import test from "node:test";
import assert from "node:assert/strict";
import { model } from "../scripts/cost.mjs";

test("published price covers cash assumptions at the stated scale", () => {
  const row = model("apple", "pro");
  assert.equal(row.customers, 29);
  assert(row.balance > 0);
  assert(model("apple", "pro", { users: 28 }).balance < 0);
  assert.equal(model("apple", "pro", { users: 5 }).minimum, null);
  assert.equal(model("apple", "pro", { bank: 3 }).customers, null);
  assert(model("reduced", "pro").customers < row.customers);
  assert.equal(model("web", "pro", { users: 5 }).minimum, null);
});
test("ceil the minimum price and enforce a hard gross limit", () => {
  for (const channel of ["apple", "reduced", "web"]) {
    for (const plan of ["free", "pro"]) {
      const min = model(channel, plan).minimum;
      assert(model(channel, plan, { price: min }).balance >= 0);
      assert(model(channel, plan, { price: min - 0.01 }).balance < 0);
    }
  }
  for (
    const input of [
      { users: -1 },
      { bank: -1 },
      { price: 5.01 },
      { users: 1.5 },
      { vat: NaN },
      { reserve: 100 },
      { price: 1.987 },
    ]
  ) {
    assert.throws(() => model("apple", "pro", input));
  }
});
