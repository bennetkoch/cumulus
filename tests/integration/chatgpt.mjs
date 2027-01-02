// Optional Mac integration. Requires a verified official helper from OpenAI.
// Only a one-use localhost control plane. The child is pinned to --agent-demo.
// Run from the repository root with two local executable paths (see docs).
import { spawn, execFileSync } from "node:child_process";
import http from "node:http";
import { readFileSync, mkdtempSync, realpathSync, rmSync } from "node:fs";
import { resolve, basename } from "node:path";
import { once } from "node:events";
import assert from "node:assert/strict";

assert.equal(process.platform, "darwin");
assert.equal(process.argv.length, 4, "Expected paths to Kontur and tunnel-client");
const path = realpathSync(process.argv[2]);
const helper = realpathSync(process.argv[3]);
assert.equal(basename(path), "Kontur");
assert.equal(basename(helper), "tunnel-client");
const draft = JSON.parse(readFileSync(new URL("../../api/dashboard.json", import.meta.url)));
const key = "offline-fixture-not-a-runtime-credential";
const tid = "tunnel_" + "0".repeat(32);
const call = (name, args = {}) => ["tools/call", { name, arguments: args }];
const discoveryMeta = {
  "io.modelcontextprotocol/protocolVersion": "2026-07-28",
  "io.modelcontextprotocol/clientCapabilities": {},
};
const commands = [
  ["initialize", { protocolVersion: "2025-11-25", capabilities: {},
                    clientInfo: { name: "Cumulus local integration fixture", version: "1" } }],
  ["notifications/initialized", {}],
  ["tools/list", {}],
  call("cashflow_summary"),
  call("publish_dashboard", draft),
  call("dashboard_progress", {id: draft.id}),
  call("publish_dashboard", {...draft, title:"Concurrently updated"}),
  call("publish_dashboard", {...draft, blocks: [{kind:"invalid"}]}),
  call("dashboard_progress"),
  ["server/discover", {_meta: discoveryMeta}],
  ["tools/list", {_meta: discoveryMeta}],
];
const dir = mkdtempSync("/tmp/cumulus-chat-");
const result = [];
const base = "/v1/tunnels/" + tid;
let busy = false, ended = false, child, fail, deadline;
function stop(error) {
  if (error) fail ??= error;
  if (ended) return;
  ended = true;
  if (child) child.stdin.end("stop\n");
}
function reply(res, obj, status = 200) {
  res.writeHead(status, {"content-type": "application/json"});
  res.end(JSON.stringify(obj));
}
const server = http.createServer(async (req, res) => {
  const uri = req.url.split("?")[0];
  try {
    assert.equal(req.socket.remoteAddress, "127.0.0.1");
    assert(req.headers.authorization === "Bearer " + key, "Missing local test credential");
    if (uri === base) return reply(res, {}, 404);
    if (req.method === "GET" && uri === base + "/poll") {
      if (ended || busy || result.length >= commands.length) {
        setTimeout(() => reply(res, {commands:[]}), 100).unref();
        return;
      }
      busy = true;
      const i = result.length;
      const [method, params] = commands[i];
      const jsonrpc = {jsonrpc:"2.0", method, params};
      if (!method.startsWith("notifications/")) jsonrpc.id = i + 1;
      const request_id = "fixture" + i;
      return reply(res, {commands: [{
        command_type: "jsonrpc", request_id, jsonrpc,
        created_at: new Date().toISOString(), shard_token: request_id,
      }]});
    }
    assert.equal(req.method, "POST");
    assert.equal(uri, base + "/response");
    let payload = "";
    for await (const chunk of req) payload += chunk;
    assert(!payload.includes(key));
    const v = JSON.parse(payload);
    assert.equal(v.request_id, "fixture" + result.length);
    if (!result.length) {
      const local = readFileSync(resolve(dir, "health"), "utf8").trim();
      assert(/^http:\/\/127[.]0[.]0[.]1:\d+$/.test(local));
      const check = await fetch(local + "/readyz", {redirect: "error", signal: AbortSignal.timeout(2500)});
      assert.equal(check.status, 200);
      assert.equal((await check.text()).trim(), "ready");
    }
    if (result.length === 1) assert([200, 202].includes(v.resp_code));
    else assert.equal(v.resp_code, 200);
    result.push(v.resp_json);
    busy = false;
    reply(res, {});
    if (result.length === commands.length) setTimeout(() => stop(), 120);
  } catch (err) {
    if (!res.headersSent) reply(res, {}, 400);
    stop(err);
  }
});
try {
  const build = resolve(dir, "probe");
  execFileSync("/usr/bin/xcrun", ["swiftc", "-j", "1",
    "app/Sources/KonturCore/TunnelPlan.swift", "tests/integration/ChatGPTProbe.swift", "-o", build],
    { timeout: 180000 });
  server.listen(0, "127.0.0.1");
  await once(server, "listening");
  child = spawn(build, [helper, path, String(server.address().port), dir, tid], {
    cwd: dir, env: {PATH: "/usr/bin:/bin", HOME: dir, TMPDIR: dir}, stdio: ["pipe", "ignore", "inherit"],
  });
  child.stdin.on("error", err => stop(err));
  deadline = setTimeout(() => stop(new Error("Local tunnel timed out after " + result.length + " replies")), 45000);
  const [code] = await once(child, "close");
  if (fail) throw fail;
  assert.equal(code, 0);
  assert.equal(result.length, commands.length);
  assert.equal(result[0].result.protocolVersion, "2025-11-25");
  assert.equal(result[2].result.tools.length, 11);
  assert.deepEqual(result[2].result.tools.filter(t => !t.annotations.readOnlyHint).map(t => t.name),
    ["publish_dashboard"]);
  const data = result.map(v => v?.result?.structuredContent);
  assert.equal(data[3].months.length, 6);
  assert.equal(data[4].status, "saved_for_this_session");
  assert.deepEqual(data[5].dashboard.edit, {...draft, if_revision: data[4].revision});
  assert.equal(data[5].dashboard.blocks[1].observations.at(-1).status, "pending");
  assert.equal(data[5].dashboard.blocks[1].observations.at(-2).headroom_minor, -6340);
  assert.equal(result[6].result?.isError, true);
  assert(result[7].result?.isError || result[7].error);
  assert(data[8].dashboards.some(b => b.id === draft.id && b.revision === data[4].revision));
  assert(result[9].result.supportedVersions.includes("2026-07-28"));
  assert.deepEqual(result[10].result.tools, result[2].result.tools);
  for (const {result: reply} of result.slice(9)) {
    assert.equal(reply.ttlMs, 0);
    assert.equal(reply.cacheScope, "private");
  }
  console.log("PASS local reference tunnel. 11 tools, six months, save, read, reject stale and invalid writes, stop.");
} finally {
  clearTimeout(deadline);
  stop();
  server.closeAllConnections();
  server.close();
  rmSync(dir, {recursive:true, force:true});
}
