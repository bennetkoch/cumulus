// Isolated test credentials, no database, network, deployed function or live profile.
import assert from "node:assert/strict";
import { remoteMcp } from "./remote_mcp.ts";
import { catalog, toolNames } from "./agent_spec.mjs";

const endpoint = "https://test.invalid/functions/v1/finance/mcp";
const key = "ktr1_" + "ab".repeat(16) + "_" + "cd".repeat(32);
const headers = {
  "content-type": "application/json; charset=utf-8",
  "authorization": "Bearer " + key,
  "accept": "application/json, text/event-stream",
};
const rpc = (method: string, params: unknown = {}, id: unknown = 1) =>
  ({ jsonrpc: "2.0", id, method, params });
const list = rpc("tools/list");
const call = rpc("tools/call", { name: "get_data_quality" });
const listData = { tools: [catalog.find(t => t.name === "get_data_quality")] };
const output = { status: "partial", records: 2 };
const current = "2026-07-28";
const versionKey = "io.modelcontextprotocol/protocolVersion";
const capabilityKey = "io.modelcontextprotocol/clientCapabilities";
const meta = { [versionKey]: current, [capabilityKey]: {} };
const version = { "mcp-protocol-version": current };

type Reader = Parameters<typeof remoteMcp>[1];
const fail: Reader = () => {
  throw new Error("Reader must not be called");
};
function harness(reader?: Reader) {
  const seen: [string, Record<string, unknown>][] = [];
  async function test(body: unknown = list, extra: Record<string, string> = {}, query = "", method = "POST") {
    const req = new Request(endpoint + query, {
      method, headers: { ...headers, ...extra },
      body: method === "POST" ? (typeof body === "string" ? body : JSON.stringify(body)) : undefined,
    });
    return await remoteMcp(req, async (token, name, args) => {
      assert.equal(token, key);
      seen.push([name, args]);
      if (reader) return await reader(token, name, args);
      return name === "tools/list" ? listData : output;
    });
  }
  return { seen, test };
}

function privateResponse(res: Response) {
  assert.match(res.headers.get("cache-control") ?? "", /no-store/);
  assert.equal(res.headers.get("access-control-allow-origin"), null);
  assert.equal(res.headers.get("mcp-session-id"), null);
  assert.equal(res.headers.get("location"), null);
  assert(!JSON.stringify([...res.headers]).includes(key));
}

Deno.test("HTTP MCP accepts the three session-era HTTP versions and never issues a session", async () => {
  for (const protocolVersion of ["2025-03-26", "2025-06-18", "2025-11-25"]) {
    const { test, seen } = harness();
    const res = await test(rpc("initialize", {
      protocolVersion, clientInfo: { name: "Demo", version: "1" }, capabilities: {},
    }, "init"));
    privateResponse(res);
    const body = await res.json();
    assert.equal(body.id, "init");
    assert.equal(body.result.protocolVersion, protocolVersion);
    assert.deepEqual(body.result.capabilities, { tools: {} });
    const h = { "mcp-protocol-version": protocolVersion };
    const notification = await test({ jsonrpc: "2.0", method: "notifications/initialized" }, h);
    assert.equal(notification.status, 202);
    assert.equal(await notification.text(), "");
    assert.deepEqual((await (await test(rpc("ping"), h)).json()).result, {});
    assert.deepEqual((await (await test(list, h)).json()).result, listData);
    assert.equal(seen.length, 4);
    assert.ok(seen.every(([op, args]) => op === "tools/list" && Object.keys(args).length === 0));
  }
});

Deno.test("HTTP MCP discovery and current requests use per-request version, headers and scope", async () => {
  const { test, seen } = harness();
  const h = { ...version, "mcp-method": "server/discover" };
  const discovery = await test(rpc("server/discover", { _meta: meta }), h);
  const info = (await discovery.json()).result;
  assert.equal(info.resultType, "complete");
  assert.equal(info._meta["io.modelcontextprotocol/serverInfo"].name, "Kontur");
  assert.ok(info.supportedVersions.includes(current));
  assert.deepEqual(info.capabilities, { tools: {} });
  const tools = await test(rpc("tools/list", { _meta: meta }), { ...version, "mcp-method": "tools/list" });
  const listing = (await tools.json()).result;
  assert.deepEqual(listing.tools, listData.tools);
  for (const result of [info, listing]) {
    assert.equal(result.ttlMs, 0);
    assert.equal(result.cacheScope, "private");
  }
  for (const name of ["get_data_quality", "=?base64?" + btoa("get_data_quality") + "?="]) {
    const args = { currency: "EUR" };
    const result = await test(rpc("tools/call", {
      _meta: { ...meta, traceparent: "ignored" }, name: "get_data_quality", arguments: args,
    }, 0), { ...version, "mcp-method": "tools/call", "mcp-name": name }, "?forceFunctionRegion=eu-central-1");
    privateResponse(result);
    const body = await result.json();
    assert.equal(body.id, 0);
    assert.equal(body.result.isError, false);
    assert.equal(body.result.resultType, "complete");
    assert.equal(body.result.ttlMs, undefined);
    assert.equal(body.result.cacheScope, undefined);
    assert.deepEqual(body.result.structuredContent, output);
    assert.deepEqual(JSON.parse(body.result.content[0].text), output);
    assert.deepEqual(seen.at(-1), ["get_data_quality", args]);
  }
  assert.equal(seen.length, 4);
});

Deno.test("HTTP MCP rejects mismatched metadata before the reader", async () => {
  const { test, seen } = harness(fail);
  const h = { ...version, "mcp-method": "tools/call", "mcp-name": "get_data_quality" };
  const base = { name: "get_data_quality", _meta: meta };
  const currentCall = rpc("tools/call", base);
  for (const headers of [
    { ...h, "mcp-name": "get_transactions" }, { ...h, "mcp-method": "tools/list" },
    { ...version, "mcp-method": "tools/call" }, { ...h, "mcp-protocol-version": "2025-11-25" }, {},
  ]) {
    const r = await test(currentCall, headers);
    assert.equal(r.status, 400);
    assert.equal((await r.json()).error.code, -32020);
  }
  const unknown = "2099-01-01";
  const wrong = await test(rpc("tools/call", { ...base, _meta: { ...meta, [versionKey]: unknown } }),
    { ...h, "mcp-protocol-version": unknown });
  assert.equal(wrong.status, 400);
  const { error } = await wrong.json();
  assert.equal(error.code, -32022);
  assert.ok(error.data.supported.includes(current));
  const bad = await test(rpc("tools/call", { ...base, _meta: { [versionKey]: current } }), h);
  assert.equal((await bad.json()).error.code, -32602);
  const missing = await test(rpc("owner/write", { _meta: meta }), { ...version, "mcp-method": "owner/write" });
  assert.equal(missing.status, 404);
  assert.equal((await missing.json()).error.code, -32601);
  assert.equal(seen.length, 0);
});

Deno.test("HTTP MCP refuses cross-origin, cookie, query, media-type and bearer confusion", async () => {
  const { test, seen } = harness(fail);
  for (const method of ["GET", "HEAD", "DELETE", "OPTIONS", "PUT"]) {
    const r = await test(list, {}, "", method);
    assert.equal(r.status, 405);
    assert.equal(r.headers.get("allow"), "POST");
  }
  const unsafeHeaders: Record<string,string>[] = [
    { origin: "null" }, { origin: "https://test.invalid" }, { cookie: "ignored=1" }, { cookie: "" }
  ];
  for (const h of unsafeHeaders) {
    const r = await test(list, h);
    assert.equal(r.status, 403);
    privateResponse(r);
  }
  for (const query of ["?token=example", "?state=abc", "?forceFunctionRegion=eu-central-1&extra=x",
    "?forceFunctionRegion=eu-central-1&forceFunctionRegion=eu-central-1", "?forceFunctionRegion=other"]) {
    assert.equal((await test(list, {}, query)).status, 400);
  }
  assert.equal((await test(list, { "content-type": "text/plain" })).status, 415);
  assert.equal((await test(list, { "content-encoding": "gzip" })).status, 415);
  assert.equal((await test(list, { accept: "text/event-stream" })).status, 406);
  for (const authorization of ["", "Bearer not-a-key", key, "Bearer  " + key, "Bearer " + key + ", other",
    "Bearer " + key.slice(0, -1), "Bearer " + key.toUpperCase(), "Basic " + key]) {
    const r = await test(list, { authorization });
    assert.equal(r.status, 401);
    privateResponse(r);
    assert.match(r.headers.get("www-authenticate")!, /^Bearer/);
  }
  assert.equal(seen.length, 0);
});

Deno.test("HTTP MCP bounds actual bytes and rejects malformed or credential-bearing envelopes", async () => {
  const { test, seen } = harness(fail);
  for (const body of [[], null, [list, call], { ...list, token: "hidden" }, { ...list, id: null },
    { ...list, id: 1.5 }, { ...list, params: null }, { ...list, params: { _meta: [] } },
    { ...list, id: key }, JSON.stringify({ ...list, id: key }).replace("ktr1", "\\u006btr1"),
    { jsonrpc: "2.0", method: "tools/call", params: { name: "get_accounts" } },
    { jsonrpc: "2.0", id: 1, result: {} }, "{", { ...call, action: "workspace" },
    rpc("tools/call", { name: "get_accounts", arguments: JSON.parse('{"__proto__":{}}') }),
    rpc("tools/call", { name: "get_accounts", arguments: { extra: "a".repeat(4100) } }),
    rpc("tools/call", { name: "get_accounts", arguments: [] }),
    rpc("tools/call", { name: "get_accounts", token: key }),
    rpc("tools/call", { name: "commit" }), rpc("tools/call", { name: "finance_overview" })]) {
    const r = await test(body);
    assert.equal(r.status, 400);
    assert(!(await r.text()).includes(key));
  }
  assert.equal((await test(list, { "content-length": "1" })).status, 400);
  assert.equal((await test(list, { "content-length": "20000" })).status, 413);
  assert.equal((await test(rpc("ping", { _meta: { label: "ä".repeat(9000) } }))).status, 413);
  const badUtf = new Request(endpoint, { headers, method: "POST", body: Uint8Array.of(0xff) });
  assert.equal((await remoteMcp(badUtf, fail)).status, 400);
  assert.equal(seen.length, 0);
});

Deno.test("HTTP MCP forwards each catalog tool once, with credentials outside its arguments", async () => {
  const { test, seen } = harness();
  for (const name of toolNames) {
    const res = await test(rpc("tools/call", { name, _meta: { progressToken: "ignore" } }));
    assert.deepEqual((await res.json()).result.structuredContent, output);
  }
  assert.deepEqual(seen, toolNames.map(name => [name, {}]));
});

Deno.test("HTTP MCP propagates denied, expired, throttled and unavailable grants without leaking diagnostics", async () => {
  for (const [reason, status] of Object.entries({ access: 401, quota: 429, unavailable: 503 })) {
    const { test } = harness(async () => { throw Error(reason); });
    for (const request of [list, call, rpc("initialize", { protocolVersion: "2025-11-25" }), rpc("server/discover")]) {
      const response = await test(request);
      assert.equal(response.status, status);
      privateResponse(response);
      assert.equal(await response.text(), "");
    }
  }
  for (const reason of ["snapshot_changed", "private upstream failure " + key]) {
    const { test } = harness(async () => { throw Error(reason); });
    const response = await test(call);
    const body = await response.json();
    assert.equal(body.result.isError, true);
    assert.equal(JSON.stringify(body).includes("private upstream"), false);
    assert.equal(JSON.stringify(body).includes(key), false);
    assert.equal(body.result.content[0].text.includes("first page"), reason === "snapshot_changed");
  }
});
