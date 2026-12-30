// Compare the executable with what a client actually downloads. Always use
// --mcp with the built-in household. No owner profile, grant or server URL.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdtempSync, readFileSync, realpathSync, rmSync, statSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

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

function exercise(lines) {
  const home = mkdtempSync(join(tmpdir(), "cumulus-mcp-"));
  try {
    const run = spawnSync(program, ["--mcp"], {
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

const legacy = exercise(example);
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
console.log("PASS sample MCP server, 8 tools × 2 protocols, catalog, fixture, 5 rejected requests and recovery");
