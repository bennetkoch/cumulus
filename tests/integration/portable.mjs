// Exchange only the two examples in this repository with Swift tests.
// Never pass a private workspace, credential or live bank export here.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { savedPages, reviewCSV, reviewJournal } from "../../journal/bridge.mjs";
import { analyse, parseJournal } from "../../journal/journal.mjs";

const [action, name] = process.argv.slice(2);
assert(["finanze", "rails"].includes(name));
const file = new URL("../../journal/" + name + ".example.json", import.meta.url);
const { groups } = savedPages([readFileSync(file)]);
assert.equal(groups.length, 1);
const [group] = groups;

// Explicit decisions about the five fictional entries in each fixture.
// Leave one old row open. Never classify real files automatically.
assert.equal(group.rows.length, 5);
const decisions = name === "finanze"
  ? ["purchase", "transfer", "income", "purchase", "review"]
  : ["pending", "purchase", "income", "purchase", "review"];
group.rows.forEach((row, i) => {
  row.kind = decisions[i];
  row.category = row.kind === "purchase" ? "coffee" : "other";
});

if (action === "export") {
  process.stdout.write(reviewCSV(group));
} else {
  assert.equal(action, "read");
  const actual = parseJournal(readFileSync(0));
  const expected = reviewJournal(group, "2026-12-01");
  const byDay = (a, b) => a.date.localeCompare(b.date);
  actual.rows.sort(byDay);
  expected.rows.sort(byDay);
  assert.deepEqual(actual, expected);
  const review = analyse(actual);
  assert.equal(review.named, false);
  assert.equal(review.accounts, 1);
  assert.equal(review.months.length, 3);
  assert.equal(review.months[0].net_spending_minor, name === "finanze" ? 1126 : 890);
  assert.equal(review.months[0].income_minor, name === "finanze" ? 468 : 189000);
  assert.equal(review.months[0].excluded[name === "finanze" ? "transfer" : "pending"], 1);
  assert.equal(review.months[2].excluded.review, 1);
  process.stdout.write("OK");
}
