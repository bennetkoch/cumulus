// Closed-day book values only. A live available amount can include credit.
// Internal digests never leave the encrypted engine; expose only baselineView.
import { supportedCurrency, type Transaction } from "./enable.ts";
const DAY = 86400000;
const local = new Intl.DateTimeFormat("sv-SE", {
  timeZone: "Europe/Berlin",
  year: "numeric",
  month: "2-digit",
  day: "2-digit",
});
const today = (time: number) => local.format(time);
const shift = (date: string, n: number) =>
  new Date(Date.parse(date) + n * DAY).toISOString().slice(0, 10);
const validDay = (x: unknown): x is string =>
  typeof x === "string" && /^20\d\d-\d\d-\d\d$/.test(x) &&
  Number.isFinite(Date.parse(x)) && shift(x, 0) === x;
const validTime = (x: unknown): x is string =>
  typeof x === "string" &&
  /^20\d\d-\d\d-\d\dT\d\d:\d\d(?::\d\d(?:\.\d{1,6})?)?(?:Z|[+-]\d\d:\d\d)$/
    .test(x) &&
  validDay(x.slice(0, 10)) && Number.isFinite(Date.parse(x));
const money = (x: unknown): x is number =>
  typeof x === "number" && Number.isSafeInteger(x) && Math.abs(x) < 1e15;
function requireValue(ok: unknown): asserts ok {
  if (!ok) throw new Error("baseline");
}

export type AnchorInput = {
  amount: number;
  currency: string;
  kind: "booked" | "available";
  source: "statement" | "bank_app" | "api";
  as_of: string;
  observed_at?: string | null;
};
type Reason =
  | "available_only"
  | "awaiting_closed_day"
  | "unverified_history"
  | "incomplete_history"
  | "missing_id"
  | "conflicting_id"
  | "direction"
  | "currency"
  | "late_posting"
  | "stale"
  | "expired"
  | "reconcile"
  | "balance_mismatch"
  | "recheck";
export type Baseline = AnchorInput & {
  account: string;
  confirmed_at: string;
  review_by: string;
  derived: number | null;
  through: string | null;
  reason: Reason | null;
  cursor: string;
  cursorDay: string;
};
export type Coverage = {
  from: string;
  until: string;
  checkedAt: string;
  reason: Reason | null;
  result?: { anchor: string; cursor: string; through: string; derived: number };
};
type Source = {
  account: string;
  currency: string;
  last: string | null;
  expires: string;
  transactions: Transaction[];
  ambiguousDirection?: boolean;
  excluded?: boolean;
  issue?: string | null;
  balance?: number | null;
  as_of?: string | null;
  baseline?: Baseline;
  coverage?: Coverage;
  balanceMeta?: { selected?: string | null };
};
type Pull = {
  transactions: Transaction[];
  ambiguousDirection?: boolean;
  excluded?: boolean;
  balance: number | null;
  as_of: string | null;
  history?: {
    from: string;
    through: string;
    complete: boolean;
    pages: number;
    flags: string[];
  };
  balanceMeta?: { selected?: string | null };
};
function blocked(src: Source, b: Baseline, now: number): Reason | null {
  if (src.account !== b.account || src.currency !== b.currency) {
    return "currency";
  }
  if (b.kind !== "booked") return "available_only";
  if (b.reason === "balance_mismatch" || b.reason === "late_posting") {
    return b.reason;
  }
  if (today(now) >= b.review_by) return "reconcile";
  if (
    !validTime(src.expires) || Date.parse(src.expires) <= now ||
    src.issue === "Abruf beendet" || src.issue === "Freigabe abgelaufen"
  ) return "expired";
  if (src.ambiguousDirection || src.issue === "Buchungsrichtung prüfen") {
    return "direction";
  }
  if (src.excluded || src.issue === "Weitere Währungen prüfen") {
    return "currency";
  }
  if (src.issue && src.issue !== "Saldo prüfen") return "incomplete_history";
  if (
    !validTime(src.last) || Date.parse(src.last) > now + 60000 ||
    now - Date.parse(src.last) > DAY
  ) return "stale";
  return null;
}
// Compare complete closed-day sets, independent of response order and page boundaries.
async function cursor(rows: Transaction[], from: string, end: string) {
  const keys = rows.filter((t) =>
    t.date >= from && t.date <= end && t.bank_status === "BOOK"
  )
    .map((t) => JSON.stringify([t.date, t.id, t.amount, t.status])).sort();
  const bytes = new TextEncoder().encode(JSON.stringify(keys));
  const digest = await crypto.subtle.digest("SHA-256", bytes);
  return Array.from(
    new Uint8Array(digest),
    (x) => x.toString(16).padStart(2, "0"),
  ).join("");
}
export function historyStart(src: Source, since: string, now = Date.now()) {
  const b = src.baseline;
  if (!b || b.kind !== "booked" || b.review_by <= today(now)) return since;
  const from = shift(b.as_of, -7);
  return since < from ? since : from;
}
export async function createBaseline(
  src: Source,
  input: AnchorInput,
  now = Date.now(),
  confirmedAt = now,
): Promise<Baseline> {
  requireValue(
    input && money(input.amount) && input.currency === src.currency &&
      /^[A-Z]{3}$/.test(input.currency) &&
      supportedCurrency(input.currency) && validDay(input.as_of) &&
      confirmedAt <= now && Number.isSafeInteger(confirmedAt),
  );
  const closed = input.kind === "booked";
  requireValue(closed || input.kind === "available");
  requireValue(
    input.source === "bank_app" || input.source === "statement" ||
      (input.source === "api" && closed &&
        src.balanceMeta?.selected === "CLBD" && src.as_of === input.as_of &&
        src.balance === input.amount),
  );
  if (closed) {
    requireValue(input.as_of < today(confirmedAt) && input.observed_at == null);
  } else {requireValue(
      validTime(input.observed_at) &&
        Date.parse(input.observed_at) <= confirmedAt &&
        today(Date.parse(input.observed_at)) === input.as_of,
    );}
  const b: Baseline = {
    account: src.account,
    amount: input.amount,
    currency: input.currency,
    kind: input.kind,
    source: input.source,
    as_of: input.as_of,
    observed_at: closed
      ? null
      : new Date(Date.parse(input.observed_at!)).toISOString(),
    confirmed_at: new Date(confirmedAt).toISOString(),
    review_by: shift(input.as_of, 30),
    cursor: closed
      ? await cursor(src.transactions, shift(input.as_of, -7), input.as_of)
      : "",
    cursorDay: input.as_of,
    reason: null,
    derived: null,
    through: null,
  };
  b.reason = blocked(src, b, now) ?? "unverified_history";
  return b;
}
// Call before merging the new page set. Never increment a saved running total.
// The whole interval is replayed, once per stable booked ID and account.
export async function trackCoverage(
  src: Source,
  since: string,
  until: string,
  p: Pull,
  now = Date.now(),
): Promise<Coverage> {
  const c: Coverage = {
    from: since,
    until,
    checkedAt: new Date(now).toISOString(),
    reason: null,
  };
  const fail = (reason: Reason): Coverage => ({ ...c, reason });
  const b = src.baseline;
  if (!b || b.kind !== "booked") return c;
  if (
    b.account !== src.account || b.currency !== src.currency || p.excluded ||
    src.excluded
  ) return fail("currency");
  if (src.ambiguousDirection || p.ambiguousDirection) return fail("direction");
  if (today(now) >= b.review_by) return fail("reconcile");
  const start = shift(b.as_of, -7), through = shift(today(now), -1);
  const h = p.history;
  if (h?.flags?.includes("missing_reference")) return fail("missing_id");
  if (h?.flags?.includes("duplicate_reference")) return fail("conflicting_id");
  if (h?.flags?.includes("direction")) return fail("direction");
  if (h?.flags?.includes("excluded_currency")) return fail("currency");
  if (
    !h || !validDay(since) || !validDay(until) || since > start ||
    until < through || h.from !== since || h.through !== until ||
    h.complete !== true || !Number.isSafeInteger(h.pages) || h.pages < 1 ||
    h.pages > 50 || !Array.isArray(h.flags) || h.flags.length
  ) {
    return fail("incomplete_history");
  }
  const rows = p.transactions,
    ids = new Set<string>(),
    states = new Set<string>();
  let sum = BigInt(b.amount), close = sum;
  const reconcile = p.balanceMeta?.selected === "CLBD" && validDay(p.as_of) &&
    p.as_of >= b.as_of && p.as_of <= through;
  for (const t of rows) {
    if (!validDay(t.date)) return fail("incomplete_history");
    if (t.bank_status === "BOOK" && (t.date < since || t.date > until)) {
      return fail("incomplete_history");
    }
    if (t.date < start) continue;
    if (t.bank_status !== "BOOK") {
      if (!["HOLD", "PDNG", "SCHD", "RJCT", "CNCL"].includes(t.bank_status)) {
        return fail("incomplete_history");
      }
      if (t.id) states.add(t.id);
      continue;
    }
    if (!t.id || !t.id.trim()) return fail("missing_id");
    if (ids.has(t.id)) return fail("conflicting_id");
    ids.add(t.id);
    if (t.date <= b.as_of || t.date > through) continue;
    if (t.status !== "booked" || !money(t.amount) || t.amount === 0) {
      return fail("incomplete_history");
    }
    sum += BigInt(t.amount);
    if (reconcile && t.date <= p.as_of!) close += BigInt(t.amount);
  }
  if ([...states].some((id) => ids.has(id))) return fail("conflicting_id");
  if (reconcile && (!money(p.balance) || BigInt(p.balance) !== close)) {
    return fail("balance_mismatch");
  }
  if (await cursor(rows, start, b.cursorDay) !== b.cursor) {
    return fail("late_posting");
  }
  if (through <= b.as_of) return fail("awaiting_closed_day");
  // A once-seen booked row must not disappear or change on a full replay.
  const records = new Map(
    rows.filter((t) => t.bank_status === "BOOK").map((t) => [t.id, t]),
  );
  for (const t of src.transactions) {
    if (t.bank_status !== "BOOK" || t.date <= b.as_of || t.date > through) {
      continue;
    }
    const item = records.get(t.id);
    if (!item || item.amount !== t.amount || item.date !== t.date) {
      return fail("late_posting");
    }
  }
  if (!money(Number(sum))) return fail("recheck");
  c.result = {
    anchor: b.confirmed_at,
    cursor: await cursor(rows, start, through),
    through,
    derived: Number(sum),
  };
  return c;
}
export async function refreshBaseline(
  src: Source,
  now = Date.now(),
): Promise<Baseline> {
  const b = src.baseline, c = src.coverage;
  requireValue(b);
  const result = c?.result;
  const reason = blocked(src, b, now) ?? c?.reason ??
    (!result || result.anchor !== b.confirmed_at ||
        !c || !validTime(c.checkedAt) || !src.last ||
        Math.abs(Date.parse(src.last) - Date.parse(c.checkedAt)) > 60000 ||
        Date.parse(c.checkedAt) < Date.parse(b.confirmed_at) ||
        result.through !== shift(today(now), -1)
      ? "unverified_history"
      : null);
  if (reason || !result) {
    return {
      ...b,
      reason: reason ?? "unverified_history",
      derived: null,
      through: null,
    };
  }
  // The ledger merge preserves altered references for manual review. Make
  // sure its final booked set still agrees with this pull before publishing.
  const merged = await cursor(
    src.transactions,
    shift(b.as_of, -7),
    result.through,
  );
  if (merged !== result.cursor) {
    return { ...b, reason: "conflicting_id", derived: null, through: null };
  }
  return {
    ...b,
    reason: null,
    derived: result.derived,
    through: result.through,
    cursor: result.cursor,
    cursorDay: result.through,
  };
}
export function baselineView(src: Source, now = Date.now()) {
  const b = src.baseline;
  if (!b || b.account !== src.account || b.currency !== src.currency) {
    return null;
  }
  const c = src.coverage, r = c?.result;
  const reason = blocked(src, b, now) ?? b.reason ??
    (!b.through || b.through !== shift(today(now), -1) ||
        !c || c.reason || !r || r.anchor !== b.confirmed_at ||
        r.cursor !== b.cursor || r.derived !== b.derived ||
        r.through !== b.through || !validTime(c.checkedAt) || !src.last ||
        Math.abs(Date.parse(src.last) - Date.parse(c.checkedAt)) > 60000
      ? "recheck"
      : null);
  return {
    kind: b.kind,
    source: b.source,
    amount: b.amount,
    currency: b.currency,
    as_of: b.as_of,
    observed_at: b.observed_at ?? null,
    confirmed_at: b.confirmed_at,
    review_by: b.review_by,
    reason,
    derived: reason ? null : b.derived,
    through: reason ? null : b.through,
  };
}
