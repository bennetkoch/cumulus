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
      Response.json({ mode: "managed", version: 1, new_accounts: true }, {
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
