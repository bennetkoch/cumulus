import { spawnSync } from "node:child_process";
import fs from "node:fs";
import path from "node:path";
import assert from "node:assert/strict";
import { randomBytes } from "node:crypto";

export function tlsSettings(root) {
  assert.match(root, /\/cumulus-lab-[^/]+$/);
  const crt = root + "/private/server.crt", key = root + "/private/server.key";
  fs.writeFileSync(
    "private/tls.cfg",
    "[req]\ndistinguished_name=dn\nprompt=no\nx509_extensions=ext\n[dn]\nCN=localhost\n[ext]\nsubjectAltName=DNS:localhost,IP:127.0.0.1\nbasicConstraints=critical,CA:TRUE\n",
  );
  const result = spawnSync("openssl", [
    "req",
    "-nodes",
    "-x509",
    "-newkey",
    "rsa:2048",
    "-sha256",
    "-days",
    "1",
    "-config",
    "private/tls.cfg",
    "-keyout",
    key,
    "-out",
    crt,
  ], { stdio: "ignore" });
  assert.equal(result.status, 0);
  fs.chmodSync(key, 0o600);
  return [
    "-c",
    "ssl=on",
    "-c",
    "ssl_cert_file=" + crt,
    "-c",
    "ssl_key_file=" + key,
  ];
}

export async function runWriter(c, source, bill, reconcile = false) {
  assert.equal(
    (await c.query("show data_directory")).rows[0].data_directory,
    process.cwd() + "/work/postgres/pgdata",
  );
  const secret = randomBytes(40).toString("hex");
  await c.query(
    "alter role cumulus_receipt_writer login password '" + secret + "'",
  );
  try {
    const steps = reconcile ? ["rollback", "accept"] : ["verify"];
    for (const action of steps) {
      const check = spawnSync("deno", [
        "run",
        "--frozen",
        "--cached-only",
        "--allow-env=USER,USERNAME,NODE_PG_FORCE_NATIVE,PGUSER,PGDATABASE,PGPORT,PGHOST,PGPASSWORD,PGBINARY,PGOPTIONS,PGCLIENT_ENCODING,PGREPLICATION,PGAPPNAME,PGCONNECT_TIMEOUT",
        "--allow-net=localhost:56287,127.0.0.1:56287,[::1]:56287",
        "--config=./deno.json",
        reconcile
          ? "../../tests/integration/reconcile.ts"
          : "../../tests/integration/writer.ts",
      ], {
        cwd: path.join(source, "supabase/functions"),
        timeout: 22000,
        input: JSON.stringify({
          ca: fs.readFileSync("private/server.crt", "utf8"),
          secret,
          event: bill,
          action,
        }),
        encoding: "utf8",
        // No inherited PG*, access tokens or secrets.
        env: {
          PATH: process.env.PATH,
          HOME: process.env.HOME,
          ...process.env.DENO_DIR ? { DENO_DIR: process.env.DENO_DIR } : {},
        },
      });
      if (check.status !== 0) {
        const verdict = check.stderr?.trim().split("\n").pop() || "";
        if (/^[a-zA-Z]{1,32}( [A-Z_0-9]{1,48})?$/.test(verdict)) {
          console.error("Writer test:", verdict);
        }
        throw Error(
          "TLS writer failed. First run npm run test:edge to populate the Deno cache.",
        );
      }
      if (reconcile) {
        assert.equal(check.stdout.trim(), "Sandbox reconciliation verified");
        const result = await c.query(
          "select count(*)::int as n from cumulus_private.entitlements",
        );
        assert.equal(result.rows[0].n, action === "rollback" ? 0 : 1);
      } else {
        assert.equal(check.stdout.trim(), "Writer TLS and role verified");
      }
    }
  } finally {
    await c.query("alter role cumulus_receipt_writer nologin password null");
  }
}
