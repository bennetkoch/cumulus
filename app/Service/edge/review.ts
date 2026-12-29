// Encrypted feed projection. No balances, IDs from the bank, policy records or
// write operations leave this module. The owner snapshot authenticates the
// monthly rule anchors, protected decisions and latest verified card period.
import { classify, type Decision, flow, type Input } from "./classify.ts";
import type { PayProof } from "./reporting.ts";

type Previous = {
  id: string;
  sig: string;
  status: string;
  bank_status: string | null;
  kind: string;
  category: string;
  reasons: string[];
  locked: boolean;
};
type Rule = {
  category: string;
  kind: string;
  start: number;
  end: number;
  low: number;
  high: number;
  examples: string[];
  since: string;
};
export type Policy = {
  v: 1;
  revision: number;
  enabled: boolean;
  rows: Previous[];
  confirmed_flows: Record<string, Rule>;
  batches: string[];
  card: { end: string; closing: number } | null;
  owner_parties?: string[];
  reserved_notes?: string[];
};
type Bill = {
  key: string;
  balance: number;
  as_of: string;
  verification?: { start: string; opening: number; summary: boolean };
  transactions: {
    id: null;
    date: string;
    merchant: string;
    amount: number;
    status: string;
  }[];
};
type Feed = {
  generated: string;
  accounts: {
    account: string;
    currency: string;
    kind?: string;
    transactions: (Omit<Input, "kind" | "currency" | "account" | "code"> & {possibleReplacement?: true})[];
  }[];
  statements: Bill[];
  paypalProof?: PayProof;
};
type Row = Decision & {
  id: string;
  account: string;
  currency: string;
  date: string;
  merchant: string;
  amount: number;
  source: "enable" | "mail";
  known: boolean;
  bank_status?: string;
  stable: boolean;
};
type Item = {
  row: Row;
  full: string;
  old?: Previous;
  input?: Input;
  protect: boolean;
  party?: string;
};

function check(value: unknown): asserts value {
  if (!value) throw new Error("review_input");
}
const day = (date: string) => {
  const t = Date.parse(date);
  return /^20\d\d-\d\d-\d\d$/.test(date) && Number.isFinite(t) &&
      new Date(t).toISOString().slice(0, 10) === date
    ? t / 86400000
    : NaN;
};
const hash = /^[a-f0-9]{64}$/;
const money = (n: number) => Number.isSafeInteger(n) && Math.abs(n) < 1e15;
const hard = new Set([
  "id_conflict",
  "provider_status_changed",
  "possible_duplicate",
  "overlap",
  "date_or_amount",
]);
const pending = new Set(["HOLD", "PDNG", "SCHD"]);
const reasons = (...keys: string[]): Decision => ({
  kind: "other",
  category: "",
  status: "review",
  reasons: [...new Set(keys)],
  rule: "review",
});
const booked = (kind: string, category: string, rule: string): Decision => ({
  kind,
  category,
  rule,
  status: "booked",
  reasons: [],
});

// Reproduce ledger.py's compact, ASCII-escaped JSON and full hash at the join.
// A 16-digit display prefix alone is never sufficient evidence of identity.
const utf8 = new TextEncoder();
async function tag(...values: unknown[]) {
  const json = JSON.stringify(values).replace(
    /[\x7f-\uffff]/g,
    (c) => "\\u" + c.charCodeAt(0).toString(16).padStart(4, "0"),
  );
  const digest = await crypto.subtle.digest("SHA-256", utf8.encode(json));
  return [...new Uint8Array(digest)].map((x) => x.toString(16).padStart(2, "0"))
    .join("");
}
function clean(name: string) {
  const value = name.trim().replace(/\s+/gu, " ").replace(
    /[\p{C}\p{Zl}\p{Zp}]/gu,
    "",
  )
    .replace(
      /\S+@\S+|\b[A-Za-z]{2}\d\d(?: ?[A-Z0-9]){11,30}\b|(?:\d[ -]?){6,}/g,
      "…",
    );
  return [...value].slice(0, 90).join("").trim() || "Unknown";
}
const fold = (s: string) =>
  s.toLowerCase().replaceAll("ß", "ss").replaceAll("ς", "σ");
const stamp = (row: Row) => tag(row.date, row.amount, row.merchant);
const party = (row: Row) =>
  tag("credit-rule-v1", row.account, row.currency, fold(row.merchant));
const mark = (t: Item, d: Decision) => Object.assign(t.row, d);
function conflict(t: Item, ...keys: string[]) {
  if (t.old?.status === "ignored") return;
  mark(t, reasons(...keys));
  t.protect = true;
}
async function restore(t: Item, known: Map<string, Previous>) {
  const previous = known.get(t.full);
  if (!previous) return;
  t.old = previous;
  const row = t.row;
  row.known = true;
  check(
    ["review", "pending", "booked", "ignored"].includes(previous.status) &&
      ["other", "income", "purchase", "refund", "repayment", "transfer"]
        .includes(previous.kind) &&
      Array.isArray(previous.reasons) &&
      typeof previous.category === "string" &&
      typeof previous.locked === "boolean",
  );
  mark(t, {
    kind: previous.kind,
    status: previous.status as Decision["status"],
    category: previous.category,
    reasons: [...previous.reasons],
    rule: "ledger",
  });
  t.protect = true;
  if (previous.status === "ignored") return;
  if (previous.sig !== await stamp(row)) return conflict(t, "id_conflict");
  const bank = t.input;
  if (bank) {
    const settled = previous.status === "pending" &&
      pending.has(previous.bank_status || "") &&
      bank.bank_status === "BOOK" && bank.status !== "pending" &&
      !previous.locked;
    if (
      !settled &&
      ((previous.bank_status != null &&
        bank.bank_status !== previous.bank_status) ||
        (previous.status === "booked" &&
          (bank.bank_status !== "BOOK" || bank.status === "pending")))
    ) {
      return conflict(t, "provider_status_changed");
    }
    if (settled) {
      t.protect = false;
      return;
    }
  }
  t.protect = previous.locked || previous.status !== "review" ||
    previous.reasons.some((k) => hard.has(k));
}

// Verify complete, non-overlapping periods forwards from an independently
// confirmed closing amount. Missing/old email evidence never creates cash.
function attested(bills: Bill[], card: Policy["card"], today: string) {
  const trusted = new Set<Bill>();
  if (!card || !Number.isFinite(day(card.end)) || !money(card.closing)) {
    return trusted;
  }
  if (bills.some((b) => b.as_of === card.end && b.balance !== card.closing)) {
    return trusted;
  }
  let end = day(card.end), balance = card.closing;
  const sorted = [...bills].sort((a, b) => a.as_of.localeCompare(b.as_of));
  for (let i = 0; i < sorted.length; i++) {
    const b = sorted[i], v = b.verification;
    if (b.as_of <= card.end) continue;
    if (
      !v || v.summary !== true || !money(v.opening) || v.opening !== balance ||
      day(v.start) !== end + 1 || !(day(b.as_of) >= day(v.start)) ||
      b.as_of > today ||
      day(b.as_of) - end > 63 || !money(b.balance) ||
      b.transactions.length > 500
    ) break;
    // A later overlapping document invalidates the older candidate as well.
    if (
      sorted.slice(i + 1).some((next) =>
        next.as_of === b.as_of ||
        (next.verification && next.verification.start <= b.as_of)
      )
    ) break;
    let sum = v.opening;
    for (const line of b.transactions) {
      if (
        !money(line.amount) || line.id !== null || line.status !== "review" ||
        !(day(line.date) <= day(b.as_of)) ||
        !Number.isSafeInteger(sum += line.amount)
      ) return trusted;
    }
    if (sum !== b.balance) break;
    trusted.add(b);
    end = day(b.as_of);
    balance = b.balance;
  }
  return trusted;
}

const payIn =
  /^(zahlung per lastschrift|einzahlung|lastschrifteinzug|zahlungseingang|ausgleich)$/i;
const issuer = /^advanzia bank s\.?a\.?$/i;
function classifyCard(t: Item, start: string) {
  const row = t.row, m = row.merchant;
  if (row.date < start) {
    if (row.amount > 0) {
      mark(t, {
        ...reasons("date_or_amount"),
        rule: "early_credit",
        kind: payIn.test(m) ? "repayment" : "other",
        category: payIn.test(m)
          ? "Tilgung · Stichtag offen"
          : "Gutschrift · Stichtag offen",
      });
    }
    return;
  }
  if (row.amount > 0 && payIn.test(m)) {
    mark(t, booked("repayment", "Kreditkartentilgung", "statement_repayment"));
  }
  if (row.amount >= 0) return;
  if (/^sollzinsen$/i.test(m)) {
    mark(t, booked("purchase", "Kreditzinsen", "statement_interest"));
  } else if (
    /^amazon\b/i.test(m) &&
    !/\b(paypal|revolut|erstattung|refund|transfer|retoure|storno|aufladung)\b/i
      .test(m)
  ) {
    mark(t, booked("purchase", "Einkauf · Amazon", "statement_retail"));
  } else if (/^revolut[.*]+[0-9]{2,6}[.* /]+dublin$/i.test(m)) {
    mark(t, {
      ...reasons("check_flow"),
      rule: "funding_question",
      category: "Revolut · Ziel prüfen",
    });
  }
}
async function statements(
  feed: Feed,
  p: Policy,
  known: Map<string, Previous>,
  today: string,
) {
  const batchSet = new Set(p.batches);
  const trusted = attested(feed.statements, p.card, today);
  const rows: Item[] = [];
  const signatures = new Map<string, Item>();
  for (const b of feed.statements) {
    check(hash.test(b.key) && b.transactions.length <= 500);
    const statement = await tag("advanzia", "statement", b.key);
    const mail = await tag("advanzia", "mail", b.key);
    const asStatement = batchSet.has(statement);
    const source = asStatement ? "statement" : "mail",
      batch = asStatement ? statement : mail;
    const overlap = asStatement && batchSet.has(mail);
    for (const [i, x] of b.transactions.entries()) {
      check(
        x.status === "review" && x.id === null && money(x.amount) &&
          Number.isFinite(day(x.date)),
      );
      const full = await tag("advanzia", source, ["file", batch, i]);
      const row: Row = {
        id: full.slice(0, 16),
        account: "advanzia",
        currency: "EUR",
        date: x.date,
        merchant: clean(x.merchant),
        amount: x.amount,
        source: "mail",
        stable: false,
        known: false,
        ...reasons("source_review", "no_stable_id"),
      };
      const t: Item = { full, row, protect: false };
      await restore(t, known);
      rows.push(t);
      if (row.status === "ignored") continue;
      const sig = JSON.stringify([row.date, row.amount, fold(row.merchant)]);
      const other = signatures.get(sig);
      if (other) {
        if (!other.old?.locked) conflict(other, "possible_duplicate");
        if (!t.old?.locked) conflict(t, "possible_duplicate");
      } else signatures.set(sig, t);
      if (
        (overlap || (p.card && b.as_of <= p.card.end && !row.known)) &&
        !t.old?.locked
      ) conflict(t, "overlap");
      if (t.protect || !trusted.has(b) || !b.verification) continue;
      classifyCard(t, b.verification.start);
    }
  }
  return rows;
}

async function bank(
  feed: Feed,
  p: Policy,
  known: Map<string, Previous>,
  today: string,
) {
  const proof = new Map<string, PayProof[number] | null>();
  for (const entry of feed.paypalProof || []) {
    proof.set(entry.id, proof.has(entry.id) ? null : entry);
  }
  const accountSet = new Set<string>();
  const rows: Item[] = [];
  const inputs: Input[] = [];
  const owners = new Set(p.owner_parties || []);
  const hasRules = Object.keys(p.confirmed_flows).length > 0;
  for (const a of feed.accounts) {
    check(!accountSet.has(a.account));
    accountSet.add(a.account);
    const occurrence = new Map<string, number>();
    for (const x of a.transactions) {
      check(
        money(x.amount) && Number.isFinite(day(x.date)) &&
          (x.id === null || typeof x.id === "string"),
      );
      const id = x.id?.trim() || "", merchant = clean(x.merchant);
      let full: string;
      if (id) full = await tag(a.account, "enable", ["bank", id]);
      else {
        const sig = await tag(
          a.account,
          "enable",
          x.date,
          x.amount,
          fold(merchant),
        );
        const pos = (occurrence.get(sig) || 0) + 1;
        occurrence.set(sig, pos);
        full = await tag(sig, pos);
      }
      const row: Row = {
        id: full.slice(0, 16),
        account: a.account,
        currency: a.currency,
        date: x.date,
        amount: x.amount,
        merchant,
        stable: !!id,
        bank_status: x.bank_status,
        known: false,
        source: "enable",
        ...reasons("check_flow"),
      };
      const input: Input = {
        account: a.account,
        currency: a.currency,
        kind: a.kind || "",
        id: x.id,
        date: x.date,
        amount: x.amount,
        merchant,
        status: x.status,
        bank_status: x.bank_status,
      };
      if (
        a.account === "paypal" && a.kind === "wallet" && a.currency === "EUR" &&
        id && x.id === id
      ) {
        const detail = proof.get(id);
        if (detail && detail.amount === x.amount && detail.date === x.date) {
          input.code = detail.code;
        }
      }
      const item: Item = { row, full, input, protect: false };
      await restore(item, known);
      if (x.possibleReplacement && !item.old?.locked && !row.reasons.some(r=>["id_conflict","provider_status_changed"].includes(r))) {
        conflict(item, "possible_duplicate");
      }
      if (
        ((hasRules || owners.size > 0) && x.amount > 0) ||
        (owners.size && x.amount < 0 && a.kind === "cash")
      ) item.party = await party(row);
      rows.push(item);
      // A locked decision or provider correction cannot supply the missing leg
      // of a newly inferred transfer, even when the amount happens to match.
      const blocked = item.protect &&
        !(item.row.status === "booked" && item.row.kind === "transfer");
      inputs.push(blocked ? { ...input, bank_status: "OTHR" } : input);
    }
  }
  const out = classify(inputs, today);
  const unique = new Map<string, Item>();
  for (const [index, t] of rows.entries()) {
    const d = out[index], old = unique.get(t.full);
    if (old) {
      // Do not let the blocked-input marker conceal a second provider
      // status for a protected ID, including a subsequent cancellation.
      const changed = old.input?.bank_status !== t.input?.bank_status ||
        old.input?.status !== t.input?.status;
      if (changed || d.rule !== "same_reference") {
        conflict(old, changed ? "provider_status_changed" : "id_conflict");
      }
      continue;
    }
    unique.set(t.full, t);
    if (t.protect) continue;
    if (d.reasons.includes("no_stable_id")) t.row.stable = false;
    if (d.reasons.some((k) => hard.has(k))) conflict(t, ...d.reasons);
    else if (t.party && owners.has(t.party) && d.status === "booked") {
      mark(t, reasons("check_flow"));
    } else if (
      !t.old || t.old.status === "pending" || d.rule.startsWith("paypal_") ||
      (d.status === "booked" && d.kind === "transfer") ||
      d.rule === "zero_event"
    ) mark(t, d);
  }
  return [...unique.values()];
}

function monthly(items: Item[], policy: Policy, today: string) {
  const broken = new Set<string>();
  const groups = new Map<string, Item[]>();
  for (const t of items) {
    const r = t.row;
    if (
      t.old &&
      (r.rule !== "ledger" || r.status === "ignored" ||
        r.reasons.some((k) => hard.has(k)))
    ) broken.add(t.full);
    if (
      !t.party || r.amount <= 0 || r.status === "ignored" ||
      !Object.hasOwn(policy.confirmed_flows, t.party)
    ) continue;
    const key = t.party + r.date.slice(0, 7);
    const group = groups.get(key) || [];
    group.push(t);
    groups.set(key, group);
  }
  for (const group of groups.values()) {
    if (group.length !== 1) continue;
    const t = group[0], r = t.row;
    if (
      !t.party || !t.input || t.protect || r.status !== "review" || !r.stable ||
      t.input.bank_status !== "BOOK" ||
      t.input.status !== "booked" || r.date > today || r.reasons.length !== 1 ||
      r.reasons[0] !== "check_flow" ||
      /^(unknown|unbekannt|…)$/i.test(r.merchant)
    ) continue;
    const rule = policy.confirmed_flows[t.party],
      dayOfMonth = Number(r.date.slice(-2));
    if (
      !["income", "other"].includes(rule.kind) ||
      typeof rule.category !== "string" || !rule.category ||
      !/^20\d\d-(?:0[1-9]|1[0-2])$/.test(rule.since) ||
      !Array.isArray(rule.examples) || new Set(rule.examples).size < 3 ||
      rule.examples.some((k) => broken.has(k) || !hash.test(k)) ||
      (r.date.slice(0, 7) <= rule.since && !rule.examples.includes(t.full)) ||
      !(1 <= rule.start && rule.start <= dayOfMonth && dayOfMonth <= rule.end &&
        rule.end <= 31) ||
      !(0 < rule.low && rule.low <= r.amount && r.amount <= rule.high)
    ) continue;
    mark(t, booked(rule.kind, rule.category, "monthly_credit"));
  }
}

// Preserve the short question labels when delayed rows arrive, including
// while the Mac is offline. The mapping never leaves the encrypted engine.
function questions(
  items: Item[],
  policy: Policy,
  notes: Record<string, string>,
) {
  const reserved = new Set(policy.reserved_notes || []);
  const used = new Set([...reserved, ...Object.values(notes)]);
  let n = 0;
  for (const { row: r, old, input, party, full, protect } of items) {
    if (
      old || protect || !input || !r.stable || input.bank_status !== "BOOK" ||
      !["cash","wallet","card"].includes(input.kind) ||
      r.status !== "review" ||
      r.amount <= 0 || r.category || r.reasons.some((x) =>
        x !== "check_flow" && x !== "source_review"
      ) ||
      (r.account !== "paypal" && r.reasons.includes("source_review")) ||
      !r.reasons.includes("check_flow") || flow.test(fold(r.merchant)) ||
      /^(unknown|unbekannt|…)$/i.test(r.merchant) ||
      (party &&
        (Object.hasOwn(policy.confirmed_flows, party) ||
          policy.owner_parties?.includes(party)))
    ) continue;
    let label = notes[full];
    if (!label || reserved.has(label)) {
      label = "";
      while (n < 702) {
        const next =
          (n >= 26 ? String.fromCharCode(64 + Math.floor(n / 26)) : "") +
          String.fromCharCode(65 + n % 26);
        n++;
        const candidate = "Rückfrage " + next + " · Zweck offen";
        if (!used.has(candidate)) {
          label = candidate;
          used.add(label);
          notes[full] = label;
          break;
        }
      }
    }
    if (label) {
      r.category = label;
      r.rule = "review_note";
    }
  }
}
export async function review(
  feed: Feed,
  policy: Policy | null | undefined,
  notes?: Record<string, string>,
) {
  check(Number.isFinite(Date.parse(feed.generated)));
  const result = {
    active: false,
    as_of: feed.generated,
    base_revision: policy?.revision ?? 0,
    rules: 0,
    new_rows: 0,
    rows: [] as Row[],
  };
  if (!policy?.enabled) return result;
  check(
    policy.v === 1 && policy.enabled === true &&
      Number.isSafeInteger(policy.revision) && policy.revision >= 0,
  );
  const today = new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Berlin" })
    .format(new Date(feed.generated));
  const known = new Map<string, Previous>();
  for (const prev of policy.rows) {
    check(hash.test(prev.id) && !known.has(prev.id));
    known.set(prev.id, prev);
  }
  const items = await bank(feed, policy, known, today);
  monthly(items, policy, today);
  items.push(...await statements(feed, policy, known, today));
  if (notes) questions(items, policy, notes);
  const ids = new Set<string>();
  for (const t of items) {
    check(!ids.has(t.row.id));
    ids.add(t.row.id);
    result.rows.push(t.row);
    if (!t.row.known && t.row.status !== "ignored") result.new_rows++;
  }
  result.active = true;
  result.rules = Object.keys(policy.confirmed_flows).length;
  return result;
}
