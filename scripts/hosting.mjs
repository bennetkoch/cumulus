import { parseArgs } from "node:util";
import { channels } from "./cost-model.mjs";
import { sample, ranges, estimate, cohorts, firstFit } from "./hosting-model.mjs";

function run() {
  const { values } = parseArgs({
    options: {
      ...Object.fromEntries(["plan", "channel", ...Object.keys(ranges)]
        .map((k) => [k, { type: "string", multiple: true }])),
      json: { type: "boolean", default: false },
    },
  });
  const input = { ...sample };
  for (const [k, v] of Object.entries(values)) {
    if (k === "json") continue;
    if (v.length !== 1) throw RangeError("duplicate");
    if (Object.hasOwn(ranges, k)) {
      if (!/^[0-9]{1,9}(\.[0-9]{1,4})?$/.test(v[0])) throw RangeError(k);
      input[k] = Number(v[0]);
    }
  }
  const plan = values.plan?.[0] ?? "pro";
  const channel = values.channel?.[0] ?? "apple";
  const result = estimate(channel, plan, input);
  const rows = cohorts(channel, plan, input);
  const alternatives = Object.keys(channels).map((id) => estimate(id, plan, input));
  const first = firstFit(channel, plan, input);
  const output = { simulation: true, input, result, alternatives, rows, first };
  if (values.json) return console.log(JSON.stringify(output));
  console.log("Estimates in EUR for 30 days. No link to a provider, purchase or live account.");
  console.log("Illustrative inputs, not an offer. Check docs/pricing.md for assumptions.");
  console.log(input);
  const { load } = result;
  console.table([{
    "owners": load.owners, "DB MB": (load.dbGB * 1000).toFixed(1),
    "egress GB": load.networkGB.toFixed(2), "snapshot": load.archive,
    "stored GB": load.storedGB.toFixed(2), "mail/day": load.dayMail,
    "mail/mo": load.monthMail, "paid mail modeled": load.paidMail,
  }]);
  function print(row) {
    return {
      users: row.users ?? input.users, channel: row.channel, plan: row.plan,
      "monthly balance": row.balance?.toFixed(2) ?? "quote needed",
      "gross floor": row.floor?.toFixed(2) ?? (row.flags.length ? "on hold" : "above EUR 5"),
      "limits": row.flags.join(", ") || "none modeled",
    };
  }
  console.table(alternatives.map(print));
  console.table(rows.map(print));
  console.log("First group covering this price among 1 to 1000 subscribers:", first ?? "none or on hold");
  console.log("Monthly costs", Object.fromEntries(
    Object.entries(result.costs).map(([k, v]) => [k, v?.toFixed(2) ?? "quote needed"]),
  ));
  if (plan === "free") console.log("Free projects can pause. Project slots are not checked.");
  if (result.load.paidMail) console.log("Crosses the free email threshold. Paid mail is a scenario only.");
  if (result.flags.includes("noQuote")) console.log("Bank integration is unpriced and excluded. No launch quote.");
}
try {
  run();
} catch {
  console.error("Invalid planning inputs. Check the ranges in scripts/hosting-model.mjs and docs/pricing.md.");
  process.exitCode = 2;
}
