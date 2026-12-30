import test from "node:test";
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { model } from "../scripts/cost.mjs";
import { cohorts, estimate, firstFit, ranges, sample, sizing } from "../scripts/hosting-model.mjs";

const near = (a, b) => assert(Math.abs(a - b) < 1e-8, String(a) + " vs " + b);
const run = (...args) => spawnSync(process.execPath, ["scripts/hosting.mjs", ...args], {
  env: {}, encoding: "utf8",
});

test("one-project case matches the base model and the extended case accounts for support", () => {
  for (const plan of ["pro", "free"]) {
    for (const ch of ["apple", "reduced", "web"]) {
      const row = estimate(ch, plan, { projects: 1, minutes: 0 });
      const base = model(ch, plan);
      near(row.balance, base.balance);
      assert.equal(row.floor, base.minimum);
      near(row.gross, row.tax + row.fees + row.risk + row.total + row.balance);
    }
  }
  const current = estimate();
  near(current.balance, -22.623529411764707);
  assert.equal(current.costs.labor, 15);
  assert.equal(current.costs.platform, 35);
  assert.equal(current.floor, 4.34);
  assert.equal(firstFit(), 53);
  assert.equal(firstFit("reduced"), 39);
  assert.equal(firstFit("web"), 38);
  assert.equal(estimate("apple", "pro", { users: 5, price: 5 }).floor, null);
  assert.equal(firstFit("apple", "pro", { price: 5 }), 25);
  assert.equal(firstFit("apple", "pro", { projects: 1, minutes: 0 }), 29);
  assert.equal(estimate("apple", "pro", { projects: 2, minutes: 0 }).balance.toFixed(2), "-7.62");
});

test("sizes cover measured body lengths, plus writes, former subscribers and backups", () => {
  for (const [bytes, sealed, ack] of [
    [1024, 1408, 1637], [250000, 333376, 333605],
    [1048576, 1398144, 1398373], [6000000, 8000044, 8000273],
  ]) {
    const row = sizing({ bytes });
    assert.equal(row.sealed, sealed);
    assert(row.full >= ack && row.full < ack + 128);
  }
  const c = sizing();
  assert.equal(c.reads, 900);
  assert.equal(c.writes, 900);
  assert.equal(c.monitored, 5400);
  assert(c.networkGB > c.bodyBytes / 1e9 + c.backupGB);
  assert.equal(sizing({ legacy: 100 }).bodyBytes, c.previousBytes);
  assert(sizing({ legacy: 50 }).bodyBytes > c.bodyBytes);
  for (const legacy of [0, 25, 50, 75, 100]) {
    const use = sizing({ users: 1, retained: 4, checks: 1, pulls: 0, writes: 1, legacy });
    assert.equal(use.reads, Math.ceil(30 * legacy / 100) + 8);
    assert.equal(use.writes, 30);
  }
  const close = sizing({ retained: 10 });
  assert(close.snapshot > c.snapshot && close.dbGB > c.dbGB && close.storedGB > c.storedGB);
  assert.equal(close.owners, 40);
  assert.equal(estimate("apple", "pro", { retained: 10 }).costs.labor, 20);
  assert.equal(sizing({ users: 16, bytes: 6000000 }).archive, "compact");
  assert.equal(sizing({ users: 17, bytes: 6000000 }).archive, "stream");
  assert.equal(sizing({ users: 1500, bytes: 6000000 }).archive, "external");
});

test("oversized free projects, missing backups and a missing provider quote are held", () => {
  for (const [channel, data, flag] of [
    ["free", { users: 30, bytes: 6000000 }, "network"],
    ["free", { baseMB: 500 }, "database"],
    ["free", { users: 50001 }, "mau"],
    ["free", { projects: 3 }, "projects"],
    ["pro", { copies: 0 }, "noBackup"],
    ["pro", { storedCopies: 0 }, "noBackup"],
    ["pro", { users: 2000, bytes: 6000000 }, "archive"],
    ["pro", { links: 1 }, "noQuote"],
  ]) {
    const r = estimate("apple", channel, data);
    assert(r.flags.includes(flag));
    assert.equal(r.withinBudget, false);
    assert.equal(r.floor, null);
  }
  const noQuote = estimate("apple", "pro", { links: 1 });
  assert.equal(noQuote.balance, null);
  assert.equal(noQuote.total, null);
  assert.equal(noQuote.costs.bank, null);
  assert.equal(firstFit("apple", "pro", { links: 1 }), null);
  const c = { links: 1.5, minimum: 20, included: 40, perLink: 0.4 };
  const q = estimate("apple", "pro", c);
  assert.equal(q.costs.bank, 22);
  assert.equal(q.floor, null);
  assert.equal(estimate("apple", "pro", { ...c, users: 20 }).costs.bank, 20);
});

test("mail allowance, overage increments, disk and independent service budgets are explicit", () => {
  assert(!sizing({ emails: 0, otherMail: 3000, otherPeak: 100 }).paidMail);
  assert(sizing({ emails: 0, otherMail: 3001 }).paidMail);
  assert(sizing({ emails: 0, otherMail: 300, otherPeak: 101 }).paidMail);
  assert.equal(sizing({ emails: 0, otherMail: 50001 }).mailUSD, 20.9);
  const over = estimate("apple", "pro", { baseMB: 7000, otherGB: 260, fx: 0.9 });
  assert.equal(over.load.diskGB, 9);
  near(over.costs.use, ((over.load.networkGB - 250) * 0.09 + 0.125) * 0.9);
  const mau = estimate("apple", "pro", { users: 100000, retained: 1, bytes: 100 });
  near(mau.costs.use, Math.max(0, mau.load.networkGB - 250) * 0.09 + 0.00325);
  const config = { peak: 100, emails: 2, projects: 1, minutes: 0, price: 1.9 };
  assert(estimate("apple", "pro", { ...config, users: 50 }).withinBudget);
  assert(!estimate("apple", "pro", { ...config, users: 51 }).withinBudget);
  assert.equal(firstFit("apple", "pro", config), 48);
});

test("the reported cent is the first passing cent, including threshold and channel cases", () => {
  for (const channel of ["apple", "reduced", "web"]) {
    for (const plan of ["free", "pro"]) {
      for (const users of [1, 5, 28, 29, 30, 52, 53, 166, 167, 750]) {
        for (const vat of [0, 7, 19, 25]) {
          const c = { users, vat };
          const r = estimate(channel, plan, c);
          const works = (price) => estimate(channel, plan, { ...c, price }).withinBudget;
          if (r.floor === null) assert(!works(5));
          else {
            assert(works(r.floor));
            if (r.floor > 0.01) assert(!works((Math.round(r.floor * 100) - 1) / 100));
          }
        }
      }
    }
  }
  assert.deepEqual(cohorts("apple", "pro", { users: 53 }).map((r) => r.users),
    [5, 15, 30, 50, 53, 75, 100, 250]);
});

test("CLI schema and €5 cap hold, with no silent fallback to a paid service", () => {
  assert.deepEqual(Object.keys(ranges).sort(), Object.keys(sample).sort());
  for (const [key, [min, max]] of Object.entries(ranges)) {
    for (const value of [min - 1, max + 1, NaN, "1", Infinity]) {
      assert.throws(() => estimate("apple", "pro", { [key]: value }));
    }
  }
  for (const v of [{ price: 2.991 }, { users: 1.1 }, { checks: 1 }, { otherPeak: 1 },
    { price: 5.0001 }, { user: 2 }]) assert.throws(() => estimate("apple", "pro", v));
  const result = run("--users", "30", "--price", "2.99", "--json");
  assert.equal(result.status, 0);
  assert.equal(JSON.parse(result.stdout).first, 53);
  for (const args of [["--users", "0"], ["--users", "1", "--users", "2"], ["--price", "5.01"],
    ["--channel", "invalid"], ["--plan", "new"], ["--test"]]) {
    const error = run(...args);
    assert.equal(error.status, 2);
    assert.equal(error.stdout, "");
  }
});
