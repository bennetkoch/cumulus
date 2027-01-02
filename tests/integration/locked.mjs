// Run from a logged-in Mac with a trusted build. Never click the status
// item during this check. Consume only fabricated requests in a disposable
// home, deny network and file writes outside it, and expect denial on every
// data call. No credentials, account lookup or approval are needed.
import assert from "node:assert/strict";
import {spawnSync} from "node:child_process";
import {mkdtempSync, readFileSync, realpathSync, rmSync, statSync} from "node:fs";
import {join} from "node:path";
import {tmpdir} from "node:os";

if (process.platform !== "darwin" || process.argv.length !== 3) {
  throw Error("Run node tests/integration/locked.mjs PATH_TO_TRUSTED_WORKSPACE_PLUGIN on a Mac");
}
const root = realpathSync(process.argv[2]);
const read = (file) => readFileSync(file, "utf8");
const manifest = JSON.parse(read(join(root, "plugin.json")));
assert.equal(manifest.name, "cumulus-workspace");
const {mcpServers} = JSON.parse(read(join(root, "mcp.json")));
assert.deepEqual(mcpServers, {"cumulus-workspace": {type:"stdio", command:"./bin/Kontur", args:["--personal"]}});
const executable = join(root, "bin", "Kontur");
assert.equal(realpathSync(executable), executable);
assert(statSync(executable).isFile());
const asset = file => read(new URL("../../api/" + file, import.meta.url));
const catalog = JSON.parse(asset("dashboard-tools.json")).tools;
const example = asset("boards.ndjson").trim().split("\n").map(line => JSON.parse(line));
const calls = new Map(example.slice(3).map(row => [row.params.name, row.params.arguments]));
const requests = catalog.map(({name}, i) => ({
  jsonrpc:"2.0", method:"tools/call", id:3+i, params:{name, arguments:calls.get(name) || {}}
}));
const meta = {
  "io.modelcontextprotocol/protocolVersion":"2026-07-28",
  "io.modelcontextprotocol/clientCapabilities":{},
};
// Probe current discovery before legacy initialization. Neither dialect can grant access.
const current = [
  {jsonrpc:"2.0", id:101, method:"server/discover", params:{_meta:meta}},
  {jsonrpc:"2.0", id:102, method:"tools/list", params:{_meta:meta}},
  ...requests.map(r => ({...r, id:100+r.id, params:{...r.params, _meta:meta}})),
];
const input = [...current, ...example.slice(0, 3), ...requests]
  .map(row => JSON.stringify(row)).join("\n") + "\n";
const policy = '(version 1) (allow default) (deny network*) (deny file-write*) (allow file-write* (subpath (param "TEST_ROOT")) (literal "/dev/null"))';
const lab = realpathSync(mkdtempSync(join(tmpdir(), "cumulus-locked-")));
try {
  for (const mode of ["--personal", "--chatgpt-personal"]) {
    const child = spawnSync("/usr/bin/sandbox-exec", ["-D","TEST_ROOT=" + lab, "-p", policy, executable, mode], {
      input, cwd:lab, timeout:45000, maxBuffer:512*1024,
      env:{PATH:"/usr/bin:/bin", HOME:lab, TMPDIR:lab+"/", CFFIXED_USER_HOME:lab},
      encoding:"utf8"
    });
    if (child.error) throw Error(child.error.code || "Spawn failed");
    assert.equal(child.status, 0, "The locked server did not terminate successfully");
    const rows = child.stdout.trim().split("\n").map(row => JSON.parse(row));
    assert.equal(rows.length, 2 * (2+catalog.length));
    for (const [prefix, responses] of [[100, rows.slice(0,current.length)], [0, rows.slice(current.length)]]) {
      assert.deepEqual(responses[1].result.tools, catalog);
      for (const {result} of responses.slice(0, 2)) {
        assert.equal(result.ttlMs, prefix ? 0 : undefined);
        assert.equal(result.cacheScope, prefix ? "private" : undefined);
      }
      for (const [i, row] of responses.slice(2).entries()) {
        assert.equal(row.id, prefix+3+i);
        const result = row.result;
        assert(result?.isError === true && !result.structuredContent && result.content?.length === 1 &&
          result.content[0].type === "text" && result.content[0].text.startsWith("Access closed."),
        "A locked tool did not return the expected denial");
      }
    }
    console.log("PASS", mode, "starts locked. All", catalog.length, "calls denied in both protocols, including publish.");
  }
} finally {
  rmSync(lab,{recursive:true, force:true});
}
