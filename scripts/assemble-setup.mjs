#!/usr/bin/env node
// Render the dashboard and CLI forms of the same transaction. No credentials,
// SDK, network connection or linked project. The deployed v1 migration is immutable.
import { mkdir, readFile, writeFile } from "node:fs/promises";
import { fileURLToPath, pathToFileURL } from "node:url";
import { resolve } from "node:path";
import { createHash } from "node:crypto";

const root = fileURLToPath(new URL("../", import.meta.url));
const read = (name) => readFile(resolve(root, name), "utf8");
const migration =
  "supabase/migrations/20261229144602_cumulus_encrypted_workspaces.sql";
const digest = (s) => createHash("sha256").update(s).digest("hex");

// Inventory only. Never return account, file, table, or application names.
// A compatible stack may not install Storage. The transactional guard below
// checks its contents whenever Storage is present, including on --pg runs.
const fresh = `
    pg_catalog.row_security_active('auth.users'::regclass)
    or exists(select from auth.users)
    or exists(select from auth.sessions)
    or exists(select from pg_catalog.pg_trigger t
      where t.tgrelid in ('auth.users'::regclass,'auth.sessions'::regclass)
        and not t.tgisinternal)
    or exists(select from pg_catalog.pg_policy p join pg_catalog.pg_class c on c.oid=p.polrelid
      where c.relnamespace=pg_catalog.to_regnamespace('storage'))
    or exists(select from pg_catalog.pg_proc p
      where p.pronamespace='public'::regnamespace
        and not exists(select from pg_catalog.pg_depend d
          where d.classid='pg_catalog.pg_proc'::regclass and d.objid=p.oid and d.deptype='e'))
    or exists(select from pg_catalog.pg_class c
      join pg_catalog.pg_namespace n on n.oid=c.relnamespace
      where c.relkind in ('r','p','m','v','f','S')
        and n.nspname !~ '^pg_'
        and n.nspname not in ('information_schema','auth','storage','extensions','graphql',
          'graphql_public','realtime','_realtime','vault','supabase_migrations','supabase_functions',
          'pgsodium','pgsodium_masks','pgbouncer','net','cron')
        and not exists(select from pg_catalog.pg_depend d
          where d.classid='pg_catalog.pg_class'::regclass and d.objid=c.oid and d.deptype='e'))`;
const stored = `
    or pg_catalog.row_security_active('storage.buckets'::regclass)
    or pg_catalog.row_security_active('storage.objects'::regclass)
    or exists(select from storage.buckets)
    or exists(select from storage.objects)`;

export async function bundle() {
  const original = await read(migration);
  // A changed migration needs a conscious review and regenerated guides.
  if (
    digest(original) !==
      "a71ab3d3a76034bba94ba3ca165fefe82df4ca825ed8fd49d9d6c5e67d1aa2e1"
  ) {
    throw new Error(
      "Review the v1 migration before producing another installer",
    );
  }
  const inspect = (await read("operator/verify.sql")).trim().replace(/;$/, "");
  const preflight = (hosted) =>
    `-- Read-only. Select the correct project in the dashboard first.
-- Returns one status. CUMULUS_EMPTY is a necessary condition, not a guarantee.
with cumulus_structure as (
${inspect}
)
select case when cumulus_check='CUMULUS_EMPTY' and (${fresh}${
      hosted ? stored : ""
    }
  ) then 'CUMULUS_MIXED' else cumulus_check end as cumulus_check
from cumulus_structure;
`;
  const start = original.indexOf("do $install$");
  const finish = original.lastIndexOf("notify pgrst");
  const stripBilling = /-- No public billing RPC\.[\s\S]*?\$billing\$;\n/;
  if (start < 0 || finish <= start || !stripBilling.test(original)) {
    throw new Error("Review the transaction markers");
  }
  const ddl = original.slice(start, finish).replace(stripBilling, "").trim();
  const changes = `set local lock_timeout = '4s';
set local statement_timeout = '45s';
set local search_path = pg_catalog, public;
set local row_security = off;
set local cumulus.install_mode = 'self_hosted';
set local cumulus.store_environment = 'Production';

do $dedicated$
declare checked text;
begin
  select q.cumulus_check into strict checked from (
${preflight(false).trim().slice(0, -1)}
  ) as q;
  if checked is distinct from 'CUMULUS_EMPTY' then
    raise exception 'Stop. Choose an empty, dedicated Supabase project.';
  end if;
  if pg_catalog.to_regnamespace('storage') is not null then
    if pg_catalog.to_regclass('storage.buckets') is null
      or pg_catalog.to_regclass('storage.objects') is null then
      raise exception 'Stop. The Storage installation is incomplete.';
    end if;
    if false${stored} then
      raise exception 'Stop. Select a project without Storage data.';
    end if;
  end if;
end
$dedicated$;

${ddl}

-- Reject unexpected effective permissions inside the same transaction.
do $inspect$
declare checked text;
begin
  select q.cumulus_check into strict checked from (
${inspect}
  ) as q;
  if checked is distinct from 'CUMULUS_READY_V1' then
    raise exception 'Cumulus verification failed. Rolling back installation.';
  end if;
end
$inspect$;

notify pgrst, 'reload schema';`;
  // A prepared-query transport only accepts one statement. Keep the same
  // preflight, DDL and in-transaction verification. PostgreSQL commits the
  // top-level DO atomically. The installer does a fresh read afterwards.
  if (changes.includes("$cumulus_bootstrap$")) {
    throw new Error("Review the CLI block delimiter");
  }
  const single = `-- Dedicated self-hosted projects only. Generated by scripts/assemble-setup.mjs.
-- Send this entire statement with the CLI installer. Do not select fragments.
do $cumulus_bootstrap$
begin
${changes}
end;
$cumulus_bootstrap$;
`;
  const install = `-- Cumulus self-hosted sync v1. New, dedicated Supabase projects only.
-- Run this WHOLE file, after reviewing it. Never run selected fragments.
-- No account, workspace or file is removed by installation. A routine for
-- later authenticated account closure is defined here, never called here.
begin;
${changes}
commit;

-- Report the actual committed state even if only this statement is selected.
${inspect};
`;
  return {
    "setup/check.sql": preflight(true),
    "operator/self-check.sql": preflight(false),
    "operator/cli-install.sql": single,
    "setup/install.sql": install,
  };
}

export async function verifyBundle() {
  for (const [name, data] of Object.entries(await bundle())) {
    if (await read(name) !== data) throw new Error("Regenerate " + name);
  }
}

if (
  process.argv[1] &&
  pathToFileURL(resolve(process.argv[1])).href === import.meta.url
) {
  if (process.argv.length === 3 && process.argv[2] === "--write") {
    await mkdir(resolve(root, "setup"), { recursive: true });
    for (const [file, data] of Object.entries(await bundle())) {
      await writeFile(resolve(root, file), data, "utf8");
    }
  } else if (process.argv.length !== 2) {
    throw new Error("Use no arguments to check or --write to regenerate");
  }
  await verifyBundle();
  console.log("Self-hosted checks and installer match the reviewed source");
}
