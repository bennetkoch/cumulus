import { parseArgs } from "node:util";
import { pathToFileURL } from "node:url";
import { channels, defaults, model, validate } from "./cost-model.mjs";
export { channels, defaults, model };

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
