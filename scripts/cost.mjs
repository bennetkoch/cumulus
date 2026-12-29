import { parseArgs } from "node:util";
import { pathToFileURL } from "node:url";

// Illustrative cash flow in EUR, separate from billing and StoreKit.
// See docs/pricing.md for inclusions, omissions, sources and assumptions.
export const defaults = Object.freeze({
  price: 2.99,
  users: 30,
  vat: 19,
  annual: 99,
  ops: 10,
  free: 0,
  pro: 25,
  bank: 0,
  variable: 0.15,
  reserve: 5,
});
export const channels = Object.freeze({
  apple: { share: 0.7, processor: 0, flat: 0 },
  reduced: { share: 0.85, processor: 0, flat: 0 },
  // Web comparison only. Payments + illustrative pay-as-you-go Billing.
  web: { share: 1, processor: 0.015 + 0.007, flat: 0.25 },
});
function validate(c) {
  for (const k of Object.keys(defaults)) {
    if (!Number.isFinite(c[k]) || c[k] < 0 || c[k] > 1e8) throw RangeError(k);
  }
  if (
    !Number.isSafeInteger(c.users) || !c.users || c.vat > 100 ||
    c.reserve >= 100 ||
    c.price < 0.01 || c.price > 5 ||
    Math.abs(c.price * 100 - Math.round(c.price * 100)) > 1e-7
  ) {
    throw RangeError("Check seats, rates and the €5 gross ceiling.");
  }
}
export function model(channel, plan, inputs = {}) {
  const c = { ...defaults, ...inputs };
  validate(c);
  if (!Object.hasOwn(channels, channel) || !["free", "pro"].includes(plan)) {
    throw RangeError("scenario");
  }
  const { share, processor, flat } = channels[channel];
  const fixed = c.annual / 12 + c.ops + c[plan];
  const rate = (share / (1 + c.vat / 100) - processor) * (1 - c.reserve / 100);
  const costs = flat * (1 - c.reserve / 100) + c.bank + c.variable;
  const unit = rate * c.price - costs;
  const minimum = rate > 0
    ? Math.max(
      0.01,
      Math.ceil(100 * (fixed / c.users + costs) / rate - 1e-8) / 100,
    )
    : Infinity;
  return {
    channel,
    plan,
    fixed,
    unit,
    customers: unit > 0 ? Math.max(1, Math.ceil(fixed / unit - 1e-9)) : null,
    minimum: minimum <= 5 ? minimum : null,
    balance: unit * c.users - fixed,
    headroom: unit - fixed / c.users,
  };
}
if (
  process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href
) {
  const { values } = parseArgs({
    options: Object.fromEntries(
      Object.keys(defaults)
        .map((k) => [k, { type: "string" }]),
    ),
  });
  const inputs = { ...defaults };
  for (const [k, v] of Object.entries(values)) {
    if (!/^[0-9]+(\.[0-9]+)?$/.test(v)) throw RangeError(k);
    inputs[k] = Number(v);
  }
  validate(inputs);
  console.log(
    "Scenario only. Prices in EUR incl. VAT. No purchases or financial data.",
  );
  console.log(inputs);
  console.table(
    ["free", "pro"].flatMap((plan) =>
      Object.keys(channels).map((channel) => {
        const row = model(channel, plan, inputs);
        return {
          plan,
          channel,
          contribution: row.unit.toFixed(2),
          breakEven: row.customers ?? "never",
          grossFloor: row.minimum?.toFixed(2) ?? "above cap",
          balance: row.balance.toFixed(2),
          extraPerUser: row.headroom.toFixed(2),
        };
      })
    ),
  );
}
