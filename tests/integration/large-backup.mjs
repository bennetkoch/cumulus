import assert from "node:assert/strict";
import { randomBytes, randomUUID, createHash } from "node:crypto";
import { spawnSync } from "node:child_process";
import { readFile, statfs, stat, writeFile } from "node:fs/promises";
import { fileURLToPath } from "node:url";
import { capture } from "../../operator/snapshot.mjs";

const origin = "https://volume.example.invalid";
const path = (file) => fileURLToPath(new URL("../../operator/" + file, import.meta.url));
const digest = (bytes) => createHash("sha256").update(bytes).digest("hex");

// Only local.mjs invokes this fixture. Use real local Auth and REST on the
// empty, disposable self-hosted installation. Nothing comes from a user.
export async function checkVolume(db, login, ack, row, env) {
  assert(env.PGHOST === "127.0.0.1" && env.PGPORT === "56287");
  const disk = await statfs(".");
  assert(disk.bsize * disk.bavail >= 1200 * 1024 ** 2, "Need 1.2 GiB free in TMPDIR");
  const people = [];
  const query = () => db.query("select count(*)::text as n from public.cumulus_workspaces");
  assert.equal((await query()).rows[0].n, "0");
  for (let i = 0; i < 30; i++) {
    const user = await login();
    assert((await ack(user)).body.write);
    const bytes = randomBytes(6000028);
    const workspace_id = randomUUID();
    const item = { workspace_id, edit_id: randomUUID(), sealed: "CM1." + bytes.toString("base64") };
    const written = await row(user.token, "POST", "", item);
    assert(written.status === 201 && written.body.length === 1);
    assert(written.body[0].owner_id === user.id && written.body[0].sealed === item.sealed);
    const visible = await row(user.token, "GET", "?select=owner_id");
    assert.deepEqual(visible.body, [{ owner_id: user.id }]);
    people.push({ user, workspace_id, expected: digest(bytes) });
    if ((i + 1) % 10 === 0) console.log("PASS isolated full-size rows", i + 1);
  }
  assert.equal((await query()).rows[0].n, "30");
  const key = randomBytes(32);
  await assert.rejects(capture(db, origin, key), /Invalid or unavailable backup/);
  const file = "private/large.cmsnap", keyFile = "private/large.key";
  const write = (p, value) => writeFile(p, value, { flag: "wx", mode: 0o600 });
  await write(keyFile, key);
  const run = (op, args = [], failure = false) => {
    const result = spawnSync(process.execPath, [
      "--max-old-space-size=112", path("snapshot-stream.mjs"), op,
      "--origin", origin, "--file", file, "--key-file", keyFile, ...args,
    ], { env: op === "check" ? {} : env, timeout: 240000, encoding: "utf8" });
    assert.equal(result.status, failure ? 1 : 0, "Stream CLI " + op);
    if (failure) {
      assert.equal(result.stdout, "");
      assert.equal(result.stderr, "Streaming backup refused. Check docs/operations.md.\n");
    } else {
      assert.equal(result.stderr, "");
      if (op === "extract") assert(result.stdout.startsWith("One encrypted recovery export"));
      else assert(result.stdout.startsWith("Verified 30 encrypted workspaces at "));
    }
  };
  run("create");
  run("check");
  const info = await stat(file);
  assert(info.size > 240000000 && info.size < 240032000);
  assert((info.mode & 0o077) === 0);
  console.log("PASS 30-owner snapshot bytes", info.size, "with 112 MiB V8 old-space limit");
  for (const i of [0, 15, 29]) {
    const { user, workspace_id, expected } = people[i];
    const account = "private/account-" + i, out = "private/rescue-" + i;
    await write(account, user.id);
    run("extract", ["--account-file", account, "--out", out]);
    const bytes = await readFile(out);
    assert(bytes.subarray(0, 8).toString() === "CMRESC01");
    const start = bytes.readUInt32BE(8) + 12;
    const header = bytes.subarray(12, start).toString().split("\n");
    assert(header[2] === user.id.toUpperCase() && header[3] === workspace_id.toUpperCase());
    assert(digest(bytes.subarray(start)) === expected);
  }
  const erased = await row(people[15].user.token, "DELETE", "?revision=eq.1&select=owner_id");
  assert(erased.body.length === 1 && erased.body[0].owner_id === people[15].user.id);
  const out = "private/refused";
  run("extract", ["--account-file", "private/account-15", "--out", out], true);
  await assert.rejects(stat(out), { code: "ENOENT" });
  assert.equal((await query()).rows[0].n, "29");
  console.log("PASS three exact single-owner copies, post-snapshot deletion refused and 29 rows intact");
}
