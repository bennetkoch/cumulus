// Operator-only Sandbox check. No transaction, account or database APIs.
import type {
  CheckTestNotificationResponse,
  ResponseBodyV2DecodedPayload,
  SendTestNotificationResponse,
} from "@apple/app-store-server-library";
import { apple } from "../../supabase/functions/_shared/apple.ts";
import { bundle } from "../../supabase/functions/_shared/billing.ts";
import { type Read, SandboxClient, testReference } from "./client.ts";

const usage = "delivery.ts --check-sandbox-test | --request-sandbox-test";
const pending = { state: "HOLD", reason: "PENDING" } as const;
const unsupported = { state: "HOLD", reason: "CONFIG" } as const;
const unverified = { state: "HOLD", reason: "UNVERIFIED" } as const;
type TestServices = {
  requestTestNotification(): Promise<SendTestNotificationResponse>;
  getTestNotificationStatus(
    token: string,
  ): Promise<CheckTestNotificationResponse>;
  decodeNotification(s: string): Promise<ResponseBodyV2DecodedPayload>;
};
function connect(read: Read, send: boolean): TestServices {
  const api = new SandboxClient(
    read,
    send ? "delivery-request" : "delivery-read",
  );
  return {
    requestTestNotification: () => api.requestTestNotification(),
    getTestNotificationStatus: (token) => api.getTestNotificationStatus(token),
    decodeNotification: apple("Sandbox", undefined).decodeNotification,
  };
}

async function verify(
  api: TestServices,
  token: string,
  started: number,
  now: () => number,
) {
  const reply = await api.getTestNotificationStatus(token);
  const attempts = reply.sendAttempts;
  if (attempts === undefined || (Array.isArray(attempts) && !attempts.length)) {
    return pending;
  }
  if (
    !Array.isArray(attempts) || attempts.length > 32 ||
    typeof reply.signedPayload !== "string" ||
    reply.signedPayload.length > 124000 ||
    !/^[\w-]+\.[\w-]+\.[\w-]+$/.test(reply.signedPayload)
  ) return unverified;
  const notice = await api.decodeNotification(reply.signedPayload);
  const end = now() + 300000;
  // This check is for a fresh deployment test. A previous success is not
  // evidence that the endpoint currently works.
  const dateOK = (v: unknown): v is number =>
    typeof v === "number" && Number.isSafeInteger(v) && v >= started &&
    v <= end;
  if (
    notice.notificationType !== "TEST" || notice.data?.bundleId !== bundle ||
    notice.data.environment !== "Sandbox" ||
    notice.data.signedTransactionInfo !== undefined ||
    !dateOK(notice.signedDate)
  ) return unverified;
  let latest = 0, accepted = false;
  const dates = new Set<number>();
  for (const attempt of attempts) {
    const date = attempt.attemptDate;
    if (
      !dateOK(date) || date < notice.signedDate - 300000 ||
      dates.has(date) || typeof attempt.sendAttemptResult !== "string" ||
      !attempt.sendAttemptResult
    ) return unverified;
    dates.add(date);
    if (date > latest) {
      latest = date;
      accepted = attempt.sendAttemptResult === "SUCCESS";
    }
  }
  return accepted
    ? {
      state: "SANDBOX_TEST_HTTP_ACCEPTED",
      attempts: attempts.length,
      at: new Date(latest).toISOString(),
    }
    : { state: "HOLD", reason: "DELIVERY", attempts: attempts.length };
}

export async function inspectDelivery(
  args: string[],
  read: Read,
  create: (r: Read, request: boolean) => TestServices = connect,
  wait: (ms: number) => Promise<void> = (ms) =>
    new Promise((resolve) => setTimeout(resolve, ms)),
  now = Date.now,
) {
  // A non-idempotent request must never be repeated on an ambiguous answer.
  let uncertain = false;
  try {
    const send = args[0] === "--request-sandbox-test";
    if (
      args.length !== 1 || (!send && args[0] !== "--check-sandbox-test") ||
      read("CUMULUS_STORE_ENVIRONMENT") !== "Sandbox"
    ) return unsupported;
    let token = send ? undefined : read("CUMULUS_TEST_NOTIFICATION_TOKEN");
    if (!send && !testReference(token)) return unsupported;
    const start = now() - (send ? 5 : 15) * 60000;
    const api = create(read, send);
    if (send) {
      uncertain = true;
      token = (await api.requestTestNotification()).testNotificationToken;
      if (!testReference(token)) {
        return { state: "HOLD", reason: "REQUEST_UNKNOWN" };
      }
      uncertain = false;
    }
    if (!testReference(token)) return unsupported;
    for (const ms of send ? [0, 5000, 15000, 30000] : [0]) {
      if (ms) await wait(ms);
      const result = await verify(api, token, start, now);
      if (result !== pending) return result;
    }
    return pending;
  } catch {
    // No HTTP body, token, credential, notification ID or provider exception.
    return uncertain
      ? { state: "HOLD", reason: "REQUEST_UNKNOWN" }
      : unverified;
  }
}

if (import.meta.main) {
  if (Deno.args.length === 1 && Deno.args[0] === "--help") console.log(usage);
  else {
    const result = await inspectDelivery(Deno.args, (k) => Deno.env.get(k));
    console.log(JSON.stringify(result));
    if (result.state === "HOLD") Deno.exitCode = 3;
  }
}
