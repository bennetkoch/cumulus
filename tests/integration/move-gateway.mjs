// Exercise the real managed router without modifying a release service.
// The disposable app-facing key differs from the lab upstream public key.
import assert from "node:assert/strict";
import { randomBytes } from "node:crypto";
import { once } from "node:events";
import { spawn } from "node:child_process";
import { createInterface } from "node:readline";
import { fileURLToPath } from "node:url";

export async function throughGateway(phase, upstreamKey, exercise) {
  assert(["free", "active", "revoked", "sizes"].includes(phase));
  const clientKey = "sb_publishable_" + randomBytes(36).toString("hex");
  const child = spawn("deno", [
    "run", "--config=./deno.json", "--frozen", "--cached-only",
    "--allow-env=USER,USERNAME,NODE_PG_FORCE_NATIVE", "--allow-net=127.0.0.1",
    "../../tests/integration/move-gateway.ts",
  ], {
    cwd: fileURLToPath(new URL("../../supabase/functions/", import.meta.url)),
    env: {
      PATH: process.env.PATH, HOME: process.env.HOME,
      DENO_NO_PROMPT: "1", DENO_NO_UPDATE_CHECK: "1",
      ...process.env.DENO_DIR ? { DENO_DIR: process.env.DENO_DIR } : {},
    },
    stdio: ["pipe", "pipe", "ignore"],
    timeout: 180000,
  });
  const lines = createInterface({ input: child.stdout })[Symbol.asyncIterator]();
  const done = once(child, "close").catch(() => [1]);
  child.stdin.on("error", () => {});
  child.stdin.write(JSON.stringify({ clientKey, upstreamKey, phase }) + "\n");
  try {
    const ready = (await lines.next()).value;
    assert(/^ready [0-9]{4,5}$/.test(ready), "Warm the frozen Deno cache for the isolated gateway");
    const port = Number(ready.split(" ")[1]);
    assert(port > 1023 && port <= 65535 && port !== 56286);
    await exercise({ clientKey, port });
  } finally {
    child.stdin.end();
    await done;
  }
  const [code] = await done;
  const result = (await lines.next()).value;
  if (code !== 0 || result !== "checked " + phase) {
    const source = /^failed [0-9]+$/.test(result) ? " at move-gateway.ts:" + result.slice(7) : "";
    throw Error("Managed routing check failed" + source);
  }
  console.log("PASS managed gateway", phase, phase === "revoked" ? "with signups paused" : "with signups enabled");
}
