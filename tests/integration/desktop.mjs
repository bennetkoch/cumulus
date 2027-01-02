// Optional macOS interoperability check for a trusted local Cumulus build.
// Use a disposable profile and deny Internet access. No model or login.
// Optional --locked-plugin installs only in this isolated test profile.
// Do not click the temporary menu item. Every tool must deny access.
import assert from "node:assert/strict";
import { execFileSync, spawn } from "node:child_process";
import { once } from "node:events";
import { mkdirSync, mkdtempSync, readFileSync, realpathSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { basename, dirname, join, relative, isAbsolute, sep } from "node:path";
import { createInterface } from "node:readline";

assert.equal(process.platform, "darwin");
const plugin = process.argv[3] === "--locked-plugin";
assert.equal(process.argv.length, plugin ? 4 : 3, "Expected the trusted Kontur executable and optional --locked-plugin");
const app = realpathSync(process.argv[2]);
assert.equal(basename(app), "Kontur");
const cli = "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex";
const requirement = 'anchor apple generic and identifier "codex" and certificate leaf[subject.OU] = "2DC432GLL2"';
execFileSync("/usr/bin/codesign", ["--verify", "--strict", "-R=" + requirement, cli]);
execFileSync("/usr/bin/codesign", ["--verify", "--strict", app]);

const fixture = file => JSON.parse(readFileSync(new URL("../../api/" + file, import.meta.url), "utf8"));
const tools = fixture("dashboard-tools.json").tools.map(t => t.name).sort();
const base = realpathSync(mkdtempSync(join(tmpdir(), "cumulus-desktop-")));
let server;
try {
  const home = join(base, "home"), config = join(base, "config"), cwd = join(base, "empty");
  for (const dir of [home, config, cwd]) mkdirSync(dir, {mode: 0o700});
  const env = {
    PATH: "/usr/bin:/bin:/usr/sbin:/sbin", LC_ALL: "en_US.UTF-8", OTEL_SDK_DISABLED: "true",
    HOME: home, CFFIXED_USER_HOME: home, CODEX_HOME: config, TMPDIR: base + "/",
  };
  writeFileSync(join(config, "config.toml"), [
    'cli_auth_credentials_store = "file"', 'mcp_oauth_credentials_store = "file"',
    'web_search = "disabled"', 'check_for_update_on_startup = false',
    'approval_policy = "never"', 'sandbox_mode = "read-only"',
    '[analytics]', 'enabled = false', '[history]', 'persistence = "none"', '[features]', 'apps = false',
    ...(plugin ? ['plugins = true'] : []),
    '[projects.' + JSON.stringify(cwd) + ']', 'trust_level = "trusted"',
    ...(plugin ? [] : [
      '[mcp_servers.cumulus]', 'command = ' + JSON.stringify(app), 'args = ["--agent-demo"]',
      'enabled = true', 'startup_timeout_sec = 100', 'tool_timeout_sec = 70',
      '[mcp_servers.cumulus.env]', 'HOME = ' + JSON.stringify(home),
      'CFFIXED_USER_HOME = ' + JSON.stringify(home), 'TMPDIR = ' + JSON.stringify(env.TMPDIR),
    ]), '',
  ].join("\n"), {mode: 0o600, flag: "wx"});

  const policy = '(version 1) (allow default) (deny network-outbound (remote ip "*:*")) ' +
    '(deny network-inbound (local ip "*:*")) (deny file-write*) ' +
    '(allow file-write* (subpath (param "LAB")) (literal "/dev/null"))';
  const sandbox = ["-D", "LAB=" + base, "-p", policy, cli];
  const version = execFileSync("/usr/bin/sandbox-exec", [...sandbox, "--version"],
    {env, cwd, encoding:"utf8", timeout: 90000, stdio:["ignore", "pipe", "pipe"]});
  assert.match(version, /\d+\.\d+\.\d+/);
  if (plugin) {
    const market = join(dirname(dirname(app)), "Resources", "KonturMarketplace");
    const dir = join(market, "plugins/cumulus-workspace");
    const manifest = JSON.parse(readFileSync(join(dir,"mcp.json"),"utf8"));
    assert.deepEqual(manifest.mcpServers, {
      "cumulus-workspace": {type:"stdio", command:"./bin/Kontur", args:["--personal"]},
    });
    const run = (...args) => execFileSync("/usr/bin/sandbox-exec", [...sandbox, "plugin", ...args],
      {env, cwd, encoding:"utf8", timeout:120000, stdio:["ignore","pipe","pipe"]});
    run("marketplace", "add", market);
    const id = "cumulus-workspace@kontur-local";
    const receipt = JSON.parse(run("add", id, "--json"));
    assert.equal(receipt.pluginId, id);
    const cache = realpathSync(receipt.installedPath);
    const location = relative(config, cache);
    assert(location && !isAbsolute(location) && location.split(sep)[0] !== "..");
    for (const leaf of ["bin/Kontur", "plugin.json", "mcp.json", "skills/cumulus-workspace/SKILL.md"]) {
      assert(readFileSync(join(cache,leaf)).equals(readFileSync(join(dir,leaf))));
    }
  }
  server = spawn("/usr/bin/sandbox-exec", [...sandbox, "app-server", "--listen", "stdio://"],
    {env, cwd, stdio: ["pipe", "pipe", "ignore"]});
  const lines = createInterface({input: server.stdout})[Symbol.asyncIterator]();
  server.stdin.on("error", () => {}); // A closed runtime is handled below.
  let serial = 0;
  async function rpc(method, params, notify = false) {
    const id = ++serial;
    server.stdin.write(JSON.stringify({jsonrpc:"2.0", method, params, ...(!notify && {id})}) + "\n");
    if (notify) return;
    const timeout = setTimeout(() => server.kill("SIGKILL"), 135000);
    try {
      for (;;) {
        const {value, done} = await lines.next();
        assert(!done, "Desktop runtime closed before " + method + " completed");
        const response = JSON.parse(value);
        if (!Object.hasOwn(response, "id")) continue;
        assert(!response.method, "Unexpected interactive request in a synthetic session");
        assert.equal(response.id, id);
        assert(!response.error, method + " failed with code " + response.error?.code);
        return response.result;
      }
    } finally { clearTimeout(timeout); }
  }
  await rpc("initialize", {
    clientInfo: {name: "cumulus_test", title:"Cumulus desktop test", version:"1"},
    capabilities: {experimentalApi:true},
  });
  await rpc("initialized", {}, true);
  // A thread ID scopes the app-server RPC. No turn is started.
  const {thread} = await rpc("thread/start", {
    cwd, ephemeral:true, sandbox:"read-only", approvalPolicy:"never", useSearchMcp:false,
  });
  assert(thread.id && !thread.turns?.length);
  const scope = {threadId:thread.id};
  let serverName;
  const until = Date.now() + 100000;
  for (;;) {
    const status = await rpc("mcpServerStatus/list", {...scope, detail:"full"});
    const matches = status.data.filter(s => plugin ? /cumulus-workspace/i.test(s.name) : s.name === "cumulus");
    assert(matches.length <= 1, "Ambiguous server");
    const [ours] = matches;
    assert(!ours?.toolsError, "Discovery failed");
    if (Object.keys(ours?.tools ?? {}).length) {
      serverName = ours.name;
      assert.deepEqual(Object.keys(ours.tools).sort(), tools);
      break;
    }
    assert(Date.now() < until, "Tool discovery timed out");
    await new Promise(resolve => setTimeout(resolve, 750));
  }
  async function call(tool, args, denied = false) {
    const result = await rpc("mcpServer/tool/call", {...scope, server:serverName, tool, arguments:args});
    assert.equal(Boolean(result.isError), denied);
    if (denied) {
      assert(result.content[0].text.startsWith(plugin ? "Access closed." : "Revision changed."));
      assert.equal(result.structuredContent, undefined);
      return;
    }
    return result.structuredContent ?? JSON.parse(result.content[0].text);
  }
  if (plugin) {
    for (const name of tools) {
      await call(name, name === "publish_dashboard" ? fixture("dashboard.json") : {}, true);
    }
    console.log("PASS", version.trim(), "· plugin installed in a disposable profile, all 11 calls denied while locked.");
  } else {
    const summary = await call("cashflow_summary", {});
    assert.equal(summary.source, "fictional_demo");
    assert.equal(summary.months.length, 6);
    for (const lang of ["en", "de"]) {
      const draft = {...fixture(lang === "de" ? "dashboard-de.json" : "dashboard.json"), id:"desktop-" + lang};
      const saved = await call("publish_dashboard", draft);
      const read = await call("dashboard_progress", {id:draft.id});
      const edit = read.dashboard.edit;
      assert.deepEqual(edit, {...draft, if_revision:saved.revision});
      // Retrying the identical request is safe. A different draft with "new"
      // cannot replace an existing board.
      assert.equal((await call("publish_dashboard", draft)).revision, saved.revision);
      await call("publish_dashboard", {...draft, title:"Conflicting draft"}, true);
      const updated = {...edit, title:draft.title + " II"};
      const next = await call("publish_dashboard", updated);
      assert.notEqual(next.revision, saved.revision);
      await call("publish_dashboard", edit, true);
      const check = await call("dashboard_progress", {id:draft.id});
      assert.deepEqual(check.dashboard.edit, {...updated, if_revision:next.revision});
    }
    console.log("PASS", version.trim(), "· 11 tools, six sample months, two dashboards with safe retries and four stale writes refused.");
  }
} finally {
  if (server?.pid && server.exitCode === null && server.signalCode === null) {
    const closed = once(server, "close");
    const timeout = setTimeout(() => server.kill("SIGKILL"), 10000);
    server.stdin.end();
    try { await closed; } finally { clearTimeout(timeout); }
  }
  rmSync(base, {recursive:true, force:true});
}
