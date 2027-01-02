// Compare the executable with what a client actually downloads. Always use
// --mcp or --agent-demo with the built-in household. No personal data.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdtempSync, readFileSync, realpathSync, rmSync, statSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import "../../scenarios.js";

if (process.argv.length !== 3) {
  throw Error("Run node tests/integration/mcp.mjs PATH_TO_TRUSTED_BUILD");
}
const program = realpathSync(process.argv[2]);
assert(statSync(program).isFile());
const asset = (file) => readFileSync(new URL("../../api/" + file, import.meta.url), "utf8");
const { protocolVersion, serverInfo, tools } = JSON.parse(asset("tools.json"));
const habit = JSON.parse(asset("habit.json"));
const example = asset("demo.ndjson");
const read = (s) => s.trimEnd().split("\n").map((line) => JSON.parse(line));
const input = read(example);
assert.equal(input.length, 11);
assert.equal(input[0].method, "initialize");
assert.equal(input[1].method, "notifications/initialized");
assert.equal(input[1].id, undefined);
assert.equal(input[2].method, "tools/list");
assert.equal(tools.length, 8);
assert.equal(new Set(tools.map((item) => item.name)).size, tools.length);
for (const [i, tool] of tools.entries()) {
  assert.equal(input[i + 3].method, "tools/call");
  assert.equal(input[i + 3].params.name, tool.name);
  assert.deepEqual(tool.annotations, {
    readOnlyHint: true,
    destructiveHint: false,
    idempotentHint: true,
    openWorldHint: false,
  });
  assert.equal(tool.inputSchema.additionalProperties, false);
}

function exercise(lines, dashboards = false) {
  const home = mkdtempSync(join(tmpdir(), "cumulus-mcp-"));
  try {
    const run = spawnSync(program, [dashboards ? "--agent-demo" : "--mcp"], {
      cwd: home,
      env: { HOME: home, CFFIXED_USER_HOME: home, TMPDIR: home, PATH: "/usr/bin:/bin" },
      input: lines,
      encoding: "utf8",
      timeout: 30000,
      maxBuffer: 2 * 1024 * 1024,
    });
    assert.equal(run.status, 0, "Sample mode did not exit cleanly");
    const replies = read(run.stdout);
    assert(replies.every((response) => response.jsonrpc === "2.0"));
    return replies;
  } finally {
    rmSync(home, { recursive: true, force: true });
  }
}

function answer(message) {
  assert.equal(message.error, undefined);
  const { isError, content, structuredContent } = message.result;
  assert.equal(isError, false);
  assert.equal(structuredContent.source, "fictional_demo");
  assert.equal(content.length, 1);
  assert.equal(content[0].type, "text");
  assert.deepEqual(JSON.parse(content[0].text), structuredContent);
  return structuredContent;
}

// The current desktop transport parses discovery and list cache hints
// strictly. No list may be reused across independent access grants.
function cacheHints(message, required) {
  if (!message.result) return;
  assert.equal(message.result.ttlMs, required ? 0 : undefined);
  assert.equal(message.result.cacheScope, required ? "private" : undefined);
}
const legacy = exercise(example);
legacy.forEach(reply => cacheHints(reply, false));
assert.deepEqual(legacy.map((r) => r.id), input.filter((r) => "id" in r).map((r) => r.id));
assert.deepEqual(legacy[0].result.serverInfo, serverInfo);
assert.equal(legacy[0].result.protocolVersion, protocolVersion);
assert.deepEqual(legacy[1].result.tools, tools);
const expected = legacy.slice(2).map(answer);
assert.deepEqual(expected[4], habit);
assert.equal(habit.monthly_effect_minor, 10698);

// The newer dialect includes metadata on each request. Use a fresh process
// so initialization on one transport cannot mask a broken discovery path.
const current = "2026-07-28";
const meta = {
  "io.modelcontextprotocol/protocolVersion": current,
  "io.modelcontextprotocol/clientInfo": { name: "cumulus-contract", version: "1" },
  "io.modelcontextprotocol/clientCapabilities": {},
};
const request = (id, method, params = {}) => JSON.stringify({
  jsonrpc: "2.0", id, method, params: { ...params, _meta: meta },
});
const modern = exercise([
  request(1, "server/discover"),
  ...input.slice(2).map((r) => request(r.id, r.method, r.params)),
  request(11, "tools/call", { name: "transfer", arguments: {} }),
  request(12, "tools/call", { name: "simulate_savings", arguments: { path: "unavailable" } }),
  request(13, "tools/call", { name: "simulate_savings", arguments: { target_minor: true } }),
  request(14, "tools/call", { name: "spending_clusters", arguments: {}, account: "other" }),
  "x".repeat(65537),
  request(15, "ping"),
].join("\n") + "\n");
assert.deepEqual(modern.map((r) => r.id), [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, null, 15]);
modern.forEach((reply, index) => cacheHints(reply, index < 2));
assert(modern[0].result.supportedVersions.includes(current));
assert(modern[0].result.supportedVersions.includes(protocolVersion));
for (const reply of modern.slice(0, 10)) {
  assert.equal(reply.result.resultType, "complete");
  assert.deepEqual(reply.result._meta["io.modelcontextprotocol/serverInfo"], serverInfo);
}
assert.deepEqual(modern[1].result.tools, tools);
assert.deepEqual(modern.slice(2, 10).map(answer), expected);
assert.equal(modern[10].error.code, -32602);
for (const refused of modern.slice(11, 13)) {
  assert.equal(refused.result.isError, true);
  assert.equal(refused.result.structuredContent, undefined);
}
assert.equal(modern[13].error.code, -32602);
assert.equal(modern[14].error.code, -32600);
assert.equal(modern[15].result.resultType, "complete");

// The website uses a fixed scenario. Exercise the full supported parameter
// matrix as a regression check on the API, independent of the visible UI.
const grid = Array.from({ length: 11 * 13 }, (_, i) => {
  const cap = Math.floor(i / 13);
  const meal = i % 13;
  const cell = globalThis.cumulusExample(cap, meal);
  assert.deepEqual(cell.request, {
    method: "tools/call", params: {
      name: "simulate_habit", arguments: { category: "takeaway", monthly_cap: cap, replacement_minor: meal * 100 },
    },
  });
  return cell;
});
assert.deepEqual(grid[4 * 13 + 6].reply, habit);
for (const pair of [[-1, 3], [3, 13], [11, 0], [1, -1], [4.1, 2], [4, "6"]]) {
  assert.throws(() => globalThis.cumulusExample(...pair), RangeError);
}
for (const version of [protocolVersion, current]) {
  const calls = grid.map(({ request: call }, i) => version === current
    ? request(i + 100, call.method, call.params)
    : JSON.stringify({ jsonrpc: "2.0", id: i + 100, ...call }));
  const messages = version === current ? calls : [...input.slice(0, 2).map(x => JSON.stringify(x)), ...calls];
  const replies = exercise(messages.join("\n") + "\n").slice(version === current ? 0 : 1);
  assert.equal(replies.length, grid.length);
  replies.forEach((result, i) => {
    assert.equal(result.id, i + 100);
    assert.deepEqual(answer(result), grid[i].reply, `Example ${i} disagrees with ${version}`);
  });
}
console.log("PASS sample MCP server, 8 tools and 143 simulated results × 2 protocols, catalog, fixture, 5 rejected requests and recovery");

// An explicit, process-local writer. No personal file, network endpoint or
// permission prompt exists in this mode. Its state must disappear on exit.
const draft = JSON.parse(asset("dashboard.json"));
const dashboardCatalog = JSON.parse(asset("dashboard-tools.json"));
const walk = exercise(asset("boards.ndjson"), true);
assert.deepEqual(walk.map(r => r.id), [1, 2, 3, 4, 5]);
assert.deepEqual(walk[0].result.serverInfo, dashboardCatalog.serverInfo);
assert.equal(walk[0].result.protocolVersion, dashboardCatalog.protocolVersion);
assert.deepEqual(walk[1].result.tools, dashboardCatalog.tools);
assert.equal(answer(walk[2]).months.length, 6);
assert.equal(answer(walk[3]).revision, answer(walk[4]).dashboard.revision);
assert.deepEqual(answer(walk[4]).dashboard.edit, {...draft, if_revision: answer(walk[3]).revision});
const boardRequests = [
  ["tools/list", {}],
  ["tools/call", { name: "cashflow_summary", arguments: {} }],
  ["tools/call", { name: "publish_dashboard", arguments: draft }],
  ["tools/call", { name: "dashboard_progress", arguments: { id: draft.id } }],
  ["tools/call", { name: "publish_dashboard", arguments: draft }],
  ["tools/call", { name: "publish_dashboard", arguments: { ...draft, title: "Duplicate without a revision" } }],
  ["tools/call", { name: "publish_dashboard", arguments: { ...draft, account: "unavailable" } }],
  ["tools/call", { name: "publish_dashboard", arguments: { ...draft, id: "another", blocks: [
    { ...draft.blocks[1], category: "sport" },
  ] } }],
  ["tools/call", { name: "dashboard_progress", arguments: {} }],
  ["tools/call", { name: "delete_dashboard", arguments: { id: draft.id } }],
  ["tools/call", { name: "transfer", arguments: {} }],
];
for (const version of [protocolVersion, current]) {
  const calls = boardRequests.map(([method, params], i) => version === current
    ? request(i + 100, method, params)
    : JSON.stringify({ jsonrpc: "2.0", id: i + 100, method, params }));
  const lines = version === current ? calls : [...input.slice(0, 2).map(x => JSON.stringify(x)), ...calls];
  const replies = exercise(lines.join("\n") + "\n", true).slice(version === current ? 0 : 1);
  assert.deepEqual(replies.map(r => r.id), boardRequests.map((_, i) => i + 100));
  replies.forEach((reply, i) => cacheHints(reply, version === current && i === 0));
  const options = replies[0].result.tools;
  assert.deepEqual(options, dashboardCatalog.tools);
  assert.deepEqual(options.slice(0, 8), tools);
  assert.deepEqual(options.slice(8).map(t => t.name), ["cashflow_summary", "dashboard_progress", "publish_dashboard"]);
  assert.deepEqual(options.filter(t => !t.annotations.readOnlyHint).map(t => t.name), ["publish_dashboard"]);
  assert.equal(options.at(-1).annotations.destructiveHint, true);
  assert.equal(options.at(-1).inputSchema.properties.blocks.items.additionalProperties, false);
  assert.equal(answer(replies[1]).months.length, 6);
  const saved = answer(replies[2]);
  assert.equal(saved.status, "saved_for_this_session");
  const board = answer(replies[3]).dashboard;
  assert.equal(board.revision, saved.revision);
  assert.deepEqual(board.edit, { ...draft, if_revision: saved.revision });
  assert.equal(board.blocks[1].observations.at(-1).actual_minor, 25630);
  assert.equal(board.blocks[1].observations.at(-1).status, "pending"); // One open transaction.
  assert.equal(board.blocks[1].observations.at(-1).headroom_minor, undefined);
  assert.equal(board.blocks[1].observations.at(-2).status, "missed");
  assert.equal(board.blocks[1].observations.at(-2).headroom_minor, -6340);
  assert.equal(answer(replies[4]).revision, saved.revision);
  for (const r of replies.slice(5, 8)) assert.equal(r.result.isError, true);
  assert.equal(answer(replies[8]).dashboards.length, 2);
  assert.equal(replies[9].error.code, -32602);
  assert.equal(replies[10].error.code, -32602);
}
const onlyExample = exercise(request(1, "tools/call", { name: "dashboard_progress", arguments: {} }) + "\n", true);
assert.deepEqual(answer(onlyExample[0]).dashboards.map(b => b.id), ["evenings"]);
const readOnly = exercise(request(1, "tools/call", { name: "publish_dashboard", arguments: draft }) + "\n");
assert.equal(readOnly[0].error.code, -32602);
console.log("PASS isolated dashboard writer and progress, 2 protocols, write boundary and session reset");

// The website describes three real tool interactions. Check each published
// field against the native response, in both languages and a fresh session.
for (const lang of ["en", "de"]) {
  const cells = globalThis.cumulusBoardDemo(lang);
  const template = JSON.parse(asset(lang === "de" ? "dashboard-de.json" : "dashboard.json"));
  assert.deepEqual(cells[1].request.params.arguments, template);
  const calls = cells.map(({request}, index) => JSON.stringify({ jsonrpc:"2.0", id:index + 12, ...request }));
  const lines = [...input.slice(0, 2).map(x => JSON.stringify(x)), ...calls];
  const result = exercise(lines.join("\n") + "\n", true).slice(1).map(answer);
  assert.deepEqual(cells[0].reply, result[0]);
  const {revision, ...saved} = result[1];
  assert.deepEqual(cells[1].reply, saved);
  const {dashboard, source, scope, currency, scale} = result[2];
  assert.equal(dashboard.revision, revision);
  assert.deepEqual(cells[2].reply, {source, scope, currency, scale, dashboard: {
    id: dashboard.id, title: dashboard.title, blocks: [dashboard.blocks[1]]
  }});
}
console.log("PASS bilingual dashboard examples, publishing and recorded progress");
