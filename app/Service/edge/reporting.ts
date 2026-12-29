// Optional first-party PayPal reporting evidence for the linked EUR wallet.
// Never creates transactions, infers ownership, or imports balances.
// https://developer.paypal.com/api/transaction-search/v1/search-get
// https://developer.paypal.com/reports/reference/t-codes
export type PayProof = { id: string; date: string; amount: number; code: string }[];
type Anchor = {
  id: string | null;
  date: string;
  amount: number;
  bank_status: string;
  currency?: string;
};
type Obj = Record<string, unknown>;
const origin = "https://api-m.paypal.com";
const requiredScope = "https://uri.paypal.com/services/reporting/search/read";
const pageSize = 100;
const pageLimit = 20;
const positive = new Set(["T0300", "T0700", "T1107"]);
const negative = new Set(["T0003", "T0006", "T0400", "T0403"]);
const localDate = new Intl.DateTimeFormat("sv-SE", {
  timeZone: "Europe/Berlin",
  year: "numeric",
  month: "2-digit",
  day: "2-digit",
});
function check(ok: unknown): asserts ok {
  if (!ok) throw new Error("paypal_reporting");
}
function record(x: unknown): x is Obj {
  return typeof x === "object" && x !== null && !Array.isArray(x);
}
function cents(x: unknown) {
  if (!record(x) || x.currency_code !== "EUR" || typeof x.value !== "string") return null;
  const parts = /^(-?)(\d{1,13})(?:\.(\d{1,2}))?$/.exec(x.value);
  if (!parts) return null;
  return (parts[1] ? -1 : 1) * (Number(parts[2]) * 100 + Number((parts[3] ?? "").padEnd(2, "0")));
}
function instant(x: unknown) {
  if (
    typeof x !== "string" ||
    !/^20\d\d-\d\d-\d\dT(?:[01]\d|2[0-3]):[0-5]\d:[0-5]\d(?:\.\d{1,9})?(?:Z|[+-]\d\d:\d\d)$/.test(x)
  ) {
    return NaN;
  }
  const day = Date.parse(x.slice(0, 10));
  if (!Number.isFinite(day) || new Date(day).toISOString().slice(0, 10) !== x.slice(0, 10)) return NaN;
  return Date.parse(x);
}
async function responseData(response: Response, limit: number): Promise<Obj> {
  const stream = response.body;
  check(stream);
  const reader = stream.getReader();
  const decoder = new TextDecoder("utf-8", { fatal: true });
  let text = "";
  try {
    check(response.status === 200 && !response.redirected);
    check(/^application\/json(?:\s*;|$)/i.test(response.headers.get("content-type") || ""));
    check(Number(response.headers.get("content-length") || "0") <= limit);
    for (;;) {
      const chunk = await reader.read();
      if (chunk.done) break;
      limit -= chunk.value.length;
      check(limit >= 0);
      text += decoder.decode(chunk.value, { stream: true });
    }
  } finally {
    await reader.cancel().catch(() => {});
  }
  const value = JSON.parse(text + decoder.decode());
  check(record(value));
  return value;
}

/** A complete replacement for this 30-day window. A failure certifies no rows. */
export async function collectPaypal(
  client: string,
  secret: string,
  anchors: Anchor[],
  send = fetch,
  now = Date.now(),
): Promise<PayProof> {
  try {
    check(/^[A-Za-z0-9._~-]{1,256}$/.test(client) && /^[\x21-\x7e]{1,512}$/.test(secret));
    check(typeof client === "string" && typeof secret === "string");
    const end = Math.floor(now / 1000) * 1000;
    const start = end - 30 * 86400000;
    const signal = AbortSignal.timeout(18000);
    const opts: RequestInit = { redirect: "error", credentials: "omit", cache: "no-store", signal };
    // Deliberately inspect the full default grant. Requesting a narrower
    // scope could hide write capabilities in a misconfigured app.
    const token = await responseData(
      await send(origin + "/v1/oauth2/token", {
        ...opts,
        method: "POST",
        headers: {
          authorization: "Basic " + btoa(client + ":" + secret),
          accept: "application/json",
          "content-type": "application/x-www-form-urlencoded",
        },
        body: "grant_type=client_credentials",
      }),
      32768,
    );
    check(typeof token.scope === "string" && token.scope.trim() === requiredScope);
    check(
      token.token_type === "Bearer" && typeof token.access_token === "string" &&
        /^[a-zA-Z0-9._~+/=-]{1,4096}$/.test(token.access_token),
    );
    check(
      typeof token.expires_in === "number" && Number.isInteger(token.expires_in) && token.expires_in > 20,
    );
    const linked = new Map<string, Anchor | null>();
    for (const a of anchors) {
      if (typeof a.id !== "string" || !/^[A-Za-z0-9-]{6,40}$/.test(a.id)) continue;
      // Multiple occurrences can signal a provider correction. Do not choose a winner.
      linked.set(
        a.id,
        linked.has(a.id) || a.bank_status !== "BOOK" ||
          (a.currency !== undefined && a.currency !== "EUR")
          ? null
          : a,
      );
    }
    const found = new Map<string, PayProof[number] | null>();
    let pages = 1, total = 0, count = 0;
    let refreshed: unknown, account: unknown;
    for (let page = 1; page <= pages; page++) {
      const query = new URLSearchParams({
        start_date: new Date(start).toISOString(),
        end_date: new Date(end).toISOString(),
        fields: "transaction_info",
        balance_affecting_records_only: "Y",
        page_size: String(pageSize),
        page: String(page),
      });
      // Never follow paging links. Include all statuses so a reversal invalidates a hit.
      const data = await responseData(
        await send(origin + "/v1/reporting/transactions?" + query, {
          ...opts,
          method: "GET",
          headers: { authorization: "Bearer " + token.access_token, accept: "application/json" },
        }),
        1024 * 1024,
      );
      check(data.page === page && Array.isArray(data.transaction_details));
      if (page === 1) {
        check(
          typeof data.total_items === "number" && Number.isSafeInteger(data.total_items) &&
            data.total_items >= 0,
        );
        total = data.total_items;
        pages = Math.max(1, Math.ceil(total / pageSize));
        check(pages <= pageLimit);
        refreshed = data.last_refreshed_datetime;
        account = data.account_number;
        if (refreshed !== undefined) {
          const stamp = instant(refreshed);
          check(stamp >= end - 6 * 3600000 && stamp <= end + 60000);
        }
      }
      check(
        data.total_items === total && (data.total_pages === pages || (total === 0 && data.total_pages === 0)),
      );
      check(data.last_refreshed_datetime === refreshed && data.account_number === account);
      check(data.transaction_details.length === Math.min(pageSize, total - count));
      count += data.transaction_details.length;
      for (const item of data.transaction_details) {
        check(record(item) && record(item.transaction_info));
        const info = item.transaction_info;
        const id = info.transaction_id;
        if (typeof id !== "string") continue;
        const a = linked.get(id);
        if (!a) continue;
        // PayPal IDs are not guaranteed unique in reporting. Even a non-successful
        // copy of a matching ID disqualifies that ID for this observation.
        const duplicate = found.has(id);
        found.set(id, null);
        if (duplicate || info.transaction_status !== "S") continue;
        const code = info.transaction_event_code;
        const amount = cents(info.transaction_amount);
        if (
          !amount || amount !== a.amount || typeof code !== "string" ||
          !(amount < 0 ? negative : positive).has(code)
        ) continue;
        if (info.fee_amount != null && cents(info.fee_amount) !== 0) continue;
        const stamp = instant(info.transaction_initiation_date);
        if (!(start <= stamp && stamp <= end) || localDate.format(stamp) !== a.date) continue;
        found.set(id, { id, date: a.date, amount, code });
      }
    }
    check(total === count);
    return [...found.values()].filter((x): x is PayProof[number] => x !== null);
  } catch {
    // Response bodies and transport exceptions can contain sensitive material.
    throw new Error("paypal_reporting");
  }
}
