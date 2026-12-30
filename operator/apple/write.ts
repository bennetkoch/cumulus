import pg from "pg";
import { writerConfig } from "../../supabase/functions/_shared/writer.ts";
import type { EventRow } from "../../supabase/functions/_shared/billing.ts";
import { check, Hold } from "./plan.ts";

// Direct TLS connection. No privileged credential, implicit environment fallback
// or persistence of the source payload. A rejected row rolls back the batch.
export async function applySandbox(
  read: (key: string) => string | undefined,
  rows: readonly EventRow[],
): Promise<number> {
  check(read("CUMULUS_STORE_ENVIRONMENT") === "Sandbox", "ENVIRONMENT");
  check(
    rows.length <= 30 && rows.every((r) => r.store_environment === "Sandbox"),
    "ENVIRONMENT",
  );
  if (!rows.length) return 0;
  for (
    const variable of [
      "PGUSER",
      "PGDATABASE",
      "PGPORT",
      "PGHOST",
      "PGPASSWORD",
      "PGBINARY",
      "PGOPTIONS",
      "PGCLIENT_ENCODING",
      "PGREPLICATION",
      "PGAPPNAME",
      "PGCONNECT_TIMEOUT",
    ]
  ) check(!read(variable), "CONFIG");
  const client = new pg.Client(writerConfig(read));
  client.on("error", () => {});
  let committing = false, begun = false;
  try {
    await client.connect();
    await client.query("begin");
    begun = true;
    await client.query("set local search_path=pg_catalog");
    await client.query("set local lock_timeout='2s'");
    await client.query("set local statement_timeout='5s'");
    // effective name is checked after pool routing. A broadly scoped user or
    // a session switched from an administrative account is not permitted.
    const profile = await client.query(
      "select current_user=session_user and current_user='cumulus_receipt_writer' and not (rolsuper or rolcreaterole or rolcreatedb or rolreplication or rolbypassrls or rolinherit) as allowed from pg_catalog.pg_roles where rolname=current_user",
    );
    check(
      profile.rows.length === 1 && profile.rows[0].allowed === true,
      "WRITER",
    );
    // The function independently validates the installation/environment,
    // membership, account binding, period ordering and existing revocations.
    for (
      const row of [...rows].sort((a, b) =>
        a.receipt_hash.localeCompare(b.receipt_hash)
      )
    ) {
      const result = await client.query(
        "select cumulus_private.record_purchase($1,$2,$3,$4,$5,$6,$7) as accepted",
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
      check(
        result.rows.length === 1 && result.rows[0].accepted === true,
        "CONFLICT",
      );
    }
    committing = true;
    const result = await client.query("commit");
    check(result.command === "COMMIT", "UNCERTAIN");
    return rows.length;
  } catch (e) {
    if (committing) throw new Hold("UNCERTAIN");
    if (begun) await client.query("rollback").catch(() => {});
    throw e instanceof Hold ? e : new Hold("WRITER");
  } finally {
    await client.end().catch(() => {});
  }
}
