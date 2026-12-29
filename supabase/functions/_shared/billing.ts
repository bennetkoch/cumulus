// Apple JWS verification and database access are injected separately. The
// decoded fields below are NEVER taken directly from the request body.
export const bundle = "com.bennetkoch.cumulus";
export const product = bundle + ".cloud.monthly";
export type Store = "Production" | "Sandbox";
export type Transaction = {
  appAccountToken?: string;
  environment?: string;
  bundleId?: string;
  productId?: string;
  transactionId?: string;
  originalTransactionId?: string;
  type?: string;
  purchaseDate?: number;
  signedDate?: number;
  expiresDate?: number;
  revocationDate?: number;
  inAppOwnershipType?: string;
  isUpgraded?: boolean;
  quantity?: number;
};
export type Notification = {
  notificationType?: string;
  data?: {
    signedTransactionInfo?: string;
    environment?: string;
    bundleId?: string;
  };
};
export type EventRow = {
  account_token: string;
  receipt_hash: string;
  period_at: string;
  ends_at: string;
  event_at: string;
  is_revoked: boolean;
  store_environment: Store;
};
export interface Services {
  environment: Store;
  member(authorization: string): Promise<string | null>;
  decodeTransaction(jws: string): Promise<Transaction>;
  decodeNotification(jws: string): Promise<Notification>;
  record(row: EventRow): Promise<boolean>;
}

export class InvalidProof extends Error {}
export class Unavailable extends Error {}
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const signed = /^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/;
function valid(v: unknown): asserts v {
  if (!v) throw new InvalidProof();
}
const ident = (v?: string) =>
  typeof v === "string" && /^[1-9][0-9]{0,30}$/.test(v);
const stamp = (v?: number): v is number =>
  typeof v === "number" && Number.isSafeInteger(v) && v > 0;
const minute = 60_000;
export async function digest(s: string): Promise<string> {
  const hash = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(s),
  );
  return Array.from(
    new Uint8Array(hash),
    (x) => x.toString(16).padStart(2, "0"),
  ).join("");
}
export async function eventFor(
  t: Transaction,
  environment: Store,
  member: string | null,
  at = Date.now(),
): Promise<EventRow> {
  valid(
    t.bundleId === bundle && t.productId === product &&
      t.environment === environment,
  );
  valid(
    t.type === "Auto-Renewable Subscription" &&
      t.inAppOwnershipType === "PURCHASED",
  );
  valid(
    t.quantity === 1 && ident(t.originalTransactionId) &&
      ident(t.transactionId),
  );
  valid(typeof t.appAccountToken === "string" && uuid.test(t.appAccountToken));
  const account = t.appAccountToken.toLowerCase();
  if (member !== null) {
    valid(uuid.test(member) && account === member.toLowerCase());
  }
  valid(stamp(t.purchaseDate) && stamp(t.signedDate) && stamp(t.expiresDate));
  valid(
    t.signedDate <= at + 5 * minute &&
      t.purchaseDate <= t.signedDate + 5 * minute,
  );
  valid(
    t.expiresDate > t.purchaseDate &&
      t.expiresDate <= at + 40 * 24 * 60 * minute,
  );
  if (t.revocationDate !== undefined) {
    valid(
      stamp(t.revocationDate) && t.revocationDate <= t.signedDate + 5 * minute,
    );
  }
  return {
    account_token: account,
    receipt_hash: await digest(
      [bundle, environment, t.originalTransactionId].join("/"),
    ),
    period_at: new Date(t.purchaseDate).toISOString(),
    ends_at: new Date(t.expiresDate).toISOString(),
    event_at: new Date(t.signedDate).toISOString(),
    is_revoked: t.revocationDate !== undefined || t.isUpgraded === true,
    store_environment: environment,
  };
}

async function read(req: Request, field: string, max: number) {
  valid(
    req.headers.get("content-type")?.split(";")[0].trim().toLowerCase() ===
      "application/json",
  );
  const size = req.headers.get("content-length");
  valid(size === null || (/^\d+$/.test(size) && Number(size) <= max));
  const stream = req.body?.getReader();
  valid(stream);
  const bytes = new Uint8Array(max);
  let n = 0;
  try {
    while (true) {
      const part = await stream.read();
      if (part.done) break;
      valid(n + part.value.length <= max);
      bytes.set(part.value, n);
      n += part.value.length;
    }
  } finally {
    await stream.cancel().catch(() => {});
  }
  let body;
  try {
    body = JSON.parse(
      new TextDecoder("utf-8", { fatal: true }).decode(bytes.subarray(0, n)),
    );
  } catch {
    throw new InvalidProof();
  }
  valid(body && typeof body === "object" && Object.keys(body).length === 1);
  const value = body[field];
  valid(typeof value === "string" && value.length < max && signed.test(value));
  return value as string;
}
export function answer(status: number): Response {
  return Response.json({ ok: status === 200 }, {
    status,
    headers: {
      "Cache-Control": "no-store",
      "X-Content-Type-Options": "nosniff",
    },
  });
}

export async function handle(
  req: Request,
  services: Services,
  kind: "purchase" | "notification",
): Promise<Response> {
  if (req.method !== "POST") return answer(405);
  try {
    let subject: string | null = null;
    let proof: string;
    let notice: string | undefined;
    if (kind === "purchase") {
      const token = req.headers.get("authorization");
      if (
        !token || !token.startsWith("Bearer ") || token.length > 16384 ||
        !signed.test(token.slice(7))
      ) return answer(401);
      proof = await read(req, "signedTransaction", 48_000);
      subject = await services.member(token);
      if (!subject || !uuid.test(subject)) return answer(403);
    } else {
      const event = await services.decodeNotification(
        await read(req, "signedPayload", 124_000),
      );
      notice = event.notificationType;
      // Apple's TEST and notices without an individual transaction cannot
      // grant or change any entitlement. The signature is checked first.
      if (notice === "TEST") return answer(200);
      valid(typeof notice === "string" && notice.length > 0);
      if (!event.data?.signedTransactionInfo) return answer(200);
      valid(
        event.data.environment === services.environment &&
          event.data.bundleId === bundle,
      );
      proof = event.data.signedTransactionInfo;
      valid(proof.length < 48_000 && signed.test(proof));
    }
    const t = await services.decodeTransaction(proof);
    if (
      kind === "notification" && t.bundleId === bundle &&
      t.productId !== product
    ) return answer(200);
    const row = await eventFor(t, services.environment, subject);
    if (notice === "REFUND" || notice === "REVOKE") valid(row.is_revoked);
    const accepted = await services.record(row);
    // A stale event, or one for an already deleted member, is a no-op.
    // Clients must always re-read their own status via authenticated RLS.
    return answer(accepted || kind === "notification" ? 200 : 409);
  } catch (err) {
    return answer(err instanceof InvalidProof ? 400 : 503);
  }
}
