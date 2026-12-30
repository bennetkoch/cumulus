import { PGlite } from "@electric-sql/pglite";
import test from "node:test";
import assert from "node:assert/strict";
import { bundle, verifyBundle } from "../scripts/assemble-setup.mjs";

const rendered = await bundle();
const hosted = rendered["setup/check.sql"];
const direct = rendered["operator/self-check.sql"];
const install = rendered["setup/install.sql"];
const empty = "CUMULUS_EMPTY";
const ready = "CUMULUS_READY_V1";
const mixed = "CUMULUS_MIXED";

async function blank(storage = true) {
  const db = new PGlite();
  await db.exec(
    "create schema auth; create role anon nologin;create role authenticated nologin;create role service_role bypassrls nologin;grant usage on schema auth to anon,authenticated,service_role;",
  );
  await db.exec(
    "create table auth.users(id uuid primary key, email text,created_at timestamptz default now(),is_anonymous boolean default false,email_confirmed_at timestamptz default now(),deleted_at timestamptz,banned_until timestamptz);create table auth.sessions(id uuid primary key,user_id uuid references auth.users(id) on delete cascade,created_at timestamptz default now(),not_after timestamptz,oauth_client_id uuid); create table auth.mfa_factors(user_id uuid,status text);",
  );
  await db.exec(
    "create function auth.jwt() returns jsonb language sql stable as $$ select coalesce(nullif(current_setting('request.jwt.claims', true),''),'{}')::jsonb $$;create function auth.uid() returns uuid language sql stable as $$ select (auth.jwt()->>'sub')::uuid $$",
  );
  if (storage) {
    await db.exec(
      "create schema storage; create table storage.buckets(id text); create table storage.objects(id text)",
    );
  }
  return db;
}
const status = async (db, sql) => (await db.query(sql)).rows[0].cumulus_check;
const untouched = async (db) => {
  const r = await db.query(
    "select to_regnamespace('cumulus_private') is null and to_regclass('public.cumulus_workspaces') is null and to_regrole('cumulus_receipt_writer') is null as clean",
  );
  assert.equal(r.rows[0].clean, true);
};
const refuse = async (db, sql = install) => {
  await assert.rejects(db.exec(sql));
  await db.exec("rollback");
  await untouched(db);
};
test("dashboard installer and CLI are in sync with reviewed routines", async () => {
  await verifyBundle();
  assert(
    !/create role|create or replace|drop table|truncate table|alter role/i.test(
      install,
    ),
  );
  assert.equal((install.match(/^commit;/gm) || []).length, 1);
  assert(
    !/^\s*(insert into |update |delete from |grant |do \$|create )/im.test(
      hosted,
    ),
  );
});
test("new project, then safe reuse with data and no privileged writer", async () => {
  const db = await blank();
  try {
    await db.exec("begin read only");
    assert.equal(await status(db, hosted), empty);
    await db.exec("commit");
    const report = install.split("\ncommit;\n").at(-1);
    assert.equal(await status(db, report), empty);
    const result = await db.exec(install);
    assert.equal(result.at(-1).rows[0].cumulus_check, ready);
    assert.equal(await status(db, direct), ready);
    assert.equal(await status(db, report), ready);
    await db.exec("begin;grant select on public.cumulus_workspaces to anon");
    assert.equal(await status(db, report), "CUMULUS_UNSAFE");
    await db.exec("rollback");
    await db.exec("insert into auth.users(id) values(gen_random_uuid())");
    assert.equal(await status(db, hosted), ready);
    await assert.rejects(db.exec(install));
    await db.exec("rollback");
    assert.equal(await status(db, hosted), ready);
    const v = await db.query(
      "select mode, accepting_members, to_regrole('cumulus_receipt_writer') is null as locked from cumulus_private.installation",
    );
    assert.deepEqual(v.rows, [{
      mode: "self_hosted",
      accepting_members: true,
      locked: true,
    }]);
  } finally {
    await db.close();
  }
});
test("avoid installing into any project with existing users, hooks, app data, buckets or policies", async () => {
  const db = await blank();
  try {
    for (
      const [fixture, revert] of [
        [
          "insert into auth.users(id) values(gen_random_uuid())",
          "delete from auth.users",
        ],
        [
          "insert into storage.buckets values('test')",
          "delete from storage.buckets",
        ],
        [
          "insert into storage.objects values('test')",
          "delete from storage.objects",
        ],
        [
          "create policy reserved on storage.objects using (false)",
          "drop policy reserved on storage.objects",
        ],
        ["create table public.in_use(id bigint)", "drop table public.in_use"],
        [
          "create view public.reserved as select 1 as id",
          "drop view public.reserved",
        ],
        [
          "create schema app;create table app.settings(id int)",
          "drop table app.settings;drop schema app",
        ],
        [
          "create function public.existing() returns int language sql as $$ select 1 $$",
          "drop function public.existing()",
        ],
        [
          "create function auth.custom() returns trigger language plpgsql as $$begin return new;end$$;create trigger foreign_action before insert on auth.users for each row execute function auth.custom()",
          "drop trigger foreign_action on auth.users;drop function auth.custom()",
        ],
        ["create schema pf_internal", "drop schema pf_internal"],
      ]
    ) {
      assert.equal(await status(db, hosted), empty);
      // The state may change after the initial check and before confirmation.
      await db.exec(fixture);
      assert.equal(await status(db, hosted), mixed);
      await refuse(db);
      assert.equal(await status(db, hosted), mixed);
      await db.exec(revert);
    }
    assert.equal(await status(db, hosted), empty);
  } finally {
    await db.close();
  }
});
test("reject incomplete Storage and roll back if the resulting grants change", async () => {
  const db = await blank(false);
  try {
    await db.exec("create schema storage");
    await refuse(db);
    await db.exec("drop schema storage");
    assert.equal(await status(db, direct), empty);
    const drift = install.replace(
      "do $inspect$",
      "grant select on public.cumulus_workspaces to anon;\ndo $inspect$",
    );
    assert.notEqual(drift, install);
    await refuse(db, drift);
    assert.equal(await status(db, direct), empty);
    await db.exec(install);
    assert.equal(await status(db, direct), ready);
  } finally {
    await db.close();
  }
});

test("one prepared statement keeps the same transaction and rolls back on drift", async () => {
  const sql = rendered["operator/cli-install.sql"];
  const body = install.split("\nbegin;\n")[1].split("\ncommit;\n")[0];
  assert(sql.includes("do $cumulus_bootstrap$\nbegin\n" + body + "\nend;\n$cumulus_bootstrap$;"));
  assert(!/^commit;/im.test(sql));
  const db = await blank();
  try {
    assert.equal(await status(db, hosted), empty);
    await db.exec("insert into storage.buckets values ('occupied')");
    await assert.rejects(db.query(sql));
    await untouched(db);
    await db.exec("delete from storage.buckets");
    const wrong = sql.replace(
      "do $inspect$",
      "grant select on public.cumulus_workspaces to anon;\ndo $inspect$",
    );
    assert.notEqual(wrong, sql);
    await assert.rejects(db.query(wrong));
    await untouched(db);
    await db.query(sql);
    assert.equal(await status(db, hosted), ready);
    await assert.rejects(db.query(sql));
    assert.equal(await status(db, hosted), ready);
  } finally {
    await db.close();
  }
});
