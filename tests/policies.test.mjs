import { PGlite } from "@electric-sql/pglite";
import { readFile } from "node:fs/promises";
import assert from "node:assert/strict";
import test from "node:test";
import { spawnSync } from "node:child_process";
import { fileURLToPath } from "node:url";
import { review } from "../operator/review.mjs";
import { validate } from "../operator/check-host.mjs";
import { randomBytes, randomUUID } from "node:crypto";

const source = await readFile(
  new URL(
    "../supabase/migrations/20261229144602_cumulus_encrypted_workspaces.sql",
    import.meta.url,
  ),
  "utf8",
);
const inspect = await readFile(
  new URL("../operator/verify.sql", import.meta.url),
  "utf8",
);
const table = "public.cumulus_workspaces";
const newActor = () => ({
  sub: randomUUID(),
  session_id: randomUUID(),
  role: "authenticated",
  aud: "authenticated",
  is_anonymous: false,
  aal: "aal1",
});
const seal = () => "CM1." + randomBytes(108).toString("base64");
const setup = async (mode) => {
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
  assert.equal(
    (await db.query(inspect)).rows[0].cumulus_check,
    "CUMULUS_EMPTY",
  );
  if (mode === "managed") await db.exec("set cumulus.install_mode='managed'");
  await db.exec(source);
  assert.equal(
    (await db.query(inspect)).rows[0].cumulus_check,
    mode === "managed" ? "CUMULUS_MANAGED" : "CUMULUS_READY_V1",
  );
  return db;
};
for (const mode of ["self_hosted", "managed"]) {
  test(
    mode + " enforces session, owner, revision, billing and erasure boundaries",
    async () => {
      const db = await setup(mode);
      try {
        const alice = newActor(), bob = newActor();
        for (const a of [alice, bob]) {
          await db.query("insert into auth.users(id,email) values($1,$2)", [
            a.sub,
            "demo-" + a.sub + "@example.invalid",
          ]);
          await db.query(
            "insert into auth.sessions(id,user_id) values($1,$2)",
            [a.session_id, a.sub],
          );
        }
        async function run(a, sql, params = []) {
          const role = a === "writer"
            ? "cumulus_receipt_writer"
            : a === "server"
            ? "service_role"
            : a
            ? "authenticated"
            : "anon";
          return await db.transaction(async (tx) => {
            await tx.exec("set local role " + role);
            await tx.query("select set_config('request.jwt.claims',$1,true)", [
              JSON.stringify(a ?? {}),
            ]);
            return (await tx.query(sql, params)).rows;
          });
        }
        const rpc = async (a, name) =>
          (await run(a, "select public.cumulus_" + name + "() as result"))[0]
            .result;
        const read = (a) => run(a, "select * from " + table);
        const write = (a) =>
          run(
            a,
            "insert into " + table +
              "(workspace_id,edit_id,sealed)values(gen_random_uuid(),gen_random_uuid(),$1) returning *",
            [seal()],
          );
        assert.equal((await rpc(null, "status")).write, false);
        await assert.rejects(read(null));
        await assert.rejects(rpc(null, "enroll"));
        await assert.rejects(write(alice));
        if (mode === "managed") {
          assert.equal((await rpc(null, "status")).new_accounts, false);
          await assert.rejects(rpc(alice, "enroll"));
          await db.exec(
            "update cumulus_private.installation set accepting_members=true",
          );
        }
        for (const a of [alice, bob]) {
          const member = await rpc(a, "enroll");
          assert.equal(member.registered, true);
          assert.equal(member.write, mode === "self_hosted");
          for (const r of ["installation", "members", "entitlements"]) {
            await assert.rejects(run(a, "select * from cumulus_private." + r));
          }
          if (mode === "managed") {
            await assert.rejects(write(a));
            const call =
              "select cumulus_private.record_purchase($1,$2,now()+interval '28 days',now(),false,$3,now()-interval '1 day') as ok";
            const args = [
              member.store_token,
              randomBytes(32).toString("hex"),
              "Production",
            ];
            await assert.rejects(run(a, call, args));
            await assert.rejects(run("server", call, args));
            await assert.rejects(read("writer"));
            await assert.rejects(read("server"));
            await assert.rejects(rpc("writer", "enroll"));
            assert.equal(
              (await run("writer", call, [
                member.store_token,
                randomBytes(32).toString("hex"),
                "Sandbox",
              ]))[0].ok,
              false,
            );
            assert.equal((await rpc(a, "status")).write, false);
            assert.equal((await run("writer", call, args))[0].ok, true);
            assert.equal((await rpc(a, "status")).write, true);
          }
          const row = (await write(a))[0];
          assert.equal(row.owner_id, a.sub);
          assert.equal(row.revision, 1);
        }
        for (const [a, b] of [[alice, bob], [bob, alice]]) {
          const rows = await read(a);
          assert.deepEqual(rows.map((x) => x.owner_id), [a.sub]);
          assert.deepEqual(
            await run(
              a,
              "delete from " + table + " where owner_id=$1 returning *",
              [b.sub],
            ),
            [],
          );
          assert.deepEqual(
            await run(
              a,
              "update " + table +
                " set revision=2,edit_id=gen_random_uuid(),sealed=$2 where owner_id=$1 returning *",
              [b.sub, seal()],
            ),
            [],
          );
          await assert.rejects(
            run(a, "update " + table + " set owner_id=$1", [b.sub]),
          );
          await assert.rejects(
            run(
              a,
              "update " + table +
                " set revision=revision+2,edit_id=gen_random_uuid(),sealed=$1",
              [seal()],
            ),
          );
          await assert.rejects(
            run(
              a,
              "update " + table +
                " set revision=revision+1,edit_id=gen_random_uuid(),sealed='not sealed'",
            ),
          );
          await assert.rejects(
            run(a, "select public.cumulus_close_account($1)", [b.sub]),
          );
          for (
            const bad of [{ is_anonymous: true }, { aud: "other" }, {
              session_id: b.session_id,
            }, { role: "anon" }]
          ) assert.deepEqual(await read({ ...a, ...bad }), []);
          await db.query(
            "update auth.sessions set oauth_client_id=gen_random_uuid() where user_id=$1",
            [a.sub],
          );
          assert.deepEqual(await read(a), []);
          await db.query(
            "update auth.sessions set oauth_client_id=null where user_id=$1",
            [a.sub],
          );
          await db.query("insert into auth.mfa_factors values($1,'verified')", [
            a.sub,
          ]);
          assert.deepEqual(await read(a), []);
          assert.equal((await read({ ...a, aal: "aal2" })).length, 1);
          await db.query("delete from auth.mfa_factors where user_id=$1", [
            a.sub,
          ]);
          await db.query(
            "update auth.users set banned_until=now()+interval '1 day' where id=$1",
            [a.sub],
          );
          assert.deepEqual(await read(a), []);
          await db.query(
            "update auth.users set banned_until=null where id=$1",
            [a.sub],
          );
          assert.deepEqual(await read(a), rows);
        }
        await run(alice, "select public.cumulus_close_account($1)", [
          alice.sub,
        ]);
        assert.deepEqual(await read(alice), []);
        assert.equal((await read(bob)).length, 1);
        for (
          const r of [
            "auth.users",
            "auth.sessions",
            "cumulus_private.members",
            table,
          ]
        ) assert.equal((await db.query("select * from " + r)).rows.length, 1);
        await db.exec("delete from auth.sessions");
        assert.deepEqual(await read(bob), []);
        await assert.rejects(write(bob));
        // The structural check must also detect policy drift on managed hosts.
        for (
          const change of [
            "grant select on " + table + " to anon",
            "grant select(sealed) on " + table + " to service_role",
            "grant update(owner_id) on " + table + " to authenticated",
            "alter policy read_own on " + table + " using(true)",
            "alter policy create_own on " + table + " with check(true)",
            "alter table " + table + " disable trigger cumulus_step",
            "drop policy no_members_access on cumulus_private.members",
            "create or replace function cumulus_private.identity(fresh boolean default false) returns uuid language sql stable security definer set search_path='' as $$ select null::uuid $$",
            "grant execute on function cumulus_private.identity(boolean) to authenticated",
            "alter role authenticated bypassrls",
            ...(mode === "managed"
              ? [
                "grant usage on schema public to cumulus_receipt_writer; grant select on " +
                table + " to cumulus_receipt_writer",
                "grant cumulus_receipt_writer to authenticated",
              ]
              : []),
          ]
        ) {
          await db.exec("begin;" + change);
          try {
            assert.equal(
              (await db.query(inspect)).rows[0].cumulus_check,
              "CUMULUS_UNSAFE",
              change,
            );
          } finally {
            await db.exec("rollback");
          }
        }
      } finally {
        await db.close();
      }
    },
  );
}

test("dedicated review emits a single catalog query and never accepts credentials", () => {
  const renderer = fileURLToPath(new URL("../operator/review.mjs", import.meta.url));
  const run = (...args) => spawnSync(process.execPath, [renderer, ...args], { encoding: "utf8" });
  assert.throws(() => review("shared"));
  for (const flags of [[], ["--unknown"], ["--managed", "--self-hosted"], ["--managed", "invalid-url"]]) {
    const { status, stdout, stderr } = run(...flags);
    assert.equal(status, 2);
    assert.equal(stdout, "");
    assert(!stderr.includes("invalid-url"));
  }
  for (const [mode, flag] of [["self_hosted", "--self-hosted"], ["managed", "--managed"]]) {
    const { status, stdout } = run(flag);
    assert.equal(status, 0);
    assert.equal(stdout, review(mode));
    const query = stdout.replace(/^\s*--[^\n]*$/gm, "");
    assert.match(query, /^\s*with\s[^;]+;\s*$/i);
    assert.doesNotMatch(query, /\b(from|join)\s+(public|cumulus_private|auth|storage|vault|pf_internal)\./i);
  }
});

for (const mode of ["self_hosted", "managed"]) {
  test(mode + " dedicated assessment holds unexpected catalog states without returning object names", async () => {
    const db = await setup(mode);
    const sql = review(mode);
    const clean = { decision: "CATALOG_MATCH", findings: [] };
    const check = async (fixture = "", query = sql) => {
      await db.exec("begin");
      try {
        if (fixture) await db.exec(fixture);
        await db.exec("set transaction read only; set local search_path=pg_catalog,pg_temp");
        const { rows } = await db.query(query);
        assert.equal(rows.length, 1);
        assert.deepEqual(Object.keys(rows[0]), ["decision", "findings"]);
        assert(!JSON.stringify(rows).includes("sentinel"));
        return validate(rows);
      } finally {
        await db.exec("rollback");
      }
    };
    try {
      assert.deepEqual((await db.query(sql)).rows[0], {
        decision: "HOLD", findings: ["catalog_path", "read_only"],
      });
      assert.deepEqual(await check(), clean);
      const opposite = review(mode === "managed" ? "self_hosted" : "managed");
      assert.deepEqual(await check("", opposite), { decision: "HOLD", findings: ["baseline"] });
      const storage = "create schema storage;create table storage.objects(id uuid);";
      const other = "create role sentinel nologin;";
      const fixtures = [
        ["baseline", "alter policy read_own on " + table + " using(true)"],
        ["owner_service", "create schema pf_internal"],
        ["other_schema", "create schema sentinel"],
        ["other_relation", "create table public.sentinel(id uuid)"],
        ["other_relation", "create view public.sentinel as select 1 as value"],
        ["other_relation", "create materialized view public.sentinel as select 1 as value"],
        ["other_relation", "create sequence cumulus_private.sentinel"],
        ["other_routine", "create function public.sentinel() returns int language sql security definer as $$select 1$$"],
        ["routine_settings", "alter function public.cumulus_status() immutable"],
        ["routine_settings", "alter function cumulus_private.close_account(uuid) strict"],
        ["ownership", other + "alter function public.cumulus_status() owner to sentinel"],
        ["columns_or_key", "alter table cumulus_private.members add column sentinel text"],
        ["columns_or_key", "alter table cumulus_private.installation drop constraint installation_pkey"],
        ["delete_cascade", "alter table cumulus_private.entitlements drop constraint entitlements_store_token_fkey"],
        ["delete_cascade", "alter table " + table + " drop constraint cumulus_workspaces_owner_id_fkey"],
        ["delete_cascade", "alter table cumulus_private.members drop constraint members_owner_id_fkey"],
        ["table_shape", "alter table cumulus_private.entitlements force row level security"],
        ["rewrite_or_trigger", "create trigger sentinel before update on auth.users for each row execute function cumulus_private.step_revision()"],
        ["rewrite_or_trigger", "create rule sentinel as on delete to cumulus_private.members do instead nothing"],
        ["publication", "create publication sentinel for table " + table],
        ["publication", "create publication sentinel for tables in schema cumulus_private"],
        ["publication", "create publication sentinel for all tables"],
        ["storage_policy", storage + "create policy sentinel on storage.objects for select using(true)"],
        ["storage_access", storage + "grant select(id) on storage.objects to anon"],
        ["auth_access", "grant truncate on auth.sessions to anon"],
        ["client_role", "grant pg_read_all_data to authenticated"],
        ["client_role", "alter role anon login"],
        ["role_membership", other + "grant authenticated to sentinel"],
        ["delegation", other + "grant select(sealed) on " + table + " to sentinel"],
        ["delegation", other + "grant execute on function cumulus_private.identity(boolean) to sentinel"],
        ["delegation", "grant delete on " + table + " to authenticated with grant option"],
        ...(mode === "managed" ? [
          ["writer_lock", "alter role cumulus_receipt_writer login"],
          ["writer_lock", other + "grant cumulus_receipt_writer to sentinel"],
          ["auth_access", "grant select(status) on auth.mfa_factors to cumulus_receipt_writer"],
        ] : []),
      ];
      for (const [category, fixture] of fixtures) {
        const { decision, findings } = await check(fixture);
        assert.equal(decision, "HOLD", fixture);
        assert(findings.includes(category), category + ": " + fixture);
      }
      assert.deepEqual(await check(), clean);
    } finally {
      await db.close();
    }
  });
}

test("operator command fails closed on invalid targets, unexpected flags or malformed results", () => {
  const cli = fileURLToPath(new URL("../operator/check-host.mjs", import.meta.url));
  for (const [status, ...args] of [
    [2, "--managed"], [2, "--pg"], [2, "--pg", "--shared"],
    [2, "--pg", "--managed", "--apply"], [2, "--pg", "--self-hosted", "sentinel"],
    [4, "--pg", "--self-hosted"],
  ]) {
    const result = spawnSync(process.execPath, [cli, ...args], {
      env: {
        PGHOST: "sentinel.invalid", PGUSER: "sentinel", PGDATABASE: "sentinel",
        PGSSLMODE: "disable",
      }, encoding: "utf8",
    });
    assert.equal(result.status, status);
    assert.equal(result.stdout, "");
    assert(!result.stderr.includes("sentinel"));
  }
  const row = { decision: "CATALOG_MATCH", findings: [] };
  for (const input of [
    [], [null], [row, row], [{ ...row, sentinel: true }], [{ decision: "HOLD", findings: [] }],
    [{ ...row, findings: ["baseline"] }], [{ decision: "HOLD", findings: ["sentinel"] }],
    [{ decision: "HOLD", findings: ["baseline", "baseline"] }], [{ ...row, findings: null }],
  ]) assert.throws(() => validate(input));
});
