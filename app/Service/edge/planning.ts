// Owner planning in integer minor units, per currency. There are no bank writes.
import { categories } from "./classify.ts";

export type Row = {
  id: string;
  account: string;
  currency: string;
  source: string;
  date: string;
  merchant: string;
  amount: number;
  status: string;
  kind: string;
  category: string;
  reasons: string[];
  stable: boolean;
  bank_status?: string | null;
  automatic?: boolean;
  manual?: boolean;
  held?: boolean;
  conflict?: boolean;
  explicit?: boolean;
  changed?: boolean;
  importBatch?: string;
  // Owner view only. A new bank or statement match invalidates prior confirmation.
  nearby?: string[];
};
export type Account = {
  account: string;
  kind: string;
  currency: string;
  balance: number | null;
  as_of: string | null;
  source?: string | null;
  unconfirmed?: boolean;
  linked?: boolean;
  manual?: boolean;
  edited?: boolean;
};
export type Rule = {
  contains?: string;
  exact?: string;
  account?: string;
  kind?: string;
  min_amount?: number;
  max_amount?: number;
  category: string;
};
type Budget = {
  category: string;
  currency: string;
  limit: number;
  month?: string;
  carry_in?: number;
  carry_confirmed?: boolean;
};
type Goal = { currency: string; name: string; target: number; saved: number; due: string; as_of: string };
type Series = {
  name: string;
  account: string;
  amount: number;
  kind: string;
  frequency: string;
  next: string;
  end?: string;
  debt?: string;
  merchant?: string;
  matched_id?: string;
  matched_date?: string;
};
export type Plan = {
  rules: Rule[];
  budgets: Budget[];
  goals: Goal[];
  recurring: Series[];
  max_age_days: number;
};
export const emptyPlan = (): Plan => ({
  rules: [],
  budgets: [],
  goals: [],
  recurring: [],
  max_age_days: 2,
});
export const kinds = ["purchase", "refund", "income", "repayment", "transfer", "other"];
export const groups = ["goals", "rules", "budgets", "recurring"] as const;
export function requireOK(ok: unknown, error = "desk_input"): asserts ok {
  if (!ok) throw new Error(error);
}
export function fields(
  value: unknown,
  required: string,
  optional = "",
): asserts value is Record<string, unknown> {
  requireOK(value && typeof value === "object" && Object.getPrototypeOf(value) === Object.prototype);
  const keys = Object.keys(value), must = required.split(" ").filter(Boolean), can = optional.split(" ");
  requireOK(
    must.every((k) => keys.includes(k)) &&
      keys.every((k) => must.includes(k) || can.includes(k) && k !== ""),
  );
}
export function validLabel(x: unknown, max = 75): x is string {
  return typeof x === "string" && x.trim() === x && x.length > 0 && x.length <= max &&
    !/[\p{C}\p{Zl}\p{Zp}<>@]|(?:\d[ -]?){6,}|(?:https?:|www\.)|\b(?:pin|passwort|password|tan|secret|iban|token)\b/iu
      .test(x.normalize("NFKC")) &&
    !Object.hasOwn(Object.prototype, x) && x !== "prototype";
}
export const fold = (x: string) =>
  x.normalize("NFKC").toLowerCase().trim().replace(/\s+/gu, " ").replaceAll("ß", "ss").replaceAll(
    "ς",
    "σ",
  );
export function money(n: unknown): n is number {
  return typeof n === "number" && Number.isSafeInteger(n) && Math.abs(n) < 1e15;
}
export function plus(a: number, b: number) {
  const n = a + b;
  requireOK(Number.isSafeInteger(n), "desk_amount");
  return n;
}
export function day(d: unknown): d is string {
  return typeof d === "string" && /^20\d\d-[01]\d-[0-3]\d$/.test(d) && Number.isFinite(Date.parse(d)) &&
    new Date(d).toISOString().slice(0, 10) === d;
}
export const days = (from: string, through: string) =>
  (Date.parse(through) - Date.parse(from)) / 86400000;
const shift = (d: string, n: number) => new Date(Date.parse(d) + n * 86400000).toISOString().slice(0, 10);
const month = (d: string) => Number(d.slice(0, 4)) * 12 + Number(d.slice(5, 7)) - 1;
const intervals: Record<string, number> = { monthly: 1, quarterly: 3, yearly: 12 };
export function nth(anchor: string, frequency: string, n: number) {
  if (frequency === "once") return anchor;
  if (frequency === "weekly") return shift(anchor, 7 * n);
  const m = month(anchor) + intervals[frequency] * n;
  const end = new Date(Date.UTC(Math.floor(m / 12), m % 12 + 1, 0)).getUTCDate();
  return new Date(Date.UTC(Math.floor(m / 12), m % 12, Math.min(end, +anchor.slice(-2)))).toISOString()
    .slice(0, 10);
}
export function occurrences(s: Series, start: string, end: string) {
  const f = s.frequency;
  let i = 0;
  if (s.next < start && f !== "once") {
    i = Math.floor(
      f === "weekly" ? days(s.next, start) / 7 : (month(start) - month(s.next)) / intervals[f],
    );
  }
  const result: string[] = [];
  for (let j = 0; j < 20; j++) {
    const date = nth(s.next, f, i++);
    if (date > end || s.end && date > s.end) break;
    if (date >= start) result.push(date);
    if (f === "once") break;
  }
  return result;
}
export function match(s: Series, t: Row | undefined, date: string) {
  const expected = s.kind === "expense" || s.kind === "subscription" ? "purchase" : s.kind;
  return !!(t && t.status === "booked" && t.stable === true &&
    (!t.bank_status || t.bank_status === "BOOK") &&
    !t.conflict && t.account === s.account && expected === t.kind && s.amount === t.amount &&
    Math.abs(days(t.date, date)) <= 2 &&
    (!s.merchant || fold(s.merchant) === fold(t.merchant)));
}
export function validatePlan(p: Plan, accounts: Account[], today: string) {
  const index = new Map(accounts.map((a) => [a.account, a]));
  const units = new Set(accounts.map((a) => a.currency));
  const unique = new Set<string>(), used = new Set<string>();
  function once(...args: unknown[]) {
    const k = JSON.stringify(args);
    requireOK(!unique.has(k), "desk_duplicate");
    unique.add(k);
  }
  requireOK(Number.isSafeInteger(p.max_age_days) && p.max_age_days >= 0 && p.max_age_days <= 31);
  for (const k of groups) requireOK(Array.isArray(p[k]) && p[k].length <= 200, "desk_limit");
  for (const r of p.rules) {
    fields(r, "category", "contains exact account kind min_amount max_amount");
    requireOK(
      ("contains" in r) !== ("exact" in r) && validLabel(r.contains ?? r.exact, 90) &&
        validLabel(r.category),
    );
    requireOK(
      (r.account === undefined || index.has(r.account)) &&
        (r.kind === undefined || kinds.includes(r.kind)),
    );
    if (r.min_amount !== undefined || r.max_amount !== undefined) {
      requireOK(
        r.account && (r.min_amount === undefined || money(r.min_amount)) &&
          (r.max_amount === undefined || money(r.max_amount)) &&
          (r.min_amount ?? -1e15) <= (r.max_amount ?? 1e15),
        "desk_amount",
      );
    }
    once(
      "rule",
      !!r.exact,
      fold((r.exact ?? r.contains)!),
      r.account,
      r.kind,
      r.min_amount,
      r.max_amount,
    );
  }
  for (const b of p.budgets) {
    fields(b, "category currency limit", "month carry_in carry_confirmed");
    requireOK(validLabel(b.category) && units.has(b.currency) && money(b.limit) && b.limit >= 0);
    if (b.month !== undefined) requireOK(typeof b.month === "string" && day(b.month + "-01"));
    if (b.carry_in !== undefined || b.carry_confirmed !== undefined) {
      requireOK(
        b.month && b.carry_confirmed === true && money(b.carry_in) && money(b.carry_in + b.limit) &&
          b.carry_in + b.limit >= 0,
        "desk_carry",
      );
    }
    once("budget", b.currency, fold(b.category), b.month);
  }
  for (const g of p.goals) {
    fields(g, "currency name target saved as_of due");
    requireOK(
      validLabel(g.name) && units.has(g.currency) && money(g.target) && g.target > 0 && money(g.saved) &&
        g.saved >= 0 &&
        day(g.as_of) && g.as_of <= today && day(g.due),
    );
    once("goal", g.currency, fold(g.name));
  }
  for (const s of p.recurring) {
    fields(s, "name account amount kind frequency next", "end debt merchant matched_id matched_date");
    const a = index.get(s.account);
    requireOK(
      a && (["cash", "wallet"].includes(a.kind) || s.kind === "subscription" && a.kind === "card") &&
        validLabel(s.name) && money(s.amount) && s.amount !== 0 &&
        (s.kind === "income") === (s.amount > 0) &&
        ["income", "expense", "repayment", "subscription"].includes(s.kind) &&
        ["once", "weekly", "monthly", "quarterly", "yearly"].includes(s.frequency) && day(s.next) &&
        (s.end === undefined || day(s.end) && s.end >= s.next) &&
        (s.merchant === undefined || validLabel(s.merchant, 90)),
      "desk_schedule",
    );
    if (s.debt !== undefined) {
      const debt = index.get(s.debt);
      requireOK(
        s.kind === "repayment" && debt && ["loan", "card"].includes(debt.kind) &&
          debt.currency === a.currency,
        "desk_schedule",
      );
    }
    if (s.matched_id !== undefined || s.matched_date !== undefined) {
      requireOK(
        typeof s.matched_id === "string" && /^[a-f0-9]{16}$/.test(s.matched_id) &&
          !used.has(s.matched_id) && day(s.matched_date) &&
          occurrences(s, s.matched_date, s.matched_date).includes(s.matched_date),
        "desk_match",
      );
      used.add(s.matched_id);
    }
    once("event", s.account, fold(s.name));
    if (s.kind === "subscription") once("subscription", s.account, fold(s.merchant || s.name));
  }
}

export function categorize(t: Row, rules: Rule[]) {
  if (t.explicit && t.category) return t.category;
  const text = fold(t.merchant);
  for (const r of rules) {
    if (
      (r.account && r.account !== t.account) || (r.kind && r.kind !== t.kind) ||
      (r.min_amount !== undefined && t.amount < r.min_amount) ||
      (r.max_amount !== undefined && t.amount > r.max_amount)
    ) continue;
    if (r.exact ? fold(r.exact) === text : text.includes(fold(r.contains!))) return r.category;
  }
  return t.category || categories.find(([rx]) => rx.test(text))?.[1] || "Uncategorized";
}
type Monthly = { booked: number; income: number; spending: number; categories: Record<string, number> };
const emptyMonth = (): Monthly => ({
  booked: 0,
  income: 0,
  spending: 0,
  categories: Object.create(null),
});
type Event = {
  name: string;
  date: string;
  account: string;
  amount: number;
  kind: string;
  frequency: string;
  status: string;
  direct_cash_flow: boolean;
};
type Cycle = {
  account: string;
  currency: string;
  name: string;
  frequency: string;
  status: string;
  planned?: number;
  direct_cash_flow?: boolean;
  next_90d?: string;
  last_seen?: string;
  last_charge?: number;
  previous_charge?: number | null;
  change?: number | null;
  observations?: number;
};
type Debt = {
  account: string;
  currency: string;
  kind: string;
  as_of: string | null;
  owed: number | null;
  last_known_owed: number | null;
  repayments_90d?: number;
  next_repayment_90d?: string;
};
type Window = {
  through: string;
  opening: number | null;
  closing: number | null;
  inflows: number;
  outflows: number;
  of_which_repayments: number;
  events: number;
  low: number | null;
  low_on: string | null;
};
type Summary = {
  months: Record<string, Monthly>;
  pending: number;
  review: number;
  duplicates: number;
  unusable_balances: { account: string; reason: string }[];
  total_debt: number | null;
  liquid: number | null;
  budgets: (Budget & { spent: number; remaining: number; over: boolean; base_limit?: number })[];
  goals:
    (Goal & { remaining: number; status: string; monthly_needed: number | null; months_left: number })[];
  upcoming: Event[];
  forecast: Record<string, Window>;
  due_today: { name: string; amount: number }[];
};
function blank(ym: string): Summary {
  return {
    months: { [ym]: emptyMonth() },
    pending: 0,
    review: 0,
    duplicates: 0,
    unusable_balances: [],
    total_debt: null,
    liquid: null,
    budgets: [],
    goals: [],
    upcoming: [],
    forecast: {},
    due_today: [],
  };
}
function forecast(data: Summary, today: string) {
  const events = data.upcoming.filter((e) =>
    e.direct_cash_flow && e.status === "planned" && e.date > today
  );
  const uncertain = data.upcoming.filter((e) => e.direct_cash_flow && e.status === "review");
  let n = 0,
    inflows = 0,
    outflows = 0,
    repaid = 0,
    closing = data.liquid,
    low = closing,
    low_on = low !== null ? today : null;
  for (const horizon of [30, 60, 90]) {
    const through = shift(today, horizon);
    while (n < events.length && events[n].date <= through) {
      const e = events[n++];
      inflows = plus(inflows, Math.max(0, e.amount));
      outflows = plus(outflows, Math.max(0, -e.amount));
      if (e.kind === "repayment") repaid = plus(repaid, -e.amount);
      if (closing !== null && low !== null) {
        closing = plus(closing, e.amount);
        if (closing < low) {
          low = closing;
          low_on = e.date;
        }
      }
    }
    const blocked = uncertain.some((x) => x.date <= through);
    data.forecast[String(horizon)] = {
      through,
      opening: data.liquid,
      closing: blocked ? null : closing,
      inflows,
      outflows,
      of_which_repayments: repaid,
      events: n,
      low: blocked ? null : low,
      low_on: blocked ? null : low_on,
    };
  }
}

export function calculate(accounts: Account[], rows: Row[], p: Plan, today: string) {
  validatePlan(p, accounts, today);
  const ym = today.slice(0, 7), currencies: Record<string, Summary> = Object.create(null);
  const debts: Debt[] = [], subscriptions: Cycle[] = [], warnings: string[] = [];
  const owners = new Map(accounts.map((a) => [a.account, a]));
  const byId = new Map<string, Row>(),
    latest = new Map<string, string>(),
    history = new Map<string, Row[]>();
  for (const a of accounts) currencies[a.currency] ??= blank(ym);
  for (const t of rows) {
    if (t.status === "ignored") continue;
    const data = currencies[t.currency];
    requireOK(
      data && owners.get(t.account)?.currency === t.currency && money(t.amount) && day(t.date) &&
        !byId.has(t.id),
      "desk_source",
    );
    byId.set(t.id, t);
    if (t.status === "pending") {
      data.pending++;
      continue;
    }
    if (
      t.status !== "booked" || t.date > today || !t.amount || t.kind === "purchase" && t.amount > 0 ||
      ["income", "refund"].includes(t.kind) && t.amount < 0
    ) {
      data.review++;
      continue;
    }
    if ((latest.get(t.account) ?? "") < t.date) latest.set(t.account, t.date);
    const m = data.months[t.date.slice(0, 7)] ??= emptyMonth();
    m.booked++;
    if (t.kind === "income") m.income = plus(m.income, t.amount);
    if (t.kind === "purchase" || t.kind === "refund") {
      const label = t.category || "Uncategorized";
      m.spending = plus(m.spending, -t.amount);
      m.categories[label] = plus(m.categories[label] || 0, -t.amount);
      if (t.kind === "purchase" && t.merchant && !/^(unknown|unbekannt|…)$/i.test(t.merchant)) {
        const key = JSON.stringify([t.account, fold(t.merchant)]);
        const items = history.get(key) || [];
        items.push(t);
        history.set(key, items);
      }
    }
  }
  for (const [iso, data] of Object.entries(currencies)) {
    let cash = 0, available = true, liquid = 0, known = true, debt = 0;
    for (const a of accounts.filter((a) => a.currency === iso)) {
      const stamp = a.as_of, value = a.balance;
      const reason = a.unconfirmed
        ? "unconfirmed"
        : !day(stamp) || !money(value)
        ? "unknown"
        : stamp > today
        ? "future"
        : stamp < (latest.get(a.account) ?? "")
        ? "newer_bookings"
        : days(stamp, today) > p.max_age_days
        ? "stale"
        : "";
      if (reason) data.unusable_balances.push({ account: a.account, reason });
      const direct = ["cash", "wallet"].includes(a.kind), liability = ["loan", "card"].includes(a.kind);
      if (direct) {
        cash++;
        if (reason) available = false;
        else liquid = plus(liquid, value!);
      }
      if (direct || liability) {
        if (reason) known = false;
        else debt = plus(debt, Math.max(0, -value!));
        if (liability || value !== null && value < 0) {
          debts.push({
            account: a.account,
            currency: iso,
            kind: a.kind,
            as_of: stamp,
            owed: reason ? null : Math.max(0, -value!),
            last_known_owed: money(value) ? Math.max(0, -value) : null,
          });
        }
      }
    }
    data.liquid = cash && available ? liquid : null;
    data.total_debt = known ? debt : null;
    const limits = new Map<string, Budget>();
    for (const b of p.budgets) {
      if (b.currency !== iso || b.month !== undefined && b.month !== ym) continue;
      if (!limits.has(fold(b.category)) || b.month) limits.set(fold(b.category), b);
    }
    for (const b of [...limits.values()].sort((a, b) => a.category.localeCompare(b.category))) {
      const spent = Object.entries(data.months[ym].categories).filter(([k]) =>
        fold(k) === fold(b.category)
      ).reduce((n, [, v]) => plus(n, v), 0);
      const limit = plus(b.limit, b.carry_in ?? 0);
      data.budgets.push({
        ...b,
        month: ym,
        limit,
        spent,
        remaining: plus(limit, -spent),
        over: spent > limit,
        ...(b.carry_in !== undefined ? { base_limit: b.limit } : {}),
      });
    }
    for (const g of p.goals.filter((g) => g.currency === iso)) {
      const remaining = Math.max(0, g.target - g.saved),
        months = g.due < today ? 0 : month(g.due) - month(today) + 1;
      data.goals.push({
        ...g,
        remaining,
        months_left: months,
        status: !remaining ? "reached" : months ? "active" : "overdue",
        monthly_needed: !remaining ? 0 : months ? Math.ceil(remaining / months) : null,
      });
    }
    data.goals.sort((a, b) => a.due.localeCompare(b.due) || a.name.localeCompare(b.name));
  }
  const cycles = new Map<string, Cycle>();
  for (const s of p.recurring) {
    if (s.end && s.end < today || s.frequency === "once" && s.next < today) continue;
    const a = owners.get(s.account)!, data = currencies[a.currency], direct = a.kind !== "card";
    const key = JSON.stringify([s.account, fold(s.merchant || s.name)]);
    let sub: Cycle | undefined;
    if (s.kind === "subscription") {
      sub = {
        account: s.account,
        currency: a.currency,
        name: s.name,
        frequency: s.frequency,
        status: "confirmed",
        planned: -s.amount,
        direct_cash_flow: direct,
      };
      cycles.set(key, sub);
      subscriptions.push(sub);
    }
    for (const d of occurrences(s, today, shift(today, 90))) {
      const status = d === s.matched_date
        ? (match(s, byId.get(s.matched_id!), d) ? "matched" : "review")
        : d === today
        ? "due_today"
        : "planned";
      data.upcoming.push({
        name: s.name,
        date: d,
        account: s.account,
        amount: s.amount,
        kind: s.kind,
        frequency: s.frequency,
        status,
        direct_cash_flow: direct,
      });
      if (status === "matched" || status === "review") continue;
      if (sub) sub.next_90d ??= d;
      if (!direct) continue;
      if (d === today) data.due_today.push({ name: s.name, amount: s.amount });
      else if (s.debt) {
        const target = debts.find((x) => x.account === s.debt)!;
        target.repayments_90d = plus(target.repayments_90d ?? 0, -s.amount);
        if (!target.next_repayment_90d || target.next_repayment_90d > d) target.next_repayment_90d = d;
      }
    }
  }
  for (const [key, charges] of history) {
    const sorted = charges.sort((a, b) => a.date.localeCompare(b.date) || b.amount - a.amount);
    const last = sorted[sorted.length - 1], prev = sorted[sorted.length - 2];
    let existing = cycles.get(key);
    if (!existing) {
      if (sorted.length < 3) continue;
      const recent = sorted.slice(-3), first = recent[0].date;
      const frequency = ["weekly", "monthly", "quarterly", "yearly"].find((f) => {
        const tolerance = f === "weekly" ? 1 : 3;
        return recent.every((t, i) => Math.abs(days(nth(first, f, i), t.date)) <= tolerance) &&
          today <= shift(nth(first, f, 3), tolerance);
      });
      if (!frequency) continue;
      existing = {
        account: last.account,
        name: fold(last.merchant).replace(/\S+@\S+|\S*\d{4,}\S*/g, "…").slice(0, 64),
        currency: last.currency,
        status: "candidate",
        frequency,
      };
      subscriptions.push(existing);
    }
    Object.assign(existing, {
      last_seen: last.date,
      last_charge: -last.amount,
      previous_charge: prev ? -prev.amount : null,
      observations: sorted.length,
      change: prev ? prev.amount - last.amount : null,
    });
  }
  for (const [iso, data] of Object.entries(currencies)) {
    data.upcoming.sort((a, b) =>
      a.date.localeCompare(b.date) || a.amount - b.amount || a.account.localeCompare(b.account) ||
      a.name.localeCompare(b.name)
    );
    forecast(data, today);
    const warn = (key: string) => warnings.push(iso + ":" + key);
    if (data.unusable_balances.length) warn("unusable_balances");
    if (data.pending) warn("pending");
    if (data.review) warn("review");
    if (data.due_today.length) warn("due_today");
    if (data.liquid === null) warn("liquidity_unknown");
    if (
      debts.some((d) =>
        d.currency === iso && ["card", "loan"].includes(d.kind) && d.owed !== 0 && !d.repayments_90d
      )
    ) warn("check_debt_schedule");
    if (!data.forecast["90"].events) warn("no_planned_flows_90d");
    if (data.budgets.some((b) => b.over)) warn("over_budget");
    if (data.goals.some((g) => g.status === "overdue")) warn("goal_overdue");
    if (data.upcoming.some((e) => e.status === "review")) warn("schedule_review");
    const low = data.forecast["90"].low;
    if (low !== null && low < 0) warn("negative_liquidity");
  }
  if (accounts.some((a) => !a.as_of)) warnings.push("inventory_incomplete");
  return { currencies, as_of: today, debts, subscriptions, warnings };
}
