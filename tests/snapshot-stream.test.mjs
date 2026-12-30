import test from "node:test";
import assert from "node:assert/strict";
import { randomBytes, randomUUID } from "node:crypto";
import { spawnSync } from "node:child_process";
import { chmod, link, mkdtemp, readFile, rm, symlink, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { captureStream, checkStream, recoverStream } from "../operator/snapshot-stream.mjs";
import { recover, unpack } from "../operator/snapshot.mjs";

const origin = "https://snapshot.example.invalid";
const key = randomBytes(32);

async function fixture(t) {
  const dir = await mkdtemp(join(tmpdir(), "cumulus-stream-"));
  await chmod(dir, 0o700);
  t.after(() => rm(dir, { recursive: true, force: true }));
  return join(dir, "snapshot");
}
function item(n = 88) {
  return {
    owner_id: randomUUID(), workspace_id: randomUUID(), revision: "4", edit_id: randomUUID(),
    sealed: "CM1." + randomBytes(n).toString("base64"),
  };
}
function stub(rows, count = rows.length, size = 1024) {
  let index = 0;
  return {
    seen: [], live: rows.map((r) => ({ ...r })),
    async query(sql, params) {
      this.seen.push(sql);
      if (sql.startsWith("select count")) return { rows: [{ owners: count, bytes: size }] };
      if (sql.startsWith("declare ")) {
        index = 0;
        assert(sql.endsWith("order by owner_id"));
      } else if (sql.startsWith("fetch ")) {
        assert.equal(sql, "fetch forward 1 from cumulus_copy");
        return { rows: index === rows.length ? [] : [rows[index++]] };
      } else if (sql.startsWith("select 1")) {
        const [owner, ws, rev] = params;
        return { rowCount: this.live.some((r) =>
          r.owner_id === owner && r.workspace_id === ws && +r.revision >= +rev
        ) ? 1 : 0 };
      } else {
        assert(/^(begin isolation level repeatable read read only|set local |commit|rollback|close )/.test(sql));
      }
      return { rows: [] };
    },
  };
}

test("stream handles empty and multi-chunk rows, with CMSNAP01 and CMRESC01 compatibility", async (t) => {
  for (const n of [0, 3]) {
    const file = await fixture(t);
    const rows = [item(), item(586000), item(196608)].slice(0, n)
      .sort((a, b) => a.owner_id.localeCompare(b.owner_id));
    const db = stub(rows);
    const result = await captureStream(db, file, origin, key);
    assert.deepEqual(Object.keys(result).sort(), ["at", "count", "size"]);
    assert.equal(result.count, n);
    assert.deepEqual(await checkStream(file, origin, key), result);
    const blob = await readFile(file);
    assert.equal(blob.length, result.size);
    assert(!blob.includes(origin));
    assert.deepEqual(unpack(blob, origin, key).rows, rows);
    for (const row of rows) {
      assert(!blob.includes(row.owner_id));
      const fromStream = await recoverStream(db, file, origin, row.owner_id, key);
      const old = await recover(db, blob, origin, row.owner_id, key);
      assert(fromStream.equals(old));
      assert.equal(fromStream.subarray(0, 8).toString(), "CMRESC01");
    }
    await assert.rejects(recoverStream(db, file, origin, randomUUID(), key));
    await assert.rejects(captureStream(db, file, origin, key));
    assert((await readFile(file)).equals(blob));
  }
});

test("incomplete or changed files never reach live account lookup", async (t) => {
  const file = await fixture(t);
  const a = item(300000), db = stub([a]);
  await captureStream(db, file, origin, key);
  db.seen = [];
  const original = await readFile(file);
  const run = (k = key, host = origin) => recoverStream(db, file, host, a.owner_id, k);
  await assert.rejects(run(randomBytes(32)));
  await assert.rejects(run(key, "https://other.example.invalid"));
  await assert.rejects(run(key, "http://snapshot.example.invalid"));
  for (const index of [0, 9, 20, 264000, original.length - 1]) {
    const copy = Buffer.from(original);
    copy[index] ^= 128;
    await writeFile(file, copy);
    await assert.rejects(run());
  }
  for (const bytes of [original.subarray(0, 5), original.subarray(0, -16),
    Buffer.concat([original, original])]) {
    await writeFile(file, bytes);
    await assert.rejects(run());
  }
  assert.deepEqual(db.seen, []);
});

test("a removed, replaced or rolled back workspace cannot receive an old rescue", async (t) => {
  const file = await fixture(t), a = item(), db = stub([a]);
  await captureStream(db, file, origin, key);
  for (const live of [[], [{ ...a, workspace_id: randomUUID() }], [{ ...a, revision: "3" }]]) {
    db.live = live;
    await assert.rejects(recoverStream(db, file, origin, a.owner_id, key));
  }
  db.live = [{ ...a, revision: "5" }];
  assert((await recoverStream(db, file, origin, a.owner_id, key)).length > 36);
});

test("reject links, permissive modes, oversized predictions and inconsistent cursors", async (t) => {
  const file = await fixture(t), a = item(), db = stub([a]);
  await captureStream(db, file, origin, key);
  await symlink(file, file + ".link");
  await assert.rejects(checkStream(file + ".link", origin, key));
  await chmod(file, 0o640);
  await assert.rejects(checkStream(file, origin, key));
  await chmod(file, 0o600);
  await link(file, file + ".extra");
  await assert.rejects(checkStream(file, origin, key));
  for (const bad of [stub([a], 1, 8 * 1024 ** 3), stub([a], 2), stub([a], 0), stub([a, a]),
    stub([{ ...a, spend: 33 }]), stub([{ ...a, sealed: "missing" }])]) {
    const out = await fixture(t);
    await assert.rejects(captureStream(bad, out, origin, key));
    assert.equal(bad.seen.at(-1), "rollback");
    await assert.rejects(checkStream(out, origin, key));
  }
});

test("standalone check needs no database, rejects duplicate options and discloses no identity", async (t) => {
  const file = await fixture(t), a = item();
  await writeFile(file + ".key", key, { flag: "wx", mode: 0o600 });
  await captureStream(stub([a]), file, origin, key);
  const run = (...args) => spawnSync(process.execPath, [
    "operator/snapshot-stream.mjs", "check", "--file", file,
    "--origin", origin, "--key-file", file + ".key", ...args,
  ], { env: {}, encoding: "utf8" });
  const result = run();
  assert.equal(result.status, 0);
  assert.match(result.stdout, /^Verified 1 encrypted workspaces at [0-9T:Z.\-]+\n$/);
  for (const args of [["--origin", origin], ["--out", file], ["--account-file", file]]) {
    const err = run(...args);
    assert.equal(err.status, 1);
    assert.equal(err.stdout, "");
    assert.equal(err.stderr, "Streaming backup refused. Check docs/operations.md.\n");
  }
});
