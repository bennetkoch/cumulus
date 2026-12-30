// An isolated disaster-recovery exercise, never an operator command.
// No database URL, account ID, backup file or restore target can be passed
// on the command line. The caller owns all processes and all test data.
import assert from "node:assert/strict";
import { once } from "node:events";
import fs from "node:fs";
import path from "node:path";
import { setTimeout as delay } from "node:timers/promises";

export async function rehearse({
  connect, retry, spawnLab, workers, stopping, login, request, rpc, row,
  a, b, bill, managed, inspect, ok, change, otherStore, reviewRecovered,
}) {
  const root = process.cwd();
  const original = path.join(root, "work/postgres/pgdata");
  const cold = path.join(root, "private/cold");
  const restored = path.join(root, "work/postgres/recovered");
  const names = ["postgres", "gotrue", "postgrest"];
  assert(/^cumulus-lab-[A-Za-z0-9]{6}$/.test(path.basename(root)));
  assert.equal(fs.realpathSync(root), root);
  assert.equal(fs.statSync(root).mode & 0o077, 0);
  assert.deepEqual([...workers.keys()], names);
  assert.equal(workers.get("postgres").args[1], original);
  assert.equal(workers.get("gotrue").settings.GOTRUE_SMTP_HOST, "127.0.0.1");
  assert.equal(workers.get("postgrest").settings.PGRST_SERVER_HOST, "127.0.0.1");
  for (const user of [a, b]) assert.match(user.email, /^test-[0-9a-f-]{36}@example\.com$/);
  assert.notEqual(a.id, b.id);
  if (managed) assert.equal(bill.store_environment, "Sandbox");

  async function checkTarget(client, folder, ids) {
    assert.equal(client.host, "127.0.0.1");
    assert.equal(client.port, 56287);
    assert.equal(client.database, "postgres");
    assert([original, restored].includes(folder));
    const directory = (await client.query("show data_directory")).rows[0];
    assert.equal(directory.data_directory, folder);
    assert.equal(fs.realpathSync(folder), folder);
    const users = await client.query("select id, email from auth.users order by id");
    assert.deepEqual(users.rows, ids.map(({ id, email }) => ({ id, email }))
      .sort((left, right) => left.id.localeCompare(right.id)));
  }
  async function down() {
    // Signal only direct children created by this invocation. Never use a
    // PID file, a shared service manager, or a name-based process search.
    for (const name of names.toReversed()) {
      const { child } = workers.get(name);
      assert(child.pid && !child.killed && child.exitCode === null);
      stopping.add(child);
      const exited = once(child, "exit");
      assert(child.kill(name === "postgres" ? "SIGINT" : "SIGTERM"));
      const timer = new AbortController();
      try {
        const [code] = await Promise.race([
          exited,
          delay(30000, null, { signal: timer.signal }).then(() => {
            throw Error("Test service did not stop");
          }),
        ]);
        if (name === "postgres") assert.equal(code, 0);
      } finally {
        timer.abort();
      }
    }
  }
  function copy(source, target) {
    assert(!fs.existsSync(path.join(source, "postmaster.pid")));
    assert.equal(fs.realpathSync(source), source);
    assert.equal(fs.realpathSync(path.dirname(target)), path.dirname(target));
    assert(!fs.existsSync(target));
    fs.cpSync(source, target, {
      recursive: true, force: false, errorOnExist: true,
      filter(file) {
        const stat = fs.lstatSync(file);
        assert(stat.isFile() || stat.isDirectory());
        return true;
      },
    });
    assert.equal(fs.statSync(target).mode & 0o077, 0);
  }
  async function boot(folder) {
    const { cmd, args } = workers.get("postgres");
    const flags = [...args];
    assert.equal(flags[0], "-D");
    flags[1] = folder;
    spawnLab("postgres", cmd, flags);
    const c = await retry(connect);
    await checkTarget(c, folder, [a, b]);
    return c;
  }
  async function expose() {
    // These are the local SMTP sink, Auth and PostgREST from this run only.
    for (const name of ["gotrue", "postgrest"]) {
      const { cmd, args, settings } = workers.get(name);
      spawnLab(name, cmd, args, settings);
      const address = name === "gotrue" ? "56288/health" : "56290/";
      await retry(async () => {
        const r = await fetch("http://127.0.0.1:" + address, { redirect: "error" });
        await r.arrayBuffer();
        assert(r.ok);
      });
    }
  }
  async function revoke(c) {
    // Reconcile a synthetic refund. No Apple account or remote receipt.
    assert.equal(bill.store_environment, "Sandbox");
    await c.query("set local role cumulus_receipt_writer");
    const result = await c.query(
      "select cumulus_private.record_purchase($1,$2,$3,$4,true,$5,$6) as applied",
      [bill.account_token, bill.receipt_hash, bill.ends_at, bill.event_at,
        bill.store_environment, bill.period_at],
    );
    assert(result.rows[0].applied);
    await c.query("reset role");
  }
  const visible = async (person) => {
    const r = await row(person.token);
    if (r.status !== 200 || r.body.length !== 1) throw Error("Expected one personal row");
    return r.body[0];
  };
  const expected = await visible(a);
  const c0 = await connect();
  await checkTarget(c0, original, [a, b]);
  assert.equal(expected.owner_id, a.id);
  assert.equal(expected.revision, 2);
  assert.equal((await visible(b)).owner_id, b.id);
  if (managed) ok((await rpc("status", a.token)).body.write, "initial access");
  await c0.end();

  await down();
  copy(original, cold);
  const source = await boot(original);
  await expose();
  // Record provider events that the backup alone cannot know about.
  const closed = await rpc("close_account", b.token, { confirmation: b.id });
  ok(closed.status === 200 && closed.body.deleted, "post-backup deletion");
  await checkTarget(source, original, [a]);
  if (managed) {
    await source.query("begin");
    await revoke(source);
    await source.query("commit");
    ok(!(await rpc("status", a.token)).body.write, "post-backup refund");
  }
  ok((await request("/auth/v1/logout?scope=local", {
    method: "POST", token: a.token,
  })).status === 204, "post-backup logout");
  await source.end();
  await down();

  // Restore to a new directory. Neither Auth nor REST is listening.
  copy(cold, restored);
  const recovered = await boot(restored);
  try {
    const q = (sql, params = []) => recovered.query(sql, params);
    const check = () => checkTarget(recovered, restored, [a, b]);
    await check();
    const snapshot = await q("select owner_id, sealed from public.cumulus_workspaces");
    ok(snapshot.rowCount === 2, "stale snapshot contains both accounts");
    ok(snapshot.rows.some((r) => r.owner_id === a.id && r.sealed === expected.sealed),
      "retained ciphertext is byte-for-byte identical");
    ok((await q("select 1 from auth.sessions")).rowCount >= 2,
      "stale snapshot also contains stale sessions");
    // Simulate the independent deletion and receipt log before any clients
    // can connect. Queries are bound to two synthetic IDs in this cluster.
    await q("begin");
    await check();
    if (managed) {
      await q("update cumulus_private.installation set accepting_members=false");
      await revoke(recovered);
    }
    await q("delete from auth.sessions where user_id in ($1,$2)", [a.id, b.id]);
    await q("delete from auth.refresh_tokens where user_id::text in ($1,$2)", [a.id, b.id]);
    const d = await q("delete from auth.users where id=$1 and email=$2", [b.id, b.email]);
    assert.equal(d.rowCount, 1);
    await checkTarget(recovered, restored, [a]);
    for (const [table, column] of [
      ["auth.sessions", "user_id"], ["auth.refresh_tokens", "user_id"],
      ["auth.identities", "user_id"], ["cumulus_private.members", "owner_id"],
      ["public.cumulus_workspaces", "owner_id"],
    ]) {
      ok((await q("select 1 from " + table + " where " + column + "::text=$1", [b.id]))
        .rowCount === 0, "deletion replay " + table);
    }
    if (managed) {
      ok((await q("select 1 from cumulus_private.entitlements where store_token=$1",
        [otherStore])).rowCount === 0, "removed owner's entitlement erased");
      ok((await q("select 1 from cumulus_private.entitlements")).rowCount === 1,
        "retained owner's billing identity is intact");
    }
    ok((await q("select 1 from auth.sessions")).rowCount === 0, "sessions invalidated");
    ok((await q("select 1 from auth.refresh_tokens")).rowCount === 0, "refresh invalidated");
    await q("commit");
    ok((await q(inspect)).rows[0].cumulus_check ===
      (managed ? "CUMULUS_MANAGED" : "CUMULUS_READY_V1"), "restored schema and grants");
    // The operator check must still match once deletions and revocations
    // are replayed and before the fixture reopens Auth and REST on loopback.
    await reviewRecovered();
    await expose();
    for (const person of [a, b]) {
      const stale = await row(person.token);
      ok([401, 403].includes(stale.status) ||
        (stale.status === 200 && stale.body.length === 0), "reject old access token");
      const refresh = await request("/auth/v1/token?grant_type=refresh_token", {
        method: "POST", json: { refresh_token: person.refresh },
      });
      ok([400, 401, 403].includes(refresh.status), "reject old refresh token");
    }
    const current = await login(a.email);
    ok(current.id === a.id, "same owner after fresh email login");
    const live = await visible(current);
    ok(JSON.stringify(live) === JSON.stringify(expected), "same workspace, revision and ciphertext");
    ok((await row(current.token, "GET", "?owner_id=eq." + b.id)).body.length === 0,
      "no access to the removed owner");
    const status = (await rpc("status", current.token)).body;
    ok(status.registered && status.write === !managed, "reconciled write access");
    if (managed) {
      ok(!status.new_accounts, "managed enrollment stays closed");
      const update = await row(current.token, "PATCH", "?revision=eq.2", change(3));
      ok([400, 401, 403].includes(update.status) ||
        (update.status === 200 && update.body.length === 0), "refund protects writes");
    }
    ok((await rpc("close_account", current.token, { confirmation: current.id }))
      .body.deleted, "retained owner can still delete");
    await checkTarget(recovered, restored, []);
    ok((await q("select 1 from public.cumulus_workspaces")).rowCount === 0,
      "no remaining personal documents");
  } finally {
    await recovered.end();
  }
}
