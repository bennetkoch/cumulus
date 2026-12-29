// Produce an auditable SQL transaction. This file never connects to a server.
import { readFileSync } from "node:fs";
import { pathToFileURL } from "node:url";
const read = (name) =>
  readFileSync(new URL(name, import.meta.url), "utf8").trim();

export function managed(
  { reviewedOwner = false, sandbox = false, transaction = true } = {},
) {
  if (reviewedOwner && sandbox) {
    throw Error("Use a dedicated test host for Sandbox.");
  }
  const migration = read(
    "../supabase/migrations/20261229144602_cumulus_encrypted_workspaces.sql",
  );
  if (!/^begin;$/m.test(migration) || !migration.endsWith("commit;")) {
    throw Error("Check migration transaction");
  }
  const body = migration.replace(/^begin;$/m, "").slice(0, -"commit;".length);
  const verify = read("verify.sql").replace(/;$/, "");
  const guard = read("managed-guard.sql");
  return [
    transaction ? "begin;" : "",
    "set local lock_timeout='4s';",
    "set local statement_timeout='45s';",
    "set local cumulus.install_mode='managed';",
    "set local cumulus.reviewed_existing_host='" +
    (reviewedOwner ? "yes" : "no") + "';",
    "set local cumulus.store_environment='" +
    (sandbox ? "Sandbox" : "Production") + "';",
    guard,
    body,
    "do $validate$ declare state text; begin",
    "select cumulus_check into state from (" + verify + ") v;",
    "if state is distinct from 'CUMULUS_MANAGED' or not exists(select from cumulus_private.installation where mode='managed' and not accepting_members and store_environment=current_setting('cumulus.store_environment')) then",
    "raise exception 'Cumulus post-installation audit failed'; end if;",
    "if exists(select from pg_roles where rolname='cumulus_receipt_writer' and rolcanlogin) then raise exception 'Writer must start locked'; end if;",
    "end; $validate$;",
    transaction ? "commit;" : "",
  ].join("\n") + "\n";
}
if (
  process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href
) {
  const op = process.argv.slice(2);
  if (
    op.length !== 1 ||
    !["--dedicated", "--sandbox", "--reviewed-owner"].includes(op[0])
  ) {
    throw new Error(
      "Select one target: --dedicated, --sandbox or --reviewed-owner",
    );
  }
  process.stdout.write(
    managed({
      reviewedOwner: op[0] === "--reviewed-owner",
      sandbox: op[0] === "--sandbox",
    }),
  );
}
