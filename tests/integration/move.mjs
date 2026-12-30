// Travel from self-hosted sync to an isolated managed installation and
// back. Three different, disposable Auth directories. Nothing is uploaded.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { fileURLToPath } from "node:url";

const portable = process.argv[2] === "--portable";
const gateway = portable || process.argv[2] === "--through-gateway";
assert.equal(process.argv.length, gateway ? 3 : 2);
assert.equal(process.platform, portable ? "linux" : "darwin");
if (portable) assert(process.env.DENO_DIR);
let input = Buffer.alloc(0);
for (const stage of ["origin", "cloud", "return"]) {
  const args = stage === "cloud" ? ["managed", "--sandbox"] : ["self_hosted"];
  const fixture = fileURLToPath(new URL("local.mjs", import.meta.url));
  const task = spawnSync(process.execPath, [
    fixture,
    ...args,
    "--move=" + stage,
    ...portable ? ["--portable-move"] : [],
    ...(gateway && stage === "cloud") ? ["--through-gateway"] : [],
  ], {
    env: {
      PATH: process.env.PATH,
      TMPDIR: process.env.TMPDIR,
      HOME: process.env.HOME,
      ...gateway && process.env.DENO_DIR ? { DENO_DIR: process.env.DENO_DIR } : {},
    },
    stdio: ["pipe", "inherit", "inherit", "pipe"],
    input,
  });
  assert.equal(task.status, 0, "Transfer failed during " + stage);
  input.fill(0);
  input = task.output[3];
  // Only the temporary encrypted fixture and its throwaway test key cross
  // this local pipe. Never print the payload, even on assertion failure.
  assert(
    stage === "return"
      ? !input.length
      : input.length > 0 && input.length < 64000,
  );
  console.log("PASS", stage, "complete and temporary server stopped");
}
console.log(
  "PASS self-hosted → managed → self-hosted, including an unpaid offline edit",
);
