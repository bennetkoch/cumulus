import {PGlite} from "@electric-sql/pglite";
import {readFile} from "node:fs/promises";
import assert from "node:assert/strict";
const db=new PGlite();
const a="00000000-0000-4000-8000-000000000001";
const b="00000000-0000-4000-8000-000000000002";
const outsider="00000000-0000-4000-8000-000000000003";
const payload=process.argv[3]? (await readFile(process.argv[3],"utf8")).trim():"A".repeat(43728);
assert.equal(payload.length,43728);
const migration=await readFile(process.argv[2],"utf8");
const table="public.kontur_snapshots";
const query="select owner_id, revision, sealed from "+table;

// Model the Supabase JWT-to-Postgres boundary in memory. No remote database connection.
await db.exec("create role anon;create role authenticated;create role service_role bypassrls;create schema auth;create table auth.users(id uuid primary key,email_confirmed_at timestamptz,is_anonymous boolean default false);");
await db.exec("create function auth.jwt() returns jsonb language sql stable as $$ select current_setting('request.jwt.claims',true)::jsonb $$;");
await db.exec("create function auth.uid() returns uuid language sql stable as $$ select (auth.jwt()->>'sub')::uuid $$;");
await db.exec("grant usage on schema auth to anon,authenticated,service_role;");
if(process.argv[5]){
  const guided=await readFile(process.argv[5],"utf8");
  const failSetup=async()=>{await assert.rejects(db.exec(guided));await db.exec("rollback;")};
  await failSetup();
  await db.query("insert into auth.users(id) values ($1)",[a]);
  await failSetup();
  await db.query("update auth.users set email_confirmed_at=now(),is_anonymous=true");
  await failSetup();
  await db.exec("update auth.users set is_anonymous=false");
  await db.query("insert into auth.users(id,email_confirmed_at) values ($1,now())",[b]);
  await failSetup();
  await db.query("delete from auth.users where id=$1",[b]);
  await db.exec(guided);
  assert.deepEqual((await db.query(query)).rows.map(x=>x.owner_id),[a]);
  // Reuse only the in-memory test database for the independent multi-owner policy fixture.
  await db.exec("drop table public.kontur_snapshots;drop schema kontur_internal cascade;delete from auth.users;");
}
await db.exec(migration);
for(const user of [a,b,outsider]) await db.query('insert into auth.users(id) values ($1)',[user]);
for(const owner of [a,b]) await db.query("insert into "+table+"(owner_id) values ($1)",[owner]);

async function as(role,user,anonymous=false){
  await db.exec("reset role;");
  await db.query("select set_config('request.jwt.claims',$1,false)",[JSON.stringify({sub:user,is_anonymous:anonymous})]);
  await db.exec("set role "+role);
}
async function denied(statement,params=[],code="42501"){
  await assert.rejects(db.query(statement,params),e=>e.code===code);
}
const patch="update "+table+" set revision=$1,sealed=$2 where owner_id=$3 and revision=$4 returning revision";
await as("anon",a);
await denied(query);
await denied(patch,[1,payload,a,0]);
await as("service_role",a);
await denied(query);
await as("authenticated",a,true);
assert.equal((await db.query(query)).rows.length,0);
assert.equal((await db.query(patch,[1,payload,a,0])).rows.length,0);
await as("authenticated",outsider);
assert.equal((await db.query(query)).rows.length,0);
await denied("insert into "+table+"(owner_id) values ($1)",[outsider]);
await as("authenticated",a);
assert.deepEqual((await db.query(query)).rows.map(x=>x.owner_id),[a]);
await denied("delete from "+table);
await denied("update "+table+" set owner_id=$1",[b]);
await denied(patch,[1,"invalid",a,0],"23514");
await denied(patch,[2,payload,a,0],"40001");
assert.equal((await db.query(patch,[1,payload,b,0])).rows.length,0);
assert.equal((await db.query(patch,[1,payload,a,0])).rows.length,1);
assert.equal((await db.query(patch,[1,payload,a,0])).rows.length,0);
await as("authenticated",b);
assert.deepEqual((await db.query(query)).rows.map(x=>x.owner_id),[b]);
assert.equal((await db.query(query)).rows[0].sealed,null);
await as("authenticated",a);
const result=(await db.query(query)).rows[0];
assert.equal(result.sealed,payload);
if(process.argv[4]){
    const {writeFile}=await import("node:fs/promises");
    await writeFile(process.argv[4],result.sealed,{mode:0o600});
}
assert.equal((await db.query(patch,[2,null,a,1])).rows.length,1);
assert.equal((await db.query(query)).rows[0].sealed,null);
await db.close();
console.log("Postgres OK. RLS, separate owners, guest/anonymous/unenrolled/service-role denial, grants, format, monotonic version, stale writes, readback and erase.");
