import {
  answer,
  bundle,
  eventFor,
  type EventRow,
  handle,
  InvalidProof,
  product,
  type Services,
  type Transaction,
} from "./billing.ts";
import { apple, appleRoot } from "./apple.ts";
import { writerConfig } from "./writer.ts";
import { backend, endpoint } from "./service.ts";

function requireValue(pass: unknown): asserts pass {
  if (!pass) throw Error("Unexpected test outcome");
}
function equal<T>(left: T, right: T) {
  requireValue(left === right);
}
const user = crypto.randomUUID();
const time = Date.now();
const base: Transaction = {
  bundleId: bundle,
  productId: product,
  appAccountToken: user,
  environment: "Production",
  transactionId: "1200131",
  originalTransactionId: "1200130",
  quantity: 1,
  type: "Auto-Renewable Subscription",
  inAppOwnershipType: "PURCHASED",
  signedDate: time,
  purchaseDate: time - 30_000,
  expiresDate: time + 30 * 86400_000,
};
const proof = ["local", "signed", "unit"].join(".");
const auth = "Bearer " + proof;
function request(
  obj: unknown = { signedTransaction: proof },
  bearer: string | null = auth,
) {
  const headers = new Headers({ "content-type": "application/json" });
  if (bearer) headers.set("Authorization", bearer);
  return new Request("https://example.invalid/", {
    method: "POST",
    body: JSON.stringify(obj),
    headers,
  });
}
function mock(t: Transaction = base) {
  const writes: EventRow[] = [];
  const service: Services = {
    environment: "Production",
    member: async (bearer) => bearer === auth ? user : null,
    decodeTransaction: async () => t,
    decodeNotification: async () => ({
      notificationType: "DID_RENEW",
      data: {
        signedTransactionInfo: proof,
        environment: "Production",
        bundleId: bundle,
      },
    }),
    record: async (event) => {
      writes.push(event);
      return true;
    },
  };
  return { service, writes };
}
Deno.test("verified purchase and renewal are scoped to one subscription", async () => {
  const { service, writes } = mock();
  equal((await handle(request(), service, "purchase")).status, 200);
  equal(
    (await handle(
      request({ signedPayload: proof }, null),
      service,
      "notification",
    )).status,
    200,
  );
  equal(writes.length, 2);
  equal(writes[0].account_token, user);
  equal(writes[0].receipt_hash, writes[1].receipt_hash);
  equal(writes[0].receipt_hash.length, 64);
  requireValue(!JSON.stringify(writes).includes(proof));
  const restored = await eventFor(
    { ...base, transactionId: "52138211" },
    "Production",
    user,
  );
  equal(restored.receipt_hash, writes[0].receipt_hash);
  const sandbox = await eventFor(
    { ...base, environment: "Sandbox" },
    "Sandbox",
    user,
  );
  requireValue(restored.receipt_hash !== sandbox.receipt_hash);
});
Deno.test("a negative entitlement is recorded without access", async () => {
  const { service, writes } = mock({ ...base, revocationDate: time });
  equal((await handle(request(), service, "purchase")).status, 200);
  equal(writes[0].is_revoked, true);
  const expired = await eventFor(
    { ...base, expiresDate: time - 1 },
    "Production",
    user,
  );
  requireValue(Date.parse(expired.ends_at) < time);
});
Deno.test("other users, products, quantities, bundle IDs and environments cannot be used", async () => {
  for (
    const invalid of [
      { appAccountToken: crypto.randomUUID() },
      { appAccountToken: undefined },
      { appAccountToken: "no" },
      { bundleId: "another.app" },
      { productId: "other" },
      { environment: "Sandbox" },
      { environment: "Xcode" },
      { inAppOwnershipType: "FAMILY_SHARED" },
      { type: "Consumable" },
      { isUpgraded: false, quantity: 2 },
      { transactionId: undefined },
      { originalTransactionId: "a097" },
      { expiresDate: time + 50 * 86400_000 },
      { expiresDate: time - 50_000 },
      { purchaseDate: time + 3600_000 },
      { signedDate: NaN },
      { revocationDate: time + 86400_000 },
      { expiresDate: undefined },
      { purchaseDate: 0 },
      { quantity: undefined },
    ]
  ) {
    const { service, writes } = mock({ ...base, ...invalid });
    equal((await handle(request(), service, "purchase")).status, 400);
    equal(writes.length, 0);
  }
});
Deno.test("requires a valid Auth membership before decoding a direct purchase", async () => {
  const { service, writes } = mock();
  service.decodeTransaction = () => {
    throw Error("must not be reached");
  };
  equal(
    (await handle(request(undefined, null), service, "purchase")).status,
    401,
  );
  equal(
    (await handle(request(undefined, "Bearer a.b.c"), service, "purchase"))
      .status,
    403,
  );
  equal(
    (await handle(
      request({ signedTransaction: proof, owner_id: user }),
      service,
      "purchase",
    )).status,
    400,
  );
  equal(
    (await handle(
      request({ signedTransaction: "x".repeat(64000) }),
      service,
      "purchase",
    )).status,
    400,
  );
  equal(
    (await handle(new Request("https://example.invalid"), service, "purchase"))
      .status,
    405,
  );
  equal(writes.length, 0);
});
Deno.test("verifies notifications before any side effect and rejects unsigned negative signals", async () => {
  const { service, writes } = mock();
  async function send() {
    return await handle(
      request({ signedPayload: proof }, null),
      service,
      "notification",
    );
  }
  service.decodeNotification = async () => ({ notificationType: "TEST" });
  equal((await send()).status, 200);
  equal(writes.length, 0);
  service.decodeNotification = async () => ({
    notificationType: "REFUND",
    data: {
      environment: "Production",
      bundleId: bundle,
      signedTransactionInfo: proof,
    },
  });
  equal((await send()).status, 400);
  equal(writes.length, 0);
  service.decodeNotification = () => {
    throw new InvalidProof();
  };
  equal((await send()).status, 400);
  service.decodeNotification = () => {
    throw Error("temporarily unavailable");
  };
  equal((await send()).status, 503);
  service.decodeTransaction = () => {
    throw new InvalidProof();
  };
  equal((await handle(request(), service, "purchase")).status, 400);
  equal(writes.length, 0);
});
Deno.test("the verifier only uses the public API for membership", async () => {
  const client = "sb_publishable_" + "fixture";
  const config = new Map([["SUPABASE_URL", "https://local.example"], [
    "SUPABASE_PUBLISHABLE_KEYS",
    JSON.stringify({ default: client }),
  ]]);
  let calls = 0;
  const stub = backend((n) => config.get(n), (input, init) => {
    const h = new Headers(init?.headers);
    equal(init?.redirect, "error");
    if (++calls === 1) {
      equal(String(input), "https://local.example/rest/v1/rpc/cumulus_status");
      equal(h.get("apikey"), client);
      equal(h.get("Authorization"), auth);
      return Promise.resolve(
        Response.json({ mode: "managed", registered: true, store_token: user }),
      );
    }
    throw Error("Unexpected second HTTP request");
  }, async (row) => {
    calls++;
    equal(row.account_token, user);
    equal(row.period_at, new Date(base.purchaseDate!).toISOString());
    equal(Object.keys(row).length, 7);
    return true;
  });
  const { service } = mock();
  const result = await handle(request(), { ...service, ...stub }, "purchase");
  equal(result.status, 200);
  equal(calls, 2);
  equal(await result.text(), '{"ok":true}');
  equal(answer(400).headers.get("cache-control"), "no-store");
  equal((await endpoint("purchase", () => undefined)(request())).status, 503);
});
Deno.test("Apple roots must match the pinned value, configuration fails closed", async () => {
  let rejections = 0;
  try {
    await appleRoot("G3", () => Promise.resolve(new Response("test")));
  } catch {
    rejections++;
  }
  try {
    await appleRoot("unknown");
  } catch {
    rejections++;
  }
  try {
    apple("Production", undefined);
  } catch {
    rejections++;
  }
  equal(rejections, 3);
});

Deno.test("receipt writer rejects elevated identities, missing credentials and TLS overrides", () => {
  const values: Record<string, string> = {
    CUMULUS_WRITER_HOST: "db.example.invalid",
    CUMULUS_WRITER_USER: "cumulus_receipt_writer",
    CUMULUS_WRITER_PASSWORD: crypto.randomUUID(),
  };
  const config = writerConfig((n) => values[n]);
  equal(config.ssl.rejectUnauthorized, true);
  equal(config.port, 5432);
  for (
    const [key, v] of [
      ["USER", "postgres"],
      ["USER", "service_role"],
      ["USER", "anon"],
      ["HOST", "db.example.invalid?sslmode=disable"],
      ["PORT", "-1"],
      ["PASSWORD", ""],
      ["PASSWORD", "sb_secret_" + crypto.randomUUID()],
      ["CA", "not a certificate"],
    ]
  ) {
    let refused = false;
    try {
      writerConfig((n) => n === "CUMULUS_WRITER_" + key ? v : values[n]);
    } catch {
      refused = true;
    }
    equal(refused, true);
  }
});
