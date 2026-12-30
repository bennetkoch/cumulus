// A read-only, application-level backup for small hosts. Does not include Auth,
// billing, access tokens, the owner's service or a usable recovery key.
// A restore emits ONE still encrypted file for the verified account holder.
// It never restores deleted accounts, overwrites the database or opens data.
import { createCipheriv, createDecipheriv, randomBytes } from "node:crypto";
import { constants as F, open, realpath } from "node:fs/promises";
import { dirname, resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { parseArgs } from "node:util";
import pg from "pg";
import { connection } from "../scripts/setup.mjs";

const magic = Buffer.from("CMSNAP01");
const maxBytes = 128 * 1024 ** 2;
const uuid = /^[a-f\d]{8}-(?:[a-f\d]{4}-){3}[a-f\d]{12}$/;
const fields = ["owner_id", "workspace_id", "revision", "edit_id", "sealed"];
function check(ok) {
  if (!ok) throw Error("Invalid or unavailable backup");
}
function base(origin) {
  check(
    typeof origin === "string" && origin.length < 320 &&
      /^https:\/\/[a-z0-9][a-z0-9.-]*\.[a-z0-9-]+(:[1-9][0-9]{0,4})?$/.test(
        origin,
      ),
  );
  const url = new URL(origin);
  check(
    !url.username && !url.password && !url.hostname.includes("..") &&
      [url.origin, url.origin + ":443"].includes(origin),
  );
  return origin;
}

function validate(row) {
  check(row && Object.keys(row).sort().join() === [...fields].sort().join());
  for (const field of ["owner_id", "workspace_id", "edit_id"]) {
    check(typeof row[field] === "string" && uuid.test(row[field]));
  }
  check(
    typeof row.revision === "string" && /^[1-9]\d{0,15}$/.test(row.revision) &&
      Number.isSafeInteger(+row.revision),
  );
  // Validate only the transport shape. Clients independently authenticate CM1.
  check(
    typeof row.sealed === "string" && row.sealed.length >= 48 &&
      row.sealed.length <= 8388608 && row.sealed.startsWith("CM1.") &&
      row.sealed.length % 4 === 0 &&
      !/[^A-Za-z0-9+/=]/.test(row.sealed.slice(4)),
  );
}
async function transaction(db, operation) {
  await db.query("begin isolation level repeatable read read only");
  try {
    await db.query(
      "set local statement_timeout='20s'; set local lock_timeout='2s'; set local row_security=off; set local search_path=''",
    );
    // row_security=off makes Postgres fail if results would be filtered.
    // A caller without permission to read every row cannot make a partial copy.
    const result = await operation();
    await db.query("commit");
    return result;
  } catch (e) {
    await db.query("rollback").catch(() => {});
    throw e;
  }
}
export async function capture(db, origin, key) {
  base(origin);
  check(Buffer.isBuffer(key) && key.length === 32);
  return await transaction(db, async () => {
    const stats = (await db.query(
      "select coalesce(sum(octet_length(sealed)+512),0) as size from public.cumulus_workspaces",
    )).rows[0];
    check(Number(stats.size) < maxBytes - 1024);
    const rows = (await db.query(
      "select owner_id,workspace_id,revision::text,edit_id,sealed from public.cumulus_workspaces order by owner_id",
    )).rows;
    rows.forEach(validate);
    const bytes = Buffer.from(
      JSON.stringify({ origin, at: new Date().toISOString(), rows }),
    );
    check(bytes.length + 36 <= maxBytes);
    const nonce = randomBytes(12);
    const enc = createCipheriv("aes-256-gcm", key, nonce);
    enc.setAAD(magic);
    return Buffer.concat([
      magic,
      nonce,
      enc.update(bytes),
      enc.final(),
      enc.getAuthTag(),
    ]);
  });
}
export function unpack(bytes, origin, key) {
  base(origin);
  check(
    Buffer.isBuffer(key) && key.length === 32 && Buffer.isBuffer(bytes) &&
      bytes.length <= maxBytes && bytes.length > 36 &&
      bytes.subarray(0, 8).equals(magic),
  );
  const dec = createDecipheriv("aes-256-gcm", key, bytes.subarray(8, 20));
  dec.setAAD(magic);
  dec.setAuthTag(bytes.subarray(-16));
  const data = JSON.parse(
    Buffer.concat([dec.update(bytes.subarray(20, -16)), dec.final()]).toString(
      "utf8",
    ),
  );
  check(
    data.origin === origin && Array.isArray(data.rows) &&
      !Number.isNaN(Date.parse(data.at)),
  );
  data.rows.forEach(validate);
  check(new Set(data.rows.map((r) => r.owner_id)).size === data.rows.length);
  return data;
}
export async function recover(db, bytes, origin, owner, key) {
  check(typeof owner === "string" && uuid.test(owner));
  const row = unpack(bytes, origin, key).rows.find((r) => r.owner_id === owner);
  return await releaseRow(db, origin, owner, row);
}

// Both readers authenticate the archive first. This common final step is
// the only point that authorizes a rescue against the CURRENT database.
async function releaseRow(db, origin, owner, row) {
  base(origin);
  validate(row);
  check(row.owner_id === owner);
  return await transaction(db, async () => {
    // Deleted accounts, removed workspaces and re-created workspaces stay gone.
    const result = await db.query(
      "select 1 from public.cumulus_workspaces where owner_id=$1 and workspace_id=$2 and revision >= $3",
      [owner, row.workspace_id, row.revision],
    );
    check(result.rowCount === 1);
    const upper = (s) => s.toUpperCase();
    const header = Buffer.from(
      [
        "CM1",
        origin,
        upper(owner),
        upper(row.workspace_id),
        row.revision,
        upper(row.edit_id),
      ].join("\n"),
    );
    const size = Buffer.alloc(4);
    size.writeUInt32BE(header.length);
    const ciphertext = Buffer.from(row.sealed.slice(4), "base64");
    check(
      ciphertext.length <= 6000028 &&
        ciphertext.toString("base64") === row.sealed.slice(4),
    );
    return Buffer.concat([Buffer.from("CMRESC01"), size, header, ciphertext]);
  });
}

async function fileInfo(fd, max) {
  const info = await fd.stat();
  check(
    info.isFile() && (info.mode & 0o077) === 0 && info.size <= max &&
      info.uid === process.getuid() && info.nlink === 1,
  );
  return info;
}
async function read(path, max) {
  const fd = await open(path, F.O_RDONLY | F.O_NOFOLLOW | F.O_NONBLOCK);
  try {
    const info = await fileInfo(fd, max);
    const buffer = Buffer.alloc(info.size + 1);
    const { bytesRead } = await fd.read(buffer);
    check(bytesRead === info.size);
    return buffer.subarray(0, bytesRead);
  } finally {
    await fd.close();
  }
}
async function createFile(file) {
  const dir = await realpath(dirname(resolve(file)));
  const repo = await realpath(fileURLToPath(new URL("../", import.meta.url)));
  check(dir !== repo && !dir.startsWith(repo + "/"));
  return await open(
    file,
    F.O_WRONLY | F.O_CREAT | F.O_EXCL | F.O_NOFOLLOW,
    0o600,
  );
}
async function save(file, bytes) {
  const fd = await createFile(file);
  try {
    await fd.writeFile(bytes);
    await fd.sync();
  } finally {
    await fd.close();
  }
}
// Internal helpers shared with the bounded-memory operator CLI.
export { base, check, createFile, fileInfo, read, releaseRow, save, transaction, validate };

async function main() {
  process.umask(0o077);
  const { values: v, positionals: args } = parseArgs({
    allowPositionals: true,
    options: Object.fromEntries(
      ["origin", "key-file", "file", "account-file", "out"].map(
        (k) => [k, { type: "string" }],
      ),
    ),
  });
  const op = args[0];
  check(
    args.length === 1 && ["new-key", "create", "check", "extract"].includes(op),
  );
  if (op === "new-key") {
    check(Object.keys(v).length === 1 && v["key-file"]);
    await save(v["key-file"], randomBytes(32));
    console.log("Operator key generated. Keep it separate from the archive.");
    return;
  }
  const key = await read(v["key-file"], 32);
  try {
    check(key.length === 32 && v.file && base(v.origin));
    const blob = op === "create" ? null : await read(v.file, maxBytes);
    if (op === "check") {
      const { rows, at } = unpack(blob, v.origin, key);
      console.log("Verified", rows.length, "encrypted workspaces at", at);
      return;
    }
    const db = new pg.Client({
      ...connection(process.env),
      application_name: "cumulus-offline-backup",
    });
    try {
      await db.connect();
      if (op === "create") {
        const bytes = await capture(db, v.origin, key);
        await save(v.file, bytes);
        const sealed = await read(v.file, maxBytes);
        const checked = unpack(sealed, v.origin, key);
        check(bytes.equals(sealed));
        console.log("Verified", checked.rows.length, "encrypted workspaces.");
      } else {
        const owner = (await read(v["account-file"], 64)).toString("utf8")
          .trim();
        await save(v.out, await recover(db, blob, v.origin, owner, key));
        console.log(
          "One encrypted recovery export prepared. The user needs their original sync key.",
        );
      }
    } finally {
      await db.end();
    }
  } finally {
    key.fill(0);
  }
}
if (
  process.argv[1] &&
  pathToFileURL(resolve(process.argv[1])).href === import.meta.url
) {
  main().catch(() => {
    console.error("Backup operation refused. Check docs/operations.md.");
    process.exitCode = 1;
  });
}
