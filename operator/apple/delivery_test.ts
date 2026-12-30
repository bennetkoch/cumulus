import { strict as assert } from "node:assert";
import { generateKeyPairSync } from "node:crypto";
import type {
  CheckTestNotificationResponse,
  ResponseBodyV2DecodedPayload,
} from "@apple/app-store-server-library";
import { bundle } from "../../supabase/functions/_shared/billing.ts";
import { SandboxClient } from "./client.ts";
import { inspectDelivery } from "./delivery.ts";

const now = Date.parse("2026-03-26T14:00:00Z");
const reference = crypto.randomUUID();
const check = ["--check-sandbox-test"], send = ["--request-sandbox-test"];
const clock = () => now;
const assertion = "fixture.test.notice";
const result = {
  signedPayload: assertion,
  sendAttempts: [{ attemptDate: now, sendAttemptResult: "SUCCESS" }],
};
const notice = {
  notificationType: "TEST",
  signedDate: now - 1000,
  data: { bundleId: bundle, environment: "Sandbox" },
};
const env: Record<string, string> = {
  CUMULUS_STORE_ENVIRONMENT: "Sandbox",
  CUMULUS_TEST_NOTIFICATION_TOKEN: reference,
};
const read = (name: string) => env[name];
const immediate = (_ms: number) => Promise.resolve();
const provider = (
  response: CheckTestNotificationResponse = result,
  decoded: ResponseBodyV2DecodedPayload = notice,
) => ({
  requestTestNotification: () =>
    Promise.reject(new Error("Unexpected request")),
  getTestNotificationStatus: (token: string) => {
    assert.equal(token, reference);
    return Promise.resolve(response);
  },
  decodeNotification: (s: string) => {
    assert.equal(s, assertion);
    return Promise.resolve(decoded);
  },
});

Deno.test("read mode checks a fresh signed test without sending anything", async () => {
  const calls: string[] = [];
  const status = await inspectDelivery(
    check,
    read,
    (_, sending) => {
      calls.push("connect");
      assert.equal(sending, false);
      return {
        ...provider(),
        requestTestNotification: () => {
          calls.push("send");
          return Promise.resolve({ testNotificationToken: reference });
        },
      };
    },
    immediate,
    clock,
  );
  assert.deepEqual(calls, ["connect"]);
  assert.deepEqual(status, {
    state: "SANDBOX_TEST_HTTP_ACCEPTED",
    attempts: 1,
    at: new Date(now).toISOString(),
  });
  assert(!JSON.stringify(status).includes(reference));
});
Deno.test("explicit Sandbox request happens once, including delayed status", async () => {
  for (const ready of [true, false]) {
    const calls: string[] = [];
    let gets = 0;
    const value = await inspectDelivery(send, read, (_, sending) => {
      assert(sending);
      return {
        ...provider(),
        requestTestNotification: () => {
          calls.push("request");
          return Promise.resolve({ testNotificationToken: reference });
        },
        getTestNotificationStatus: (token: string) => {
          ++gets;
          assert.equal(token, reference);
          calls.push("get");
          return Promise.resolve(
            gets === 3 && ready ? result : { sendAttempts: [] },
          );
        },
      };
    }, (n) => {
      calls.push(String(n));
      return Promise.resolve();
    }, clock);
    assert.deepEqual(calls, [
      "request",
      "get",
      "5000",
      "get",
      "15000",
      "get",
      ...ready ? [] : ["30000", "get"],
    ]);
    if (ready) assert.equal(value.state, "SANDBOX_TEST_HTTP_ACCEPTED");
    else assert.deepEqual(value, { state: "HOLD", reason: "PENDING" });
  }
});
Deno.test("a lost test response is never retried or logged", async () => {
  for (const broken of ["error", "bad reference"]) {
    let calls = 0;
    const value = await inspectDelivery(
      send,
      read,
      () => ({
        ...provider(),
        requestTestNotification: () => {
          calls++;
          return broken === "error"
            ? Promise.reject(new Error(reference))
            : Promise.resolve({ testNotificationToken: "../private" });
        },
      }),
      immediate,
      clock,
    );
    assert.equal(calls, 1);
    assert.deepEqual(value, { state: "HOLD", reason: "REQUEST_UNKNOWN" });
    assert(!JSON.stringify(value).includes(reference));
  }
});
Deno.test("missing, stale or unrelated signed material never counts as delivery", async () => {
  for (
    const decoded of [
      { ...notice, notificationType: "DID_RENEW" },
      { ...notice, data: undefined },
      { ...notice, data: { ...notice.data, bundleId: "com.example" } },
      { ...notice, data: { ...notice.data, environment: "Production" } },
      {
        ...notice,
        data: { ...notice.data, signedTransactionInfo: "unrelated" },
      },
      { ...notice, signedDate: now - 16 * 60000 },
      { ...notice, signedDate: now + 301000 },
    ]
  ) {
    const value = await inspectDelivery(
      check,
      read,
      () => provider(result, decoded),
      immediate,
      clock,
    );
    assert.deepEqual(value, { state: "HOLD", reason: "UNVERIFIED" });
  }
  const value = await inspectDelivery(
    check,
    read,
    () => ({
      ...provider(),
      decodeNotification: () => Promise.reject(new Error(reference)),
    }),
    immediate,
    clock,
  );
  assert.deepEqual(value, { state: "HOLD", reason: "UNVERIFIED" });
});
Deno.test("latest delivery result wins and ambiguous attempts hold", async () => {
  const ok = result.sendAttempts[0],
    late = { ...ok, attemptDate: now + 500, sendAttemptResult: "TIMED_OUT" };
  for (const attempts of [[ok, late], [late, ok]]) {
    const value = await inspectDelivery(
      check,
      read,
      () => provider({ ...result, sendAttempts: attempts }),
      immediate,
      clock,
    );
    assert.deepEqual(value, { state: "HOLD", reason: "DELIVERY", attempts: 2 });
  }
  for (
    const bad of [
      { ...result, signedPayload: "" },
      { ...result, signedPayload: "a".repeat(124001) + ".m.n" },
      { ...result, sendAttempts: [ok, ok] },
      { ...result, sendAttempts: [{}] },
      { ...result, sendAttempts: [{ ...ok, attemptDate: now - 86400000 }] },
      { ...result, sendAttempts: [{ ...ok, attemptDate: now + 301000 }] },
    ]
  ) {
    const value = await inspectDelivery(
      check,
      read,
      () => provider(bad),
      immediate,
      clock,
    );
    assert.deepEqual(value, { state: "HOLD", reason: "UNVERIFIED" });
  }
});
Deno.test("delivery requires Sandbox and an explicit, single action", async () => {
  let connections = 0;
  const connect = () => {
    connections++;
    return provider();
  };
  for (
    const args of [[], ["--send"], ["--production"], [...send, ...check], [
      ...check,
      "token",
    ]]
  ) {
    assert.equal((await inspectDelivery(args, read, connect)).state, "HOLD");
  }
  for (const mode of ["Production", "sandbox", undefined]) {
    assert.equal(
      (await inspectDelivery(send, () => mode, connect)).state,
      "HOLD",
    );
  }
  for (
    const invalid of [
      "../wrong",
      undefined,
      reference + "/next",
      reference + "?a",
      "",
    ]
  ) {
    const settings = (k: string) =>
      k === "CUMULUS_TEST_NOTIFICATION_TOKEN" ? invalid : read(k);
    assert.equal(
      (await inspectDelivery(check, settings, connect)).state,
      "HOLD",
    );
  }
  assert.equal(connections, 0);
});
Deno.test("official Sandbox client keeps history, test request and test read separate", async () => {
  const pair = generateKeyPairSync("ec", { namedCurve: "prime256v1" });
  const settings: Record<string, string> = {
    CUMULUS_STORE_ENVIRONMENT: "Sandbox",
    CUMULUS_IAP_ISSUER: crypto.randomUUID(),
    CUMULUS_IAP_KEY_ID: "DEMO123456",
    CUMULUS_IAP_PRIVATE_KEY: pair.privateKey.export({
      format: "pem",
      type: "pkcs8",
    }).toString(),
  };
  const calls: string[] = [];
  const mock: typeof fetch = (url, options) => {
    const target = new URL(String(url));
    assert.equal(target.origin, "https://api.storekit-sandbox.apple.com");
    assert.equal(options?.redirect, "error");
    assert.equal(options?.cache, "no-store");
    assert.equal(target.search, "");
    assert(!options?.body);
    assert(
      new Headers(options?.headers).get("authorization")?.startsWith("Bearer "),
    );
    calls.push(options?.method + " " + target.pathname);
    return Promise.resolve(
      Response.json(
        options?.method === "POST"
          ? { testNotificationToken: reference }
          : result,
      ),
    );
  };
  const reader = new SandboxClient((k) => settings[k], "delivery-read", mock);
  const request = new SandboxClient(
    (k) => settings[k],
    "delivery-request",
    mock,
  );
  const history = new SandboxClient((k) => settings[k], "history", mock);
  await assert.rejects(() => reader.requestTestNotification());
  await assert.rejects(() => history.requestTestNotification());
  await assert.rejects(() => history.getTestNotificationStatus(reference));
  await assert.rejects(() => request.getAllSubscriptionStatuses("713"));
  await assert.rejects(() => reader.getAllSubscriptionStatuses("713"));
  assert.deepEqual(calls, []);
  assert.equal(
    (await request.requestTestNotification()).testNotificationToken,
    reference,
  );
  assert.deepEqual(await reader.getTestNotificationStatus(reference), result);
  assert.deepEqual(calls, [
    "POST /inApps/v1/notifications/test",
    "GET /inApps/v1/notifications/test/" + reference,
  ]);
});
