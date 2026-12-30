// A disposable entrance to the real managed router. The parent starts
// this child for one Swift phase or the size fixture. Its only upstream is the lab on loopback.
import { strict as assert } from "node:assert";
import { gateway } from "../../supabase/functions/_shared/gateway.ts";

async function serve() {
  const reader = Deno.stdin.readable.pipeThrough(new TextDecoderStream())
    .getReader();
  let first = "";
  while (!first.endsWith("\n")) {
    const { done, value } = await reader.read();
    assert(!done && value);
    first += value;
    assert(first.length < 1024);
  }
  const { phase, clientKey, upstreamKey } = JSON.parse(first);
  assert(["free", "active", "revoked", "sizes"].includes(phase));
  const key = /^sb_publishable_[a-f0-9]{72}$/;
  assert(
    key.test(clientKey) && key.test(upstreamKey) && clientKey !== upstreamKey,
  );
  const closed = phase === "revoked";
  const fake = "https://managed-test.example.invalid";
  const env: Record<string, string> = {
    SUPABASE_URL: fake,
    CUMULUS_PUBLIC_KEY: clientKey,
    CUMULUS_SIGNUP: closed ? "closed" : "enabled",
    SUPABASE_PUBLISHABLE_KEYS: JSON.stringify({ default: upstreamKey }),
  };
  const events = new Map<string, number>();
  let failed = false;
  const handle = gateway((name) => env[name], async (url, options) => {
    try {
      assert(String(url).startsWith(fake + "/"));
      assert(new Headers(options?.headers).get("apikey") === upstreamKey);
      const res = await fetch(
        "http://127.0.0.1:56286" + String(url).slice(fake.length),
        options,
      );
      const route = options?.method + " " + new URL(String(url)).pathname;
      if (res.ok) events.set(route, 1 + (events.get(route) ?? 0));
      else failed = true;
      return res;
    } catch {
      failed = true;
      throw new Error("Local upstream unavailable");
    }
  });
  const server = Deno.serve({
    hostname: "127.0.0.1",
    port: 0,
    onListen: () => {},
    onError: () => {
      failed = true;
      return new Response(null, { status: 503 });
    },
  }, handle);
  console.log("ready " + server.addr.port);
  assert((await reader.read()).done);
  await server.shutdown();
  const seen = (r: string) => events.get(r) ?? 0;
  if (phase === "sizes") {
    assert.equal(seen("POST /rest/v1/rpc/cumulus_status"), 4);
    assert.equal(seen("GET /rest/v1/cumulus_workspaces"), 16);
    assert.equal(seen("POST /rest/v1/cumulus_workspaces"), 1);
    assert.equal(seen("PATCH /rest/v1/cumulus_workspaces"), 3);
    assert.equal(seen("DELETE /rest/v1/cumulus_workspaces"), 1);
    assert.equal(events.size, 5);
    assert(!failed);
    console.log("checked sizes");
    return;
  }
  const people = phase === "active" ? 2 : 1;
  for (
    const route of [
      "POST /auth/v1/otp",
      "POST /auth/v1/verify",
      "GET /auth/v1/user",
    ]
  ) {
    assert.equal(seen(route), people);
  }
  assert.equal(seen("POST /rest/v1/rpc/cumulus_enroll"), closed ? 0 : people);
  assert(seen("POST /rest/v1/rpc/cumulus_status") >= people);
  assert(seen("GET /rest/v1/cumulus_workspaces") >= 1);
  assert.equal(
    seen("POST /rest/v1/cumulus_workspaces"),
    phase === "active" ? 1 : 0,
  );
  assert.equal(seen("PATCH /rest/v1/cumulus_workspaces"), 0);
  assert.equal(seen("DELETE /rest/v1/cumulus_workspaces"), 0);
  assert.equal(seen("POST /rest/v1/rpc/cumulus_close_account"), closed ? 1 : 0);
  assert(!failed);
  console.log("checked " + phase);
}

try {
  await serve();
} catch (err) {
  // Report a source location only. No account IDs, keys or transport errors.
  const line = err instanceof Error
    ? err.stack?.match(/move-gateway\.ts:(\d+)/)?.[1]
    : undefined;
  console.log("failed " + (line ?? "unknown"));
  Deno.exit(1);
}
