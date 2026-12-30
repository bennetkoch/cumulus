// Notification history identifies subscription chains. It can never, on its
// own, grant time or recreate an account. Always ask Apple about current state.
import type { AppStoreServerAPIClient } from "@apple/app-store-server-library";
import {
  bundle,
  eventFor,
  type EventRow,
  product,
  type Services,
} from "../../supabase/functions/_shared/billing.ts";

export type Source =
  & Pick<
    AppStoreServerAPIClient,
    "getNotificationHistory" | "getAllSubscriptionStatuses"
  >
  & Pick<Services, "decodeTransaction" | "decodeNotification">;
export type Interval = { startDate: number; endDate: number };
export type Outcome = {
  pages: number;
  notices: number;
  unrelated: number;
  chains: number;
  active: number;
  expired: number;
  revoked: number;
};
export type Plan = { rows: EventRow[]; counts: Outcome };
export type Reason =
  | "INTERVAL"
  | "PAGE"
  | "LIMIT"
  | "NOTICE"
  | "STATE"
  | "GRACE"
  | "IDENTITY"
  | "PERIOD"
  | "ENVIRONMENT"
  | "WRITER"
  | "CONFLICT"
  | "UNCERTAIN"
  | "CONFIG";
export class Hold extends Error {
  constructor(public readonly reason: Reason) {
    super("Hold");
  }
}
export function check(value: unknown, reason: Reason): asserts value {
  if (!value) throw new Hold(reason);
}
const hour = 3600000;
export function checkInterval({ startDate, endDate }: Interval, now: number) {
  check(
    Number.isSafeInteger(now) && Number.isSafeInteger(startDate) &&
      Number.isSafeInteger(endDate) &&
      startDate < endDate && endDate <= now && endDate - startDate <= hour &&
      now - startDate < 30 * 24 * hour,
    "INTERVAL",
  );
}
function proof(s: unknown, limit: number): asserts s is string {
  check(
    typeof s === "string" && s.length < limit &&
      /^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(s),
    "NOTICE",
  );
}
function bound(record: EventRow, next: EventRow) {
  check(
    record.account_token === next.account_token &&
      record.receipt_hash === next.receipt_hash,
    "IDENTITY",
  );
}
function compare(a: EventRow, b: EventRow) {
  return Date.parse(a.period_at) - Date.parse(b.period_at) ||
    Date.parse(a.event_at) - Date.parse(b.event_at);
}
async function discover(
  src: Source,
  range: Interval,
  at: number,
  counts: Outcome,
) {
  const seen = new Set<string>(), chains = new Map<string, EventRow>();
  let cursor: string | null = null;
  do {
    check(counts.pages < 20, "LIMIT");
    const page = await src.getNotificationHistory(cursor, { ...range });
    counts.pages++;
    check(
      typeof page.hasMore === "boolean" &&
        Array.isArray(page.notificationHistory) &&
        page.notificationHistory.length <= 20,
      "PAGE",
    );
    for (const item of page.notificationHistory) {
      counts.notices++;
      proof(item?.signedPayload, 124000);
      const notice = await src.decodeNotification(item.signedPayload);
      if (notice.notificationType === "TEST") {
        counts.unrelated++;
        continue;
      }
      check(
        typeof notice.notificationType === "string" &&
          notice.notificationType.length > 0,
        "NOTICE",
      );
      check(
        notice.data?.bundleId === bundle &&
          notice.data.environment === "Sandbox",
        "IDENTITY",
      );
      const nested = notice.data.signedTransactionInfo;
      proof(nested, 48000);
      const tx = await src.decodeTransaction(nested);
      check(
        tx.bundleId === bundle && tx.environment === "Sandbox" &&
          typeof tx.productId === "string" && tx.productId.length > 0,
        "IDENTITY",
      );
      if (tx.productId !== product) {
        counts.unrelated++;
        continue;
      }
      const row = await eventFor(tx, "Sandbox", null, at);
      if (["REFUND", "REVOKE"].includes(notice.notificationType)) {
        check(row.is_revoked, "NOTICE");
      }
      const original = tx.originalTransactionId;
      check(!!original, "IDENTITY");
      const prior = chains.get(original);
      if (prior) {
        bound(prior, row);
        if (compare(row, prior) === 0) {
          check(
            prior.is_revoked === row.is_revoked &&
              prior.ends_at === row.ends_at,
            "PERIOD",
          );
        }
      }
      if (!prior || compare(row, prior) > 0) chains.set(original, row);
      check(chains.size <= 30, "LIMIT");
    }
    if (!page.hasMore) break;
    cursor = page.paginationToken ?? null;
    check(
      typeof cursor === "string" && cursor.length > 0 &&
        cursor.length <= 4096 && !seen.has(cursor) &&
        page.notificationHistory.length > 0,
      "PAGE",
    );
    seen.add(cursor);
  } while (true);
  counts.chains = chains.size;
  return chains;
}
async function current(
  src: Source,
  id: string,
  prior: EventRow,
  at: number,
  counts: Outcome,
) {
  // Responses can also include the customer's other subscription groups.
  const response = await src.getAllSubscriptionStatuses(id);
  check(
    response.bundleId === bundle && response.environment === "Sandbox",
    "IDENTITY",
  );
  check(Array.isArray(response.data) && response.data.length <= 50, "STATE");
  const matches = response.data.flatMap((group) => {
    check(
      Array.isArray(group?.lastTransactions) &&
        group.lastTransactions.length <= 50,
      "STATE",
    );
    return group.lastTransactions.filter((item) =>
      item?.originalTransactionId === id
    );
  });
  check(matches.length === 1, "STATE");
  const { signedTransactionInfo, status } = matches[0];
  proof(signedTransactionInfo, 48000);
  const tx = await src.decodeTransaction(signedTransactionInfo);
  check(tx.originalTransactionId === id, "IDENTITY");
  const row = await eventFor(tx, "Sandbox", prior.account_token, at);
  bound(prior, row);
  check(compare(row, prior) >= 0, "PERIOD");
  if (compare(row, prior) === 0) {
    check(
      row.is_revoked === prior.is_revoked && row.ends_at === prior.ends_at,
      "PERIOD",
    );
  }
  // Never invent a signed revocation or a grace extension from an outer status.
  const ended = Date.parse(row.ends_at) <= at;
  switch (status) {
    case 1:
      check(!ended && !row.is_revoked, "STATE");
      counts.active++;
      break;
    case 2:
    case 3:
      check(ended && !row.is_revoked, "STATE");
      counts.expired++;
      break;
    case 4:
      throw new Hold("GRACE");
    case 5:
      check(row.is_revoked && tx.revocationDate !== undefined, "STATE");
      counts.revoked++;
      break;
    default:
      throw new Hold("STATE");
  }
  return row;
}
export async function plan(
  src: Source,
  range: Interval,
  clock = Date.now,
): Promise<Plan> {
  const counts: Outcome = {
    pages: 0,
    notices: 0,
    unrelated: 0,
    chains: 0,
    active: 0,
    expired: 0,
    revoked: 0,
  };
  const start = clock();
  checkInterval(range, start);
  const chains = await discover(src, range, start, counts);
  const rows: EventRow[] = [];
  for (const [id, prior] of chains) {
    rows.push(await current(src, id, prior, clock(), counts));
  }
  // A short-lived Sandbox purchase may expire while fetching other groups.
  // Reject a long run or a boundary crossing before handing anything to SQL.
  const now = clock();
  check(now >= start && now - start <= 120000, "LIMIT");
  check(
    rows.filter((r) => !r.is_revoked && Date.parse(r.ends_at) > now).length ===
      counts.active,
    "STATE",
  );
  return { rows, counts };
}
