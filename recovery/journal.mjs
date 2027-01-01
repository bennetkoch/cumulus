// Called only after the owner has opened a personal file. Rebuild a
// journal from an allowlist, never by deleting fields from a workspace.
import { parseJournal, CURRENCIES } from "../journal/journal.mjs";

const buckets = new Set([
  "home", "bills", "groceries", "transit", "dining", "takeaway", "coffee",
  "shopping", "taxi", "digital", "sport", "travel", "other",
]);
const types = new Set(["purchase", "refund", "income", "transfer", "pending", "review"]);
const cleanText = (s, max) => typeof s === "string" && s.length <= max &&
  !/[\p{Cc}\p{Cs}\p{Bidi_Control}]/u.test(s) && new TextEncoder().encode(s).length <= max;
const mapLike = (o) => o !== null && typeof o === "object" && !Array.isArray(o);
const idOK = (id) => typeof id === "string" &&
  /^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i.test(id);

function requireJournal(allowed) {
  if (!allowed) throw new Error("journal");
}

// The native reader consults notebook.scoped.accounts, not every account
// present in the archive. Indices are local to the eligible, nonempty list.
function eligible(bytes) {
  requireJournal(bytes instanceof Uint8Array && bytes.length <= 6_000_000);
  const doc = JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(bytes));
  const book = doc?.notebook;
  const list = book?.portfolio?.accounts;
  const known = (doc?.format === 1 && book?.boardArchive === undefined) ||
    (doc?.format === 2 && Array.isArray(book?.boardArchive) && book.boardArchive.length > 0 && book.boardArchive.length <= 12);
  requireJournal(known && Array.isArray(list) && list.length > 0 && list.length <= 24);
  const ids = new Set();
  let total = 0;
  for (const a of list) {
    requireJournal(idOK(a?.id) && !ids.has(a.id.toUpperCase()) &&
      ["workspace", "csv", "camt", "enable"].includes(a.book?.origin) &&
      CURRENCIES.includes(a.book.currency) && Array.isArray(a.book.rows));
    ids.add(a.id.toUpperCase());
    total += a.book.rows.length;
  }
  requireJournal(total <= 12_000);
  if (book.members != null) {
    const m = book.members;
    requireJournal(Array.isArray(m) && m.length > 0 && m.length <= ids.size &&
      m.every((id) => idOK(id) && ids.has(id.toUpperCase())));
    const members = new Set(m.map((id) => id.toUpperCase()));
    requireJournal(members.size === m.length);
    return list.filter((a) => members.has(a.id.toUpperCase()) && a.book.rows.length);
  }
  return list.filter((a) => a.book.rows.length);
}

export function journalAccounts(bytes, reveal = false) {
  return eligible(bytes).map((a) => {
    const card = { currency: a.book.currency, entries: a.book.rows.length };
    if (reveal === true && cleanText(a.label, 192) && a.label.trim()) card.label = a.label;
    return card;
  });
}

// Swift's Foundation folding varies beyond this tested alphabet. If a
// merchant rule needs a mapping outside it, defer to Cumulus. Never guess.
function merchantKey(text) {
  const clean = text.normalize("NFC");
  requireJournal(/^[\x20-\x7eÀ-ÖØ-öø-ÿẞ]*$/u.test(clean));
  return clean.normalize("NFD").replace(/[\u0300-\u036f]/gu, "").toLowerCase()
    .replaceAll("ß", "ss").split(/[^\p{L}\p{N}]+/u).filter(Boolean).join(" ");
}

function choices(table) {
  requireJournal(mapLike(table));
  const entries = Object.entries(table);
  requireJournal(entries.length <= 12_000);
  const output = new Map();
  for (const [k, v] of entries) {
    const key = k.normalize("NFC");
    requireJournal(!output.has(key));
    output.set(key, v);
  }
  return output;
}

// Mirrors Account.resolved and Journal.personal. Explicit decisions win,
// followed by an applicable directional rule and finally a category group.
function projectAccount(a) {
  const decisions = choices(a.decisions), rules = choices(a.rules), groups = choices(a.groups);
  const seen = new Set();
  return a.book.rows.map((r) => {
    requireJournal(cleanText(r?.id, 256) && r.id && cleanText(r.merchant, 512) &&
      typeof r.resolvable === "boolean" && types.has(r.kind) && buckets.has(r.category) &&
      Number.isSafeInteger(r.amount) && Math.abs(r.amount) <= 100_000_000_000 &&
      typeof r.date === "string" && r.date.length === 10);
    const id = r.id.normalize("NFC");
    requireJournal(!seen.has(id));
    seen.add(id);
    let kind = r.kind, category = r.category;
    const match = r.kind === "review" && r.resolvable && id.startsWith("r-") && r.amount !== 0;
    let choice;
    if (decisions.has(id)) {
      choice = decisions.get(id);
      requireJournal(mapLike(choice));
    } else if (groups.size || (rules.size && match)) {
      const key = merchantKey(r.merchant);
      const rule = (r.amount < 0 ? "out:" : "in:") + key;
      if (match && key && rules.has(rule)) {
        choice = rules.get(rule);
        requireJournal(mapLike(choice));
      } else if (groups.has(key)) category = groups.get(key);
    }
    if (choice) {
      kind = choice.movement;
      category = choice.category;
      requireJournal(r.resolvable && r.kind !== "pending" && r.amount !== 0 &&
        (kind === "transfer" || (r.amount < 0 && kind === "purchase") ||
          (r.amount > 0 && ["income", "refund"].includes(kind))));
    }
    requireJournal(buckets.has(category));
    const excluded = kind === "pending" || kind === "review";
    return {
      account: "account_1", date: r.date, currency: a.book.currency, amount_minor: r.amount,
      category, status: excluded ? kind : "booked", kind: excluded ? "other" : kind,
    };
  });
}

export function singleAccountJournal(bytes, index, day) {
  requireJournal(Number.isInteger(index) && index >= 0);
  const accounts = eligible(bytes);
  requireJournal(index < accounts.length);
  const rows = projectAccount(accounts[index]);
  const output = new TextEncoder().encode(
    JSON.stringify({ schema: "kontur.journal.v1", as_of: day, rows }, null, 2) + "\n");
  try {
    parseJournal(output);
    return output;
  } catch {
    output.fill(0);
    throw new Error("journal");
  }
}
