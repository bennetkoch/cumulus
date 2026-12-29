// Synthetic coexistence checks. This file is imported by local.mjs only after
// it has verified a brand new, private PostgreSQL data directory on loopback.
// Never point the fixture at a linked Supabase project.
import { readFileSync } from "node:fs";
import { createHash, randomBytes } from "node:crypto";
import assert from "node:assert/strict";
const file = (p) =>
  readFileSync(new URL("../../app/Service/" + p, import.meta.url), "utf8");
const pins = JSON.parse(file("source-map.json"));
const hash = (x) => createHash("sha256").update(x).digest("hex");
const pinned = (p) => {
  const text = file(p);
  if (pins[p]) assert.equal(hash(text), pins[p], p);
  else {assert(
      ["tests/lab.sql", "setup/foundation.sql", "setup/commission.sql"]
        .includes(p),
    );}
  return text;
};

async function fingerprint(db) {
  // Do not select any application rows. Compare structure, ACLs, policies,
  // routine definitions and constraints on both sides of the migration.
  const sql = `with targets as (
    select c.* from pg_class c join pg_namespace n on n.oid=c.relnamespace
      where n.nspname in ('pf_internal','vault','net','cron','storage')
        or (n.nspname='public' and c.relname like 'pf\\_%')
  ), catalog as (
    select 'rel' k,oid,concat_ws('/',relname,relkind,relrowsecurity,relforcerowsecurity,relacl) info from targets
    union all select 'column',attrelid,concat_ws('/',attname,atttypid,attacl) from pg_attribute where attrelid in (select oid from targets)
    union all select 'constraint',oid,pg_get_constraintdef(oid) from pg_constraint where conrelid in (select oid from targets)
    union all select 'policy',oid,concat_ws('/',polname,polcmd,polroles,polpermissive,polqual,polwithcheck) from pg_policy where polrelid in (select oid from targets)
    union all select 'fn',p.oid,concat_ws('/',pg_get_functiondef(p.oid),p.proacl) from pg_proc p
      where p.pronamespace='pf_internal'::regnamespace or (p.pronamespace='public'::regnamespace and p.proname like 'pf\\_%')
    ) select * from catalog order by k,oid,info`;
  return hash(JSON.stringify((await db.query(sql)).rows));
}
export async function installOwner(db, migration, inspect) {
  assert.match(
    (await db.query("show data_directory")).rows[0].data_directory,
    /\/cumulus-lab-[^/]+\/work\/postgres\/pgdata$/,
  );
  // The lab already has the real pgcrypto extension and Supabase roles.
  const lab = pinned("tests/lab.sql")
    .replace(/^create role \w+;$/gm, "")
    .replace("create schema extensions;", "")
    .replace(/create function extensions\.gen_random_bytes[\s\S]+?\$\$;/, "");
  await db.query(lab);
  const layers = [
    "foundation",
    "runner",
    "internal",
    "finance_private_documents",
    "kontur_owner_device",
    "kontur_read_audit",
    "clock",
    "commission",
  ];
  await db.query(
    layers.map((name) => pinned("setup/" + name + ".sql")).join("\n")
      .replaceAll("__PROJECT_REF__", "x".repeat(20))
      .replaceAll("__FIRST_ALIAS__", "daily")
      .replaceAll("__FIRST_CURRENCY__", "EUR")
      .replaceAll("__FIRST_KIND__", "cash"),
  );
  // Include older header-gated writer and broad server privileges, even
  // though the clean single-owner template grants neither. Test data only.
  await db.query(`grant usage on schema vault to service_role;
    grant select on vault.secrets,vault.decrypted_secrets to service_role;
    grant update(revision) on public.pf_snapshot to anon;
    create policy pf_write on public.pf_snapshot for update to anon using(
      slot='portal' and portal_hash=(select encode(sha256(convert_to(
        nullif(current_setting('request.headers',true),'')::jsonb->>'x-pf-token','UTF8')),'hex'))
    ) with check (slot='portal');
    insert into public.pf_live values('portal',1,'UEZM'||repeat('A',60));
    create schema storage;
    create table storage.objects (id uuid primary key default gen_random_uuid(), owner_id uuid);
    create table storage.buckets (id text primary key);
    alter table storage.objects enable row level security;
    alter table storage.buckets enable row level security;
    grant usage on schema storage to anon,authenticated;
    grant all on storage.objects, storage.buckets to anon,authenticated;
    insert into storage.objects default values;
    insert into storage.buckets values('private');
    alter default privileges in schema public grant all on tables to anon,authenticated,service_role;
    alter default privileges in schema public grant execute on functions to anon,authenticated,service_role;`);
  const before = await fingerprint(db);
  assert.equal(
    (await db.query(inspect)).rows[0].cumulus_check,
    "CUMULUS_MIXED",
  );
  await assert.rejects(db.query(migration), /explicit operator review/);
  await db.query("rollback");
  assert.equal(await fingerprint(db), before);
  await db.query("set cumulus.reviewed_existing_host='yes'");
  const header = (await db.query(
    "select decrypted_secret::jsonb->>'token' t from vault.decrypted_secrets where name='pf_web_config'",
  )).rows[0].t;
  assert.match(header, /^[a-f0-9]{64}$/);
  return async function check(db, request, ok, accounts) {
    ok(before === await fingerprint(db), "owner and storage catalog unchanged");
    ok(
      (await db.query(inspect)).rows[0].cumulus_check === "CUMULUS_MANAGED",
      "managed catalog",
    );
    const owner = async (name, token, headerToken = header, method = "GET") => {
      const path = name === "snapshot"
        ? "pf_snapshot?select=slot,revision"
        : "pf_live?select=slot";
      return await request("/rest/v1/" + path, {
        token,
        ownerHeader: headerToken,
        method,
        ...(method === "PATCH"
          ? { json: { revision: 2 }, prefer: "return=representation" }
          : {}),
      });
    };
    const none = (r) =>
      [400, 401, 403, 404].includes(r.status) ||
      (r.status >= 200 && r.status < 300 && r.body?.length === 0);
    for (const table of ["snapshot", "live"]) {
      const valid = await owner(table);
      ok(
        valid.status === 200 && valid.body.length === 1 &&
          valid.body[0].slot === "portal",
        "owner retains reader",
      );
      ok(none(await owner(table, null, "")), "no anonymous owner read");
      ok(
        none(await owner(table, null, randomBytes(32).toString("hex"))),
        "wrong reader",
      );
      for (const account of accounts) {
        ok(
          none(await owner(table, account.token)),
          "customer denied even with correct fixture header",
        );
        ok(none(await owner(table, account.token, "")), "no customer read");
      }
    }
    ok(
      none(await owner("snapshot", null, "", "PATCH")),
      "no anonymous owner write",
    );
    ok(
      none(
        await request("/rest/v1/cumulus_workspaces", { ownerHeader: header }),
      ),
      "no reverse access",
    );
    ok(
      none(
        await request("/rest/v1/rpc/cumulus_enroll", {
          ownerHeader: header,
          method: "POST",
          json: {},
        }),
      ),
      "reader cannot enroll",
    );
    for (const account of accounts) {
      ok(
        none(await owner("snapshot", account.token, header, "PATCH")),
        "no customer owner write",
      );
      for (
        const profile of ["pf_internal", "vault", "storage", "cumulus_private"]
      ) {
        const table = {
          pf_internal: "engine",
          vault: "decrypted_secrets",
          storage: "objects",
          cumulus_private: "members",
        }[profile];
        const r = await request("/rest/v1/" + table, {
          profile,
          token: account.token,
        });
        ok(
          [400, 401, 403, 404, 406].includes(r.status),
          "private schema unavailable",
        );
      }
      await db.query("begin;set local role authenticated");
      try {
        const acl = (await db.query(`select
          not has_schema_privilege('pf_internal','usage') and
          not has_schema_privilege('vault','usage') and
          not pg_has_role('anon','usage') and not pg_has_role('service_role','usage') and
          not exists (select from pg_class c where (c.relnamespace='pf_internal'::regnamespace
            or c.oid in ('public.pf_snapshot'::regclass,'public.pf_live'::regclass))
            and (has_table_privilege(c.oid,'select,insert,update,delete,truncate,references,trigger')
             or has_any_column_privilege(c.oid,'select,insert,update,references'))) as safe`))
          .rows[0];
        ok(acl.safe, "customer role has no owner grants");
        ok(
          (await db.query(
            "select from storage.objects union all select from storage.buckets",
          )).rowCount === 0,
          "storage RLS",
        );
      } finally {
        await db.query("rollback");
      }
    }
    const after = await owner("snapshot");
    ok(after.body[0].revision === 0, "owner was not changed");
  };
}
