import test from "node:test";
import { spawnSync } from "node:child_process";
import { fileURLToPath } from "node:url";
import assert from "node:assert/strict";
import {
  BackupError, inspectBackup, maxBackupBytes, openPersonalBackup,
} from "../recovery/open.mjs";
import { synthetic, workspace } from "./fixtures/backup.mjs";
const reason = (tag) => (error) => error instanceof BackupError && error.message === tag;

test("a personal backup returns the exact bytes with only counts in the preview", async () => {
  for (const [accounts, rows] of [[1, 0], [2, 3], [24, 2], [24, 500]]) {
    const { bytes, code, payload } = synthetic(workspace(accounts, rows));
    const input = Uint8Array.from(bytes);
    const result = await openPersonalBackup(input, "  " + code + "\n");
    assert.deepEqual(result.counts, { accounts, entries: accounts * rows });
    assert(Buffer.from(result.bytes).equals(payload));
    assert(Buffer.from(input).equals(bytes));
    result.bytes.fill(0);
  }
});

test("reject other Cumulus formats, incomplete envelopes and oversized files", async () => {
  for (const data of [
    null, "CUMULUS1", new Uint8Array(), new Uint8Array(100),
    Buffer.from("CUMULUS1"), Buffer.alloc(maxBackupBytes + 1, "CUMULUS1"),
    Buffer.from(JSON.stringify(workspace())),
  ]) assert.throws(() => inspectBackup(data), reason("file"));
  assert.throws(() => inspectBackup(Buffer.from("CMRESC01")), reason("rescue"));
});

test("only the correct canonical key opens this specific authenticated backup", async () => {
  const first = synthetic(), second = synthetic();
  for (const code of ["", first.code.slice(1), first.code + "=", "  ", 42, "a".repeat(145)]) {
    await assert.rejects(openPersonalBackup(first.bytes, code), reason("key"));
  }
  await assert.rejects(openPersonalBackup(first.bytes, second.code), reason("pair"));
  const broken = Buffer.from(first.bytes);
  broken[broken.length - 1] ^= 1;
  await assert.rejects(openPersonalBackup(broken, first.code), reason("pair"));
});

test("a valid envelope does not turn other formats or invalid counts into a workspace", async () => {
  const other = workspace();
  other.notebook.portfolio.accounts[1].id = other.notebook.portfolio.accounts[0].id;
  const duplicate = workspace(1);
  duplicate.notebook.portfolio.accounts[0].book.rows[1].id = "local-1";
  const demo = workspace(1);
  demo.notebook.portfolio.accounts[0].book.origin = "demo";
  for (const invalid of [
    other, duplicate, demo, { ...workspace(), format: 2 }, workspace(0), workspace(25),
    workspace(1, 12001), { ...workspace(), note: "€".repeat(2000) },
    Buffer.from([255]), Buffer.from("not JSON"), false,
  ]) {
    const { bytes, code } = synthetic(invalid);
    await assert.rejects(openPersonalBackup(bytes, code), reason("document"));
  }
});

test("the interop child keeps the synthetic test confined to its pipes", () => {
  const cmd = fileURLToPath(new URL("./integration/backup.mjs", import.meta.url));
  const { bytes, code, payload } = synthetic(workspace(1, 2));
  const packet = Buffer.concat([Buffer.from(code), bytes]);
  const run = (input, ...args) =>
    spawnSync(process.execPath, [cmd, ...args], { input, timeout: 8000 });
  for (const bad of [run(packet), run(Buffer.alloc(2), "--synthetic-interoperability")]) {
    assert(bad.status !== 0 && !bad.stdout.length && !bad.stderr.length);
  }
  const ok = run(packet, "--synthetic-interoperability");
  assert(ok.status === 0 && !ok.stderr.length && ok.stdout.equals(payload));
});
