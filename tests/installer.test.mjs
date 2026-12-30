import assert from "node:assert/strict";
import test from "node:test";
import { connection, install, parseStatus, saveSetup, setupFile, target, testPublic } from "../scripts/setup.mjs";
import { mkdtemp, readFile, rm, stat } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
test("explicit destination and credentials", () => {
  assert.equal(target("a".repeat(20)), "a".repeat(20));
  for (
    const input of [
      "",
      "-".repeat(20),
      "https://example.com",
      "a".repeat(19) + ";",
      "a".repeat(20) + "\ncommands",
    ]
  ) {
    assert.throws(() => target(input));
  }
  const cfg = {
    PGHOST: "db.example.invalid",
    PGUSER: "postgres",
    PGDATABASE: "test",
  };
  assert.throws(() => connection({}));
  assert.throws(() => connection({ ...cfg, PGSSLMODE: "disable" }));
  assert.throws(() => connection({ ...cfg, PGPORT: "bad" }));
  assert.equal(connection(cfg).ssl.rejectUnauthorized, true);
  assert.equal(connection({ ...cfg, PGHOST: "127.0.0.1" }).ssl, false);
});
test("operator consent and read-only rechecks", async () => {
  let schema = "CUMULUS_EMPTY", writes = 0;
  const mock = {
    check: async () => schema,
    apply: async () => {
      writes++;
      schema = "CUMULUS_READY_V1";
    },
  };
  assert.equal(await install(mock, async () => false), "cancelled");
  await assert.rejects(install(mock, async () => true, true));
  assert.equal(writes, 0);
  assert.equal(await install(mock, async () => true), "installed");
  assert.equal(await install(mock, async () => true), "already");
  for (schema of ["CUMULUS_MIXED", "CUMULUS_MANAGED", "CUMULUS_UNSAFE", null]) {
    await assert.rejects(install(mock, async () => true));
  }
  assert.equal(writes, 1);
});
test("a public connection test rejects privileged input before using the network", async () => {
  await assert.rejects(
    testPublic("https://example.invalid", "sb_secret_" + "fixture"),
  );
  for (
    const url of [
      "http://example.invalid",
      "https://foo@example.invalid",
      "https://example.invalid/?query",
    ]
  ) {
    await assert.rejects(testPublic(url, "sb_publishable_" + "x".repeat(25)));
  }
});

test("device setup matches native bytes and excludes private material", () => {
  const url = "https://sync.example.invalid:8443";
  const key = "sb_publishable_" + "a".repeat(32);
  assert.equal(
    setupFile(url + "/", key),
    '{"format":"cumulus.setup.v1","origin":"' + url + '","publishable":"' + key + '"}\n',
  );
  for (const bad of [
    "https://user@sync.example.invalid", "https://evil.invalid/#host",
    "https://sync.example.invalid/route", "https://sync.example.invalid?auth",
    "https://sync.example.invalid%2fother.invalid", "http://127.0.0.1:56286",
    "https://sync.example.invalid:0", "https://test..invalid", "file:///tmp/server",
  ]) assert.throws(() => setupFile(bad, key));
  for (const bad of ["sb_secret_" + "x".repeat(30), "a.b.c", key + ".test.test", key + "\n", null]) {
    assert.throws(() => setupFile(url, bad));
  }
});

test("export waits for a successful public check and refuses overwrite", async (t) => {
  const directory = await mkdtemp(join(tmpdir(), "cumulus-settings-"));
  t.after(() => rm(directory, { recursive: true, force: true }));
  const file = join(directory, "Setup.json");
  const url = "https://sync.example.invalid";
  const key = "sb_publishable_" + "c".repeat(32);
  let mode = "managed", requests = 0;
  t.mock.method(globalThis, "fetch", async (destination, options) => {
    requests++;
    assert.equal(destination.href, url + "/rest/v1/rpc/cumulus_status");
    assert.equal(options.headers.apikey, key);
    assert.equal(options.redirect, "error");
    assert.equal(options.body, "{}");
    return Response.json({ mode, version: 1, write: false, registered: false, store_token: null });
  });
  await assert.rejects(saveSetup(file, url, "sb_secret_" + "example"));
  await assert.rejects(saveSetup(file + ".bad", url, key));
  assert.equal(requests, 0);
  await assert.rejects(saveSetup(file, url, key));
  await assert.rejects(stat(file), { code: "ENOENT" });
  mode = "self_hosted";
  await saveSetup(file, url, key);
  if (process.platform !== "win32") assert.equal((await stat(file)).mode & 0o077, 0);
  await assert.rejects(saveSetup(file, url, key + "x"));
  assert.equal(await readFile(file, "utf8"), setupFile(url, key));
  assert.equal(requests, 3);
});

test("CLI 3.8 JSON arrays, warning envelopes and unambiguous status", () => {
  const row = { cumulus_check: "CUMULUS_EMPTY" };
  const existing = { cumulus_check: "CUMULUS_READY_V1" };
  for (const output of [
    [row], row, { rows: [row], boundary: "test", warning: "untrusted data" },
    { result: [row] }, { data: row },
  ]) assert.equal(parseStatus(JSON.stringify(output)), row.cumulus_check);
  for (const invalid of [
    null, [], {}, [row, existing], [row, row], { error: "failed", rows: [row] },
    { success: false, result: [row] }, { rows: [row], data: [existing] },
    { rows: [row], cumulus_check: existing.cumulus_check },
    [{ ...row, other: 2 }], [{ cumulus_check: "CUMULUS_EMPTY " }],
    { boundary: "test", warning: "CUMULUS_EMPTY" },
  ]) assert.throws(() => parseStatus(JSON.stringify(invalid)));
  assert.throws(() => parseStatus("{"));
  assert.throws(() => parseStatus(JSON.stringify({ rows: [row], warning: "ä".repeat(65536) })));
});

test("a lost response never causes an automatic second write", async () => {
  let installed = false, writes = 0;
  const api = {
    check: () => Promise.resolve(installed ? "CUMULUS_READY_V1" : "CUMULUS_EMPTY"),
    apply: () => {
      installed = true;
      writes++;
      return Promise.reject(new Error("synthetic transport loss"));
    },
  };
  await assert.rejects(install(api, () => true), /verify:cloud/);
  assert.equal(await install(api, () => false, true), "already");
  assert.equal(writes, 1);
});
