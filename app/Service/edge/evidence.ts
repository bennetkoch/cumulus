// Dated observations are independent evidence. They never enter the ledger,
// the baseline engine, budget, forecast or the API balance selector.
import {
  type Account,
  day,
  fields,
  money,
  requireOK as check,
  validLabel,
} from "./planning.ts";
import { supportedCurrency } from "./enable.ts";
const types: Record<string, string[]> = {
  display: ["cash", "wallet"],
  available: ["cash", "wallet", "card"],
  wallet: ["wallet"],
  card: ["card"],
  debt: ["loan", "card"],
  pay_later: [],
  fund: ["investment"],
  pending: ["cash", "wallet", "card"],
  scheduled: ["cash", "wallet", "card"],
  unavailable: ["card", "loan", "cash", "wallet", "investment"],
};
// A point-in-time display. Neither the committed facility nor a planned draw
// is a deposit. Dates here are contractual dates, never settlement dates.
type LoanDisplay = {
  contracted: string;
  phase: "disbursement";
  rate_bps: number;
  ceiling: number;
  requested: number;
  payouts: { due: string; net: number }[];
  unknown_from: string;
};
export type Observation = {
  id: string;
  label: string;
  source: "bank_app" | "owner" | "statement";
  account: string | null;
  kind: string;
  currency: string;
  amount: number | null;
  start: string;
  end: string;
  reason:
    | "confirmed"
    | "identity"
    | "scope"
    | "separate"
    | "maintenance"
    | "awaiting";
  effective?: string;
  loan?: LoanDisplay;
};
const iso = (s: unknown): s is string =>
  typeof s === "string" &&
  /^20\d\d-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3}Z$/.test(s) &&
  Number.isFinite(Date.parse(s)) &&
  new Date(s).toISOString() === s;
export const signature = (x: Observation) =>
  JSON.stringify([
    x.label.normalize("NFKC").toLowerCase(),
    x.kind,
    x.currency,
    x.start,
    x.end,
    x.source,
    x.effective,
  ]);
function validate(x: Observation, accounts: Account[], now: string) {
  fields(
    x,
    "id label kind source account currency amount start end reason",
    "effective loan",
  );
  const type = x.kind,
    note = type === "unavailable",
    movement = ["pending", "scheduled"].includes(type);
  check(
    typeof type === "string" && Object.hasOwn(types, type) &&
      validLabel(x.label, 60) &&
      typeof x.id === "string" && /^[a-f0-9]{16}$/.test(x.id) &&
      typeof x.currency === "string" && supportedCurrency(x.currency) &&
      ["bank_app", "statement", "owner"].includes(x.source) &&
      iso(x.start) && iso(x.end) && x.start <= x.end &&
      Date.parse(x.end) <= Date.parse(now) &&
      Date.parse(x.end) - Date.parse(x.start) <= 86400000 &&
      (note
        ? x.amount === null && ["maintenance", "awaiting"].includes(x.reason)
        : money(x.amount) &&
          ["confirmed", "identity", "scope", "separate"].includes(x.reason)) &&
      (!["debt", "pay_later"].includes(type) || x.amount! <= 0) &&
      (!["fund", "wallet"].includes(type) || x.amount! >= 0) &&
      (movement ? day(x.effective) && !!x.amount : x.effective === undefined),
    "desk_evidence",
  );
  if (x.loan !== undefined) {
    const l = x.loan;
    fields(
      l,
      "contracted phase rate_bps ceiling requested payouts unknown_from",
    );
    const observed = x.end.slice(0, 10);
    check(
      x.kind === "debt" && x.reason === "confirmed" &&
        accounts.some((a) => a.account === x.account && a.kind === "loan") &&
        day(l.contracted) && l.contracted <= observed &&
        l.phase === "disbursement" &&
        Number.isInteger(l.rate_bps) && l.rate_bps >= 0 &&
        l.rate_bps <= 10000 &&
        money(l.ceiling) && l.ceiling > 0 && -x.amount! <= l.ceiling &&
        money(l.requested) && l.requested > 0 && l.requested <= l.ceiling &&
        Array.isArray(l.payouts) && l.payouts.length <= 120 &&
        day(l.unknown_from),
      "desk_evidence",
    );
    let previous = observed;
    let total = -x.amount!;
    for (const item of l.payouts) {
      fields(item, "due net");
      check(
        day(item.due) && item.due > previous && money(item.net) &&
          item.net >= 0 && item.net <= l.requested,
        "desk_evidence",
      );
      total += l.requested;
      check(total <= l.ceiling, "desk_evidence");
      previous = item.due;
    }
    check(l.unknown_from > previous, "desk_evidence");
  }
  if (x.account === null) {
    check(x.reason !== "confirmed" && !movement, "desk_evidence");
  } else {
    const a = accounts.find((a) => a.account === x.account);
    check(
      a && a.currency === x.currency && types[type].includes(a.kind) &&
        (note || x.reason === "confirmed"),
      "desk_account",
    );
  }
}
export type Changes = {
  added?: Observation[];
  matches?: Record<string, string>;
};
export function observations(
  input: Observation[] | undefined,
  changes: Changes | undefined,
  accounts: Account[],
  now: string,
) {
  const seed = input ?? [],
    edits = changes ?? {},
    all = [...seed, ...(edits.added ?? [])];
  const ids = new Set<string>(), seen = new Set<string>();
  check(all.length <= 500, "desk_limit");
  return all.flatMap((record, index) => {
    validate(record, accounts, now);
    const id = record.id;
    check(!ids.has(id), "desk_duplicate");
    ids.add(id);
    check(!seen.has(signature(record)), "desk_duplicate");
    seen.add(signature(record));
    const target = edits.matches?.[id];
    const row: Observation = target
      ? { ...record, account: target, reason: "confirmed" }
      : record;
    if (target) {
      check(
        !record.account &&
          ["identity", "scope", "separate"].includes(record.reason),
        "desk_evidence",
      );
      validate(row, accounts, now);
    }
    return [{ ...row, manual: index >= seed.length, matched: !!target }];
  }).sort((a, b) => b.end.localeCompare(a.end));
}
type Visible = ReturnType<typeof observations>[number];
export function editObservation(
  cmd: Record<string, unknown>,
  existing: Visible[],
  edits: Changes,
  accounts: Account[],
  stamp: string,
  next: () => string,
) {
  check(cmd.verified === true, "desk_evidence");
  if (cmd.op === "observe") {
    fields(
      cmd,
      "op verified label account kind source currency amount start end",
    );
    check(
      typeof cmd.kind === "string" &&
        ["available", "display", "fund", "wallet", "debt", "card", "pay_later"]
          .includes(cmd.kind),
      "desk_evidence",
    );
    const { op: _, verified: __, ...raw } = cmd;
    const x = {
      ...raw,
      id: next(),
      reason: cmd.account
        ? "confirmed"
        : cmd.kind === "fund"
        ? "separate"
        : "identity",
    } as Observation;
    validate(x, accounts, stamp);
    check(
      !existing.some((item) =>
        signature(item) === signature(x) ||
        x.account && item.account === x.account && x.kind === item.kind &&
          x.start <= item.end && x.end >= item.start
      ),
      "desk_duplicate",
    );
    (edits.added ??= []).push(x);
    return;
  }
  fields(cmd, "op verified id account");
  const row = existing.find((x) => x.id === cmd.id);
  check(row, "desk_conflict");
  if (cmd.op === "withdraw_observation") {
    check(row.manual && cmd.account === null && !row.matched, "desk_in_use");
    edits.added = edits.added?.filter((x) => x.id !== row.id);
    return;
  }
  check(
    cmd.op === "match_observation" && row.kind !== "unavailable",
    "desk_evidence",
  );
  if (cmd.account === null) {
    check(row.matched && edits.matches, "desk_conflict");
    delete edits.matches[row.id];
    return;
  }
  check(!row.account && typeof cmd.account === "string", "desk_evidence");
  validate(
    {
      ...Object.fromEntries(
        Object.entries(row).filter(([k]) => k !== "manual" && k !== "matched"),
      ),
      account: cmd.account,
      reason: "confirmed",
    } as Observation,
    accounts,
    stamp,
  );
  check(
    !existing.some((y) =>
      y.account === cmd.account && y.kind === row.kind && row.start <= y.end &&
      row.end >= y.start
    ),
    "desk_duplicate",
  );
  (edits.matches ??= {})[row.id] = cmd.account;
}
export function publicEvidence(rows: Visible[]) {
  // Never expose internal object IDs, edit flags or new owner fields.
  return rows.map((
    {
      label,
      source,
      account,
      kind,
      currency,
      amount,
      start,
      end,
      reason,
      effective,
      loan,
    },
  ) => ({
    label,
    source,
    account,
    kind,
    currency,
    amount,
    start,
    end,
    reason,
    ...(effective ? { effective } : {}),
    ...(loan
      ? {
        loan_display: {
          phase: loan.phase,
          rate_bps: loan.rate_bps,
          payouts: loan.payouts.map(({ due, net }) => ({ due, net })),
          unknown_from: loan.unknown_from,
        },
      }
      : {}),
  }));
}
