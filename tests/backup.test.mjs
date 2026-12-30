import test from "node:test";
import { spawnSync } from "node:child_process";
import { fileURLToPath } from "node:url";
import assert from "node:assert/strict";
import {
  BackupError, inspectBackup, inspectPortableBackup, maxBackupBytes, maxPortableBytes,
  openPersonalBackup, openPortableBackup,
} from "../recovery/open.mjs";
import { synthetic, syntheticRescue, workspace } from "./fixtures/backup.mjs";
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
  for (const bad of [
    run(packet), run(Buffer.alloc(2), "--synthetic-interoperability"), run(packet, "--synthetic-journal"),
    run(packet, "--synthetic-interoperability", "file"), run(packet, "--unavailable"),
  ]) {
    assert(bad.status !== 0 && !bad.stdout.length && !bad.stderr.length);
  }
  const ok = run(packet, "--synthetic-interoperability");
  assert(ok.status === 0 && !ok.stderr.length && ok.stdout.equals(payload));
});

test("the portable reader distinguishes a personal backup and a single rescue file", async () => {
  const copy = syntheticRescue(), personal = synthetic();
  assert.equal(inspectPortableBackup(personal.bytes), "personal");
  const decoded = await openPortableBackup(personal.bytes, personal.code);
  assert(Buffer.from(decoded.bytes).equals(personal.payload));
  decoded.bytes.fill(0);
  assert.equal(inspectPortableBackup(copy.bytes), "rescue");
  await assert.rejects(openPersonalBackup(copy.bytes, copy.code), reason("rescue"));
  await assert.rejects(openPortableBackup(copy.bytes, personal.code), reason("pair"));
  await assert.rejects(openPortableBackup(personal.bytes, copy.code), reason("pair"));
  for (const origin of ["https://sync.example.invalid", "https://sync.example.invalid:443",
    "https://127.0.0.1:8080", "https://lab-1.example.invalid:65535"]) {
    const { bytes, payload, code } = syntheticRescue(workspace(2, 4), origin, "9007199254740991");
    const buf = new Uint8Array(bytes.length + 43);
    buf.set(bytes, 17);
    const slice = buf.subarray(17, 17 + bytes.length);
    assert.equal(inspectPortableBackup(slice), "rescue");
    const opened = await openPortableBackup(slice, code);
    assert.deepEqual(Object.keys(opened).sort(), ["bytes", "counts"]);
    assert.deepEqual(opened.counts, { accounts: 2, entries: 8 });
    assert(Buffer.from(opened.bytes).equals(payload));
    opened.bytes.fill(0);
    assert(bytes.equals(slice));
  }
  const invalid = syntheticRescue({ ...workspace(), format: 42 });
  await assert.rejects(openPortableBackup(invalid.bytes, invalid.code), reason("document"));
});

test("reject malformed rescue headers and full-host snapshots before asking for a key", async () => {
  const { bytes, context } = syntheticRescue();
  const wrong = (val, i) => {
    const fields = [...context];
    fields[i] = val;
    const tag = Buffer.from(fields.join("\n"));
    const frame = Buffer.concat([bytes.subarray(0, 12), tag, bytes.subarray(12 + bytes.readUInt32BE(8))]);
    frame.writeUInt32BE(tag.length, 8);
    return frame;
  };
  const broken = (length) => {
    const f = Buffer.from(bytes);
    f.writeUInt32BE(length, 8);
    return f;
  };
  for (const file of [
    null, new Uint8Array(0), Buffer.alloc(121, "CMSNAP01"), Buffer.alloc(48, "CMRESC01"),
    bytes.subarray(0, 8), bytes.subarray(0, 12 + bytes.readUInt32BE(8) + 28),
    Buffer.concat([bytes, Buffer.alloc(maxPortableBytes - bytes.length + 1)]),
    Buffer.concat([bytes.subarray(0, 12 + bytes.readUInt32BE(8)), Buffer.alloc(6_000_029)]),
    ...[0, 1, 640, 641, 0xffffffff].map(broken),
    wrong("CUMULUS1", 0), wrong("\uFEFFCM1", 0), wrong("CM1\r", 0),
    wrong("invalid", 2), wrong("00000000-0000-0000-0000-00000000000a", 3),
    wrong(context[5] + "\n", 5), wrong(context[5] + "\0", 5),
    ...["", "0", "01", "9007199254740992", "-1", "3.0", "3e1", "+1"].map((n) => wrong(n, 4)),
    ...["http://a.example", "https://example", "https://a.example/secret", "https://user@a.example",
      "https://a..example", "https://a.example:65536", "https://a.example?qs", "https://ä.example",
      "https://" + "a".repeat(312) + ".example"].map((host) => wrong(host, 1)),
  ]) {
    assert.throws(() => inspectPortableBackup(file), reason("file"));
    await assert.rejects(openPortableBackup(file, ""), reason("file"));
  }
});

test("a rescue file authenticates the exact origin, owner, workspace, revision and edit", async () => {
  const { bytes, code, context } = syntheticRescue();
  let at = 12 + context[0].length + 1;
  for (let field = 1; field < context.length; field++) {
    const changed = Buffer.from(bytes);
    const offset = field === 1 ? at + "https://".length : at;
    changed[offset] = changed[offset] === 49 ? 50 : 49;
    assert.equal(inspectPortableBackup(changed), "rescue");
    await assert.rejects(openPortableBackup(changed, code), reason("pair"));
    at += context[field].length + 1;
  }
  const truncated = bytes.subarray(0, -1);
  await assert.rejects(openPortableBackup(truncated, code), reason("pair"));
});
