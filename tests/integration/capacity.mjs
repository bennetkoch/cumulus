// Client-visible body sizes on synthetic rows. No external URL, keys or files.
import assert from "node:assert/strict";
import { randomBytes, randomUUID } from "node:crypto";
import { capture } from "../../operator/snapshot.mjs";
import { throughGateway } from "./move-gateway.mjs";

export async function measureSizes(db, managed, upstreamKey, a, b) {
  const cases = [1024, 250000, 1048576, 6000000];
  const table = "/rest/v1/cumulus_workspaces";
  const filter = "?owner_id=eq." + a.id;
  const version = filter + "&select=owner_id,workspace_id,revision,edit_id";
  const workspace = randomUUID();
  const exact = (revision, edit) =>
    filter + "&workspace_id=eq." + workspace + "&revision=eq." + revision + "&edit_id=eq." + edit;
  async function run({ port, clientKey }) {
    assert(Number.isInteger(port) && port > 1023 && port < 65536 && a.id !== b.id);
    const origin = "http://127.0.0.1:" + port;
    async function send(user, path, method = "GET", data, expected = 200) {
      const body = data ? JSON.stringify(data) : undefined;
      const response = await fetch(origin + path, {
        method, body, redirect: "error", signal: AbortSignal.timeout(25000),
        headers: {
          apikey: clientKey, authorization: "Bearer " + user.token,
          "content-type": "application/json", accept: "application/json",
          ...(path.startsWith(table) && method !== "GET"
            ? { Prefer: "return=representation" } : {}),
        },
      });
      assert.equal(response.status, expected, method + " size check");
      const bytes = Buffer.from(await response.arrayBuffer());
      return { result: JSON.parse(bytes.toString("utf8")), bytes: bytes.length,
        sent: body ? Buffer.byteLength(body) : 0 };
    }
    let previous;
    for (const [i, plain] of cases.entries()) {
      // Model the 12-byte nonce and 16-byte tag, not a decryptable document.
      const sealed = "CM1." + randomBytes(plain + 28).toString("base64");
      const revision = i + 1, edit_id = randomUUID();
      const status = await send(a, "/rest/v1/rpc/cumulus_status", "POST", {});
      assert(status.result.registered && status.result.write && status.bytes < 512);
      const ack = i === 0
        ? await send(a, table, "POST", { workspace_id: workspace, edit_id, sealed }, 201)
        : await send(a, table + exact(i, previous), "PATCH", { revision, edit_id, sealed });
      const full = await send(a, table + filter);
      const cursor = await send(a, table + version);
      assert.deepEqual(cursor.result, [{
        owner_id: a.id, workspace_id: workspace, edit_id, revision,
      }]);
      assert(cursor.bytes <= 200);
      for (const own of [full, ack]) {
        assert(own.result.length === 1 && own.result[0].sealed === sealed);
        assert.equal(own.result[0].revision, revision);
        assert.equal(own.result[0].edit_id, edit_id);
        assert(own.bytes > sealed.length && own.bytes <= sealed.length + 320);
      }
      assert(ack.sent > sealed.length && ack.sent < 8390000);
      assert.deepEqual((await send(b, table + filter)).result, []);
      assert.deepEqual((await send(b, table + version)).result, []);
      const size = (await db.query(
        "select pg_column_size(sealed) as column_bytes, " +
          "pg_total_relation_size('public.cumulus_workspaces')::text as relation_bytes " +
          "from public.cumulus_workspaces where owner_id=$1", [a.id],
      )).rows[0];
      const snapshot = await capture(db, "https://sizes.example.invalid", randomBytes(32));
      assert(snapshot.length > sealed.length && snapshot.length < sealed.length + 1024);
      console.log("PASS envelope bytes", JSON.stringify({
        route: managed ? "managed" : "direct", plain, sealed: sealed.length,
        status: status.bytes, metadata: cursor.bytes, read: full.bytes,
        upload: ack.sent, ack: ack.bytes, snapshot: snapshot.length,
        column: Number(size.column_bytes), relation: Number(size.relation_bytes),
      }));
      previous = edit_id;
    }
    const cut = exact(cases.length, previous) + "&select=owner_id,edit_id";
    const removed = await send(a, table + cut, "DELETE");
    assert.deepEqual(removed.result, [{ owner_id: a.id, edit_id: previous }]);
  }
  if (managed) await throughGateway("sizes", upstreamKey, run);
  else await run({ port: 56286, clientKey: upstreamKey });
}
