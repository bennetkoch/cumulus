// Compare only fictional workspaces. No native file or user key is accepted.
import test from "node:test";
import assert from "node:assert/strict";
import { analyse, parseJournal } from "../journal/journal.mjs";
import { journalAccounts, singleAccountJournal } from "../recovery/journal.mjs";
import { openPortableBackup } from "../recovery/open.mjs";
import { synthetic, syntheticRescue, workspace } from "./fixtures/backup.mjs";
const day = "2026-12-01";
const bytes = (doc) => Buffer.from(JSON.stringify(doc));
const rows = (doc, i = 0) => parseJournal(singleAccountJournal(bytes(doc), i, day)).rows;

test("v2 backup preserves authored boards but journals exclude the board and its text", async () => {
  const doc = workspace(1, 4);
  const expected = rows(doc);
  const member = doc.notebook.portfolio.accounts[0].id;
  doc.format = 2;
  doc.notebook.boardArchive = [{
    members: [member],
    current: { saved: doc.updated, revision: crypto.randomUUID(), draft: {
      title: "Not in a journal", currency: "EUR", id: "sample",
      blocks: [{ kind: "note", text: "Never send this in the journal" }],
    } },
  }];
  for (const make of [synthetic, syntheticRescue]) {
    const sample = make(doc);
    const opened = await openPortableBackup(sample.bytes, sample.code);
    assert.deepEqual(JSON.parse(new TextDecoder().decode(opened.bytes)), doc);
    assert.deepEqual(rows(doc), expected);
    const exported = singleAccountJournal(opened.bytes, 0, day);
    assert.doesNotMatch(new TextDecoder().decode(exported), /boardArchive|Not in a journal|Never send/);
  }
  for (const bad of [[], [{}], [{ members: [crypto.randomUUID()] }]]) {
    doc.notebook.boardArchive = bad;
    const sample = synthetic(doc);
    await assert.rejects(openPortableBackup(sample.bytes, sample.code));
  }
});

test("choose exactly one account after opening either kind of backup", async () => {
  for (const make of [synthetic, syntheticRescue]) {
    const doc = workspace(3, 5);
    const list = doc.notebook.portfolio.accounts;
    list[1].book.rows[2].amount = -4199;
    list[2].book.rows = [];
    list[1].label = "Fictional <tag>";
    const f = make(doc);
    const data = await openPortableBackup(f.bytes, f.code);
    assert.deepEqual(journalAccounts(data.bytes), [
      { currency: "EUR", entries: 5 }, { currency: "USD", entries: 5 },
    ]);
    assert(!journalAccounts(data.bytes, "true")[0].label);
    assert.equal(journalAccounts(data.bytes, true)[1].label, list[1].label);
    const out = singleAccountJournal(data.bytes, 1, day);
    const journal = parseJournal(out);
    assert.deepEqual([journal.as_of, journal.rows.length], [day, 5]);
    assert.equal(journal.rows[2].amount_minor, -4199);
    assert(journal.rows.every((row) => row.account === "account_1" && row.currency === "USD"));
    assert.deepEqual(Object.keys(journal.rows[1]).sort(),
      ["account", "amount_minor", "category", "currency", "date", "kind", "status"]);
    const readable = new TextDecoder().decode(out);
    for (const value of ["<tag>", "EUR", "Rücklage", "Example", "Fictional", "local-1",
      ...list.map((a) => a.id)]) assert(!readable.includes(value));
    assert(f.payload.equals(data.bytes));
    for (const index of [null, 0.1, 2, -1, "1", false, undefined]) {
      assert.throws(() => singleAccountJournal(data.bytes, index, day));
    }
    assert.throws(() => singleAccountJournal(data.bytes, 1, "2026-02-31"));
    out.fill(0);
    data.bytes.fill(0);
  }
});

test("respect a saved plan's account scope, order and empty accounts", () => {
  const doc = workspace(3, 1);
  const [a, b, c] = doc.notebook.portfolio.accounts;
  b.book.rows[0].amount = -982;
  c.book.rows[0].amount = -1408;
  doc.notebook.members = [c.id.toLowerCase(), b.id];
  assert.deepEqual(rows(doc).map((r) => r.amount_minor), [-982]);
  assert.deepEqual(rows(doc, 1).map((r) => r.amount_minor), [-1408]);
  for (const scope of [[], [b.id, b.id], ["x"], [a.id.slice(1)], {}, a.id]) {
    doc.notebook.members = scope;
    assert.throws(() => journalAccounts(bytes(doc)));
    assert.throws(() => rows(doc));
  }
  doc.notebook.members = [c.id];
  c.book.rows = [];
  assert.deepEqual(journalAccounts(bytes(doc)), []);
  assert.throws(() => rows(doc));
});

test("apply per-entry decisions before directional rules, merchant categories and status", () => {
  const doc = workspace(1, 8);
  const a = doc.notebook.portfolio.accounts[0];
  const r = a.book.rows;
  for (let k = 0; k < r.length; k++) {
    Object.assign(r[k], { id: "r-" + k, merchant: "Übung - Café", kind: "review" });
  }
  a.decisions["r-0"] = { movement: "transfer", category: "other" };
  a.rules["out:ubung cafe"] = { movement: "purchase", category: "dining" };
  a.groups["ubung cafe"] = "coffee";
  r[3].kind = "refund";
  r[4].resolvable = false;
  r[5].kind = "pending";
  r[6].id = "import-6";
  r[7].kind = "income";
  const output = parseJournal(singleAccountJournal(bytes(doc), 0, day));
  assert.deepEqual(output.rows.map((v) => [v.kind, v.category, v.status]), [
    ["transfer", "other", "booked"], ["other", "coffee", "review"],
    ["purchase", "dining", "booked"], ["refund", "coffee", "booked"],
    ["other", "coffee", "review"], ["other", "coffee", "pending"],
    ["other", "coffee", "review"], ["income", "coffee", "booked"],
  ]);
  const g = analyse(output).months[0];
  assert.equal(g.net_spending_minor, -701);
  assert.equal(g.income_minor, 1100);
  assert.equal(g.excluded.pending, 1);
  assert.equal(g.excluded.review, 3);
  assert.equal(g.excluded.transfer, 1);
});

test("defer unsupported folding and invalid decisions to the native app without moving data", () => {
  const doc = workspace(1, 2);
  const a = doc.notebook.portfolio.accounts[0], row = a.book.rows[0];
  row.merchant = "例示";
  assert.equal(rows(doc).length, 2);
  a.groups = { test: "other" };
  assert.throws(() => rows(doc));
  a.decisions[row.id] = { movement: "purchase", category: "bills" };
  assert.equal(rows(doc)[0].category, "bills");
  row.kind = "pending";
  assert.throws(() => rows(doc));
  for (const patch of [
    { amount: Number.MAX_SAFE_INTEGER }, { kind: "repayment" }, { id: "local-2" },
    { date: "2026-02-29" }, { category: "private-name" }, { merchant: "\u202e" },
  ]) {
    const invalid = workspace();
    Object.assign(invalid.notebook.portfolio.accounts[0].book.rows[0], patch);
    assert.throws(() => rows(invalid));
  }
  const odd = workspace(1, 1);
  const other = odd.notebook.portfolio.accounts[0];
  other.label = "Hidden\naddress";
  assert(!journalAccounts(bytes(odd), true)[0].label);
  other.book.rows[0].id = "toString";
  assert.equal(rows(odd).length, 1);
  other.book.origin = "demo";
  assert.throws(() => rows(odd));
});

test("read a maximum-size synthetic journal with exact minor units", () => {
  const doc = workspace(1, 12000);
  const list = doc.notebook.portfolio.accounts[0].book.rows;
  for (const e of list) { e.kind = "purchase"; e.amount = -100_000_000_000; }
  const out = singleAccountJournal(bytes(doc), 0, day);
  const result = analyse(parseJournal(out));
  assert.equal(result.months[0].net_spending_minor, 1_200_000_000_000_000);
  list.push(list[0]);
  assert.throws(() => rows(doc));
});
