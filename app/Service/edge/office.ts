// The owner edits a durable overlay on the authenticated ledger, never provider data.
// Keep originals, file references, full rules and matching evidence out of agent responses.
import {
  type Account,
  calculate,
  categorize,
  day,
  days,
  fields,
  fold,
  groups,
  kinds,
  match,
  money,
  occurrences,
  type Plan,
  plus,
  requireOK as ok,
  type Row,
  validatePlan,
  validLabel,
} from "./planning.ts";
import type { Policy, review } from "./review.ts";
import { supportedCurrency } from "./enable.ts";
import { type Observation, type Changes, observations, publicEvidence, editObservation } from "./evidence.ts";
import type { feed } from "./engine.ts";

type Feed = ReturnType<typeof feed>;
type Decisions = Awaited<ReturnType<typeof review>>;
export type FileRef = { id: string; type: string; size: number; hash: string };
type Receipt = {
  id: string;
  date: string;
  currency: string;
  seller: string;
  amount: number;
  reference?: string;
  original?: string;
  archived?: boolean;
  files?: FileRef[];
};
type Link = { document: string; transaction: string; amount: number };
type Proposal = { account: string; amount: number; as_of: string; id: string };
export type Mobile = {
  evidence?: Observation[];
  rows: Row[];
  accounts: Account[];
  documents: Receipt[];
  allocations: Link[];
  plan: Plan;
  invoices: Record<string, unknown>[];
  proposals: Proposal[];
};
export type Seed = Policy & { mobile?: Mobile };
type Mark = { bound: string; mode: string; kind?: string; category?: string };
export type Office = {
  evidence?: Changes;
  revision: number;
  marks: Record<string, Mark>;
  documents: Record<string, Receipt>;
  links: Record<string, Link | null>;
  accounts: Account[];
  balances: Record<string, { amount: number; as_of: string; source: string }>;
  manual: Row[];
  plan?: Plan;
  paused?: boolean;
  frozen?: string[];
};
export const freshOffice = (): Office => ({
  revision: 0,
  marks: {},
  documents: {},
  links: {},
  accounts: [],
  balances: {},
  manual: [],
});
export const localDate = (stamp: string) =>
  new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Berlin" }).format(new Date(stamp));
const byId = (x: { id: string }, y: { id: string }) => x.id.localeCompare(y.id);
const validKey = (v: unknown): v is string => typeof v === "string" && /^[a-f0-9]{16}$/.test(v);
const identifier = () => crypto.randomUUID().replaceAll("-", "").slice(0, 16);
const linkId = (x: Link) => x.document + "." + x.transaction;
const hard = (t: Row) =>
  !!t.conflict || t.reasons.some((r) => ["id_conflict", "provider_status_changed"].includes(r));
const duplicate = (t: Row) => t.reasons.some((r) => ["overlap", "possible_duplicate"].includes(r));
const bound = (t: Row) =>
  JSON.stringify([
    t.source === "mail" ? "statement" : t.source,
    t.account,
    t.currency,
    t.date,
    t.amount,
    t.merchant,
    t.bank_status ?? null,
    duplicate(t),
    ...(t.nearby?.length?[t.nearby]:[]),
  ]);
const isValidAmount = (n: number, kind: string) =>
  money(n) && n !== 0 && kinds.includes(kind) &&
  (kind !== "purchase" || n < 0) && (!["income", "refund"].includes(kind) || n > 0);
const canLink = (d: Pick<Receipt, "amount" | "currency" | "archived">, t: Row) =>
  !d.archived && t.status === "booked" && d.currency === t.currency &&
  (d.amount > 0 && t.amount < 0 && t.kind === "purchase" ||
    d.amount < 0 && t.amount > 0 && t.kind === "refund") &&
  !hard(t);
function unique<T extends { id: string }>(items: T[]) {
  const idx = new Map<string, T>();
  for (const row of items) {
    ok(validKey(row.id) && !idx.has(row.id), "desk_source");
    idx.set(row.id, row);
  }
  return idx;
}
function assembleRows(seed: Mobile, feed: Feed, result: Decisions, o: Office, today: string) {
  const index = unique(seed.rows.map((t) => ({ ...t, explicit: !!t.category && !t.automatic } as Row)));
  const seen = new Set<string>();
  for (const raw of result.rows) {
    ok(validKey(raw.id) && !seen.has(raw.id), "desk_source");
    seen.add(raw.id);
    const prev = index.get(raw.id);
    if (raw.status === "ignored" && !prev) continue;
    ok(
      raw.known === !!prev && (!prev || prev.account === raw.account && prev.currency === raw.currency),
      "desk_source",
    );
    const conflict = raw.reasons.includes("id_conflict") ||
      raw.reasons.includes("provider_status_changed") ||
      !!(prev &&
        (prev.amount !== raw.amount || prev.date !== raw.date ||
          prev.merchant !== undefined && prev.merchant !== raw.merchant));
    if (prev) {
      if (raw.source === "enable") prev.bank_status = raw.bank_status ?? null;
      const merchant = prev.merchant ?? raw.merchant;
      prev.merchant = merchant;
      if (conflict) {
        prev.conflict = true;
        prev.status = "review";
        prev.reasons = [
          raw.reasons.includes("provider_status_changed") ? "provider_status_changed" : "id_conflict",
        ];
        continue;
      }
      if (
        raw.rule === "ledger" || prev.manual || prev.held || prev.status === "booked" ||
        o.paused && prev.status !== "pending" && !o.frozen?.includes(raw.id)
      ) continue;
    }
    const paused = !!o.paused && raw.status !== "pending" && !o.frozen?.includes(raw.id);
    const record: Row = {
      id: raw.id,
      account: raw.account,
      currency: raw.currency,
      date: raw.date,
      amount: raw.amount,
      merchant: raw.merchant,
      status: paused ? "review" : raw.status,
      kind: paused ? "other" : raw.kind,
      category: paused ? "" : raw.category,
      reasons: paused ? [...new Set([...raw.reasons, "source_review"])] : raw.reasons,
      stable: raw.stable,
      source: prev?.source ?? raw.source,
      automatic: !paused && raw.rule !== "review" && raw.rule !== "pending",
      explicit: !paused && raw.rule !== "merchant" && !!raw.category,
    };
    if (raw.source === "enable") record.bank_status = raw.bank_status ?? null;
    index.set(raw.id, record);
  }
  for (const t of o.manual) {
    ok(!index.has(t.id), "desk_source");
    index.set(t.id, { ...t });
  }
  const rows = [...index.values()];
  const duplicateAccounts = new Set(
    (feed.inventory?.items ?? []).filter((i) => i.duplicate).map((i) => i.alias),
  );
  // Bank posting and receipt dates can straddle a weekend. Flag a possible
  // overlap, but never infer that equal signed amounts are the same purchase.
  const observations = new Map<string,string[]>();
  for(const t of rows){
    if(t.source==="manual" || t.source==="export" || t.status==="ignored")continue;
    const key=JSON.stringify([Date.parse(t.date),t.account,t.amount,t.currency]);
    const items=observations.get(key)??[];
    items.push(t.id+"@"+t.date);
    observations.set(key,items);
  }
  let conflicts = 0;
  const missing = Object.keys(o.marks).filter((key) => !index.has(key)).length;
  const frozen = new Set(o.frozen ?? []);
  for (const row of rows) {
    if (o.paused && row.automatic && !frozen.has(row.id) && row.status === "booked" && !row.manual) {
      row.status = "review";
      row.category = "";
      row.automatic = false;
      row.reasons = [...new Set([...row.reasons, "source_review"])];
    }
    if (!row.merchant) {
      row.merchant = "Unknown";
      row.conflict = true;
      row.reasons = ["source_review"];
      row.status = "review";
    }
    const change = o.marks[row.id];
    if (duplicateAccounts.has(row.account)) {
      row.conflict = true;
      row.status = "review";
      row.reasons = ["possible_duplicate"];
      conflicts++;
      continue;
    }
    if(row.source==="manual"||row.source==="export"){
      const at=Date.parse(row.date);
      const matches:string[]=[];
      for(let i=-4;i<=4;i++){
        const key=JSON.stringify([at+i*86400000,row.account,row.amount,row.currency]);
        for(const entry of observations.get(key)??[])matches.push(entry);
      }
      if(matches.length){
        row.nearby=matches.sort();
        row.reasons=[...new Set([...row.reasons,"possible_duplicate"])];
        row.status="review";
      }
    }
    if (change) {
      row.changed = true;
      if (
        hard(row) || change.bound !== bound(row) || row.status === "pending" || row.date > today ||
        row.source === "enable" && row.bank_status !== "BOOK"
      ) {
        row.conflict = true;
        row.status = "review";
        row.reasons = ["provider_status_changed"];
        conflicts++;
      } else if (change.mode === "ignore") {
        row.status = "ignored";
      } else if (change.mode === "hold") {
        row.status = "review";
        row.held = true;
        row.manual = false;
        row.automatic = false;
        row.reasons = [...new Set([...row.reasons, "manual_hold"])];
        row.category = "";
        row.explicit = false;
      } else {
        ok(change.mode === "assign" && isValidAmount(row.amount, change.kind!), "desk_source");
        row.kind = change.kind!;
        row.category = change.category ?? "";
        row.explicit = !!change.category;
        row.status = "booked";
        row.manual = true;
        row.held = false;
        row.automatic = false;
      }
    }
    if (row.status === "pending" && days(row.date, today) > 7 && !row.reasons.includes("stale_hold")) {
      row.reasons = [...row.reasons, "stale_hold"];
    }
    if (
      row.status === "booked" &&
      (!isValidAmount(row.amount, row.kind) || row.date > today || hard(row) ||
        row.source === "enable" && row.bank_status !== "BOOK")
    ) {
      row.status = "review";
      row.reasons = [...new Set([...row.reasons, "date_or_amount"])];
    }
  }
  rows.sort((a, b) => b.date.localeCompare(a.date) || byId(a, b));
  return { rows, conflicts: conflicts + missing };
}
function accountList(seed: Mobile, f: Feed, o: Office) {
  const accounts = new Map<string, Account>();
  for (
    const x of [
      ...seed.accounts,
      ...o.accounts.filter((a) =>
        !seed.accounts.some((b) =>
          a.account === b.account && a.kind === b.kind && a.currency === b.currency
        )
      ),
    ]
  ) {
    ok(!accounts.has(x.account), "desk_source");
    accounts.set(x.account, { ...x });
  }
  const stamp = Date.parse(f.generated);
  for (const src of f.accounts) {
    const a = accounts.get(src.account) ??
      { account: src.account, kind: src.kind!, currency: src.currency, balance: null, as_of: null };
    ok(a.currency === src.currency && a.kind === src.kind, "desk_source");
    a.linked = true;
    const fresh = src.last && Date.parse(src.last) <= stamp + 300000 &&
      Date.parse(src.last) >= stamp - 86400000 && Date.parse(src.expires) > stamp;
    const checked = Date.parse(src.balanceCheckedAt ?? "");
    const confirmed = src.balanceMeta?.status === "booked" &&
      ["CLBD", "ITBD"].includes(src.balanceMeta?.selected ?? "") &&
      src.balanceMeta?.types?.includes(src.balanceMeta.selected!) &&
      checked >= stamp - 86400000 && checked <= stamp + 300000 &&
      Math.abs(checked - Date.parse(src.last ?? "")) <= 300000;
    const duplicate = f.inventory?.items.some((i) => i.alias === src.account && i.duplicate);
    const good = confirmed && !duplicate && fresh && !src.failure && !src.ambiguousDirection &&
      !src.excluded && !src.issue && !src.missingBooked &&
      money(src.balance) && day(src.as_of) && src.as_of <= localDate(f.generated) &&
      days(src.as_of, localDate(f.generated)) <= 2 &&
      !src.transactions.some(t=>t.bank_status==="BOOK" && t.date>src.as_of!);
    a.unconfirmed = !good;
    a.source = "enable";
    a.balance = good ? src.balance : null;
    a.as_of = good ? src.as_of : null;
    accounts.set(a.account, a);
  }
  for (const [alias, b] of Object.entries(o.balances)) {
    const a = accounts.get(alias);
    if (!a || a.linked) continue;
    if (a.as_of && a.as_of > b.as_of) continue;
    a.balance = b.amount;
    a.as_of = b.as_of;
    a.source = b.source;
    a.unconfirmed = false;
    a.edited = true;
  }
  return [...accounts.values()];
}
function receiptList(seed: Mobile, o: Office, rows: Row[]) {
  const map = unique(seed.documents);
  for (const d of Object.values(o.documents)) map.set(d.id, d);
  const docs = [...map.values()].sort((a, b) => b.date.localeCompare(a.date) || byId(a, b));
  const links = new Map(seed.allocations.map((a) => [linkId(a), a]));
  for (const [key, value] of Object.entries(o.links)) {
    if (value) links.set(key, value);
    else links.delete(key);
  }
  const tx = unique(rows), dTotals = new Map<string, number>(), tTotals = new Map<string, number>();
  const list = [...links.values()];
  for (const a of list) {
    dTotals.set(a.document, plus(dTotals.get(a.document) ?? 0, a.amount));
    tTotals.set(a.transaction, plus(tTotals.get(a.transaction) ?? 0, a.amount));
  }
  const allocations = list.map((a) => {
    const t = tx.get(a.transaction), d = map.get(a.document);
    const valid =
      !!(d && t && canLink(d, t) && a.amount > 0 && dTotals.get(d.id)! <= Math.abs(d.amount) &&
        tTotals.get(t.id)! <= Math.abs(t.amount));
    return { ...a, valid };
  });
  const invalid = allocations.filter((a) => !a.valid).length;
  const documents = docs.map(({ files, ...d }) => ({
    ...d,
    files: (files ?? []).map(({ id, type, size }) => ({ id, type, size })),
    allocated: allocations.filter((a) => a.document === d.id && a.valid).reduce(
      (n, a) => plus(n, a.amount),
      0,
    ),
    problem: allocations.some((a) => a.document === d.id && !a.valid),
  }));
  const active = documents.filter((d) => !d.archived);
  const candidates =
    active.filter((d) =>
      !d.allocated && !d.problem && rows.some((t) =>
        canLink(d, t) && d.amount === -t.amount &&
        Math.abs(days(d.date, t.date)) <= 7 && !tTotals.has(t.id) &&
        fold(d.seller).split(" ").some((word) => word.length >= 4 && fold(t.merchant).includes(word))
      )
    ).length;
  const receipts = {
    documents: active.length,
    allocations: list.length - invalid,
    invalid,
    candidates,
    open: active.filter((d) => d.problem || d.allocated !== Math.abs(d.amount)).length,
  };
  return { documents, allocations, receipts };
}

// Only suggest groups for owner review. No status, amount or classification
// changes unless the owner identifies the exact rows and confirms the source.
function reviewGroups(rows: Row[], today: string, occupied: Set<string>) {
  const candidates = new Map<string, Row[]>();
  const copies = new Map<string, number>();
  const fingerprint = (t: Row) =>
    JSON.stringify([t.account, t.date, t.amount, t.currency, fold(t.merchant)]);
  for (const t of rows) {
    if (t.status === "ignored") continue;
    const key = fingerprint(t);
    copies.set(key, (copies.get(key) ?? 0) + 1);
    if (
      t.status !== "review" || t.date > today || !t.amount || !day(t.date) ||
      t.held || t.changed || hard(t) || duplicate(t) || t.manual || occupied.has(t.id) ||
      t.source === "enable" && t.bank_status !== "BOOK" ||
      !t.reasons.every((r) => ["check_flow", "source_review", "no_stable_id"].includes(r))
    ) continue;
    const name = fold(t.merchant);
    if (
      name.length < 3 || !/\p{L}/u.test(name) ||
      /^(unknown|unbekannt|ohne händlerangabe|n\/a)$/u.test(name)
    ) continue;
    const by = JSON.stringify([
      t.account,
      t.source,
      t.currency,
      Math.sign(t.amount),
      name,
      t.kind,
      !!t.stable,
      [...t.reasons].sort(),
    ]);
    const group = candidates.get(by) ?? [];
    group.push(t);
    candidates.set(by, group);
  }
  return [...candidates.values()].map((group) =>
    group.filter((t) => copies.get(fingerprint(t)) === 1).map((t) => t.id)
  ).filter((group) => group.length > 1).sort((a, b) => b.length - a.length);
}

export function buildOffice(policy: Seed, f: Feed, review: Decisions, o: Office) {
  const seed = policy.mobile, today = localDate(f.generated);
  ok(
    seed && review.active && review.base_revision === policy.revision && review.as_of === f.generated,
    "desk_source",
  );
  const accounts = accountList(seed, f, o);
  const { rows, conflicts } = assembleRows(seed, f, review, o, today);
  const plan = structuredClone(o.plan ?? seed.plan);
  validatePlan(plan, accounts, today);
  for (const t of rows) t.category = categorize(t, plan.rules);
  const summary = calculate(accounts, rows, plan, today);
  const { documents, allocations, receipts } = receiptList(seed, o, rows);
  const proposals = seed.proposals.slice();
  for (const b of f.statements) {
    if (
      !proposals.some((p) => p.account === "advanzia" && p.as_of === b.as_of && p.amount === b.balance)
    ) {
      proposals.push({ account: "advanzia", amount: b.balance, as_of: b.as_of, id: b.key.slice(0, 16) });
    }
  }
  const openProposals = proposals.filter((p) =>
    !accounts.some((a) =>
      a.account === p.account && a.as_of &&
      (a.as_of > p.as_of || a.as_of === p.as_of && a.balance === p.amount)
    )
  );
  if (receipts.invalid) summary.warnings.push("invalid_allocations");
  if (conflicts) summary.warnings.push("office_conflict");
  const version = { seq: f.revision, base: policy.revision, edition: o.revision, day: today };
  return {
    version,
    today,
    generated: f.generated,
    evidence: observations(seed.evidence, o.evidence, accounts, f.generated),
    accounts,
    plan,
    rows,
    summary,
    proposals: openProposals,
    groups: reviewGroups(
      rows,
      today,
      new Set([
        ...allocations.map((a) => a.transaction),
        ...plan.recurring.flatMap((s) => s.matched_id ? [s.matched_id] : []),
      ]),
    ),
    invoices: seed.invoices,
    documents,
    allocations,
    receipts,
    conflicts,
    paused: !!o.paused,
  };
}
export type Desk = ReturnType<typeof buildOffice>;
// Only this strict subset can enter either scoped reader feed. Never share
// private receipt fields, opaque file locators, matching rules or click history.
export function forReaders(d: Desk) {
  const transactions = d.rows.filter((t) => t.status !== "ignored").map((t) => ({
    id: t.id,
    account: t.account,
    currency: t.currency,
    amount: t.amount,
    merchant: t.merchant,
    kind: t.kind,
    category: t.category,
    date: t.date,
    status: t.status,
    reasons: t.reasons,
  }));
  const ignored = d.rows.filter((t) => t.status === "ignored").map((t) => t.id);
  return {
    v: 1,
    version: d.version,
    generated: d.generated,
    transactions,
    ignored,
    accounts: d.accounts,
    evidence: publicEvidence(d.evidence),
    summary: d.summary,
    receipts: d.receipts,
    conflicts: d.conflicts,
    paused: d.paused,
  };
}
export function requireCurrent(d: Desk, input: unknown) {
  fields(input, "base seq edition day");
  ok(
    input.day === d.today && input.base === d.version.base && input.seq === d.version.seq &&
      input.edition === d.version.edition,
    "desk_conflict",
  );
}
export type FileChange = { insert?: { id: string; content: string; type: string }; remove?: string };
export function documentFiles(d: Desk, o: Office, key: string) {
  const doc = d.documents.find((x) => x.id === key);
  ok(doc, "desk_conflict");
  return o.documents[key]?.files ?? [];
}

export const FILE_LIMIT = 2097152;
export const ARCHIVE_LIMIT = 96 * 1024 * 1024;
function receipt(d: Desk, o: Office, key: unknown): Receipt {
  ok(validKey(key));
  const doc = d.documents.find((x) => x.id === key);
  ok(doc, "desk_conflict");
  const { allocated: _a, problem: _p, files: _f, ...base } = doc;
  return { ...base, files: structuredClone(documentFiles(d, o, key)) };
}
function allocate(d:Desk,o:Office,doc:Receipt,transaction:unknown,amount:unknown) {
  ok(validKey(transaction),"desk_link");
  const t=d.rows.find(x=>x.id===transaction);
  ok(t && canLink(doc,t) && money(amount) && amount>0,"desk_link");
  const value={document:doc.id,transaction,amount};
  const rest=d.allocations.filter(a=>linkId(a)!==linkId(value));
  for(const [which,cap] of [["document",Math.abs(doc.amount)],["transaction",Math.abs(t.amount)]] as const){
    const used=rest.filter(a=>a[which]===value[which]).reduce((v,a)=>plus(v,a.amount),0);
    ok(plus(used,amount)<=cap,"desk_over");
  }
  o.links[linkId(value)]=value;
}
function canChange(d: Desk, key: string) {
  ok(
    !d.allocations.some((a) => a.transaction === key) &&
      !d.plan.recurring.some((r) => r.matched_id === key),
    "desk_in_use",
  );
}
function signed(amount: unknown, kind: unknown): asserts amount is number {
  ok(typeof kind === "string" && money(amount) && isValidAmount(amount, kind), "desk_amount");
}
function unlinked(d: Desk, name: unknown) {
  const a = d.accounts.find((a) => a.account === name);
  ok(a && !a.linked, "desk_account");
  return a;
}
function setBalance(
  d: Desk,
  o: Office,
  account: unknown,
  amount: unknown,
  as_of: unknown,
  source: unknown,
) {
  const a = unlinked(d, account);
  ok(
    money(amount) && day(as_of) && as_of <= d.today && typeof source === "string" &&
      ["statement", "app", "cash"].includes(source),
    "desk_balance",
  );
  ok((a.kind !== "loan" || amount <= 0) && (source !== "cash" || a.kind === "cash"), "desk_balance");
  ok(!a.as_of || as_of >= a.as_of, "desk_balance");
  o.balances[a.account] = { amount, as_of, source };
}
function changePlan(d: Desk, o: Office, cmd: Record<string, unknown>) {
  const plan = o.plan ??= structuredClone(d.plan);
  const { op, index, group } = cmd;
  if (op === "age") {
    fields(cmd, "op days");
    ok(typeof cmd.days === "number");
    plan.max_age_days = cmd.days;
  } else if (op === "match" || op === "unmatch") {
    fields(cmd, "op index" + (op === "match" ? " id date" : ""));
    ok(typeof index === "number" && Number.isSafeInteger(index));
    const s = plan.recurring[index];
    ok(s, "desk_conflict");
    if (op === "unmatch") {
      ok(s.matched_id, "desk_match");
      delete s.matched_date;
      delete s.matched_id;
    } else {
      const t = d.rows.find((t) => t.id === cmd.id), date = cmd.date;
      ok(
        t && day(date) && date >= d.today && days(d.today, date) <= 90 &&
          occurrences(s, date, date).includes(date) && match(s, t, date) &&
          (!s.matched_id || s.matched_date! < d.today) &&
          !plan.recurring.some((x) => x.matched_id === t.id),
        "desk_match",
      );
      // A stable provider ID is only useful if the owner can tell which
      // payment it identifies. Never choose arbitrarily among identical rows.
      ok(
        !d.rows.some((other) =>
          other.id !== t.id && other.date === t.date && other.currency === t.currency &&
          fold(other.merchant) === fold(t.merchant) && match(s, other, date) &&
          !plan.recurring.some((x) => x.matched_id === other.id)
        ),
        "desk_ambiguous",
      );
      s.matched_id = t.id;
      s.matched_date = date;
    }
  } else {
    ok(
      typeof index === "number" && Number.isSafeInteger(index) && typeof group === "string" &&
        groups.some((g) => g === group),
    );
    const dest = plan[group as typeof groups[number]];
    ok(index >= 0 && index < dest.length || op === "put" && index === -1, "desk_conflict");
    if (op === "move") {
      fields(cmd, "op index group to");
      ok(
        typeof cmd.to === "number" && Number.isSafeInteger(cmd.to) && cmd.to >= 0 &&
          cmd.to < dest.length,
      );
      dest.splice(cmd.to, 0, dest.splice(index, 1)[0] as never);
    } else {
      if (group === "recurring" && index >= 0) ok(!plan.recurring[index].matched_id, "desk_in_use");
      if (op === "remove") {
        fields(cmd, "op index group");
        dest.splice(index, 1);
      } else {
        fields(cmd, "op index group item");
        const item = cmd.item;
        ok(
          op === "put" && item && typeof item === "object" && !Array.isArray(item) &&
            !Object.hasOwn(item, "matched_id") && !Object.hasOwn(item, "matched_date"),
        );
        // A one-month override made from a recurring budget is an exception.
        // Do not drop the default for all subsequent months.
        const budget = group === "budgets" ? item as Plan["budgets"][number] : undefined;
        if (budget?.carry_in !== undefined) {
          ok(typeof budget.month === "string" && budget.month <= d.today.slice(0, 7), "desk_carry");
        }
        const keepDefault = !!budget?.month && index >= 0 && !plan.budgets[index].month;
        dest[index === -1 || keepDefault ? dest.length : index] = structuredClone(item) as never;
      }
    }
  }
  validatePlan(plan, d.accounts, d.today);
}
async function checkFile(content: unknown, type: unknown) {
  ok(
    typeof content === "string" && content.length > 0 && content.length <= 2796204 &&
      content.length % 4 === 0 &&
      typeof type === "string" && ["image/jpeg", "image/png", "application/pdf"].includes(type),
    "desk_file",
  );
  let raw: string;
  try {
    raw = atob(content);
  } catch {
    throw Error("desk_file");
  }
  ok(btoa(raw) === content && raw.length >= 12 && raw.length <= FILE_LIMIT, "desk_file");
  ok(
    type === "application/pdf"
      ? raw.startsWith("%PDF-") && /%%EOF[\x00\r\n \t]*$/.test(raw.slice(-1024))
      : type === "image/jpeg"
      ? raw.startsWith("\xff\xd8\xff") && raw.endsWith("\xff\xd9")
      : raw.startsWith("\x89PNG\r\n\x1a\n") && raw.slice(-8, -4) === "IEND",
    "desk_file",
  );
  const hash = Array.from(
    new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(content))),
    (v) => v.toString(16).padStart(2, "0"),
  ).join("");
  return { type, content, hash, size: raw.length };
}
async function addFile(doc: Receipt, o: Office, target: FileChange, content: unknown, type: unknown) {
  ok(!doc.archived && (doc.files?.length ?? 0) < 6, "desk_limit");
  const value = await checkFile(content, type);
  ok(
    !Object.values(o.documents).some((a) => a.files?.some((x) => x.hash === value.hash)),
    "desk_duplicate",
  );
  const id = crypto.randomUUID();
  (doc.files ??= []).push({ id, type: value.type, size: value.size, hash: value.hash });
  o.documents[doc.id] = doc;
  target.insert = { id, content: value.content, type: value.type };
}
export async function editOffice(current: Office, d: Desk, version: unknown, command: unknown) {
  requireCurrent(d, version);
  ok(
    command && typeof command === "object" && !Array.isArray(command) &&
      Object.getPrototypeOf(command) === Object.prototype,
  );
  const cmd = command as Record<string, unknown>;
  const o = structuredClone(current);
  const file: FileChange = {};
  let focus: string | undefined;
  switch (cmd.op) {
    case "mark": {
      fields(cmd, "op id mode", "kind category evidence");
      const t = d.rows.find((t) => t.id === cmd.id);
      ok(t && validKey(cmd.id), "desk_conflict");
      canChange(d, t.id);
      const mode = cmd.mode;
      if (mode === "reset") {
        ok(o.marks[t.id], "desk_conflict");
        delete o.marks[t.id];
        break;
      }
      ok(mode === "ignore" || mode === "assign" || mode === "hold");
      ok(
        t.status !== "pending" && !hard(t) && t.date <= d.today &&
          (t.source !== "enable" || t.bank_status === "BOOK"),
        "desk_pending",
      );
      const entry: Mark = { mode, bound: bound(t) };
      if (mode === "assign") {
        signed(t.amount, cmd.kind);
        ok(cmd.category === undefined || validLabel(cmd.category));
        if (
          !t.stable || duplicate(t) ||
          t.reasons.some((r) => ["source_review", "date_or_amount", "no_stable_id"].includes(r))
        ) {
          ok(cmd.evidence === true, "desk_evidence");
        }
        entry.kind = cmd.kind as string;
        entry.category = cmd.category as string | undefined;
      } else {
        ok(cmd.kind === undefined && cmd.category === undefined);
      }
      o.marks[t.id] = entry;
      break;
    }
    case "assign_group": {
      fields(cmd, "op ids kind evidence", "category");
      const ids = cmd.ids;
      ok(
        Array.isArray(ids) && ids.length >= 2 && ids.length <= 25 && ids.every(validKey) &&
          new Set(ids).size === ids.length &&
          d.groups.some((group) => ids.every((id) => group.includes(id))),
        "desk_group",
      );
      ok(cmd.evidence === true, "desk_evidence");
      ok(cmd.category === undefined || validLabel(cmd.category));
      for (const id of ids) {
        const t = d.rows.find((x) => x.id === id);
        ok(t && t.status === "review" && !o.marks[id], "desk_conflict");
        canChange(d, id);
        signed(t.amount, cmd.kind);
        o.marks[id] = {
          mode: "assign",
          bound: bound(t),
          kind: cmd.kind as string,
          category: cmd.category as string | undefined,
        };
      }
      break;
    }
    case "pause": {
      fields(cmd, "op paused", "reopen");
      ok(
        typeof cmd.paused === "boolean" &&
          (cmd.reopen === undefined || cmd.reopen === true && cmd.paused),
      );
      const automatic = d.rows.filter((t) =>
        t.automatic && t.status === "booked" && !t.manual && !hard(t)
      );
      if (cmd.reopen) {
        const linked = new Set([
          ...d.allocations.map((a) => a.transaction),
          ...d.plan.recurring.map((r) => r.matched_id),
        ]);
        for (const t of automatic) {
          if (!linked.has(t.id) && !o.marks[t.id]) {
            o.marks[t.id] = { mode: "hold", bound: bound(t) };
          }
        }
      }
      o.frozen = cmd.paused ? automatic.map((t) => t.id) : undefined;
      o.paused = cmd.paused;
      break;
    }
    case "observe":
    case "match_observation":
    case "withdraw_observation": {
      editObservation(cmd, d.evidence, o.evidence ??= {}, d.accounts, d.generated, identifier);
      break;
    }
    case "account": {
      fields(cmd, "op account currency kind");
      const { account, currency, kind } = cmd;
      ok(
        typeof account === "string" && /^[a-z][a-z0-9_-]{1,47}$/.test(account) &&
          !/\d{5}/.test(account) && validLabel(account, 48) &&
          typeof currency === "string" && supportedCurrency(currency) && typeof kind === "string" &&
          ["cash", "card", "wallet", "loan", "investment"].includes(kind),
        "desk_account",
      );
      ok(!d.accounts.some((a) => a.account === account), "desk_duplicate");
      ok(d.accounts.length < 50, "desk_limit");
      o.accounts.push({ account, currency, kind, manual: true, balance: null, as_of: null });
      focus = account;
      break;
    }
    case "remove_account": {
      fields(cmd, "op account");
      const a = unlinked(d, cmd.account);
      ok(
        a.manual === true && !d.evidence.some((item) => item.account === a.account) && o.accounts.some((x) => x.account === a.account) && !o.balances[a.account] &&
          !d.rows.some((t) => t.account === a.account) &&
          !d.plan.rules.some((r) => r.account === a.account) &&
          !d.plan.recurring.some((r) => r.account === a.account || r.debt === a.account) &&
          (d.accounts.some((x) => x.account !== a.account && x.currency === a.currency) ||
            ![...d.plan.goals, ...d.plan.budgets].some((x) => x.currency === a.currency)),
        "desk_in_use",
      );
      o.accounts = o.accounts.filter((x) => x.account !== a.account);
      break;
    }
    case "export_rows": {
      fields(cmd, "op account currency rows evidence");
      const a = unlinked(d, cmd.account);
      const candidates = cmd.rows;
      ok(cmd.evidence === true, "desk_evidence");
      ok(
        a.currency === cmd.currency && Array.isArray(candidates) && candidates.length > 0 &&
          candidates.length <= 100,
        "desk_import",
      );
      ok(o.manual.length + candidates.length <= 5000, "desk_limit");
      const batch = identifier();
      const dates = new Map<number, number[]>();
      function remember(v: number, date: string) {
        const items = dates.get(v) ?? [];
        items.push(Date.parse(date));
        dates.set(v, items);
      }
      for (const t of d.rows) if (t.account === a.account) remember(t.amount, t.date);
      for (const item of candidates) {
        fields(item, "date amount merchant");
        const { date, amount, merchant } = item;
        ok(
          day(date) && date <= d.today && money(amount) && amount !== 0 && validLabel(merchant, 90) &&
            !/^[=+@-]/.test(merchant.normalize("NFKC")),
          "desk_import",
        );
        ok(
          !dates.get(amount)?.some((at) => Math.abs(Date.parse(date) - at) <= 4 * 86400000),
          "desk_duplicate",
        );
        remember(amount, date);
        o.manual.push({
          id: identifier(),
          importBatch: batch,
          date,
          amount,
          merchant,
          currency: a.currency,
          account: a.account,
          source: "export",
          status: "review",
          stable: false,
          reasons: ["no_stable_id", "source_review"],
          kind: "other",
          category: "",
        });
      }
      focus = batch;
      break;
    }
    case "withdraw_export": {
      fields(cmd, "op batch");
      ok(validKey(cmd.batch), "desk_input");
      const batch = o.manual.filter((t) => t.source === "export" && t.importBatch === cmd.batch);
      ok(batch.length, "desk_conflict");
      for (const t of batch) {
        unlinked(d, t.account);
        canChange(d, t.id);
        ok(!o.marks[t.id], "desk_in_use");
      }
      o.manual = o.manual.filter((t) => t.importBatch !== cmd.batch);
      break;
    }
    case "manual": {
      fields(cmd, "op account amount date merchant kind", "category id");
      const idx = cmd.id === undefined ? -1 : o.manual.findIndex((t) => t.id === cmd.id);
      if (cmd.id !== undefined) {
        ok(idx >= 0 && validKey(cmd.id), "desk_conflict");
        const existing = d.rows.find((t) => t.id === cmd.id);
        ok(
          existing?.source === "manual" && !existing.conflict && existing.status === "booked" &&
            !o.marks[cmd.id],
          "desk_in_use",
        );
        unlinked(d, existing.account);
        canChange(d, cmd.id);
      }
      const { account, amount, date, merchant, category, kind } = cmd, a = unlinked(d, account);
      signed(amount, kind);
      ok(
        day(date) && date <= d.today && validLabel(merchant, 90) &&
          (category === undefined || validLabel(category)),
      );
      ok(
        !d.rows.some((t) =>
          t.source === "export" && t.account === account && t.amount === amount &&
          Math.abs(days(t.date, date)) <= 4
        ) && !d.rows.some((t) =>
          t.id !== cmd.id && t.status !== "ignored" && t.account === account && t.date === date &&
          t.amount === amount &&
          fold(t.merchant) === fold(merchant)
        ),
        "desk_duplicate",
      );
      ok(idx >= 0 || o.manual.length < 5000, "desk_limit");
      focus = idx >= 0 ? o.manual[idx].id : identifier();
      o.manual[idx < 0 ? o.manual.length : idx] = {
        id: focus,
        account: a.account,
        source: "manual",
        date,
        amount,
        merchant,
        category: category ?? "",
        currency: a.currency,
        kind: kind as string,
        status: "booked",
        stable: true,
        manual: true,
        reasons: [],
        explicit: !!category,
      };
      break;
    }
    case "balance": {
      fields(cmd, "op account amount as_of source");
      setBalance(d, o, cmd.account, cmd.amount, cmd.as_of, cmd.source);
      break;
    }
    case "reset_balance": {
      fields(cmd, "op account");
      const a = unlinked(d, cmd.account);
      ok(o.balances[a.account], "desk_conflict");
      delete o.balances[a.account];
      break;
    }
    case "proposal": {
      fields(cmd, "op id");
      const hits = d.proposals.filter((x) => x.id === cmd.id);
      ok(hits.length === 1, "desk_conflict");
      const b = hits[0];
      setBalance(d, o, b.account, b.amount, b.as_of, "statement");
      break;
    }
    case "move":
    case "remove":
    case "put":
    case "age":
    case "match":
    case "unmatch": {
      changePlan(d, o, cmd);
      break;
    }
    case "document": {
      fields(cmd, "op date seller currency amount", "id original reference file allocation");
      const { date, seller, currency, amount, original, reference } = cmd;
      const prev = cmd.id === undefined ? undefined : receipt(d, o, cmd.id);
      ok(
        !prev || !prev.archived && !d.allocations.some((a) => a.document === prev.id) &&
            !d.documents.some((a) => a.original === prev.id),
        "desk_in_use",
      );
      ok(
        day(date) && date <= d.today && validLabel(seller, 90) && typeof currency === "string" &&
          supportedCurrency(currency) &&
          money(amount) && amount !== 0 && (reference === undefined || validLabel(reference, 48)),
      );
      if (amount < 0) {
        const ref = d.documents.find((x) => x.id === original);
        ok(
          ref && ref.id !== prev?.id && ref.amount > 0 && !ref.archived && ref.currency === currency &&
            ref.date <= date,
          "desk_credit",
        );
        const other = d.documents.filter((x) =>
          !x.archived && x.id !== prev?.id && x.original === ref.id
        )
          .reduce((n, x) => plus(n, -x.amount), 0);
        ok(plus(other, -amount) <= ref.amount, "desk_credit");
      } else ok(original === undefined, "desk_credit");
      ok(
        !d.documents.some((x) =>
          x.id !== prev?.id && x.currency === currency && fold(x.seller) === fold(seller) &&
          (reference && x.reference && fold(x.reference) === fold(reference) ||
            x.date === date && x.amount === amount && (!reference || !x.reference))
        ),
        "desk_duplicate",
      );
      ok(prev || d.documents.length < 4000, "desk_limit");
      focus = prev?.id ?? identifier();
      o.documents[focus] = {
        id: focus,
        date,
        seller,
        currency,
        amount,
        reference,
        original: original as string | undefined,
        files: prev?.files || [],
      };
      if(cmd.allocation!==undefined) {
        ok(!prev,"desk_input");
        fields(cmd.allocation,"transaction amount");
        allocate(d,o,o.documents[focus],cmd.allocation.transaction,cmd.allocation.amount);
      }
      if (cmd.file !== undefined) {
        ok(!prev, "desk_input");
        fields(cmd.file, "content type");
        await addFile(o.documents[focus], o, file, cmd.file.content, cmd.file.type);
      }
      break;
    }
    case "archive": {
      fields(cmd, "op document archived");
      const doc = receipt(d, o, cmd.document);
      ok(
        typeof cmd.archived === "boolean" && !d.allocations.some((a) => a.document === doc.id) &&
          !d.documents.some((a) => a.original === doc.id && !a.archived),
        "desk_in_use",
      );
      if (!cmd.archived && doc.original) {
        const parent = d.documents.find((a) => a.id === doc.original && !a.archived);
        ok(
          parent &&
            parent.amount >=
              d.documents.filter((a) => a.id !== doc.id && !a.archived && a.original === parent.id)
                .reduce((n, a) => plus(n, -a.amount), -doc.amount),
          "desk_credit",
        );
      }
      doc.archived = cmd.archived;
      o.documents[doc.id] = doc;
      break;
    }
    case "link":
    case "unlink": {
      fields(cmd, cmd.op === "link" ? "op document transaction amount" : "op document transaction");
      const { document, transaction, amount } = cmd;
      ok(validKey(document) && validKey(transaction));
      const existing = d.allocations.find((a) =>
        a.document === document && a.transaction === transaction
      );
      if (cmd.op === "unlink") {
        ok(existing, "desk_conflict");
        o.links[linkId(existing)] = null;
        break;
      }
      allocate(d,o,receipt(d,o,document),transaction,amount);
      break;
    }
    case "file": {
      fields(cmd, "op document content type");
      const doc = receipt(d, o, cmd.document);
      await addFile(doc, o, file, cmd.content, cmd.type);
      break;
    }
    case "remove_file": {
      fields(cmd, "op document id");
      const doc = receipt(d, o, cmd.document);
      ok(typeof cmd.id === "string" && doc.files?.some((x) => x.id === cmd.id), "desk_conflict");
      doc.files = doc.files!.filter((x) => x.id !== cmd.id);
      file.remove = cmd.id;
      o.documents[doc.id] = doc;
      break;
    }
    default:
      throw Error("desk_input");
  }
  o.revision++;
  ok(Number.isSafeInteger(o.revision));
  return { office: o, file, focus };
}
