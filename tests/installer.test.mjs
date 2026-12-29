import assert from "node:assert/strict";
import test from "node:test";
import { connection, install, target, testPublic } from "../scripts/setup.mjs";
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
