// Called only by the loopback integration lab. The Apple response doubles
// below run in a Deno process that has no permission to contact Apple.
import { strict as assert } from "node:assert";
import {
  bundle,
  type EventRow,
  product,
  type Transaction,
} from "../../supabase/functions/_shared/billing.ts";
import { Hold, plan, type Source } from "../../operator/apple/plan.ts";
import { applySandbox } from "../../operator/apple/write.ts";

const input = await new Response(Deno.stdin.readable).json();
const event: EventRow = input.event;
assert.equal(event.store_environment, "Sandbox");
assert(["rollback", "accept"].includes(input.action));
const settings: Record<string, string> = {
  CUMULUS_STORE_ENVIRONMENT: "Sandbox",
  CUMULUS_WRITER_HOST: "localhost",
  CUMULUS_WRITER_PORT: "56287",
  CUMULUS_WRITER_USER: "cumulus_receipt_writer",
  CUMULUS_WRITER_PASSWORD: input.secret,
};
const read = (k: string) => settings[k];
const item: Transaction = {
  appAccountToken: event.account_token,
  environment: "Sandbox",
  bundleId: bundle,
  productId: product,
  transactionId: "9031001",
  originalTransactionId: "9031000",
  type: "Auto-Renewable Subscription",
  purchaseDate: Date.parse(event.period_at),
  signedDate: Date.parse(event.event_at),
  expiresDate: Date.parse(event.ends_at),
  inAppOwnershipType: "PURCHASED",
  quantity: 1,
};
const simulated: Source = {
  getNotificationHistory: () =>
    Promise.resolve({
      notificationHistory: [{ signedPayload: "lab.notice.first" }, {
        signedPayload: "lab.notice.again",
      }],
      hasMore: false,
    }),
  decodeNotification: () =>
    Promise.resolve({
      notificationType: "DID_RENEW",
      data: {
        signedTransactionInfo: "lab.earlier.period",
        environment: "Sandbox",
        bundleId: bundle,
      },
    }),
  decodeTransaction: (v) =>
    Promise.resolve(
      v === "lab.earlier.period"
        ? {
          ...item,
          transactionId: "9031000",
          purchaseDate: item.purchaseDate! - 1800000,
          signedDate: item.signedDate! - 1800000,
          expiresDate: item.purchaseDate,
        }
        : item,
    ),
  getAllSubscriptionStatuses: () =>
    Promise.resolve({
      bundleId: bundle,
      environment: "Sandbox",
      data: [{
        lastTransactions: [{
          originalTransactionId: item.originalTransactionId,
          signedTransactionInfo: "lab.current.period",
          status: 1,
        }],
      }],
    }),
};
const now = Date.now();
const reviewed = await plan(simulated, {
  startDate: now - 3600000,
  endDate: now - 10000,
});
if (
  reviewed.counts.active !== 1 || reviewed.rows.length !== 1 ||
  JSON.stringify(Object.entries(reviewed.rows[0]).sort()) !==
    JSON.stringify(Object.entries(event).sort())
) {
  throw Error("Unexpected test plan");
}
const hold = (reason: string) => (e: unknown) =>
  e instanceof Hold && e.reason === reason;
if (input.action === "rollback") {
  // No private CA until the TLS refusal has been observed.
  await assert.rejects(() => applySandbox(read, reviewed.rows), hold("WRITER"));
  settings.CUMULUS_WRITER_CA = input.ca;
  // The valid account is processed first. A non-member on row two must
  // abort the entire batch. The parent checks zero rows after we return.
  const other = {
    ...event,
    account_token: crypto.randomUUID(),
    receipt_hash: "f".repeat(64),
  };
  assert(event.receipt_hash < other.receipt_hash);
  await assert.rejects(
    () => applySandbox(read, [event, other]),
    hold("CONFLICT"),
  );
} else {
  settings.CUMULUS_WRITER_CA = input.ca;
  for (let run = 0; run < 2; run++) {
    assert.equal(await applySandbox(read, reviewed.rows), 1);
  }
  // Replay of an older period signed later cannot displace this renewal.
  await assert.rejects(
    () =>
      applySandbox(read, [{
        ...event,
        period_at: new Date(item.purchaseDate! - 3600000).toISOString(),
        event_at: new Date().toISOString(),
      }]),
    hold("CONFLICT"),
  );
}
console.log("Sandbox reconciliation verified");
