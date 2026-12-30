import { gateway } from "./gateway.ts";
import { strict as assert } from "node:assert";
const publicKey = "sb_publishable_" + crypto.randomUUID();
const upstreamKey = "sb_publishable_" + crypto.randomUUID();
const settings: Record<string, string> = {
  CUMULUS_PUBLIC_KEY: publicKey,
  SUPABASE_PUBLISHABLE_KEYS: JSON.stringify({ default: upstreamKey }),
  SUPABASE_URL: "https://project.example.invalid",
};
const user = crypto.randomUUID(),
  workspace = crypto.randomUUID(),
  edit = crypto.randomUUID();
const auth = "Bearer aa.bb.cc", base = "https://sync.example.invalid";
function req(
  path: string,
  body?: unknown,
  method = "POST",
  token: string | null = auth,
) {
  return new Request(base + path, {
    method,
    headers: {
      "Content-Type": "application/json",
      "apikey": publicKey,
      "cookie": "should-not-travel",
      "Accept-Profile": "private",
      "X-PF-Token": "nope",
      "Prefer": "tx=rollback",
      ...(token ? { authorization: token } : {}),
    },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
}
const anonymous = {
  mode: "managed",
  version: 1,
  new_accounts: true,
  registered: false,
  write: false,
  store_token: null,
  paid_until: null,
  account_deletion: false,
};

Deno.test("managed gateway pins the host, identity channels and admission switch", async () => {
  const app = gateway((k) => settings[k], (u, i) => {
    assert.equal(i?.redirect, "error");
    assert.equal(i?.method, "POST");
    const h = new Headers(i.headers);
    assert.equal(h.get("apikey"), upstreamKey);
    for (const name of ["cookie", "accept-profile", "x-pf-token", "prefer"]) {
      assert(!h.has(name));
    }
    assert.equal(h.get("authorization"), null);
    if (String(u).endsWith("/otp")) {
      assert.equal(JSON.parse(i.body as string).create_user, false);
      return Promise.resolve(Response.json({ secret: "never return this" }));
    }
    assert.equal(u, settings.SUPABASE_URL + "/rest/v1/rpc/cumulus_status");
    return Promise.resolve(
      Response.json(anonymous, {
        headers: { "set-cookie": "ignored=1" },
      }),
    );
  });
  const status = await app(
    req("/rest/v1/rpc/cumulus_status", {}, "POST", null),
  );
  assert.equal(status.status, 200);
  assert.equal((await status.json()).new_accounts, false);
  assert(!status.headers.has("set-cookie"));
  const r = await app(
    req(
      "/auth/v1/otp",
      { email: "demo@example.invalid", create_user: true },
      "POST",
      null,
    ),
  );
  assert.equal(r.status, 200);
  assert.deepEqual(await r.json(), { ok: true });
  assert.throws(() =>
    gateway((k) => k === "CUMULUS_PUBLIC_KEY" ? upstreamKey : settings[k])
  );
});
Deno.test("no generic proxy, bank collector, arbitrary Auth, receipt RPC or unsigned activation", async () => {
  let hits = 0;
  const app = gateway((k) => settings[k], () => {
    hits++;
    throw Error("No upstream call allowed");
  });
  for (
    const bad of [
      req("/rest/v1/other", {}),
      req("/rest/v1/pf_snapshot", undefined, "GET"),
      req("/auth/v1/signup", {}),
      req("/rest/v1/rpc/cumulus_status?query=abc", {}),
      req(
        "/auth/v1/otp",
        {
          email: "demo@example.invalid",
          redirect_to: "https://unsafe.invalid",
          create_user: true,
        },
        "POST",
        null,
      ),
      req("/auth/v1/token?grant_type=password", {}),
      req("/rest/v1/rpc/record_purchase", {}),
      req("/rest/v1/rpc/cumulus_enroll", {}, "POST", null),
      req("/rest/v1/rpc/cumulus_close_account", { confirmation: "not-an-id" }),
      req("/rest/v1/cumulus_workspaces", {}, "DELETE"),
      req(
        "/rest/v1/cumulus_workspaces?owner_id=eq." + user + "&select=*",
        undefined,
        "GET",
      ),
      req("/rest/v1/cumulus_workspaces", {
        edit_id: edit,
        workspace_id: workspace,
        sealed: "plaintext",
      }),
      req("/rest/v1/cumulus_workspaces", {
        edit_id: edit,
        workspace_id: workspace,
        sealed: "CM1." + "x".repeat(80),
        owner_id: user,
      }),
      req(
        "/auth/v1/token?grant_type=refresh_token",
        { refresh_token: "a".repeat(17408) },
        "POST",
        null,
      ),
    ]
  ) assert([400, 401, 404].includes((await app(bad)).status));
  for (
    const path of [
      "/functions/v1/cumulus-billing",
      "/functions/v1/cumulus-notifications",
    ]
  ) {
    assert.equal((await app(req(path, {}))).status, 503);
  }
  assert.equal(hits, 0);
});
Deno.test("only the exact owner-filtered write reaches PostgREST", async () => {
  const query = "?owner_id=eq." + user + "&workspace_id=eq." + workspace +
    "&revision=eq.1&edit_id=eq." + edit;
  let n = 0;
  const app = gateway((k) => settings[k], (url, i) => {
    n++;
    assert.equal(
      url,
      settings.SUPABASE_URL + "/rest/v1/cumulus_workspaces" + query,
    );
    assert.equal(
      new Headers(i?.headers).get("prefer"),
      "return=representation",
    );
    assert.equal(new Headers(i?.headers).get("authorization"), auth);
    return Promise.resolve(
      new Response("sensitive upstream message", { status: 403 }),
    );
  });
  const r = await app(
    req("/rest/v1/cumulus_workspaces" + query, {
      edit_id: crypto.randomUUID(),
      revision: 2,
      sealed: "CM1." + "Z".repeat(72),
    }, "PATCH"),
  );
  assert.equal(n, 1);
  assert.equal(r.status, 403);
  assert.deepEqual(await r.json(), { ok: false });
});

const enrolled = {
  ...anonymous,
  registered: true,
  write: true,
  account_deletion: true,
  store_token: crypto.randomUUID(),
  paid_until: "2026-10-12T12:15:05.832514+00:00",
};
const statusRoute = "/rest/v1/rpc/cumulus_status";
const enrollRoute = "/rest/v1/rpc/cumulus_enroll";

Deno.test("a registration pause permits repeat login using only a membership read", async () => {
  for (const flag of [undefined, "", "closed", "true", "ENABLED"]) {
    const calls: string[] = [];
    const row = { ...enrolled };
    const handler = gateway(
      (k) => k === "CUMULUS_SIGNUP" ? flag : settings[k],
      (u, init) => {
        calls.push(String(u));
        assert.equal(new Headers(init?.headers).get("authorization"), auth);
        assert.equal(init?.body, "{}");
        return Promise.resolve(Response.json({ ...row, debug: "ignored" }));
      },
    );
    for (const path of [statusRoute, enrollRoute]) {
      const result = await handler(req(path, {}));
      assert.equal(result.status, 200);
      assert.equal(result.headers.get("cache-control"), "private, no-store");
      assert.deepEqual(await result.json(), {
        ...enrolled,
        new_accounts: false,
      });
    }
    const waiting = gateway(
      (k) => k === "CUMULUS_SIGNUP" ? flag : settings[k],
      (u) => {
        calls.push(String(u));
        return Promise.resolve(Response.json(anonymous));
      },
    );
    const rejected = await waiting(req(enrollRoute, {}));
    assert.equal(rejected.status, 403);
    assert.deepEqual(await rejected.json(), { ok: false });
    assert.deepEqual(calls, Array(3).fill(settings.SUPABASE_URL + statusRoute));
  }
});

Deno.test("only explicit enablement forwards enrollment, without inventing write rights", async () => {
  const calls: string[] = [];
  const handler = gateway(
    (k) => k === "CUMULUS_SIGNUP" ? "enabled" : settings[k],
    (url, init) => {
      calls.push(String(url));
      assert.equal(new Headers(init?.headers).get("authorization"), auth);
      assert.equal(init?.body, "{}");
      return Promise.resolve(Response.json({
        ...enrolled,
        write: false,
        paid_until: null,
        new_accounts: false,
      }));
    },
  );
  for (
    const bad of [
      req(enrollRoute, {}, "POST", null),
      req(enrollRoute, { owner: user }),
    ]
  ) {
    assert([400, 401].includes((await handler(bad)).status));
  }
  const response = await handler(req(enrollRoute, {}));
  assert.equal(response.status, 200);
  assert.deepEqual(await response.json(), {
    ...enrolled,
    write: false,
    paid_until: null,
    new_accounts: false,
  });
  assert.deepEqual(calls, [settings.SUPABASE_URL + enrollRoute]);
});

Deno.test("anonymous and unregistered responses cannot carry billing data", async () => {
  for (
    const r of [
      { ...anonymous, write: true },
      { ...anonymous, registered: "no" },
      { ...anonymous, account_deletion: true },
      { ...anonymous, new_accounts: undefined },
      { ...anonymous, store_token: enrolled.store_token },
      { ...anonymous, paid_until: enrolled.paid_until },
      { ...anonymous, mode: "self_hosted" },
      { ...anonymous, version: 2 },
      { ...enrolled, store_token: null },
      { ...enrolled, store_token: "bad" },
      { ...enrolled, paid_until: {} },
      { ...enrolled, paid_until: "tomorrow" },
    ]
  ) {
    const handler = gateway(
      (k) => settings[k],
      () => Promise.resolve(Response.json(r)),
    );
    for (const path of [statusRoute, enrollRoute]) {
      const response = await handler(req(path, {}));
      assert.equal(response.status, 503);
      assert.deepEqual(await response.json(), { ok: false });
    }
  }
  const handler = gateway(
    (k) => settings[k],
    () => Promise.resolve(Response.json(enrolled)),
  );
  const result = await handler(req(statusRoute, {}, "POST", null));
  assert.equal(result.status, 503);
  assert.deepEqual(await result.json(), { ok: false });
});

Deno.test("version reads expose exactly four fields on one authenticated route", async () => {
  const path = "/rest/v1/cumulus_workspaces?owner_id=eq." + user;
  const selection = path + "&select=owner_id,workspace_id,revision,edit_id";
  const version = {
    owner_id: user,
    workspace_id: workspace,
    revision: 7,
    edit_id: edit,
  };
  let hits = 0;
  let rows: unknown = [{
    ...version,
    sealed: "not selected",
    extra: "not selected",
  }];
  const handler = gateway((k) => settings[k], (url, init) => {
    ++hits;
    assert.equal(url, settings.SUPABASE_URL + selection);
    assert.equal(init?.method, "GET");
    assert.equal(init?.body, undefined);
    assert.equal(new Headers(init?.headers).get("authorization"), auth);
    return Promise.resolve(Response.json(rows));
  });
  const result = await handler(req(selection, undefined, "GET"));
  assert.equal(result.status, 200);
  assert.equal(result.headers.get("cache-control"), "private, no-store");
  assert.deepEqual(await result.json(), [version]);
  rows = [];
  assert.deepEqual(
    await (await handler(req(selection, undefined, "GET"))).json(),
    [],
  );
  assert.equal(hits, 2);
  for (
    const request of [
      req(selection, undefined, "GET", null),
      req(selection, {}, "POST"),
      req(path + "&select=sealed", undefined, "GET"),
      req(selection + "&limit=2", undefined, "GET"),
      req(selection + ",sealed", undefined, "GET"),
      req(path + "&select=revision", undefined, "GET"),
    ]
  ) assert([401, 404].includes((await handler(request)).status));
  assert.equal(hits, 2);
  for (
    const invalid of [
      version,
      [null],
      [version, version],
      [{ ...version, owner_id: crypto.randomUUID() }],
      [{ ...version, workspace_id: null }],
      [{ ...version, revision: 0 }],
      [{ ...version, revision: Number.MAX_SAFE_INTEGER + 1 }],
      [{ ...version, edit_id: "bad" }],
    ]
  ) {
    rows = invalid;
    const failure = await handler(req(selection, undefined, "GET"));
    assert.equal(failure.status, 503);
    assert.deepEqual(await failure.json(), { ok: false });
  }
});
