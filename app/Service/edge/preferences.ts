// Private owner metadata. The order of each array is its display order.
// No bank identifiers other than existing aliases, no prices or derived balances.
const icons = [
  "bank",
  "wallet",
  "card",
  "chart",
  "coins",
  "home",
  "car",
  "gem",
  "box",
  "globe",
  "leaf",
  "target",
] as const;
const colors = [
  "mint",
  "teal",
  "blue",
  "violet",
  "rose",
  "amber",
  "slate",
] as const;
const kinds = [
  "cash",
  "securities",
  "property",
  "vehicle",
  "tangible",
  "crypto",
  "other",
] as const;
const currencies = new Set(
  ("EUR USD GBP CHF AUD CAD NZD SEK NOK DKK PLN CZK HUF RON BGN TRY " +
    "INR HKD SGD BRL CNY MXN ZAR THB AED ILS SAR MYR PHP TWD").split(" "),
);

type Appearance = {
  name: string;
  icon: typeof icons[number];
  color: typeof colors[number];
};
export const pluginTools = [
  "status",
  "overview",
  "transactions",
  "cash_flow",
] as const;
export type Preferences = {
  revision: number;
  plugin: boolean;
  tools?: (typeof pluginTools[number])[];
  accounts: (Appearance & { alias: string })[];
  assets: (Appearance & {
    id: string;
    kind: typeof kinds[number];
    amount: number;
    currency: string;
    as_of: string;
  })[];
};
type Alias = { alias: string; currency: string; kind: string };

export function initialPreferences(): Preferences {
  return { revision: 0, plugin: true, accounts: [], assets: [] };
}
function ensure(ok: unknown): asserts ok {
  if (!ok) throw new Error("input");
}
function fields(
  obj: unknown,
  keys: string[],
): asserts obj is Record<string, unknown> {
  ensure(
    typeof obj === "object" && obj !== null && !Array.isArray(obj) &&
      Object.getPrototypeOf(obj) === Object.prototype &&
      Object.keys(obj).length === keys.length &&
      keys.every((k) => Object.hasOwn(obj, k)),
  );
}
function oneOf<T extends string>(value: unknown, list: readonly T[]): T {
  ensure(
    typeof value === "string" && (list as readonly string[]).includes(value),
  );
  return value as T;
}
function label(raw: unknown) {
  ensure(
    typeof raw === "string" && raw.length <= 80 &&
      !/[\p{C}\p{Zl}\p{Zp}]/u.test(raw),
  );
  const name = raw.normalize("NFKC").trim().replace(/ +/g, " ");
  // No URLs, bidirectional controls, lengthy digit strings or payment fields.
  ensure(
    name.length <= 40 && /^\p{L}[\p{L}\p{M}0-9 &’'()_+–—-]*$/u.test(name) &&
      name.replace(/[^0-9]/g, "").length <= 4 &&
      !/\b(?:iban|bic|swift|pin|tan|passwort|password|token|secret|https?|www)\b/i
        .test(name),
  );
  return name;
}
function appearance(o: Record<string, unknown>): Appearance {
  return {
    name: label(o.name),
    icon: oneOf(o.icon, icons),
    color: oneOf(o.color, colors),
  };
}
function day(raw: unknown): raw is string {
  return typeof raw === "string" && /^20\d\d-\d\d-\d\d$/.test(raw) &&
    Number.isFinite(Date.parse(raw)) &&
    new Date(raw).toISOString().slice(0, 10) === raw;
}

export function editPreferences(
  current: Preferences,
  input: unknown,
  aliases: Alias[],
  today: string,
): Preferences {
  const keys = ["revision", "plugin", "accounts", "assets"];
  if (input && typeof input === "object" && Object.hasOwn(input, "tools")) {
    keys.push("tools");
  }
  fields(input, keys);
  ensure(
    Number.isSafeInteger(input.revision) && Number(input.revision) >= 0 &&
      current.revision < Number.MAX_SAFE_INTEGER && day(today),
  );
  if (input.revision !== current.revision) throw new Error("conflict");
  ensure(
    typeof input.plugin === "boolean" && Array.isArray(input.accounts) &&
      input.accounts.length <= 50 && Array.isArray(input.assets) &&
      input.assets.length <= 64,
  );
  // Older clients omit this field. Preserve any narrower, saved selection
  // so a rename from such a client can never expand access.
  const requested = input.tools === undefined ? current.tools : input.tools;
  let tools: Preferences["tools"];
  if (requested !== undefined) {
    ensure(
      Array.isArray(requested) && requested.length <= pluginTools.length &&
        (!input.plugin || requested.length > 0) &&
        new Set(requested).size === requested.length,
    );
    tools = Array.from(requested, (x: unknown) => oneOf(x, pluginTools));
  }
  const known = new Set(aliases.map((a) => a.alias));
  ensure(known.size === aliases.length);
  const accounts = input.accounts.map((o: unknown) => {
    fields(o, ["alias", "name", "icon", "color"]);
    const { alias } = o;
    ensure(
      typeof alias === "string" && /^[a-z][a-z0-9_-]{1,47}$/.test(alias) &&
        !Object.hasOwn(Object.prototype, alias) && alias !== "prototype" &&
        known.delete(alias),
    );
    return { alias, ...appearance(o) };
  });
  const seen = new Set<string>();
  const assets = input.assets.map((o: unknown) => {
    fields(o, [
      "id",
      "name",
      "icon",
      "color",
      "kind",
      "amount",
      "currency",
      "as_of",
    ]);
    const { id, amount, currency, as_of } = o;
    ensure(
      typeof id === "string" &&
        /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/
          .test(id) &&
        !seen.has(id),
    );
    seen.add(id);
    ensure(
      typeof amount === "number" && Number.isSafeInteger(amount) &&
        amount >= 0 && amount < 100_000_000_000_000,
    );
    ensure(
      typeof currency === "string" && currencies.has(currency) && day(as_of) &&
        as_of <= today,
    );
    return {
      id,
      ...appearance(o),
      kind: oneOf(o.kind, kinds),
      amount,
      currency,
      as_of,
    };
  });
  return {
    revision: current.revision + 1,
    plugin: input.plugin,
    ...(tools === undefined ? {} : { tools }),
    accounts,
    assets,
  };
}
