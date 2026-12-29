// Deterministic, read-only projection of a complete Enable Banking batch.
// The caller joins report codes using immutable ID, date, currency and amount.
// Never pass a code supplied by browser input or extracted from a merchant label.
export type Input = {
  account: string;
  currency: string;
  kind: string;
  id: string | null;
  date: string;
  amount: number;
  merchant: string;
  status: string;
  bank_status: string;
  code?: string;
};
export type Decision = {
  kind: string;
  status: "booked" | "review" | "pending" | "ignored";
  category: string;
  reasons: string[];
  rule: string;
};

export const categories: [RegExp, string][] = [
  [
    /\b(rewe|aldi|lidl|penny|edeka|netto marken.discount|kaufland|tegut)\b/,
    "Groceries",
  ],
  [/\b(dm drogerie|rossmann|apotheke|docmorris)\b/, "Health & personal care"],
  [
    /\b(deutsche bahn|db vertrieb|flixbus|rheinbahn|nextbike|vrr)\b/,
    "Transport",
  ],
  [/\b(spotify|netflix|disney plus|youtube premium)\b/, "Entertainment"],
  [/\b(vodafone|telekom|telefonica|congstar)\b/, "Telecom"],
];
export const flow =
  /(?:^|[^\p{L}\p{N}])(pay\s?pal|revolut|dkb|advanzia|barclays|easybank|umbuchung|transfer|überweisung|top.up|aufladung|kreditkarte|mastercard|kfw|trade republic|zahlungseingang|einzahlung|auszahlung|bargeld|cash withdrawal|rückzahlung|tilgung|refund|erstattung|retoure|storno|eigenübertrag)(?=$|[^\p{L}\p{N}])/u;
const pending = new Set(["HOLD", "PDNG", "SCHD"]);
const signOut = new Set(["T0400", "T0403"]);
function asDay(s: string) {
  if (!/^20\d\d-\d\d-\d\d$/.test(s)) return NaN;
  const t = Date.parse(s);
  return Number.isFinite(t) && new Date(t).toISOString().slice(0, 10) === s
    ? t / 86400000
    : NaN;
}
function stable(id: string | null) {
  return typeof id === "string" && id.length > 0 && id.length <= 512 &&
    id.trim() === id &&
    !/^(?:|na|none|null|notprovided|unbekannt)$/i.test(
      id.replace(/[^a-z0-9]/gi, ""),
    );
}
function result(
  kind: string,
  category: string,
  rule: string,
  status: Decision["status"] = "booked",
  reasons: string[] = [],
): Decision {
  return { kind, status, category, reasons, rule };
}
function hold(...reasons: string[]) {
  return result("other", "", "review", "review", reasons);
}
function first(r: Input, name: string, date: number, today: number): Decision {
  const reasons: string[] = [];
  if (!stable(r.id)) reasons.push("no_stable_id");
  if (
    !/^[a-z][a-z0-9_-]{1,47}$/.test(r.account) ||
    !/^[A-Z]{3}$/.test(r.currency) ||
    r.currency === "XXX" ||
    !["cash", "wallet", "card", "loan", "investment"].includes(r.kind) ||
    !["booked", "review", "pending"].includes(r.status)
  ) return hold("source_review");
  if (
    pending.has(r.bank_status) ||
    (r.status === "pending" && r.bank_status === "BOOK")
  ) {
    return result("other", "", "pending", "pending", reasons);
  }
  if (r.bank_status !== "BOOK") {
    return hold(...reasons, "provider_status_changed");
  }
  if (
    !Number.isSafeInteger(r.amount) || Math.abs(r.amount) >= 1e15 ||
    !(date <= today)
  ) {
    return hold(...reasons, "date_or_amount");
  }
  if (!r.amount) {
    return reasons.length
      ? hold(...reasons, "date_or_amount")
      : result("other", "Ohne Geldbewegung", "zero_event", "ignored");
  }
  if (r.status === "review") reasons.push("source_review");
  if (
    r.account === "paypal" && r.kind === "wallet" && r.currency === "EUR" &&
    stable(r.id)
  ) {
    if (r.amount < 0 && (r.code === "T0003" || r.code === "T0006")) {
      return result(
        "purchase",
        r.code === "T0003" ? "Abo · PayPal" : "Einkauf · PayPal",
        "paypal_" + r.code,
      );
    }
    if (r.amount > 0 && r.code === "T1107") {
      return result("refund", "Einkauf · PayPal", "paypal_T1107");
    }
    if (
      (r.amount > 0 && r.code === "T0300") ||
      (r.amount < 0 && signOut.has(r.code || ""))
    ) {
      return result("transfer", "Umbuchung · PayPal", "paypal_" + r.code);
    }
  }
  // Positive names and free-form text are not proof of income or a refund.
  // Monthly owner rules and protected historical decisions run separately.
  if (
    r.amount > 0 || r.account === "paypal" || !name || name === "unknown" ||
    name === "unbekannt" || name === "…" || flow.test(name) ||
    r.kind === "investment" || r.kind === "loan"
  ) reasons.push("check_flow");
  if (reasons.length) return hold(...reasons);
  const category = categories.find(([pattern]) => pattern.test(name))?.[1] ||
    "Uncategorized";
  return result("purchase", category, "merchant");
}

// A label alone is never evidence that two accounts have the same owner.
export function classify(rows: Input[], today: string): Decision[] {
  const cutoff = asDay(today);
  if (!Number.isFinite(cutoff)) throw new Error("Invalid classification date");
  const refs = new Map<string, number>();
  const byDate = new Map<string, number[]>();
  const out: Decision[] = [];
  for (const [i, r] of rows.entries()) {
    const day = asDay(r.date);
    const name = r.merchant.normalize("NFKC").toLowerCase().trim().replace(
      /\s+/g,
      " ",
    );
    out.push(first(r, name, day, cutoff));
    if (stable(r.id)) {
      const key = JSON.stringify([r.account, r.id]);
      const old = refs.get(key);
      if (old === undefined) refs.set(key, i);
      else {
        const a = rows[old];
        if (
          a.date === r.date && a.currency === r.currency && a.kind === r.kind &&
          a.amount === r.amount && a.merchant === r.merchant &&
          a.status === r.status &&
          a.bank_status === r.bank_status && a.code === r.code
        ) {
          out[i] = result("other", "", "same_reference", "ignored", [
            "possible_duplicate",
          ]);
          continue;
        }
        const reason = a.bank_status === r.bank_status && a.status === r.status
          ? "id_conflict"
          : "provider_status_changed";
        out[old] = hold(reason);
        out[i] = hold(reason);
      }
    }
    if (!Number.isSafeInteger(r.amount) || !r.amount || !(day <= cutoff)) {
      continue;
    }
    const key = JSON.stringify([r.account, r.currency, day, r.amount]);
    const similar = byDate.get(key) || [];
    similar.push(i);
    byDate.set(key, similar);
  }
  for (const members of byDate.values()) {
    if (
      members.length > 1 &&
      members.some((i) => !stable(rows[i].id) || out[i].status === "pending")
    ) {
      for (const i of members) {
        if (out[i].status !== "pending") {
          out[i] = hold(...out[i].reasons, "possible_duplicate");
        }
      }
    }
  }
  return out;
}
