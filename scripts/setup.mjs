#!/usr/bin/env node
import { verifyBundle } from "./assemble-setup.mjs";
import { spawn } from "node:child_process";
import { readFile, writeFile } from "node:fs/promises";
import { parseArgs } from "node:util";
import { createInterface } from "node:readline/promises";
import { fileURLToPath, pathToFileURL } from "node:url";
import { join, resolve } from "node:path";

const root = fileURLToPath(new URL("../", import.meta.url));
const migration = join(root, "setup", "install.sql");
const checkFile = join(root, "operator", "self-check.sql");
const hostedInstall = join(root, "operator", "cli-install.sql");
const hostedCheck = join(root, "setup", "check.sql");
const known = new Set([
  "CUMULUS_READY_V1",
  "CUMULUS_EMPTY",
  "CUMULUS_MANAGED",
  "CUMULUS_UNSAFE",
  "CUMULUS_MIXED",
]);
const stop = (message) => {
  throw new Error(message);
};
const de = process.argv.includes("--de");
const t = (en, german) => de ? german : en;
const msg = {
  failed: t(
    "The database check failed. Check project isolation, permissions, the database and Supabase Auth.",
    "Datenbankprüfung fehlgeschlagen. Prüfe Projekttrennung, Rechte, Datenbank und Supabase Auth.",
  ),
  ref: t(
    "Enter only your 20-character project reference.",
    "Gib nur die 20 Zeichen deiner Projektreferenz ein.",
  ),
  cli: t(
    "Install Supabase CLI 3.8+ and run supabase login, or use --pg.",
    "Installiere die Supabase CLI 3.8+ und nutze supabase login oder --pg.",
  ),
  settings: t(
    "Use --check with a trusted HTTPS origin, a publishable key and a new .json file in a writable folder.",
    "Nutze --check mit einer vertrauten HTTPS-Adresse, einem öffentlichen Schlüssel und einer neuen .json-Datei in einem beschreibbaren Ordner.",
  ),
  uncertain: t(
    "Installation could not be confirmed. Run npm run verify:cloud for this same project and connection method before trying again.",
    "Die Installation ließ sich nicht bestätigen. Prüfe dasselbe Projekt mit npm run verify:cloud und derselben Verbindung, bevor du es erneut versuchst.",
  ),
  separate: t(
    "Use a dedicated Supabase project with its own users. No changes were made.",
    "Nutze ein eigenes Supabase-Projekt mit separaten Nutzern. Es wurde nichts geändert.",
  ),
  notReady: t(
    "No verified self-hosted schema. Inspect the project before retrying.",
    "Kein geprüftes Self-Hosting-Schema gefunden. Prüfe das Projekt vor einem erneuten Versuch.",
  ),
};
export function target(ref) {
  const normalized = ref.trim();
  if (!/^[a-z0-9]{20}$/.test(normalized)) stop(msg.ref);
  return normalized;
}
export function connection(env) {
  const host = env.PGHOST ?? "";
  const loopback = ["127.0.0.1", "::1", "localhost"].includes(host);
  const port = Number(env.PGPORT || 5432);
  if (
    !host || (!loopback && !/^[a-z0-9.-]+$/i.test(host)) || !env.PGUSER ||
    !env.PGDATABASE ||
    !Number.isInteger(port) || port <= 0 || port > 65535
  ) {
    stop(
      t(
        "Set PGHOST, PGUSER and PGDATABASE explicitly.",
        "Setze PGHOST, PGUSER und PGDATABASE ausdrücklich.",
      ),
    );
  }
  if (!loopback && env.PGSSLMODE && env.PGSSLMODE !== "verify-full") {
    stop(
      t(
        "Remote Postgres requires verified TLS.",
        "Für externe Datenbanken ist geprüftes TLS erforderlich.",
      ),
    );
  }
  return {
    host,
    database: env.PGDATABASE,
    port,
    user: env.PGUSER,
    connectionTimeoutMillis: 15000,
    query_timeout: 55000,
    application_name: "cumulus-schema-installer",
    ssl: loopback ? false : { rejectUnauthorized: true },
  };
}

// The CLI can emit a row array or a warning envelope. Neither an empty
// result nor a second conflicting status can authorize a schema change.
const limit = 128 * 1024;
export function parseStatus(text) {
  if (typeof text !== "string" || Buffer.byteLength(text) > limit) stop(msg.failed);
  let raw;
  try {
    raw = JSON.parse(text);
  } catch {
    stop(msg.failed);
  }
  if (!raw || typeof raw !== "object" || raw.error != null ||
      raw._tag === "Error" || raw.success === false) stop(msg.failed);
  const fields = ["rows", "data", "result", "cumulus_check"].filter((key) =>
    Object.hasOwn(raw, key)
  );
  if (fields.length > 1) stop(msg.failed);
  const rows = fields.length === 1 && fields[0] !== "cumulus_check"
    ? raw[fields[0]]
    : raw;
  if (Array.isArray(rows) && rows.length !== 1) stop(msg.failed);
  const row = Array.isArray(rows) ? rows[0] : rows;
  if (!row || typeof row !== "object" || Object.keys(row).length !== 1 ||
      !Object.hasOwn(row, "cumulus_check") || !known.has(row.cumulus_check)) {
    stop(msg.failed);
  }
  return row.cumulus_check;
}

async function cli(ref, file, change) {
  const args = [
    "db",
    "query",
    "--remote=" + target(ref),
    "--file",
    file,
    change ? "--yes" : "--read-only",
    "--output-format",
    "json",
  ];
  return await new Promise((resolve, reject) => {
    const c = spawn("supabase", args, {
      cwd: root,
      shell: false,
      stdio: ["ignore", "pipe", "pipe"],
      timeout: 90000,
    });
    const chunks = [];
    let bytes = 0;
    c.stdout.on("data", (chunk) => {
      bytes += chunk.length;
      if (bytes <= limit) chunks.push(chunk);
    });
    c.stderr.resume();
    c.once("error", () => reject(new Error(msg.cli)));
    c.once("close", (code) => {
      if (code !== 0 || bytes > limit) {
        return reject(new Error(msg.failed + " " + msg.cli));
      }
      if (change) return resolve(undefined);
      try {
        const text = new TextDecoder("utf-8", { fatal: true }).decode(Buffer.concat(chunks));
        resolve(parseStatus(text));
      } catch {
        reject(new Error(msg.failed));
      }
    });
  });
}
async function direct(pgOptions) {
  const { default: pg } = await import("pg");
  if (pgOptions.ssl && process.env.PGSSLROOTCERT) {
    pgOptions.ssl.ca = await readFile(process.env.PGSSLROOTCERT);
  }
  const db = new pg.Client(pgOptions);
  try {
    await db.connect();
  } catch {
    stop(msg.failed);
  }
  const query = async (file) => {
    try {
      return await db.query(await readFile(file, "utf8"));
    } catch {
      stop(msg.failed);
    }
  };
  return {
    check: async () => (await query(checkFile)).rows[0]?.cumulus_check,
    apply: () => query(migration),
    end: () => db.end(),
  };
}
export async function install(api, confirm, checkOnly = false) {
  const status = await api.check();
  if (status === "CUMULUS_READY_V1") return "already";
  if (status === "CUMULUS_MIXED" || status === "CUMULUS_MANAGED") {
    stop(msg.separate);
  }
  if (status !== "CUMULUS_EMPTY" || checkOnly) stop(msg.notReady);
  if (!(await confirm())) return "cancelled";
  try {
    await api.apply();
    if ((await api.check()) !== "CUMULUS_READY_V1") stop(msg.notReady);
    return "installed";
  } catch {
    // Even a transport error can follow a commit. Never replay a write here.
    stop(msg.uncertain);
  }
}
export async function testPublic(url, key) {
  const u = new URL(url);
  const local = u.hostname === "127.0.0.1" || u.hostname === "localhost";
  if (
    (u.protocol !== "https:" && !(local && u.protocol === "http:")) ||
    u.username || u.password || u.search || u.hash || u.pathname !== "/"
  ) stop(msg.failed);
  if (!/^sb_publishable_[a-zA-Z0-9_-]{10,160}$/.test(key)) stop(msg.failed);
  const r = await fetch(new URL("/rest/v1/rpc/cumulus_status", u), {
    method: "POST",
    body: "{}",
    headers: { apikey: key, "Content-Type": "application/json" },
    redirect: "error",
    signal: AbortSignal.timeout(15000),
  });
  if (!r.ok) stop(msg.failed);
  const v = await r.json();
  if (
    v.mode !== "self_hosted" || v.version !== 1 || v.write !== false ||
    v.registered !== false || v.store_token !== null
  ) stop(msg.notReady);
}
// Intentionally separate from the encrypted financial backup. Never serialize
// environment variables, a DB connection, the CLI response, or a full session.
export function setupFile(url, key) {
  const u = new URL(url);
  if (
    u.protocol !== "https:" || u.origin.length >= 320 ||
    (url !== u.origin && url !== u.origin + "/") ||
    !/^[a-z0-9][a-z0-9.-]*[a-z0-9]$/.test(u.hostname) ||
    !u.hostname.includes(".") || u.hostname.includes("..") ||
    u.hostname.length > 253 || u.port === "0" ||
    typeof key !== "string" || !/^sb_publishable_[a-zA-Z0-9_-]{10,160}$/.test(key)
  ) stop(msg.settings);
  return JSON.stringify({
    format: "cumulus.setup.v1",
    origin: u.origin,
    publishable: key,
  }) + "\n";
}

export async function saveSetup(path, url, key) {
  if (!path || !path.toLowerCase().endsWith(".json")) stop(msg.settings);
  const bytes = setupFile(url, key);
  await testPublic(url, key);
  try {
    await writeFile(path, bytes, { flag: "wx", mode: 0o600 });
  } catch {
    stop(msg.settings);
  }
}

async function main() {
  const { values: v } = parseArgs({
    options: {
      pg: { type: "boolean" },
      ref: { type: "string" },
      apply: { type: "boolean" },
      "save-setup": { type: "string" },
      check: { type: "boolean" },
      de: { type: "boolean" },
      help: { type: "boolean" },
    },
  });
  if (v.help) {
    console.log(
      "node scripts/setup.mjs [--ref PROJECT_REF | --pg] [--apply | --check [--save-setup FILE.json]] [--de]",
    );
    return;
  }
  if ((v.pg && v.ref !== undefined) || (v.apply && v.check)) stop(msg.failed);
  const settings = v["save-setup"];
  if (
    settings !== undefined &&
    (!v.check || !settings || !process.env.CUMULUS_PUBLISHABLE_KEY)
  ) stop(msg.settings);
  await verifyBundle();
  const prompts = createInterface({
    input: process.stdin,
    output: process.stdout,
  });
  let api;
  try {
    const ask = async (q) =>
      process.stdin.isTTY ? await prompts.question(q) : "";
    console.log(
      t(
        "Cumulus • Self-hosting   1 / 3   Select a dedicated project",
        "Cumulus • Self-Hosting   1 / 3   Eigenes Projekt wählen",
      ),
    );
    const ref = v.pg ? null : target(
      v.ref ??
        await ask(
          t("Supabase project reference  ", "Supabase-Projektreferenz  "),
        ),
    );
    const cfg = v.pg ? connection(process.env) : null;
    const label = ref ?? cfg.host + "/" + cfg.database;
    console.log(
      t("2 / 3   Checking project ", "2 / 3   Projekt prüfen  ") + label,
    );
    api = cfg ? await direct(cfg) : {
      check: () => cli(ref, hostedCheck, false),
      apply: () => cli(ref, hostedInstall, true),
      end: async () => {},
    };
    const result = await install(api, async () => {
      if (v.apply) return true;
      const answer = await ask(
        t(
          "Install the encrypted workspace schema here? [y/N] ",
          "Schema für verschlüsselte Bereiche hier installieren? [j/N] ",
        ),
      );
      return /^(yes|y|j|ja)$/i.test(answer.trim());
    }, v.check);
    if (result === "cancelled") {
      console.log(t("No changes.", "Keine Änderungen."));
      return;
    }
    console.log(
      t(
        "3 / 3   Schema and access rules verified.",
        "3 / 3   Schema und Zugriffsregeln geprüft.",
      ),
    );
    if (process.env.CUMULUS_PUBLISHABLE_KEY) {
      const url = ref
        ? "https://" + ref + ".supabase.co"
        : process.env.CUMULUS_PUBLIC_URL;
      if (!url) stop(msg.failed);
      if (settings !== undefined) {
        await saveSetup(settings, url, process.env.CUMULUS_PUBLISHABLE_KEY);
        console.log(t(
          "Saved server address and public key. Check the address on your other device before connecting.",
          "Serveradresse und öffentlicher Schlüssel gesichert. Prüfe die Adresse vor dem Verbinden auf dem anderen Gerät.",
        ));
      } else {
        await testPublic(url, process.env.CUMULUS_PUBLISHABLE_KEY);
      }
      console.log(
        t(
          "The public status endpoint responded correctly.",
          "Der öffentliche Verbindungstest war erfolgreich.",
        ),
      );
    }
    console.log(t(
      "In Auth, include {{ .Token }} in Confirm signup and Magic link. Configure SMTP for external users. In Cumulus choose Devices and sync, enter the project and publishable key, then Test connection.",
      "In Auth muss {{ .Token }} in Confirm signup und Magic link stehen. Für externe Nutzer SMTP einrichten. In Cumulus unter Geräte und Sync Projekt und öffentlichen Schlüssel eingeben und Verbindung prüfen.",
    ));
  } finally {
    await api?.end();
    prompts.close();
  }
}
if (
  process.argv[1] &&
  pathToFileURL(resolve(process.argv[1])).href === import.meta.url
) {
  main().catch((err) => {
    // Never print database errors, connection strings, environment or CLI output.
    console.error(
      Object.values(msg).some((x) => err.message.includes(x)) ? err.message : t(
        "Setup could not finish. Check docs/self-hosting.md before retrying.",
        "Einrichtung fehlgeschlagen. Prüfe docs/self-hosting.md.",
      ),
    );
    process.exitCode = 1;
  });
}
