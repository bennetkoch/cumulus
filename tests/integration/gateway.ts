// Loopback-only transport. Imports the release router without a test switch
// in production code. Only the random synthetic users from local.mjs exist.
import { gateway } from "../../supabase/functions/_shared/gateway.ts";
import { strict as assert } from "node:assert";
const input = JSON.parse(await new Response(Deno.stdin.readable).text());
const fake = "https://fixture.example.invalid";
const token = "sb_publishable_" + crypto.randomUUID();
assert(["paused", "workspace"].includes(input.phase));
const paused = input.phase === "paused";
const env: Record<string, string> = {
  SUPABASE_URL: fake,
  CUMULUS_PUBLIC_KEY: token,
  CUMULUS_SIGNUP: paused ? "closed" : "enabled",
  SUPABASE_PUBLISHABLE_KEYS: JSON.stringify({ default: input.publicKey }),
};
const handle = gateway((k) => env[k], (url, options) => {
  assert(String(url).startsWith(fake + "/"));
  if (paused) assert.equal(url, fake + "/rest/v1/rpc/cumulus_status");
  return fetch(
    "http://127.0.0.1:56286" + String(url).slice(fake.length),
    options,
  );
});
const server = Deno.serve({
  port: 0,
  hostname: "127.0.0.1",
  onListen: () => {},
}, handle);
try {
  const request = async (
    path: string,
    method = "GET",
    body?: unknown,
    bearer?: string,
  ) => {
    const response = await fetch(
      "http://127.0.0.1:" + server.addr.port + path,
      {
        method,
        headers: {
          "Content-Type": "application/json",
          "apikey": token,
          "x-pf-token": "dropped",
          "Accept-Profile": "private",
          ...(bearer ? { Authorization: "Bearer " + bearer } : {}),
        },
        body: body === undefined ? undefined : JSON.stringify(body),
      },
    );
    return { status: response.status, value: await response.json() };
  };
  const ping = await request("/rest/v1/rpc/cumulus_status", "POST", {});
  if (paused) {
    assert.equal(ping.status, 200);
    assert.equal(ping.value.new_accounts, false);
    assert.equal(input.people.length, 2);
    const [existing, waiting] = input.people;
    const enrolled = await request(
      "/rest/v1/rpc/cumulus_enroll",
      "POST",
      {},
      existing.token,
    );
    assert.equal(enrolled.status, 200);
    assert.equal(enrolled.value.registered, true);
    assert.equal(enrolled.value.new_accounts, false);
    assert.equal(enrolled.value.write, false);
    assert.equal(typeof enrolled.value.store_token, "string");
    const refused = await request(
      "/rest/v1/rpc/cumulus_enroll",
      "POST",
      {},
      waiting.token,
    );
    assert.equal(refused.status, 403);
    assert.deepEqual(refused.value, { ok: false });
    const check = await request(
      "/rest/v1/rpc/cumulus_status",
      "POST",
      {},
      waiting.token,
    );
    assert.equal(check.status, 200);
    assert.equal(check.value.registered, false);
    assert.equal(check.value.store_token, null);
  } else {
    assert(
      ping.status === 200 && ping.value.new_accounts === true &&
        ping.value.registered === false,
    );
    for (const person of input.people) {
      const result = await request(
        "/auth/v1/user",
        "GET",
        undefined,
        person.token,
      );
      assert(result.status === 200 && result.value.id === person.id);
      const status = await request(
        "/rest/v1/rpc/cumulus_status",
        "POST",
        {},
        person.token,
      );
      assert(status.status === 200 && status.value.registered === true);
      for (const target of input.people) {
        const w = await request(
          "/rest/v1/cumulus_workspaces?owner_id=eq." + target.id,
          "GET",
          undefined,
          person.token,
        );
        assert(
          w.status === 200 &&
            w.value.length === (person.id === target.id ? 1 : 0),
        );
        if (person.id === target.id) assert(w.value[0].owner_id === person.id);
        const meta = await request(
          "/rest/v1/cumulus_workspaces?owner_id=eq." + target.id +
            "&select=owner_id,workspace_id,revision,edit_id",
          "GET",
          undefined,
          person.token,
        );
        assert.equal(meta.status, 200);
        assert.deepEqual(
          meta.value,
          w.value.map(
            (
              { owner_id, workspace_id, revision, edit_id }: Record<
                string,
                unknown
              >,
            ) => ({ owner_id, workspace_id, revision, edit_id }),
          ),
        );
      }
    }
    const wrong = await request(
      "/rest/v1/pf_live",
      "GET",
      undefined,
      input.people[0].token,
    );
    assert(wrong.status === 404);
    const noReceipt = await request(
      "/functions/v1/cumulus-billing",
      "POST",
      {},
      input.people[0].token,
    );
    assert(noReceipt.status === 503);
  }
  console.log("Managed gateway isolation verified");
} finally {
  await server.shutdown();
}
