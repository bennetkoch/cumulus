// Operator-only. No install or repair path, interactive prompts or data reads.
import { readFile } from "node:fs/promises";
import { pathToFileURL } from "node:url";
import { connection } from "../scripts/setup.mjs";
import { review } from "./review.mjs";

// A result must be unambiguous. Never reflect a server string, exception,
// hostname, object identifier or query text into the operator log.
const categories = new Set([
  "read_only", "catalog_path", "baseline", "owner_service", "other_schema",
  "other_relation", "other_routine", "ownership", "table_shape", "columns_or_key",
  "routine_settings", "delete_cascade", "rewrite_or_trigger", "publication",
  "storage_policy", "storage_access", "auth_access", "client_role", "role_membership",
  "delegation", "writer_lock",
]);

export function validate(rows) {
  if (
    !Array.isArray(rows) || rows.length !== 1 || !rows[0] ||
    Object.keys(rows[0]).length !== 2
  ) throw Error("Incomplete assessment");
  const { decision, findings } = rows[0];
  if (
    !Array.isArray(findings) || new Set(findings).size !== findings.length ||
    !findings.every((item) => categories.has(item)) ||
    decision !== (findings.length ? "HOLD" : "CATALOG_MATCH")
  ) throw Error("Unexpected assessment");
  return { decision, findings };
}

async function audit(mode) {
  const sql = review(mode);
  const options = connection(process.env);
  if (options.ssl && process.env.PGSSLROOTCERT) {
    options.ssl.ca = await readFile(process.env.PGSSLROOTCERT);
  }
  const { default: pg } = await import("pg");
  const db = new pg.Client({
    ...options,
    application_name: "cumulus-catalog-review",
    options: "-c default_transaction_read_only=on -c search_path=pg_catalog,pg_temp",
    statement_timeout: 20000,
    lock_timeout: 3000,
    query_timeout: 25000,
  });
  let interrupted = false;
  db.on("error", () => { interrupted = true; });
  let report;
  try {
    await db.connect();
    await db.query("begin isolation level repeatable read read only");
    await db.query("set local search_path=pg_catalog,pg_temp");
    report = validate((await db.query(sql)).rows);
    await db.query("rollback");
  } finally {
    await db.end();
  }
  if (interrupted) throw Error("Connection interrupted");
  return report;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const [protocol, mode, ...extra] = process.argv.slice(2);
  if (protocol !== "--pg" || !["--managed", "--self-hosted"].includes(mode) || extra.length) {
    const help = protocol === "--help" && mode === undefined;
    const out = help ? process.stdout : process.stderr;
    out.write(
      "Usage: node operator/check-host.mjs --pg --managed | --pg --self-hosted\n" +
      "Read-only catalog check. Set PGHOST, PGUSER and PGDATABASE. See docs/operations.md.\n",
    );
    if (!help) process.exitCode = 2;
  } else {
    try {
      const result = await audit(mode === "--managed" ? "managed" : "self_hosted");
      process.stdout.write(JSON.stringify(result) + "\n");
      if (result.decision !== "CATALOG_MATCH") process.exitCode = 3;
    } catch {
      process.stderr.write("HOLD. Catalog check incomplete. Check the target, TLS, permissions and release.\n");
      process.exitCode = 4;
    }
  }
}
