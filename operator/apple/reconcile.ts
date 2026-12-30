import { source } from "./source.ts";
import { applySandbox } from "./write.ts";
import { check, checkInterval, Hold, plan } from "./plan.ts";
const usage = "reconcile.ts (--check-sandbox|--apply-sandbox) FROM_UTC TO_UTC";
function stamp(value: string) {
  const n = Date.parse(value);
  check(
    Number.isSafeInteger(n) &&
      new Date(n).toISOString().replace(".000Z", "Z") === value,
    "INTERVAL",
  );
  return n;
}
export function parse(args: string[], now = Date.now()) {
  check(
    args.length === 3 &&
      ["--check-sandbox", "--apply-sandbox"].includes(args[0]),
    "CONFIG",
  );
  const range = { startDate: stamp(args[1]), endDate: stamp(args[2]) };
  checkInterval(range, now);
  return { range, apply: args[0] === "--apply-sandbox" };
}
export async function run(
  args: string[],
  read: (key: string) => string | undefined,
  get = source,
  save = applySandbox,
) {
  try {
    const { range, apply } = parse(args);
    check(read("CUMULUS_STORE_ENVIRONMENT") === "Sandbox", "ENVIRONMENT");
    const { counts, rows } = await plan(get(read), range);
    const recorded = apply ? await save(read, rows) : 0;
    return {
      state: apply ? "APPLIED_SANDBOX" : "CHECKED_SANDBOX",
      ...counts,
      recorded,
    };
  } catch (e) {
    // Never print JWTs, request URLs, transaction IDs or database errors.
    return {
      state: "HOLD",
      reason: e instanceof Hold ? e.reason : "UNVERIFIED",
    };
  }
}
if (import.meta.main) {
  if (Deno.args.length === 1 && Deno.args[0] === "--help") console.log(usage);
  else {
    const result = await run(Deno.args, (k) => Deno.env.get(k));
    console.log(JSON.stringify(result));
    if (result.state === "HOLD") Deno.exitCode = 3;
  }
}
