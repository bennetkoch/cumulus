// Optional Linux integration test. The CLI must be the pinned release binary.
// There is no Supabase login in this process and no remote project reference
// reaches the binary. The temporary route changes ONLY the target and output mode.
import { strict as assert } from "node:assert";
import { createHash } from "node:crypto";
import { spawnSync } from "node:child_process";
import { fileURLToPath } from "node:url";
import { dirname, join, resolve } from "node:path";
import fs from "node:fs";

const digest = "4e56ea428f16fcd583d0fb4d5c0610ae92306433ced459cce6d6e741fa30fa17";
const file = fileURLToPath(import.meta.url);
const fixture = "localcliworkspacetst";
const origin = "postgresql://postgres@127.0.0.1:56287/postgres?sslmode=disable";

function runBinary() {
  const { LAB_CLI: cli, LAB_AGENT: agent, HOME: home } = process.env;
  const args = process.argv.slice(2);
  const [db, command, target, flag, sql, policy, output, json] = args;
  const src = resolve(dirname(file), "../..");
  const change = sql === join(src, "operator", "cli-install.sql");
  assert.match(home, /\/cumulus-lab-[^/]+\/work$/);
  assert(["yes", "no"].includes(agent));
  assert.equal(args.length, 8);
  assert.equal(db, "db");
  assert.equal(command, "query");
  assert.equal(target, "--remote=" + fixture);
  assert.equal(flag, "--file");
  if (!change) assert.equal(sql, join(src, "setup", "check.sql"));
  assert.equal(policy, change ? "--yes" : "--read-only");
  assert.equal(output, "--output-format");
  assert.equal(json, "json");
  args[2] = "--remote=" + origin;
  args.push("--agent=" + agent);
  const result = spawnSync(cli, args, {
    cwd: home, env: process.env, encoding: "utf8", timeout: 18000,
  });
  assert.equal(result.status, 0);
  assert(result.stderr.includes("127.0.0.1:56287"));
  fs.appendFileSync(join(home, "steps"), change ? "write\n" : "read\n");
  process.stdout.write(result.stdout);
}

if (process.argv[1] && resolve(process.argv[1]) === file) {
  try {
    runBinary();
  } catch {
    // Don't print database errors, paths, local credentials or CLI output.
    process.exitCode = 1;
  }
}

export async function setupCLI(client, source, db) {
  const root = process.cwd();
  assert.match(root, /\/cumulus-lab-[^/]+$/);
  assert.equal(db.host, "127.0.0.1");
  assert.equal(db.port, 56287);
  assert.equal(
    (await client.query("show data_directory")).rows[0].data_directory,
    join(root, "work/postgres/pgdata"),
  );
  const cli = process.env.CUMULUS_TEST_CLI;
  assert(cli && cli.startsWith("/") && fs.lstatSync(cli).isFile());
  assert.equal(createHash("sha256").update(fs.readFileSync(cli)).digest("hex"), digest);
  const home = join(root, "work"), trace = join(home, "steps");
  const env = {
    HOME: home, TMPDIR: home, PATH: home + ":/usr/bin:/bin",
    DO_NOT_TRACK: "1", SUPABASE_TELEMETRY_DISABLED: "1", NO_COLOR: "1",
    CHECKPOINT_DISABLE: "1", CI: "1",
    LAB_CLI: cli, LAB_NODE: process.execPath, LAB_ROUTE: file,
  };
  const version = spawnSync(cli, ["--version"], {
    cwd: home, env, encoding: "utf8", timeout: 10000,
  });
  assert.equal(version.status, 0);
  assert.equal(version.stdout.trim(), "3.8.0");
  fs.writeFileSync(join(home, "supabase"),
    '#!/bin/sh\nexec "$LAB_NODE" "$LAB_ROUTE" "$@"\n',
    { flag: "wx", mode: 0o700 });
  fs.writeFileSync(trace, "", { flag: "wx", mode: 0o600 });

  const wizard = (agent, opts, allowed, expected) => {
    fs.writeFileSync(trace, "");
    const result = spawnSync(process.execPath, [
      join(source, "scripts", "setup.mjs"), "--ref", fixture, ...opts,
    ], {
      env: { ...env, PGPASSWORD: db.password, LAB_AGENT: agent },
      cwd: source, input: "", encoding: "utf8", timeout: 65000,
    });
    assert.equal(result.status, allowed ? 0 : 1);
    assert.deepEqual(fs.readFileSync(trace, "utf8").trim().split("\n"), expected);
    assert(![result.stdout, result.stderr].some((s) => s.includes(db.password)));
  };
  const clean = async () => {
    const result = await client.query(
      "select to_regnamespace('cumulus_private') is null and to_regclass('public.cumulus_workspaces') is null as fresh",
    );
    assert.equal(result.rows[0].fresh, true);
  };
  // Only these two synthetic Storage relations are needed by the hosted check.
  await client.query(
    "create schema storage;create table storage.buckets(id text);create table storage.objects(id text)",
  );
  await client.query("insert into storage.buckets values ('occupied')");
  wizard("yes", ["--apply"], false, ["read"]);
  await clean();
  await client.query("delete from storage.buckets where id='occupied'");
  wizard("no", ["--check"], false, ["read"]);
  wizard("no", [], true, ["read"]);
  await clean();
  wizard("yes", ["--apply", "--de"], true, ["read", "write", "read"]);
  wizard("no", ["--apply"], true, ["read"]);
  wizard("yes", ["--check"], true, ["read"]);
  console.log("PASS Supabase CLI 3.8.0 on loopback, both JSON formats and one atomic installation");
}
