// Sizing and monthly cash estimates for one independent managed deployment.
// No inputs from a project, no credential handling and no billing operations.
import { channels, defaults, model } from "./cost-model.mjs";

export const sample = Object.freeze({
  users: defaults.users, price: defaults.price, vat: defaults.vat, reserve: defaults.reserve,
  annual: defaults.annual, ops: defaults.ops, variable: defaults.variable,
  projects: 2, fx: 1, minutes: 1, hourly: 30,
  retained: 0, bytes: 250000, checks: 6, pulls: 1, writes: 1, legacy: 0,
  copies: 30, storedCopies: 14, overhead: 15, baseMB: 100, otherGB: 0,
  emails: 2, peak: 30, otherMail: 0, otherPeak: 0,
  links: 0, minimum: 0, included: 0, perLink: 0,
});

// Values outside the supported planning range are refused, never clamped.
export const ranges = Object.freeze({
  users: [1, 100000], price: [0.01, 5, 2], vat: [0, 100, 2], reserve: [0, 99, 2],
  annual: [0, 10000, 2], ops: [0, 100000, 2], variable: [0, 100, 2],
  projects: [1, 5], fx: [0.01, 5, 4], minutes: [0, 60, 2], hourly: [0, 500, 2],
  retained: [0, 100000], bytes: [1, 6000000], checks: [0, 96],
  pulls: [0, 96], writes: [0, 96], legacy: [0, 100],
  copies: [0, 120], storedCopies: [0, 365], overhead: [0, 200],
  baseMB: [0, 100000], otherGB: [0, 100000, 2],
  emails: [0, 50], peak: [0, 100], otherMail: [0, 100000], otherPeak: [0, 100000],
  links: [0, 10, 2], minimum: [0, 100000, 2], included: [0, 1000000],
  perLink: [0, 100, 2],
});
function inputs(data) {
  if (!data || typeof data !== "object" || Array.isArray(data)) throw RangeError("inputs");
  for (const k of Object.keys(data)) if (!Object.hasOwn(ranges, k)) throw RangeError("option");
  const c = { ...sample, ...data };
  for (const [k, [lo, hi, decimals = 0]] of Object.entries(ranges)) {
    const n = c[k], scaled = n * 10 ** decimals;
    if (!Number.isFinite(n) || n < lo || n > hi ||
      Math.abs(scaled - Math.round(scaled)) > 1e-7 ||
      (!decimals && !Number.isSafeInteger(n))) throw RangeError(k);
  }
  if (c.pulls + c.writes > c.checks) throw RangeError("checks");
  if (c.otherPeak > c.otherMail) throw RangeError("otherMail");
  return c;
}

const GB = 1e9;
const plus = (n) => Math.max(0, n);
const roundUp = (n) => Math.ceil(n - 1e-9);
export function sizing(c = {}) {
  c = inputs(c);
  const owners = c.users + c.retained;
  const sealed = 4 + 4 * Math.ceil((c.bytes + 28) / 3);
  const full = sealed + 320;
  const monitored = c.users * c.checks * 30;
  const fallback = c.legacy / 100;
  const old = roundUp(monitored * fallback);
  const pulls = old + roundUp(30 * c.users * c.pulls * (1 - fallback));
  const writes = 30 * c.users * c.writes;
  // Also allow two full exports per former subscriber each month.
  const reads = pulls + 2 * c.retained;
  const bodyBytes = (reads + writes) * full + 256 * (monitored + 2 * c.retained) +
    200 * (monitored - old);
  const previousBytes = (monitored + writes + 2 * c.retained) * full +
    256 * (monitored + 2 * c.retained);
  const snapshot = (sealed + 512) * owners + 1024;
  const archive = snapshot < 128 * 1024 ** 2 ? "compact"
    : snapshot <= 8 * 1024 ** 3 ? "stream" : "external";
  const backupGB = snapshot * c.copies / GB;
  const storedGB = snapshot * c.storedCopies / GB;
  const networkGB = (bodyBytes / GB + backupGB + owners * 0.000128) *
    (1 + c.overhead / 100) + c.otherGB;
  // Estimate relation overhead separately from provisioned disk capacity.
  const dbGB = c.baseMB / 1000 + (sealed + 512) * owners * 1.35 / GB;
  const diskGB = Math.max(8, Math.ceil(dbGB / 0.8));
  const monthMail = c.emails * owners + c.otherMail;
  const dayMail = Math.max(Math.ceil(monthMail / 30),
    roundUp(c.emails * owners * c.peak / 100) + c.otherPeak);
  const paidMail = monthMail > 3000 || dayMail > 100;
  const mailUSD = paidMail ? 20 + 0.9 * Math.ceil(plus(monthMail - 50000) / 1000) : 0;
  const accounts = roundUp(c.users * c.links);
  return {
    owners, sealed, full, monitored, reads, writes, bodyBytes, previousBytes, snapshot,
    archive, backupGB, storedGB, networkGB, dbGB, diskGB, monthMail, dayMail,
    paidMail, mailUSD, accounts,
  };
}

export function estimate(channel = "apple", plan = "pro", data = {}) {
  const c = inputs(data);
  if (!Object.hasOwn(channels, channel) || !["pro", "free"].includes(plan)) {
    throw RangeError("scenario");
  }
  const load = sizing(c);
  const pro = plan === "pro";
  const { share, processor, flat } = channels[channel];
  const gross = c.price * c.users;
  const taxable = gross / (1 + c.vat / 100);
  const fees = taxable * (1 - share) + processor * gross + flat * c.users;
  const payout = taxable - fees;
  const risk = Math.max(0, payout * c.reserve / 100);
  const platform = pro ? (25 + (c.projects - 1) * 10) * c.fx : 0;
  const use = pro ? c.fx * (
    plus(load.networkGB - 250) * 0.09 + plus(load.diskGB - 8) * 0.125 +
    plus(load.owners - 100000) * 0.00325
  ) : 0;
  const mail = load.mailUSD * c.fx;
  const labor = load.owners * c.minutes * c.hourly / 60;
  const bank = c.minimum + plus(load.accounts - c.included) * c.perLink;
  const costs = {
    membership: c.annual / 12, ops: c.ops, platform, use, mail, labor, bank,
    other: c.users * c.variable,
  };
  const total = Object.values(costs).reduce((a, b) => a + b, 0);
  const flags = [];
  if (!pro) {
    if (load.networkGB > 5) flags.push("network");
    if (load.dbGB > 0.5) flags.push("database");
    if (load.owners > 50000) flags.push("mau");
    if (c.projects > 2) flags.push("projects");
  }
  if (load.archive === "external") flags.push("archive");
  if (!c.copies || !c.storedCopies) flags.push("noBackup");
  if (load.accounts > 0 && !c.minimum && !c.perLink) flags.push("noQuote");
  const unknown = flags.includes("noQuote");
  if (unknown) costs.bank = null;
  const balance = unknown ? null : payout - risk - total;
  const floor = model(channel, plan, {
    price: c.price, users: c.users, vat: c.vat, reserve: c.reserve,
    annual: 0, ops: 0, pro: 0, free: 0, variable: total / c.users, bank: 0,
  }).minimum;
  return {
    channel, plan, load, fees, gross, tax: gross - taxable, payout, risk, costs,
    total: unknown ? null : total, balance, flags,
    floor: flags.length ? null : floor,
    // These are estimates, not storefront price points or approvals.
    withinBudget: flags.length === 0 && balance >= -1e-8,
  };
}

// A provider threshold can cause a second loss after the first positive
// result. Check each group independently instead of scaling a unit margin.
export function cohorts(channel = "apple", plan = "pro", data = {}) {
  const c = inputs(data);
  const sizes = [...new Set([5, 15, 30, 50, 75, 100, 250, c.users])].sort((a, b) => a - b);
  return sizes.map((users) => ({ users, ...estimate(channel, plan, { ...c, users }) }));
}

// First group that covers this price in an explicitly bounded search.
// Re-evaluate the exact target separately, especially at mail tier changes.
export function firstFit(channel = "apple", plan = "pro", data = {}) {
  const c = inputs(data);
  for (let users = 1; users <= 1000; users++) {
    const row = estimate(channel, plan, { ...c, users });
    if (row.withinBudget) return users;
    if (row.flags.length) return null;
  }
  return null;
}
