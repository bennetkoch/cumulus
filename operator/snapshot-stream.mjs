// Stream the existing CMSNAP01 envelope using whitespace between JSON rows.
// A rescue is only released after full-file authentication, structural checks
// and the same live-workspace check used for the compact operator backup.
import { createCipheriv, createDecipheriv, randomBytes } from "node:crypto";
import { constants as F, open } from "node:fs/promises";
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";
import { parseArgs } from "node:util";
import pg from "pg";
import { connection } from "../scripts/setup.mjs";
import {
  base, check, createFile, fileInfo, read, releaseRow, save, transaction, validate,
} from "./snapshot.mjs";

const magic = Buffer.from("CMSNAP01");
const maxFile = 8 * 1024 ** 3;
const maxRow = 8388608 + 512;
const uuid = /^[a-f\d]{8}-(?:[a-f\d]{4}-){3}[a-f\d]{12}$/;
const header = (origin, at) =>
  JSON.stringify({ origin, at }).slice(0, -1) + ',"rows":[';

function inputs(origin, key) {
  base(origin);
  check(Buffer.isBuffer(key) && key.length === 32);
}

async function emit(fd, bytes) {
  let offset = 0;
  while (offset < bytes.length) {
    const { bytesWritten } = await fd.write(bytes, offset, bytes.length - offset);
    check(bytesWritten > 0);
    offset += bytesWritten;
  }
}

export async function captureStream(db, file, origin, key) {
  inputs(origin, key);
  // PostgreSQL guarantees one consistent view. row_security=off raises
  // an error on filtered reads rather than producing a partial snapshot.
  const expected = await transaction(db, async () => {
    const stats = (await db.query(
      "select count(*)::text as owners, coalesce(sum(octet_length(sealed)+512),0)::text as bytes " +
        "from public.cumulus_workspaces",
    )).rows[0];
    const total = Number(stats.owners), limit = Number(stats.bytes);
    check(Number.isSafeInteger(total) && total >= 0);
    check(Number.isSafeInteger(limit) && limit >= 0 && limit + 1024 <= maxFile);
    const at = new Date().toISOString();
    await db.query(
      "declare cumulus_copy no scroll cursor for select owner_id,workspace_id," +
        "revision::text,edit_id,sealed from public.cumulus_workspaces order by owner_id",
    );
    const fd = await createFile(file);
    try {
      const nonce = randomBytes(12);
      const enc = createCipheriv("aes-256-gcm", key, nonce);
      enc.setAAD(magic);
      await emit(fd, Buffer.concat([magic, nonce]));
      let size = 36;
      async function append(line) {
        const bytes = Buffer.byteLength(line) + 1;
        size += bytes;
        check(bytes <= maxRow && size <= maxFile);
        await emit(fd, enc.update(line + "\n", "utf8"));
      }
      await append(header(origin, at));
      let count = 0, last = "";
      for (;;) {
        const page = await db.query("fetch forward 1 from cumulus_copy");
        if (page.rows.length === 0) break;
        check(page.rows.length === 1 && count < total);
        const row = page.rows[0];
        validate(row);
        check(row.owner_id > last);
        last = row.owner_id;
        await append((count ? "," : "") + JSON.stringify(row));
        count++;
      }
      check(count === total);
      await db.query("close cumulus_copy");
      await append("]}");
      await emit(fd, Buffer.concat([enc.final(), enc.getAuthTag()]));
      await fd.sync();
      const info = await fileInfo(fd, maxFile);
      check(info.size === size);
      return { count, at, size, dev: info.dev, ino: info.ino };
    } finally {
      await fd.close();
    }
  });
  const result = await scan(file, origin, key);
  for (const k of ["count", "at", "size", "dev", "ino"]) {
    check(expected[k] === result[k]);
  }
  return summary(result);
}

async function exact(fd, position, length) {
  const block = Buffer.alloc(length);
  let index = 0;
  while (index < length) {
    const { bytesRead } = await fd.read(block, index, length - index, position + index);
    check(bytesRead > 0);
    index += bytesRead;
  }
  return block;
}

function lines(origin, owner) {
  const utf8 = new TextDecoder("utf-8", { fatal: true });
  let at, last = "", count = 0, row, end = false, size = 0, parts = [];
  function line(text) {
    check(!end);
    if (!at) {
      check(text.length <= 512);
      const candidate = JSON.parse(text + "]}").at;
      check(typeof candidate === "string" && candidate === new Date(candidate).toISOString());
      check(text === header(origin, candidate));
      at = candidate;
    } else if (text === "]}") {
      end = true;
    } else {
      check(text.startsWith(count ? ",{" : "{"));
      const item = JSON.parse(count ? text.slice(1) : text);
      validate(item);
      check(item.owner_id > last);
      last = item.owner_id;
      if (last === owner) row = item;
      count++;
    }
  }
  return {
    add(chunk) {
      let i = 0;
      while (i < chunk.length) {
        const next = chunk.indexOf(10, i);
        const segment = chunk.subarray(i, next < 0 ? chunk.length : next);
        size += segment.length;
        check(size < maxRow);
        parts.push(segment);
        if (next < 0) break;
        line(utf8.decode(Buffer.concat(parts, size)));
        parts = [];
        size = 0;
        i = next + 1;
      }
    },
    finish() {
      check(end && at && !size && !parts.length && (!owner || row));
      return { count, at, row };
    },
  };
}

async function scan(file, origin, key, owner) {
  inputs(origin, key);
  if (owner !== undefined) check(typeof owner === "string" && uuid.test(owner));
  const fd = await open(file, F.O_RDONLY | F.O_NOFOLLOW | F.O_NONBLOCK);
  try {
    const info = await fileInfo(fd, maxFile);
    const { size, dev, ino } = info;
    check(size > 36);
    const start = await exact(fd, 0, 20);
    check(start.subarray(0, 8).equals(magic));
    const tag = await exact(fd, size - 16, 16);
    async function verify(parser) {
      const dec = createDecipheriv("aes-256-gcm", key, start.subarray(8));
      dec.setAAD(magic);
      dec.setAuthTag(tag);
      for (let pos = 20; pos < size - 16;) {
        const chunk = await exact(fd, pos, Math.min(256 * 1024, size - 16 - pos));
        const clear = dec.update(chunk);
        if (parser) parser.add(clear);
        else clear.fill(0);
        pos += chunk.length;
      }
      const last = dec.final();
      if (parser) parser.add(last);
      const now = await fileInfo(fd, maxFile);
      check(["size", "ctimeMs", "mtimeMs", "dev", "ino"].every((k) => info[k] === now[k]));
    }
    // First pass discards the plaintext. Authenticate again while parsing
    // the same descriptor. No user-visible output or DB query before final().
    await verify();
    const parser = lines(origin, owner);
    await verify(parser);
    return { ...parser.finish(), size, dev, ino };
  } finally {
    await fd.close();
  }
}

function summary({ at, count, size }) {
  return { at, count, size };
}
export async function checkStream(file, origin, key) {
  return summary(await scan(file, origin, key));
}
export async function recoverStream(db, file, origin, owner, key) {
  const { row } = await scan(file, origin, key, owner);
  return await releaseRow(db, origin, owner, row);
}

async function main() {
  process.umask(0o077);
  const fields = ["file", "key-file", "origin", "account-file", "out"];
  const { values, positionals } = parseArgs({
    allowPositionals: true,
    options: Object.fromEntries(fields.map((k) => [k, { type: "string", multiple: true }])),
  });
  const op = positionals[0];
  check(positionals.length === 1 && ["create", "check", "extract"].includes(op));
  const want = fields.slice(0, op === "extract" ? 5 : 3);
  check(Object.keys(values).length === want.length);
  check(want.every((k) => values[k]?.length === 1 && values[k][0]));
  const v = Object.fromEntries(want.map((k) => [k, values[k][0]]));
  const key = await read(v["key-file"], 32);
  try {
    inputs(v.origin, key);
    if (op === "check") {
      const result = await checkStream(v.file, v.origin, key);
      console.log("Verified", result.count, "encrypted workspaces at", result.at);
      return;
    }
    const db = new pg.Client({
      ...connection(process.env),
      application_name: "cumulus-stream-backup",
    });
    try {
      await db.connect();
      if (op === "create") {
        const result = await captureStream(db, v.file, v.origin, key);
        console.log("Verified", result.count, "encrypted workspaces at", result.at);
      } else {
        const owner = (await read(v["account-file"], 64)).toString("utf8").trim();
        const bytes = await recoverStream(db, v.file, v.origin, owner, key);
        await save(v.out, bytes);
        console.log("One encrypted recovery export prepared. Verify the recipient before handoff.");
      }
    } finally {
      await db.end();
    }
  } finally {
    key.fill(0);
  }
}
if (process.argv[1] && pathToFileURL(resolve(process.argv[1])).href === import.meta.url) {
  main().catch(() => {
    console.error("Streaming backup refused. Check docs/operations.md.");
    process.exitCode = 1;
  });
}
