import { type EventRow, Unavailable } from "./billing.ts";
import pg from "npm:pg@8.16.3";

type Settings = (name: string) => string | undefined;
export function writerConfig(read: Settings) {
  const user = read("CUMULUS_WRITER_USER");
  const host = read("CUMULUS_WRITER_HOST");
  const port = Number(read("CUMULUS_WRITER_PORT") || "5432");
  const password = read("CUMULUS_WRITER_PASSWORD");
  const ca = read("CUMULUS_WRITER_CA");
  // Do not accept a free-form DSN or honor parameters that can disable TLS.
  if (
    !user || !/^cumulus_receipt_writer(?:\.[a-z0-9]{20})?$/.test(user) ||
    !host || !/^(?=.{3,253}$)[a-z0-9](?:[a-z0-9.-]*[a-z0-9])?$/.test(host) ||
    !Number.isInteger(port) || port < 1 || port > 65535 ||
    !password || password.length < 32 || password.startsWith("sb_") ||
    (ca && !ca.startsWith("-----BEGIN CERTIFICATE-----"))
  ) throw new Unavailable();
  return {
    user,
    host,
    port,
    database: "postgres",
    password,
    ssl: { rejectUnauthorized: true, servername: host, ...(ca ? { ca } : {}) },
    application_name: "cumulus-verifier",
    max: 1,
    idleTimeoutMillis: 5000,
    connectionTimeoutMillis: 5000,
    query_timeout: 8000,
  };
}

// Dedicated Postgres role. Its only Cumulus privilege is EXECUTE on this one
// function. The PostgREST API schemas expose no receipt or entitlement RPC.
export function receiptWriter(read: Settings) {
  const pool = new pg.Pool(writerConfig(read));
  pool.on(
    "error",
    () => {/* never log connection details or transaction IDs */},
  );
  return async (row: EventRow) => {
    const result = await pool.query(
      "select case when current_user='cumulus_receipt_writer' then " +
        "cumulus_private.record_purchase($1,$2,$3,$4,$5,$6,$7) else null end as recorded",
      [
        row.account_token,
        row.receipt_hash,
        row.ends_at,
        row.event_at,
        row.is_revoked,
        row.store_environment,
        row.period_at,
      ],
    );
    const recorded = result.rows[0]?.recorded;
    if (typeof recorded !== "boolean") throw new Unavailable();
    return recorded;
  };
}
