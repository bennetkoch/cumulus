import pg from "pg";
import { review } from "../../operator/review.mjs";
import { managed as managedInstall } from "../../operator/render.mjs";
import { runWriter, tlsSettings } from "./database-tls.mjs";
import { capture, recover, unpack } from "../../operator/snapshot.mjs";
import { installOwner } from "./owner.mjs";
import { runPhone } from "./phone.mjs";
import fs from "node:fs";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { execFile, spawn, spawnSync } from "node:child_process";
import { promisify } from "node:util";
import { createServer } from "node:http";
import { createServer as tcpServer } from "node:net";
import { once } from "node:events";
import path from "node:path";
import os from "node:os";
import { fileURLToPath } from "node:url";
import assert from "node:assert/strict";
import { setTimeout as delay } from "node:timers/promises";
// Every invocation creates a private, temporary Postgres cluster with random
// credentials, Auth, a local SMTP sink and PostgREST. No linked projects.
const source = fileURLToPath(new URL("../../", import.meta.url));
// Exercise the same bilingual sign-in template that operators install.
// Keep only a minimal local fixture for the Swift and HTTP clients.
const template = fs.readFileSync(
  path.join(source, "supabase/templates/code.html"),
  "utf8",
);
assert.equal(template.split("{{ .Token }}").length, 2);
assert(!/https?:|href=|src=/i.test(template));
function receive(mail) {
  const decoded = mail.replace(/=\n/g, "").replace(
    /=([0-9a-f]{2})/ig,
    (_, hex) => String.fromCharCode(parseInt(hex, 16)),
  );
  const recipient = decoded.match(/^To:.*?(test-[0-9a-f-]{36}@example\.com)/im)
    ?.[1];
  const codes = [...decoded.matchAll(/>\s*(\d{6,10})\s*<\/p>/g)];
  if (
    !recipient || codes.length !== 1 ||
    !decoded.includes("Your sign-in code") ||
    !decoded.includes("Dein Anmeldecode") || decoded.includes("{{ .Token }}")
  ) {
    return false;
  }
  fs.writeFileSync(
    "private/testmail.txt",
    recipient + "\nCode " + codes[0][1] + "\n",
    { mode: 0o600 },
  );
  return true;
}
const mode = process.argv[2];
const sandbox = process.argv.includes("--sandbox");
const volume = process.argv.includes("--stream-volume");
if (volume) assert.deepEqual(process.argv.slice(2), ["self_hosted", "--stream-volume"]);
const capacity = process.argv.includes("--capacity");
if (capacity) {
  assert.deepEqual(process.argv.slice(2), mode === "managed"
    ? ["managed", "--sandbox", "--capacity"] : ["self_hosted", "--capacity"]);
}
const dedicated = sandbox || process.argv.includes("--dedicated");
const reconcile = process.argv.includes("--reconcile");
if (reconcile) {
  assert(mode === "managed" && sandbox && !process.argv.includes("--writer"));
}
const tls = reconcile || (mode === "managed" && process.argv.includes("--writer"));
const native = process.argv.includes("--native");
const swiftFolder = process.argv.includes("--swift-test") ? process.cwd() : undefined;
if (swiftFolder) {
  assert(process.platform === "linux" && mode === "self_hosted" && process.argv.length === 4);
}
const move = process.argv.find((x) => x.startsWith("--move="))?.slice(7);
const phone = move === "phone";
const moveFolder = process.argv.includes("--portable-move") ? process.cwd() : undefined;
const through = process.argv.includes("--through-gateway");
if (through) assert(move === "cloud" && mode === "managed" && sandbox);
if (moveFolder) {
  assert(process.platform === "linux" && !phone && !swiftFolder && !native && !tls);
  assert(["origin", "cloud", "return"].includes(move) && through === (move === "cloud"));
  assert(path.basename(moveFolder) === "app" && /^cumulus-swift-/.test(path.basename(path.dirname(moveFolder))));
}
let ingress;
const closeOnPhone = process.argv.includes("--close-on-phone");
if (closeOnPhone) assert(phone && mode === "self_hosted" && !sandbox);
const cli = process.argv.includes("--setup-cli");
if (cli) assert(mode === "self_hosted" && process.argv.length === 4);
const restore = process.argv.includes("--rehearse-restore");
if (restore) {
  assert(!native && !tls && !move);
  assert(mode === "self_hosted" || (mode === "managed" && sandbox));
}
let phoneHandler;
if (move !== undefined) {
  assert((moveFolder || process.platform === "darwin") && !native && !tls);
  assert(["origin", "cloud", "return", "phone"].includes(move));
  assert(
    move === "cloud" ? mode === "managed" && sandbox : mode === "self_hosted",
  );
}
assert(!native || (mode === "self_hosted" && process.platform === "darwin"));
assert(["self_hosted", "managed"].includes(mode));
assert(!dedicated || (mode === "managed" && (!tls || reconcile)));
const root = fs.realpathSync(
  fs.mkdtempSync(path.join(os.tmpdir(), "cumulus-lab-")),
);
process.chdir(root);
process.umask(0o077);
for (const sub of ["work/postgres", "logs", "private"]) {
  fs.mkdirSync(sub, { recursive: true });
}
const find = (name) => {
  const value =
    spawnSync("/usr/bin/which", [name], { encoding: "utf8" }).stdout.trim()
      .split("\n")[0];
  if (!path.isAbsolute(value)) {
    throw Error("Install " + name + " first. See docs/testing.md");
  }
  return value;
};
const tools = Object.fromEntries(
  ["initdb", "postgres", "postgrest", "gotrue"].map((n) => [n, find(n)]),
);
const dirs = path.dirname(tools.postgrest) + ":" +
  path.resolve(path.dirname(tools.postgres), "../lib") + ":/usr/lib";
const secretFile = root + "/private/lab.json",
  body = (p) => fs.readFileSync(p, "utf8").trim();
const rnd = () => randomBytes(36).toString("hex");
fs.writeFileSync("private/localpg", rnd(), { mode: 0o600, flag: "wx" });
const cluster = spawnSync(tools.initdb, [
  "--locale=C",
  "-E",
  "UTF8",
  "--no-sync",
  "--auth=scram-sha-256",
  "--username=postgres",
  "--pwfile=private/localpg",
  "-D",
  root + "/work/postgres/pgdata",
], { env: { PATH: process.env.PATH, HOME: root + "/work" }, stdio: "ignore" });
if (cluster.status !== 0) throw Error("Could not initialise isolated Postgres");
if (!fs.existsSync(secretFile)) {
  fs.writeFileSync(
    secretFile,
    JSON.stringify({
      app: rnd(),
      auth: rnd(),
      jwt: rnd(),
      publishable: "sb_publishable_" + rnd(),
      rest: rnd(),
    }),
    { mode: 0o600, flag: "wx" },
  );
}
const lab = JSON.parse(body(secretFile));
export const db = {
  host: "127.0.0.1",
  port: 56287,
  database: "postgres",
  user: "postgres",
  password: body("private/localpg"),
};
export const client = async () => {
  const c = new pg.Client(db);
  await c.connect();
  return c;
};
const workers = new Map(), stopping = new WeakSet();
const spawnLab = (name, cmd, args = [], settings = {}) => {
  const fd = fs.openSync("logs/" + name + ".log", "a", 0o600);
  const task = spawn(cmd, args, {
    cwd: root,
    env: {
      LANG: "en_US.UTF-8",
      PATH: process.env.PATH,
      HOME: root + "/work",
      ...settings,
    },
    stdio: ["ignore", fd, fd],
  });
  fs.closeSync(fd);
  if (restore) workers.set(name, { child: task, cmd, args, settings });
  kids.push(task);
  task.once("exit", (code) => {
    if (!shutting && !stopping.has(task)) {
      console.log(name, "stopped", code);
      void finish(2);
    }
  });
  return task;
};
const kids = [], servers = [];
let shutting = false;
async function finish(ret = 0) {
  if (shutting) return;
  shutting = true;
  for (const server of servers) server.close();
  for (const proc of [...kids].reverse()) {
    if (proc.exitCode === null && !proc.killed) {
      proc.kill("SIGTERM");
      await Promise.race([once(proc, "exit"), delay(2500)]);
    }
  }
  process.chdir(source);
  if (
    kids.every((p) => p.exitCode !== null || p.signalCode !== null) &&
    path.basename(root).startsWith("cumulus-lab-")
  ) {
    fs.rmSync(root, { recursive: true, force: true });
  }
  process.exit(ret);
}
async function retry(action) {
  let last;
  for (let i = 0; i < 100; i++) {
    try {
      return await action();
    } catch (e) {
      last = e;
      await delay(180);
    }
  }
  throw last;
}
async function listen(server, port) {
  servers.push(server);
  server.listen(port, "127.0.0.1");
  await once(server, "listening");
}
async function run() {
  process.on("SIGTERM", () => void finish(143));
  process.on("SIGINT", () => void finish(130));
  spawnLab("postgres", tools.postgres, [
    "-D",
    root + "/work/postgres/pgdata",
    "-k",
    "",
    "-h",
    tls ? "127.0.0.1,::1" : "127.0.0.1",
    "-p",
    String(db.port),
    "-c",
    "log_min_error_statement=panic",
    "-c",
    "log_statement=none",
    "-c",
    "shared_buffers=32MB",
    ...(tls ? tlsSettings(root) : []),
  ]);
  const c = await retry(client);
  // A used port must never turn a local test into a schema change on
  // another instance, even when that instance trusts loopback logins.
  assert.equal(
    (await c.query("show data_directory")).rows[0].data_directory,
    root + "/work/postgres/pgdata",
  );
  if (
    (await c.query("select 1 from pg_roles where rolname='authenticator'"))
      .rowCount === 0
  ) {
    await c.query(
      "begin;create role anon nologin; create role authenticated nologin;create role service_role nologin bypassrls;create role supabase_auth_admin noinherit login password '" +
        lab.auth + "';create role authenticator noinherit login password '" +
        lab.rest +
        '\';grant anon,authenticated,service_role to authenticator;create schema auth authorization supabase_auth_admin; grant usage on schema auth to authenticated,anon,service_role; create schema extensions; create extension pgcrypto with schema extensions;create extension if not exists "uuid-ossp" with schema extensions; grant usage on schema extensions to anon,authenticated,service_role,supabase_auth_admin; alter role supabase_auth_admin set search_path=auth,public,extensions; revoke create on schema public from public; commit',
    );
  }
  console.log("PostgreSQL ready");
  await listen(
    tcpServer((socket) => {
      let mail = "", buffer = "", inside = false;
      socket.setEncoding("utf8");
      socket.on("error", () => {});
      socket.write("220 localhost Cumulus test\r\n");
      socket.on("data", (part) => {
        buffer += part;
        while (buffer.includes("\r\n")) {
          const eol = buffer.indexOf("\r\n"), s = buffer.slice(0, eol);
          buffer = buffer.slice(eol + 2);
          if (inside) {
            if (s === ".") {
              inside = false;
              const delivered = mail.length < 48000 && receive(mail);
              mail = "";
              socket.write(
                delivered
                  ? "250 Delivered locally\r\n"
                  : "550 Template check failed\r\n",
              );
            } else mail += s + "\n";
          } else if (/^DATA/i.test(s)) {
            inside = true;
            socket.write("354 Finish with dot\r\n");
          } else if (/^QUIT/i.test(s)) {
            socket.end("221 Bye\r\n");
          } else if (/^EHLO/i.test(s)) {
            socket.write("250-localhost\r\n250 8BITMIME\r\n");
          } else socket.write("250 OK\r\n");
        }
      });
    }),
    56289,
  );
  const self = "http://127.0.0.1:56286",
    url = "postgres://supabase_auth_admin:" + lab.auth + "@127.0.0.1:" +
      db.port + "/postgres?sslmode=disable";
  const env = {
    GOTRUE_API_HOST: "127.0.0.1",
    GOTRUE_API_PORT: "56288",
    PORT: "56288",
    API_EXTERNAL_URL: self + "/auth/v1",
    GOTRUE_SITE_URL: self,
    GOTRUE_EXTERNAL_EMAIL_ENABLED: "true",
    GOTRUE_DISABLE_SIGNUP: "false",
    GOTRUE_DB_DRIVER: "postgres",
    GOTRUE_DB_DATABASE_URL: url,
    DATABASE_URL: url,
    GOTRUE_DB_NAMESPACE: "auth",
    GOTRUE_DB_AUTOMIGRATE: "true",
    GOTRUE_JWT_SECRET: lab.jwt,
    GOTRUE_JWT_EXP: "3600",
    GOTRUE_JWT_AUD: "authenticated",
    GOTRUE_JWT_DEFAULT_GROUP_NAME: "authenticated",
    GOTRUE_JWT_ADMIN_ROLES: "service_role",
    GOTRUE_MAILER_AUTOCONFIRM: "false",
    GOTRUE_MAILER_OTP_LENGTH: "8",
    GOTRUE_SMTP_HOST: "127.0.0.1",
    GOTRUE_SMTP_PORT: "56289",
    GOTRUE_SMTP_ADMIN_EMAIL: "test@example.invalid",
    GOTRUE_SMTP_SENDER_NAME: "Cumulus Lab",
    GOTRUE_SMTP_MAX_FREQUENCY: "1s",
    GOTRUE_MAILER_TEMPLATES_MAGIC_LINK: self + "/mail.html",
    GOTRUE_MAILER_TEMPLATES_CONFIRMATION: self + "/mail.html",
    GOTRUE_RATE_LIMIT_EMAIL_SENT: "250",
    GOTRUE_RATE_LIMIT_VERIFY: "500",
    GOTRUE_RATE_LIMIT_OTP: "500",
    GOTRUE_LOG_LEVEL: "error",
  };
  const proxy = createServer(async (req, res) => {
    try {
      if (phoneHandler && req.url.startsWith("/_phone/")) {
        return phoneHandler(req, res);
      }
      if (req.url === "/mail.html") {
        res.writeHead(200, { "Content-Type": "text/html" });
        return res.end(template);
      }
      const a = req.url.startsWith("/auth/v1/"),
        r = req.url.startsWith("/rest/v1/");
      // Only a separate, temporary client key enters this test route.
      // The gateway's own request comes back here with the upstream key.
      const gate = ingress && req.headers.apikey === ingress.clientKey ? ingress : null;
      if ((!a && !r) || (!gate && req.headers.apikey !== lab.publishable)) {
        res.writeHead(403);
        return res.end("{}");
      }
      const h = {};
      for (
        const k of [
          "authorization",
          "content-type",
          "accept",
          "prefer",
          "cache-control",
          "range",
          "x-pf-token",
          "accept-profile",
          "content-profile",
        ]
      ) if (req.headers[k]) h[k] = req.headers[k];
      const parts = [];
      let count = 0;
      for await (const bytes of req) {
        count += bytes.byteLength;
        if (count > 9000000) throw Error("Size");
        parts.push(bytes);
      }
      if (gate) h.apikey = gate.clientKey;
      const port = gate ? gate.port : a ? 56288 : 56290;
      const url = new URL(
        "http://127.0.0.1:" + port + (gate ? req.url : req.url.slice(8)),
      );
      if (url.host !== "127.0.0.1:" + port) {
        throw Error("origin");
      }
      const reply = await fetch(url, {
        method: req.method,
        redirect: "manual",
        headers: h,
        body: parts.length ? Buffer.concat(parts) : undefined,
      });
      res.writeHead(reply.status, {
        "Content-Type": reply.headers.get("content-type") || "application/json",
        "Cache-Control": "no-store",
      });
      res.end(Buffer.from(await reply.arrayBuffer()));
    } catch {
      res.writeHead(502);
      res.end('{"error":"Local fixture not ready"}');
    }
  });
  await listen(proxy, 56286);
  spawnLab("gotrue", tools.gotrue, [], env);
  await retry(async () => {
    if (!(await fetch("http://127.0.0.1:56288/health")).ok) throw Error("Auth");
  });
  console.log("Supabase Auth ready");
  await c.query(
    "create or replace function auth.jwt() returns jsonb language sql stable as $$select coalesce(nullif(current_setting('request.jwt.claims',true),''),'{}')::jsonb$$; create or replace function auth.uid() returns uuid language sql stable as $$select nullif(auth.jwt()->>'sub','')::uuid$$;grant usage on schema auth to authenticated,anon,service_role;grant execute on function auth.jwt(),auth.uid() to authenticated,anon,service_role",
  );
  assert.equal(
    (await c.query("show data_directory")).rows[0].data_directory,
    root + "/work/postgres/pgdata",
  );
  if (mode === "managed") await c.query("set cumulus.install_mode='managed'");
  const migration = fs.readFileSync(
    path.join(
      source,
      "supabase/migrations/20261229144602_cumulus_encrypted_workspaces.sql",
    ),
    "utf8",
  );
  const inspect = fs.readFileSync(
    path.join(source, "operator/verify.sql"),
    "utf8",
  );
  const checkOwner = mode === "managed" && !dedicated
    ? await installOwner(c, migration, inspect)
    : null;
  if (checkOwner) {
    await c.query("begin;grant select on public.pf_snapshot to authenticated");
    await assert.rejects(
      c.query(managedInstall({ reviewedOwner: true, transaction: false })),
      /Unexpected public application tables/,
    );
    await c.query("rollback");
    await c.query(managedInstall({ reviewedOwner: true }));
  } else if (dedicated) {
    await c.query(managedInstall({ sandbox }));
    assert.equal(
      (await c.query(
        "select store_environment from cumulus_private.installation",
      )).rows[0].store_environment,
      sandbox ? "Sandbox" : "Production",
    );
  } else if (cli) {
    const { setupCLI } = await import("./cli.mjs");
    await setupCLI(c, source, db);
  } else {
    await setupLab("--apply");
  }
  assert.equal(
    (await c.query(inspect)).rows[0].cumulus_check,
    mode === "managed" ? "CUMULUS_MANAGED" : "CUMULUS_READY_V1",
  );
  // A structurally valid owner-compatibility installation is never a
  // dedicated host. Check the same report used by an operator before signup.
  await c.query("begin read only; set local search_path=pg_catalog,pg_temp");
  try {
    const { rows } = await c.query(review(mode));
    assert.equal(rows.length, 1);
    if (checkOwner) {
      assert.equal(rows[0].decision, "HOLD");
      assert(rows[0].findings.includes("owner_service"));
    } else {
      assert.deepEqual(rows[0], { decision: "CATALOG_MATCH", findings: [] });
    }
    console.log("Catalog gate:", checkOwner ? "owner fixture held" : "dedicated fixture matched");
  } finally {
    await c.query("rollback");
  }
  await dedicatedLab(Boolean(checkOwner));
  await c.end();
  spawnLab("postgrest", tools.postgrest, [], {
    DYLD_LIBRARY_PATH: dirs,
    PGRST_DB_URI: "postgres://authenticator:" + lab.rest + "@127.0.0.1:" +
      db.port + "/postgres?sslmode=disable",
    PGRST_DB_SCHEMAS: "public",
    PGRST_DB_ANON_ROLE: "anon",
    PGRST_JWT_SECRET: lab.jwt,
    PGRST_SERVER_HOST: "127.0.0.1",
    PGRST_SERVER_PORT: "56290",
    PGRST_LOG_LEVEL: "error",
    PGRST_DB_POOL: "5",
  });
  await retry(async () => {
    if (!(await fetch("http://127.0.0.1:56290/")).ok) throw Error("REST");
  });
  console.log("Cumulus integration host available only on loopback");
  if (mode === "self_hosted") {
    await setupLab("--check");
    await setupLab("--apply"); // Existing installations are idempotent.
    console.log("PASS guided install, public status and repeat install");
  }
  await runChecks(checkOwner, inspect);
  if (native && !process.exitCode) await nativeChecks();
  if (swiftFolder && !process.exitCode) {
    const { testSwift } = await import("../portable/services.mjs");
    await testSwift(swiftFolder, origin, lab.publishable, path.join(root, "private/testmail.txt"));
  }
  await finish(process.exitCode || 0);
}
// Launch the same public installer that a self-hosting user runs. Never
// inherit a linked project, remote credentials or the shell's PG settings.
function labEnvironment() {
  assert.equal(db.host, "127.0.0.1");
  assert.equal(db.port, 56287);
  return {
    HOME: root + "/work",
    PATH: process.env.PATH,
    PGHOST: db.host,
    PGPORT: String(db.port),
    PGDATABASE: db.database,
    PGUSER: db.user,
    PGPASSWORD: db.password,
  };
}

async function dedicatedLab(owner) {
  const result = spawnSync(process.execPath, [
    path.join(source, "operator/check-host.mjs"), "--pg",
    mode === "managed" ? "--managed" : "--self-hosted",
  ], {
    env: labEnvironment(), cwd: source, timeout: 50000, encoding: "utf8",
  });
  assert.equal(result.status, owner ? 3 : 0);
  assert.equal(result.stderr, "");
  const report = JSON.parse(result.stdout);
  if (owner) {
    assert.equal(report.decision, "HOLD");
    assert(report.findings.includes("owner_service"));
  } else {
    assert.deepEqual(report, { decision: "CATALOG_MATCH", findings: [] });
  }
  console.log("Read-only operator CLI:", report.decision);
}

async function setupLab(option) {
  const env = labEnvironment();
  if (option === "--check") {
    env.CUMULUS_PUBLIC_URL = origin;
    env.CUMULUS_PUBLISHABLE_KEY = lab.publishable;
  }
  const { stdout } = await promisify(execFile)(
    process.execPath,
    [path.join(source, "scripts/setup.mjs"), "--pg", option],
    { env, cwd: source, timeout: 60000 },
  );
  assert.match(stdout, /Schema and access rules verified/);
  if (option === "--check") assert.match(stdout, /public status endpoint/);
}

// Keep the event loop running while the actual Swift clients exchange codes
// via our temporary SMTP sink, write data, reconnect and resolve conflicts.
async function nativeChecks() {
  const { stdout } = await promisify(execFile)(
    "/usr/bin/xcrun",
    ["swift", "test", "-j", "2", "--filter", "Cumulus(Device|Transfer)Tests"],
    {
      cwd: path.join(source, "app"),
      env: {
        HOME: process.env.HOME,
        PATH: process.env.PATH,
        TMPDIR: root + "/work/",
        CUMULUS_LAB_ORIGIN: origin,
        CUMULUS_LAB_PUBLIC: lab.publishable,
        CUMULUS_LAB_MAIL: path.join(root, "private/testmail.txt"),
        CUMULUS_INTEROP: "1",
      },
      timeout: 480000,
      maxBuffer: 4 * 1024 ** 2,
    },
  );
  for (const name of [
    "testEndToEndTwoClientsAndDivergence",
    "testTwoDeviceLoopback",
    "testServerRescueAuthenticatesOriginalContext",
  ]) {
    assert(stdout.split("\n").some((line) =>
      line.includes(name) && line.includes("passed")
    ));
  }
  console.log("PASS two Swift clients, session lifecycle and backup interop");
}

export const origin = "http://127.0.0.1:56286";
export async function request(
  p,
  { token = "", method = "GET", json, prefer, ownerHeader, profile } = {},
) {
  let h = {
    apikey: lab.publishable,
    "content-type": "application/json",
    ...(token ? { Authorization: "Bearer " + token } : {}),
    ...(prefer ? { prefer } : {}),
    ...(ownerHeader ? { "x-pf-token": ownerHeader } : {}),
    ...(profile ? { "accept-profile": profile } : {}),
  };
  let r = await fetch(origin + p, {
    method,
    redirect: "error",
    headers: h,
    body: json ? JSON.stringify(json) : undefined,
  });
  const text = await r.text();
  let body;
  try {
    body = JSON.parse(text);
  } catch {}
  return { status: r.status, body, bytes: Buffer.byteLength(text, "utf8") };
}
export async function login(email = "test-" + randomUUID() + "@example.com") {
  const mail = "private/testmail.txt",
    old = fs.existsSync(mail) ? fs.statSync(mail).mtimeMs : 0;
  const res = await request("/auth/v1/otp", {
    method: "POST",
    json: { email, create_user: true },
  });
  if (res.status !== 200) {
    throw Error(
      "Local OTP: " + res.status + " " + (res.body?.error_code ?? ""),
    );
  }
  for (
    let i = 0;
    i < 50 && (!fs.existsSync(mail) || fs.statSync(mail).mtimeMs === old);
    i++
  ) await delay(50);
  if (!fs.existsSync(mail) || fs.statSync(mail).mtimeMs === old) {
    throw Error("No fixture e-mail");
  }
  const text = fs.readFileSync(mail, "utf8");
  let token = text.match(/Code\s+(\d{6,10})/)?.[1];
  if (!token) throw Error("Mail template did not include expected OTP");
  const v = await request("/auth/v1/verify", {
    method: "POST",
    json: { email, token, type: "email" },
  });
  if (v.status !== 200) {
    throw Error(
      "Local verification: " + v.status + " " + (v.body?.error_code ?? ""),
    );
  }
  assert(
    v.body.user.email === email && v.body.user.email_confirmed_at &&
      v.body.access_token,
  );
  return {
    id: v.body.user.id,
    email,
    token: v.body.access_token,
    refresh: v.body.refresh_token,
  };
}

// A child of move.mjs. Only the private laboratory can drive this fixture.
// No control route is added to the gateway, the public API or either app.
async function verifyMove({ exec, event, rpc, ack, read, ok, row, first, noRows, denied }) {
  assert.equal(
    (await exec("show data_directory")).rows[0].data_directory,
    root + "/work/postgres/pgdata",
  );
  assert.equal(origin, "http://127.0.0.1:56286");
  const cloud = move === "cloud";
  assert.equal(sandbox, cloud);
  if (!phone && move !== "origin") {
    const payload = fs.readFileSync(0);
    assert(payload.length > 0 && payload.length < 64000);
    const { data, key } = JSON.parse(payload.toString());
    assert.equal(typeof key, "string");
    assert(key.length === 48 && key.startsWith("CMK1-"));
    fs.writeFileSync("private/input.cmbackup", Buffer.from(data, "base64"), {
      flag: "wx",
      mode: 0o600,
    });
    fs.writeFileSync("private/input.key", key, { flag: "wx", mode: 0o600 });
  }
  const account = await login();
  const membership = (await ack(account)).body;
  ok(
    membership.registered && membership.write === !cloud,
    "initial membership",
  );
  async function exercise(phase) {
    if (!through) return runDevice(phase);
    const { throughGateway } = await import("./move-gateway.mjs");
    await throughGateway(phase, lab.publishable, async (gate) => {
      assert(!ingress);
      ingress = gate;
      try { await runDevice(phase); } finally { ingress = undefined; }
    });
  }
  async function runDevice(phase) {
    const publishable = ingress?.clientKey ?? lab.publishable;
    if (moveFolder) {
      const { testMove } = await import("../portable/services.mjs");
      return testMove(moveFolder, origin, publishable,
        path.join(root, "private/testmail.txt"), account.email, phase);
    }
    const target = "CumulusMoveTests.testPortableWorkspace";
    const args = ["swift", "test", "-j", "2", "--filter", target];
    if (phase !== "origin" && phase !== "desktop") args.push("--skip-build");
    const options = {
      cwd: path.join(source, "app"),
      env: {
        HOME: process.env.HOME,
        PATH: process.env.PATH,
        TMPDIR: root + "/work/",
        CUMULUS_LAB_ORIGIN: origin,
        CUMULUS_LAB_PUBLIC: publishable,
        CUMULUS_LAB_MAIL: path.join(root, "private/testmail.txt"),
        CUMULUS_MOVE_PHASE: phase,
        CUMULUS_MOVE_ADDRESS: account.email,
      },
      maxBuffer: 8 * 1024 ** 2,
      timeout: 900000,
    };
    try {
      const { stdout } = await promisify(execFile)(
        "/usr/bin/xcrun",
        args,
        options,
      );
      assert(
        stdout.split("\n").some((line) =>
          line.includes("testPortableWorkspace") && line.includes("passed")
        ),
      );
    } catch (e) {
      // Report only source locations, never test data, codes or session values.
      const locations = (String(e.stdout) + String(e.stderr)).match(
        /[\w-]+\.swift:\d+/g,
      );
      console.error(
        "Swift transfer failed",
        phase,
        locations?.slice(-5) ?? e.code,
      );
      throw new Error("Swift transfer stopped");
    }
    console.log("PASS native device phase", phase);
  }
  if (phone) {
    await exercise("desktop");
    // Keep an unrelated owner signed in during the UI erasure flow.
    const peer = closeOnPhone ? await login() : null;
    const sample = first();
    if (peer) {
      ok(peer.id !== account.id && (await ack(peer)).body.write, "separate owner");
      const stored = await row(peer.token, "POST", "", sample);
      ok(stored.status === 201 && stored.body[0].owner_id === peer.id, "peer seeded");
    }
    await runPhone({
      source, publishable: lab.publishable, email: account.email, closeOnPhone,
      install: (handler) => { phoneHandler = handler; },
    });
    if (peer) {
      ok(noRows(await row(account.token)), "former session cannot read");
      ok(denied(await ack(account)), "former session cannot enroll");
      const revoked = await request("/auth/v1/token?grant_type=refresh_token", {
        method: "POST", json: { refresh_token: account.refresh },
      });
      ok([400, 401, 403].includes(revoked.status), "former session cannot refresh");
      const rows = await read(peer);
      ok(rows.length === 1 && rows[0].owner_id === peer.id &&
        rows[0].sealed === sample.sealed && rows[0].edit_id === sample.edit_id &&
        rows[0].workspace_id === sample.workspace_id, "peer intact");
      const current = await login(peer.email);
      ok(current.id === peer.id, "peer can sign in");
      const closed = await rpc("close_account", current.token, { confirmation: peer.id });
      ok(closed.status === 200 && closed.body.deleted, "tear down test peer");
      console.log("PASS old session blocked and unrelated workspace intact");
    } else {
      await exercise("receive");
    }
  } else if (cloud) {
    await exercise("free");
    ok((await read(account)).length === 0, "no upload before subscription");
    // This fixture stands in for the authorized billing writer AFTER receipt
    // verification. It can never mint a signed Apple receipt.
    const simulated = {
      account_token: membership.store_token,
      receipt_hash: randomBytes(32).toString("hex"),
      ends_at: new Date(Date.now() + 3600000).toISOString(),
      event_at: new Date().toISOString(),
      is_revoked: false,
      store_environment: "Sandbox",
      period_at: new Date(Date.now() - 30000).toISOString(),
    };
    ok(await event(simulated), "activate the isolated sandbox fixture");
    ok(
      (await rpc("status", account.token)).body.write,
      "authorized after grant",
    );
    await exercise("active");
    const rows = (await exec(
      "select revision, sealed from public.cumulus_workspaces where owner_id=$1",
      [account.id],
    )).rows;
    ok(
      rows.length === 1 && Number(rows[0].revision) === 1 &&
        rows[0].sealed.startsWith("CM1.") &&
        !rows[0].sealed.includes("Fictional shop"),
      "sealed workspace read on the second device",
    );
    ok(
      await event({
        ...simulated,
        is_revoked: true,
        event_at: new Date().toISOString(),
      }),
      "revoke test grant",
    );
    await exercise("revoked");
  } else {
    await exercise(move);
  }
  for (
    const [table, column] of [
      ["auth.users", "id"],
      ["auth.sessions", "user_id"],
      ["auth.refresh_tokens", "user_id"],
      ["public.cumulus_workspaces", "owner_id"],
      ["cumulus_private.members", "owner_id"],
    ]
  ) {
    ok(
      (await exec("select 1 from " + table + " where " + column + "::text=$1", [
        account.id,
      ])).rowCount === 0,
      "removed " + table,
    );
  }
  if (closeOnPhone) console.log("PASS no residual account, sessions, refresh tokens, membership or workspace");
  if (cloud) {
    ok(
      (await exec(
        "select 1 from cumulus_private.entitlements where store_token=$1",
        [membership.store_token],
      )).rowCount === 0,
      "removed subscription binding",
    );
  }
  if (!phone && move !== "return") {
    const data = fs.readFileSync("private/output.cmbackup").toString("base64");
    const key = fs.readFileSync("private/output.key", "utf8");
    fs.writeFileSync(3, JSON.stringify({ data, key }));
  }
}

async function runChecks(checkOwner, inspect) {
  const c = await client(), managed = mode === "managed";
  let connected = true;
  const exec = (sql, params) => c.query(sql, params);
  const api = "/rest/v1/", table = api + "cumulus_workspaces";
  let count = 0;
  function ok(x, why) {
    if (!x) throw Error("Failed " + why);
    count++;
  }
  const rpc = (method, token, json = {}) =>
    request(api + "rpc/cumulus_" + method, { method: "POST", token, json });
  const row = (token, method = "GET", where = "", json) =>
    request(table + where, {
      token,
      method,
      json,
      prefer: "return=representation",
    });
  const fake = () => "CM1." + randomBytes(105).toString("base64");
  const first = () => ({
    workspace_id: randomUUID(),
    edit_id: randomUUID(),
    sealed: fake(),
  });
  const change = (rev) => ({
    revision: rev,
    edit_id: randomUUID(),
    sealed: fake(),
  });
  const denied = (r) => [400, 401, 403, 404].includes(r.status);
  const noRows = (r) => denied(r) || (r.status === 200 && r.body.length === 0);
  const read = async (a) => (await row(a.token)).body;
  async function runGateway(phase, a, b) {
    const child = spawn("deno", [
      "run",
      "--config=./deno.json",
      "--frozen",
      "--cached-only",
      "--allow-env=USER,USERNAME,NODE_PG_FORCE_NATIVE",
      "--allow-net=127.0.0.1",
      "../../tests/integration/gateway.ts",
    ], {
      timeout: 24000,
      cwd: path.join(source, "supabase/functions"),
      env: {
        HOME: process.env.HOME,
        PATH: process.env.PATH,
        ...process.env.DENO_DIR ? { DENO_DIR: process.env.DENO_DIR } : {},
      },
      stdio: ["pipe", "pipe", "pipe"],
    });
    const done = once(child, "close");
    let output = "";
    child.stdout.on("data", (bytes) => {
      output += bytes.toString();
    });
    child.stderr.resume();
    child.stdin.end(
      JSON.stringify({
        phase,
        publicKey: lab.publishable,
        people: [a, b].map(({ id, token }) => ({ id, token })),
      }),
    );
    ok(
      (await done)[0] === 0 &&
        output.trim() === "Managed gateway isolation verified",
      "real Deno gateway " + phase,
    );
  }
  const ack = async (a) => rpc("enroll", a.token);
  try {
    const dir = (await exec("show data_directory")).rows[0].data_directory;
    assert.equal(dir, process.cwd() + "/work/postgres/pgdata");
    await delay(660);
    const info = await rpc("status");
    ok(
      info.status === 200 &&
        info.body.mode === (managed ? "managed" : "self_hosted") &&
        !info.body.store_token,
      "public status",
    );
    ok(denied(await row()), "no anon read");
    ok(denied(await rpc("enroll")), "no anon registration");
    const a = await login(), b = await login();
    ok(a.id !== b.id, "identities");
    if (checkOwner) await checkOwner(c, request, ok, [a, b]);
    ok(denied(await row(a.token, "POST", "", first())), "enrollment required");
    if (managed) {
      ok(info.body.new_accounts === false, "managed enrollment starts closed");
      ok(
        denied(await ack(a)),
        "disabled enrollment is enforced at the database",
      );
      await exec(
        "update cumulus_private.installation set accepting_members=true",
      );
    }
    const ra = await ack(a);
    if (tls) {
      // The database allows registration here. The paused gateway must
      // still recognize A without creating a membership for B.
      await runGateway("paused", a, b);
      const waiting = await rpc("status", b.token);
      ok(
        waiting.status === 200 && waiting.body.registered === false &&
          waiting.body.store_token === null && waiting.body.new_accounts === true,
        "gateway pause kept the pending identity outside the membership table",
      );
    }
    const rb = await ack(b);
    if (managed) {
      await exec(
        "update cumulus_private.installation set accepting_members=false",
      );
      ok(
        (await ack(a)).body.registered,
        "existing accounts still work after a registration pause",
      );
      await exec(
        "update cumulus_private.installation set accepting_members=true",
      );
    }
    ok(ra.body.registered && rb.body.registered, "two verified users");
    ok(
      (await ack(a)).body.store_token === ra.body.store_token,
      "idempotent enroll",
    );
    ok(
      ra.body.write === !managed && rb.body.write === !managed,
      "provisioning state",
    );
    const bill = {
      account_token: ra.body.store_token ?? randomUUID(),
      receipt_hash: createHash("sha256").update(
        reconcile ? "com.bennetkoch.cumulus/Sandbox/9031000" : randomBytes(16),
      ).digest("hex"),
      ends_at: new Date(Date.now() + 3600000).toISOString(),
      event_at: new Date().toISOString(),
      is_revoked: false,
      store_environment: sandbox ? "Sandbox" : "Production",
      period_at: new Date(Date.now() - 60000).toISOString(),
    };
    const event = async (values) => {
      await exec(
        managed ? "begin;set local role cumulus_receipt_writer" : "begin",
      );
      try {
        return (await exec(
          "select cumulus_private.record_purchase($1,$2,$3,$4,$5,$6,$7) as ok",
          Object.values(values),
        )).rows[0].ok;
      } finally {
        await exec("commit");
      }
    };
    ok(
      denied(await rpc("record_purchase", a.token, bill)),
      "no client billing",
    );
    ok(
      denied(await rpc("record_purchase", null, bill)),
      "no anonymous billing",
    );
    if (managed) {
      ok(
        ra.body.store_token && ra.body.store_token !== rb.body.store_token,
        "independent tokens",
      );
      ok(
        denied(await row(a.token, "POST", "", first())),
        "no paid writes without receipt",
      );
      ok(
        !await event({
          ...bill,
          receipt_hash: "e".repeat(64),
          store_environment: sandbox ? "Production" : "Sandbox",
        }),
        "reject mismatched App Store environment",
      );
      ok(
        !(await rpc("status", a.token)).body.write,
        "no cross-environment grant",
      );
      if (tls) {
        await runWriter(c, source, bill, reconcile);
        if (reconcile) {
          ok(
            !(await rpc("status", b.token)).body.write,
            "recovered renewal never grants the other account access",
          );
        }
        ok(
          (await rpc("status", a.token)).body.write,
          "TLS writer accepted through dedicated role",
        );
      }
      ok(await event(bill), "receipt verified upstream");
      ok(
        !await event({
          ...bill,
          period_at: new Date(Date.parse(bill.period_at) - 30 * 86400_000).toISOString(),
          event_at: new Date(Date.parse(bill.event_at) + 1000).toISOString(),
          is_revoked: true,
        }),
        "prior billing period cannot cancel a newer period",
      );
      ok((await rpc("status", a.token)).body.write, "current renewal retained");
      const priv = (await exec(
        "select has_function_privilege('service_role','cumulus_private.record_purchase(uuid,text,timestamptz,timestamptz,boolean,text,timestamptz)','execute') as elevated, coalesce(has_schema_privilege('cumulus_receipt_writer',to_regnamespace('vault'),'usage'),false) as vault,coalesce(has_schema_privilege('cumulus_receipt_writer',to_regnamespace('pf_internal'),'usage'),false) as owner,has_table_privilege('cumulus_receipt_writer','public.cumulus_workspaces','select,insert,update,delete') as customer",
      )).rows[0];
      ok(
        Object.values(priv).every((v) => v === false),
        "dedicated writer isolation",
      );
      ok(
        !await event({ ...bill, account_token: rb.body.store_token }),
        "receipt bound to A",
      );
      ok(!(await rpc("status", b.token)).body.write, "no cross-grant");
      ok(
        await event({
          ...bill,
          account_token: rb.body.store_token,
          receipt_hash: randomBytes(32).toString("hex"),
        }),
        "B entitlement",
      );
    } else ok(!await event(bill), "no billing on self-host");
    if (capacity) {
      const { measureSizes } = await import("./capacity.mjs");
      await measureSizes(c, managed, lab.publishable, a, b);
      ok(!(await read(a)).length && !(await read(b)).length, "size fixtures cleared");
    }
    // Only the ordinary self-hosted run needs a one-MiB opaque payload.
    // The Swift lab separately exercises genuine encryption and decryption.
    const measure = mode === "self_hosted" && process.argv.length === 3;
    const ar = first(), br = first();
    ok(
      denied(await row(a.token, "POST", "", { ...ar, owner_id: b.id })),
      "no forged owner",
    );
    ok(
      denied(await row(a.token, "POST", "", { ...ar, revision: 3 })),
      "no custom revision",
    );
    ok(
      denied(await row(a.token, "POST", "", { ...ar, sealed: "cleartext" })),
      "bad envelope",
    );
    if (measure) ar.sealed = "CM1." + randomBytes(768 * 1024).toString("base64");
    const ins = await row(a.token, "POST", "", ar),
      insB = await row(b.token, "POST", "", br);
    ok(
      ins.status === 201 && ins.body[0].owner_id === a.id &&
        ins.body[0].revision === 1,
      "A insert " + ins.status + "/" + ins.body?.code,
    );
    ok(insB.status === 201 && insB.body[0].owner_id === b.id, "B insert");
    const metadata = (auth, owner) => row(
      auth.token,
      "GET",
      "?owner_id=eq." + owner.id + "&select=owner_id,workspace_id,revision,edit_id",
    );
    if (measure) {
      const version = await metadata(a, a);
      const full = await row(a.token, "GET", "?owner_id=eq." + a.id);
      ok(full.status === 200 && full.body[0]?.sealed === ar.sealed, "full read");
      ok(version.status === 200 && version.body.length === 1, "version read");
      assert.deepEqual(version.body[0], {
        owner_id: a.id, workspace_id: ar.workspace_id, revision: 1, edit_id: ar.edit_id,
      });
      ok(
        version.bytes <= 2048 && full.bytes > 1024 * 1024 && version.bytes * 1000 < full.bytes,
        "bounded projection",
      );
      for (const [user, other] of [[a, b], [b, a]]) {
        const denied = await metadata(user, other);
        ok(denied.status === 200 && denied.body.length === 0, "no foreign metadata");
      }
      console.log("PASS sync JSON body bytes, full", full.bytes, "version", version.bytes);
    }
    if (checkOwner) await checkOwner(c, request, ok, [a, b]);
    ok(
      (await read(a)).length === 1 && (await read(a))[0].sealed === ar.sealed,
      "A list",
    );
    ok(
      (await read(b)).length === 1 && (await read(b))[0].sealed === br.sealed,
      "B list",
    );
    for (const [one, other] of [[a, b], [b, a]]) {
      const target = "?owner_id=eq." + other.id;
      ok(noRows(await row(one.token, "GET", target)), "filtered read");
      ok(
        noRows(await row(one.token, "PATCH", target, change(2))),
        "filtered update",
      );
      ok(noRows(await row(one.token, "DELETE", target)), "filtered delete");
      ok(
        denied(
          await row(one.token, "PATCH", "", {
            owner_id: other.id,
            ...change(2),
          }),
        ),
        "owner rewrite denied",
      );
      ok(
        denied(
          await rpc("close_account", one.token, { confirmation: other.id }),
        ),
        "cannot close other account",
      );
      ok(
        denied(
          await row(one.token, "PATCH", "", {
            workspace_id: randomUUID(),
            ...change(2),
          }),
        ),
        "workspace rewrite denied",
      );
    }
    ok((await read(b))[0].sealed === br.sealed, "B untouched");
    const requestRace = () =>
      row(
        a.token,
        "PATCH",
        "?revision=eq.1&workspace_id=eq." + ar.workspace_id,
        change(2),
      );
    const both = await Promise.all([requestRace(), requestRace()]);
    ok(
      both.every((x) => x.status === 200) &&
        both.reduce((n, x) => n + x.body.length, 0) === 1,
      "one update wins",
    );
    ok((await read(a))[0].revision === 2, "revision advance");
    ok(
      (await row(a.token, "PATCH", "", change(9))).status >= 400,
      "revision skips denied",
    );
    ok((await read(b))[0].revision === 1, "B remains at 1");
    if (measure) {
      const selected = await metadata(a, a);
      const winner = both.flatMap((x) => x.body)[0];
      ok(
        selected.status === 200 && selected.body.length === 1 &&
          selected.body[0].revision === 2 && selected.body[0].edit_id === winner.edit_id,
        "projection reflects winning edit",
      );
      ok((await metadata(b, b)).body[0].edit_id === br.edit_id, "B version unchanged");
    }
    if (tls) await runGateway("workspace", a, b);
    const host = "https://sync.example.invalid", key = randomBytes(32);
    const snap = await capture(c, host, key);
    const stored = unpack(snap, host, key);
    ok(
      stored.rows.length === 2 && !snap.includes(a.id) && !snap.includes(b.id),
      "opaque two-account snapshot",
    );
    ok(
      !JSON.stringify(stored).includes(a.email) &&
        !JSON.stringify(stored).includes(b.email),
      "no Auth identities in workspace backup",
    );
    assert.throws(() => unpack(snap, host, randomBytes(32)));
    assert.throws(() => unpack(snap, "https://other.example.invalid", key));
    const damaged = Buffer.from(snap);
    damaged[41] ^= 1;
    assert.throws(() => unpack(damaged, host, key));
    const backupA = await recover(c, snap, host, a.id, key);
    const streamed = "private/stream.cmsnap";
    const { captureStream, recoverStream } = await import("../../operator/snapshot-stream.mjs");
    if (capacity) {
      const result = await captureStream(c, streamed, host, key);
      ok(result.count === 2, "authenticated stream read");
      const rescue = await recoverStream(c, streamed, host, a.id, key);
      ok(backupA.equals(rescue), "same one-account rescue from both snapshots");
      const prior = await recover(c, snap, host, b.id, key);
      ok(prior.equals(await recoverStream(c, streamed, host, b.id, key)), "separate B rescue");
    }
    const header = backupA.subarray(12, 12 + backupA.readUInt32BE(8)).toString(
      "utf8",
    ).split("\n");
    ok(
      backupA.subarray(0, 8).toString() === "CMRESC01" &&
        header[2] === a.id.toUpperCase() && header[4] === "2",
      "restore only A at revision two",
    );
    ok(
      !backupA.includes(b.id.toUpperCase()) &&
        backupA.subarray(12 + backupA.readUInt32BE(8)).toString("base64") ===
          (await read(a))[0].sealed.slice(4),
      "exact encrypted backup, no sibling rows",
    );
    await assert.rejects(recover(c, snap, host, randomUUID(), key));
    await c.query("set role authenticated");
    try {
      await assert.rejects(capture(c, host, key));
      if (capacity) await assert.rejects(captureStream(c, "private/partial.cmsnap", host, key));
    } finally {
      await c.query("reset role");
    }
    if (restore) {
      const { rehearse } = await import("./restore.mjs");
      await c.end();
      connected = false;
      await rehearse({
        connect: client, retry, spawnLab, workers, stopping, login, request,
        rpc, row, a, b, bill, managed, inspect, ok, change,
        reviewRecovered: () => dedicatedLab(false),
        otherStore: rb.body.store_token,
      });
      console.log("PASS cold restore", mode, count, "real Auth + REST checks");
      return;
    }
    if (managed) {
      // Receipt ordering belongs to the signed events. A fresh wall-clock
      // value minus five seconds becomes a *newer* event on a busy runner.
      const signed = Date.parse(bill.event_at);
      const at = (offset) => new Date(signed + offset).toISOString();
      const refund = { ...bill, is_revoked: true };
      ok(await event(refund), "refund");
      ok(await event(refund), "duplicate refund is idempotent");
      ok(!await event(bill), "equal timestamp cannot undo refund");
      ok(!await event({ ...bill, event_at: at(-5000) }), "replay rejected");
      ok(!(await rpc("status", a.token)).body.write, "refund still applies");
      // A newer verified update in the same period may reverse a refund.
      ok(await event({ ...bill, event_at: at(1) }), "newer update");
      ok(!await event(refund), "old refund cannot supersede newer state");
      ok((await rpc("status", a.token)).body.write, "newer state retained");
      ok(await event({ ...refund, event_at: at(2) }), "subsequent refund");
      ok(!(await rpc("status", a.token)).body.write, "grant removed");
      ok(
        noRows(await row(a.token, "PATCH", "", change(3))),
        "no writing after expiry",
      );
      ok((await read(a)).length === 1, "can export after expiry");
    }
    ok(
      denied(
        await rpc("close_account", a.token, { confirmation: randomUUID() }),
      ),
      "explicit closure",
    );
    await exec(
      "update auth.sessions set created_at=now()-interval '11 minutes' where user_id=$1",
      [a.id],
    );
    ok(
      denied(await rpc("close_account", a.token, { confirmation: a.id })),
      "fresh sign-in required",
    );
    ok(
      (await row(a.token, "DELETE", "?revision=eq.2")).body.length === 1,
      "owner erase after expiry",
    );
    ok((await read(a)).length === 0, "owner data absent");
    await assert.rejects(recover(c, snap, host, a.id, key));
    if (capacity) await assert.rejects(recoverStream(c, streamed, host, a.id, key));
    ok((await read(b)).length === 1, "B unaffected");
    const loggedOut = await request("/auth/v1/logout?scope=local", {
      method: "POST",
      token: b.token,
    });
    ok(loggedOut.status === 204, "Supabase signout");
    ok(noRows(await row(b.token)), "session revocation enforced");
    ok(denied(await ack(b)), "no re-enroll from logged-out token");
    await delay(1160);
    const current = await login(b.email);
    ok(
      current.id === b.id && (await read(current)).length === 1,
      "same account second login",
    );
    const close = await rpc("close_account", current.token, {
      confirmation: current.id,
    });
    ok(
      close.status === 200 && close.body.deleted,
      "account deletion " + close.status,
    );
    ok(noRows(await row(current.token)), "old token blocked after deletion");
    await assert.rejects(recover(c, snap, host, b.id, key));
    if (capacity) await assert.rejects(recoverStream(c, streamed, host, b.id, key));
    ok(true, "snapshot cannot restore deleted members or removed workspaces");
    for (
      const [name, col] of [
        ["auth.users", "id"],
        ["auth.sessions", "user_id"],
        ["auth.refresh_tokens", "user_id"],
        ["cumulus_private.members", "owner_id"],
        ["public.cumulus_workspaces", "owner_id"],
      ]
    ) {
      ok(
        (await exec("select 1 from " + name + " where " + col + "::text=$1", [
          b.id,
        ])).rowCount === 0,
        "no residual " + name,
      );
    }
    if (managed) {
      ok(
        (await exec(
          "select 1 from cumulus_private.entitlements where store_token=$1",
          [rb.body.store_token],
        )).rowCount === 0,
        "receipt removed",
      );
    }
    ok(
      (await exec("select 1 from auth.users where id=$1", [a.id])).rowCount ===
        1,
      "A retained",
    );
    const newer = await login(a.email);
    const deleted = await rpc("close_account", newer.token, {
      confirmation: a.id,
    });
    ok(deleted.body.deleted, "second account removed");
    if (checkOwner) await checkOwner(c, request, ok, [a, b]);
    if (capacity) console.log("PASS stream matches both owners and respects RLS, row removal and account deletion");
    if (volume) {
      const { checkVolume } = await import("./large-backup.mjs");
      await checkVolume(c, login, ack, row, labEnvironment());
    }
    if (move) await verifyMove({ exec, event, rpc, ack, read, ok, row, first, noRows, denied });
    console.log(
      "PASS",
      managed
        ? (sandbox ? "sandbox" : dedicated ? "managed-dedicated" : "managed")
        : "self_hosted",
      count,
      "real Auth + REST checks",
    );
  } catch (e) {
    console.error(
      "After",
      count,
      "assertions:",
      e.name,
      e.code,
      e.stack?.match(/(?:owner|local|restore|large-backup|snapshot-stream)\.mjs:\d+:\d+/g),
    );
    process.exitCode = 1;
  } finally {
    if (connected) await c.end();
  }
}
run().catch((e) => {
  console.error(
    "Isolated integration test failed",
    e.code || e.name,
    e.position,
    e.stack?.match(/(?:owner|local)\.mjs:\d+:\d+/g),
  );
  void finish(3);
});
