// No Apple accounts, production credentials, network permissions or files.
// Signed-object decoding is substituted only at this test boundary.
import { strict as assert } from "node:assert";
import { generateKeyPairSync } from "node:crypto";
import {
  bundle,
  type Notification,
  product,
  type Transaction,
} from "../../supabase/functions/_shared/billing.ts";
import { Hold, plan, type Source } from "./plan.ts";
import { parse, run } from "./reconcile.ts";
import { applySandbox } from "./write.ts";
import { source } from "./source.ts";

const now = Math.floor(Date.now() / 1000) * 1000, hour = 3600000;
const range = { startDate: now - hour, endDate: now - 60000 };
const iso = (n: number) => new Date(n).toISOString().replace(".000Z", "Z");
const args = ["--check-sandbox", iso(range.startDate), iso(range.endDate)];
const env = (k: string) =>
  k === "CUMULUS_STORE_ENVIRONMENT" ? "Sandbox" : undefined;
const account = crypto.randomUUID();
const example: Transaction = {
  appAccountToken: account,
  environment: "Sandbox",
  bundleId: bundle,
  productId: product,
  transactionId: "80001",
  originalTransactionId: "80000",
  type: "Auto-Renewable Subscription",
  purchaseDate: now - 120000,
  signedDate: now - 100000,
  expiresDate: now + 3600000,
  inAppOwnershipType: "PURCHASED",
  quantity: 1,
};
const notice: Notification = {
  notificationType: "SUBSCRIBED",
  data: {
    signedTransactionInfo: "demo.notice.tx",
    bundleId: bundle,
    environment: "Sandbox",
  },
};
function fixture(
  tx: Partial<Transaction> = {},
  status = 1,
  other: Partial<Source> = {},
): Source {
  return {
    getNotificationHistory: () =>
      Promise.resolve({
        hasMore: false,
        notificationHistory: [{ signedPayload: "demo.page.first" }],
      }),
    decodeNotification: () => Promise.resolve(notice),
    decodeTransaction: (v) =>
      Promise.resolve(v === "demo.notice.tx" ? example : { ...example, ...tx }),
    getAllSubscriptionStatuses: () =>
      Promise.resolve({
        environment: "Sandbox",
        bundleId: bundle,
        data: [{
          lastTransactions: [{
            status,
            originalTransactionId: example.originalTransactionId,
            signedTransactionInfo: "demo.current.tx",
          }],
        }],
      }),
    ...other,
  };
}
const read = (src: Source) => plan(src, range, () => now);
async function reject(src: Source, reason?: string) {
  await assert.rejects(
    () => read(src),
    reason
      ? (e: unknown) => e instanceof Hold && e.reason === reason
      : () => true,
  );
}

Deno.test("Explicit Sandbox intervals and immutable one-hour windows", () => {
  assert.deepEqual(parse(args, now), { apply: false, range });
  for (
    const a of [
      [],
      ["--apply", ...args.slice(1)],
      [...args, "x"],
      [args[0], "0", args[2]],
      [args[0], args[2], args[1]],
      [args[0], iso(now - hour - 1000), iso(now)],
      [args[0], iso(now - 30 * 24 * hour), iso(now - 30 * 24 * hour + 1000)],
      [args[0], args[2], iso(now + 2000)],
      [args[0], args[1].slice(0, -1), args[2]],
      [args[0], args[2], args[2]],
    ]
  ) {
    assert.throws(() => parse(a, now));
  }
});
Deno.test("Empty histories are complete only with an explicit end", async () => {
  const quiet = await read(
    fixture({}, 1, {
      getNotificationHistory: () =>
        Promise.resolve({ notificationHistory: [], hasMore: false }),
    }),
  );
  assert.equal(quiet.rows.length, 0);
  assert.equal(quiet.counts.pages, 1);
  for (
    const page of [
      {},
      { hasMore: false },
      { notificationHistory: [] },
      { hasMore: true, notificationHistory: [] },
      { hasMore: true, notificationHistory: [], paginationToken: "page" },
      {
        hasMore: false,
        notificationHistory: Array.from(
          { length: 21 },
          () => ({ signedPayload: "demo.hist.rec" }),
        ),
      },
    ]
  ) {
    await reject(
      fixture({}, 1, { getNotificationHistory: () => Promise.resolve(page) }),
      "PAGE",
    );
  }
});
Deno.test("Repeated cursors stop the scan. Empty pages never advance it", async () => {
  let calls = 0;
  await reject(
    fixture({}, 1, {
      getNotificationHistory: () => {
        calls++;
        return Promise.resolve({
          hasMore: true,
          paginationToken: "p",
          notificationHistory: [{ signedPayload: "demo.hist.rec" }],
        });
      },
    }),
    "PAGE",
  );
  assert.equal(calls, 2);
  calls = 0;
  await reject(
    fixture({}, 1, {
      getNotificationHistory: () =>
        Promise.resolve({
          hasMore: true,
          paginationToken: String(++calls),
          notificationHistory: [{ signedPayload: "demo.hist.rec" }],
        }),
    }),
    "LIMIT",
  );
  assert.equal(calls, 20);
});
Deno.test("One current lookup per chain across pages, including successful deliveries", async () => {
  const cursors: Array<string | null> = [];
  let lookups = 0;
  const src = fixture({
    transactionId: "80002",
    purchaseDate: now - 30000,
    signedDate: now - 24000,
  });
  const real = src.getAllSubscriptionStatuses;
  src.getAllSubscriptionStatuses = (id) => {
    assert.equal(id, example.originalTransactionId);
    lookups++;
    return real(id);
  };
  src.getNotificationHistory = (cursor, request) => {
    assert.deepEqual(request, range);
    cursors.push(cursor);
    return Promise.resolve({
      hasMore: cursor === null,
      paginationToken: "p",
      notificationHistory: [{ signedPayload: "demo.page.first" }, {
        signedPayload: "demo.page.second",
      }],
    });
  };
  const r = await read(src);
  assert.deepEqual(cursors, [null, "p"]);
  assert.equal(lookups, 1);
  assert.equal(r.counts.notices, 4);
  assert.equal(r.rows.length, 1);
  assert.equal(r.counts.active, 1);
  assert.equal(r.rows[0].period_at, new Date(now - 30000).toISOString());
  assert.equal(r.rows[0].account_token, account);
});
Deno.test("A historical refund is superseded by a verified current renewal", async () => {
  const src = fixture({}, 1, {
    decodeNotification: () =>
      Promise.resolve({ ...notice, notificationType: "REFUND" }),
    decodeTransaction: (v) =>
      Promise.resolve(
        v === "demo.notice.tx"
          ? { ...example, revocationDate: now - 110000 }
          : {
            ...example,
            transactionId: "80808",
            purchaseDate: now - 30000,
            signedDate: now - 20000,
          },
      ),
  });
  const result = await read(src);
  assert.equal(result.counts.active, 1);
  assert(!result.rows[0].is_revoked);
});
Deno.test("Apple TEST and other signed products never touch a subscription", async () => {
  for (
    const src of [
      fixture({}, 1, {
        decodeNotification: () => Promise.resolve({ notificationType: "TEST" }),
      }),
      fixture({}, 1, {
        decodeTransaction: () =>
          Promise.resolve({ ...example, productId: "other" }),
      }),
    ]
  ) {
    src.getAllSubscriptionStatuses = () => {
      throw Error("unexpected lookup");
    };
    const r = await read(src);
    assert.equal(r.rows.length, 0);
    assert.equal(r.counts.unrelated, 1);
  }
});
Deno.test("Signed refund, expiration and billing retry cannot extend access", async () => {
  const refund = await read(
    fixture({ signedDate: now - 5000, revocationDate: now - 15000 }, 5),
  );
  assert.equal(refund.counts.revoked, 1);
  assert(refund.rows[0].is_revoked);
  for (const status of [2, 3]) {
    const r = await read(
      fixture({ signedDate: now - 4000, expiresDate: now - 9000 }, status),
    );
    assert.equal(r.counts.expired, 1);
    assert.equal(r.counts.active, 0);
  }
});
Deno.test("Never fabricate grace, revocation or a future term from unsigned status", async () => {
  await reject(fixture({}, 4), "GRACE");
  for (const code of [0, 2, 3, 5, 6]) await reject(fixture({}, code), "STATE");
  await reject(
    fixture({ revocationDate: now - 55000, signedDate: now - 50000 }, 1),
    "STATE",
  );
  await reject(
    fixture({ signedDate: now - 10000, expiresDate: now - 20000 }, 1),
    "STATE",
  );
});
Deno.test("Reject mismatched identities and older or conflicting periods", async () => {
  for (
    const delta of [
      { appAccountToken: crypto.randomUUID() },
      { originalTransactionId: "81011" },
      { productId: "other" },
      { bundleId: "other" },
      { environment: "Production" },
      { quantity: 2 },
      { appAccountToken: undefined },
    ]
  ) await reject(fixture(delta));
  await reject(
    fixture({ purchaseDate: now - 200000, signedDate: now - 2000 }),
    "PERIOD",
  );
  await reject(fixture({ signedDate: now - 110000 }), "PERIOD");
  await reject(fixture({ expiresDate: now + 200000 }), "PERIOD");
  await reject(
    fixture({}, 1, {
      decodeNotification: () =>
        Promise.resolve({ ...notice, notificationType: "REFUND" }),
    }),
    "NOTICE",
  );
});
Deno.test("A chain may not switch owners between history pages", async () => {
  let n = 0;
  await reject(
    fixture({}, 1, {
      getNotificationHistory: () =>
        Promise.resolve({
          hasMore: false,
          notificationHistory: [{ signedPayload: "demo.page.first" }, {
            signedPayload: "demo.page.next",
          }],
        }),
      decodeTransaction: () =>
        Promise.resolve({
          ...example,
          appAccountToken: ++n === 1 ? account : crypto.randomUUID(),
        }),
    }),
    "IDENTITY",
  );
});
Deno.test("Incomplete notifications and ambiguous status groups stop review", async () => {
  for (
    const entry of [
      { notificationType: "DID_RENEW" },
      { ...notice, data: { ...notice.data, bundleId: "different" } },
      { ...notice, data: { ...notice.data, environment: "Production" } },
      { ...notice, data: { ...notice.data, signedTransactionInfo: "" } },
    ]
  ) {
    await reject(
      fixture({}, 1, { decodeNotification: () => Promise.resolve(entry) }),
    );
  }
  const item = {
    status: 1,
    originalTransactionId: example.originalTransactionId,
    signedTransactionInfo: "demo.last.tx",
  };
  for (
    const data of [[], [{}], [{
      lastTransactions: [{ ...item, originalTransactionId: "80099" }],
    }], [{ lastTransactions: [item, item] }]]
  ) {
    await reject(
      fixture({}, 1, {
        getAllSubscriptionStatuses: () =>
          Promise.resolve({ environment: "Sandbox", bundleId: bundle, data }),
      }),
      "STATE",
    );
  }
});
Deno.test("A changing clock or a crossed expiry requires fresh review", async () => {
  let n = 0;
  await assert.rejects(
    () =>
      plan(
        fixture({ signedDate: now - 4000, expiresDate: now + 1000 }),
        range,
        () => now + (++n === 3 ? 2000 : 0),
      ),
    Hold,
  );
  await assert.rejects(
    () => plan(fixture(), range, () => now + (++n * 70000)),
    Hold,
  );
});
Deno.test("No check opens a writer. Failure on the last record blocks all writing", async () => {
  let writes = 0;
  const write = () => Promise.resolve(++writes);
  let r = await run(args, env, () => fixture(), write);
  assert.equal(r.state, "CHECKED_SANDBOX");
  assert.equal(writes, 0);
  assert(!JSON.stringify(r).includes(account));
  const commit = ["--apply-sandbox", ...args.slice(1)];
  r = await run(commit, env, () =>
    fixture({}, 1, {
      getNotificationHistory: () =>
        Promise.resolve({
          hasMore: false,
          notificationHistory: [{ signedPayload: "demo.page.first" }, {
            signedPayload: "demo.page.second",
          }],
        }),
      decodeNotification: (v) =>
        v.endsWith("second")
          ? Promise.reject(Error("sensitive test value " + account))
          : Promise.resolve(notice),
    }), write);
  assert.deepEqual(r, { state: "HOLD", reason: "UNVERIFIED" });
  assert.equal(writes, 0);
  r = await run(commit, env, () => fixture(), write);
  assert.equal(r.state, "APPLIED_SANDBOX");
  assert.equal(writes, 1);
});
Deno.test("No Production option, no implicitly selected credentials", async () => {
  for (const mode of [undefined, "production", "Production", "sandbox", ""]) {
    const read = () => mode;
    assert.throws(() => source(read), Hold);
    await assert.rejects(() => applySandbox(read, []), Hold);
    const r = await run(args, read, () => {
      throw Error("unexpected");
    });
    assert.deepEqual(r, { state: "HOLD", reason: "ENVIRONMENT" });
  }
  const row = (await read(fixture())).rows[0];
  await assert.rejects(
    () => applySandbox(env, [{ ...row, store_environment: "Production" }]),
    Hold,
  );
  assert.throws(() => source(env), Hold);
});
Deno.test("Official API client uses only allowed Sandbox requests, without network", async () => {
  const pair = generateKeyPairSync("ec", { namedCurve: "prime256v1" });
  const secret = pair.privateKey.export({ format: "pem", type: "pkcs8" })
    .toString();
  const settings: Record<string, string> = {
    CUMULUS_STORE_ENVIRONMENT: "Sandbox",
    CUMULUS_IAP_ISSUER: crypto.randomUUID(),
    CUMULUS_IAP_KEY_ID: "DEMO123456",
    CUMULUS_IAP_PRIVATE_KEY: secret,
  };
  const calls: string[] = [];
  const client = source((k) => settings[k], (input, params) => {
    const u = new URL(String(input));
    assert.equal(u.origin, "https://api.storekit-sandbox.apple.com");
    assert.equal(params?.redirect, "error");
    assert.equal(params?.cache, "no-store");
    assert(params?.signal);
    assert(
      new Headers(params?.headers).get("authorization")?.startsWith("Bearer "),
    );
    assert(!JSON.stringify(params).includes(secret));
    calls.push(u.pathname);
    if (params?.method === "POST") {
      assert.deepEqual(JSON.parse(String(params.body)), range);
      assert.equal(u.searchParams.get("paginationToken"), "page 2");
      return Promise.resolve(
        Response.json({ hasMore: false, notificationHistory: [] }),
      );
    }
    assert.equal(params?.method, "GET");
    return Promise.resolve(
      Response.json({ environment: "Sandbox", bundleId: bundle, data: [] }),
    );
  });
  assert.equal(
    (await client.getNotificationHistory("page 2", range)).hasMore,
    false,
  );
  assert.equal(
    (await client.getAllSubscriptionStatuses("80000")).environment,
    "Sandbox",
  );
  assert.deepEqual(calls, [
    "/inApps/v1/notifications/history",
    "/inApps/v1/subscriptions/80000",
  ]);
  for (
    const response of [
      () => new Response(null, { status: 503 }),
      () => new Response("wrong"),
      () =>
        new Response(new Uint8Array(3000001), {
          headers: { "Content-Type": "application/json" },
        }),
    ]
  ) {
    const unready = source(
      (k) => settings[k],
      () => Promise.resolve(response()),
    );
    await assert.rejects(
      () => unready.getNotificationHistory(null, range),
      Hold,
    );
  }
});
