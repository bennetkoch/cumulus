// Private Enable Banking AIS provider. No PIS routes, user credentials, cookies or online PSU headers.
// Reference: https://enablebanking.com/docs/api/reference/ and https://enablebanking.com/docs/faq/
export type App = { pem: string; cert: string; kid: string };
export type Account = { uid: string; identity: string; currency: string; reportedCurrency?: "XXX" };
export type Observation = {
  type: "ITBD" | "CLBD" | "ITAV" | "CLAV";
  amount: number;
  reference_date: string | null;
};
export type Transaction = {
  id: string | null;
  date: string;
  amount: number;
  merchant: string;
  status: "booked" | "pending" | "review";
  bank_status: string;
  // Internal review marker set by the collector, never read from the bank payload.
  possibleReplacement?: true;
};
export type PullHistory = {
  // Inclusive UTC bounds requested with strategy=default. A completed page
  // chain is evidence for this pull only, never for the gap between pulls.
  from: string; through: string; complete: boolean; pages: number; flags: string[];
};
export type BalanceMeta = {
  status: "booked" | "undated" | "available_only" | "empty" | "other_currency" |
    "unsupported" | "forbidden" | "ambiguous" | "future";
  types: string[];
  selected: "ITBD" | "CLBD" | null;
};
type Obj = Record<string, unknown>;
type Params = Record<string, string>;
const api = "https://api.enablebanking.com";
const rsa = { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" };
const encoder = new TextEncoder();
const uuidRe = /^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i;
const units = new Set(("EUR USD GBP CHF AUD CAD NZD SEK NOK DKK PLN CZK HUF RON BGN " +
  "TRY INR HKD SGD BRL CNY MXN ZAR THB AED ILS SAR MYR PHP TWD").split(" "));

export function supportedCurrency(code:string){return units.has(code)}
function check(value: unknown, code = "enable_data"): asserts value {
  if (!value) throw new Error(code);
}
function obj(x: unknown): Obj {
  check(x !== null && typeof x === "object" && !Array.isArray(x));
  return x as Obj;
}
function array(x: unknown): unknown[] {
  check(Array.isArray(x));
  return x;
}
function str(x: unknown, max = 4096): string {
  check(typeof x === "string" && x.length > 0 && x.length <= max);
  return x;
}
function uuid(x: unknown): string {
  const id = str(x, 36);
  check(uuidRe.test(id));
  return id.toLowerCase();
}
function day(x: unknown): string {
  const d = str(x, 10);
  check(
    /^\d{4}-\d{2}-\d{2}$/.test(d) && Number.isFinite(Date.parse(d)) &&
      new Date(d).toISOString().slice(0, 10) === d,
  );
  return d;
}
function expiry(payload: Obj): string {
  const raw = str(obj(payload.access).valid_until, 64);
  check(
    /^\d{4}-\d{2}-\d{2}T\d\d:\d\d:\d\d(?:\.\d+)?(?:Z|[+-]\d\d:\d\d)$/.test(raw) &&
      Date.parse(raw) > Date.now(),
    "enable_consent",
  );
  return new Date(raw).toISOString();
}
function b64(bytes: Uint8Array) {
  return btoa(String.fromCharCode(...bytes));
}
function baseUrl(bytes: Uint8Array) {
  return b64(bytes).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}
async function hash(value: string) {
  const bytes = await crypto.subtle.digest("SHA-256", encoder.encode(value));
  return Array.from(new Uint8Array(bytes), (b) => b.toString(16).padStart(2, "0")).join("");
}
function pem(type: string, data: Uint8Array) {
  return "-----BEGIN " + type + "-----\n" + b64(data).match(/.{1,64}/g)!.join("\n") +
    "\n-----END " + type + "-----\n";
}

// Minimal DER encoding for the single fixed, self-signed registration certificate.
// Key generation, SPKI/PKCS8 encoding and signatures are exclusively WebCrypto.
function der(tag: number, ...fields: Uint8Array[]): Uint8Array<ArrayBuffer> {
  const size = fields.reduce((n, f) => n + f.length, 0);
  check(size < 65536, "enable_key");
  const length = size < 128 ? [size] : size < 256 ? [129, size] : [130, size >> 8, size & 255];
  const bytes = new Uint8Array(1 + length.length + size);
  bytes.set([tag, ...length]);
  let pos = 1 + length.length;
  for (const field of fields) {
    bytes.set(field, pos);
    pos += field.length;
  }
  return bytes;
}

export async function createKeys(): Promise<{ pem: string; cert: string }> {
  try {
    const keys = await crypto.subtle.generateKey(
      { ...rsa, modulusLength: 3072, publicExponent: new Uint8Array([1, 0, 1]) },
      true,
      ["sign", "verify"],
    );
    const publicKey = new Uint8Array(await crypto.subtle.exportKey("spki", keys.publicKey));
    const privateKey = new Uint8Array(await crypto.subtle.exportKey("pkcs8", keys.privateKey));
    // sha256WithRSAEncryption and commonName
    const algorithm = der(0x30, new Uint8Array([6, 9, 42, 134, 72, 134, 247, 13, 1, 1, 11, 5, 0]));
    const cn = der(
      0x30,
      der(
        0x31,
        der(0x30, new Uint8Array([6, 3, 85, 4, 3]), der(12, encoder.encode("Private Finance AIS"))),
      ),
    );
    const serial = crypto.getRandomValues(new Uint8Array(16));
    serial[0] = (serial[0] & 0x7f) | 1;
    const utc = (t: number) =>
      der(
        23,
        encoder.encode(
          new Date(t).toISOString().slice(2, 19).replace(/[-:T]/g, "") + "Z",
        ),
      );
    const now = Date.now();
    const data = der(
      0x30,
      new Uint8Array([0xa0, 3, 2, 1, 2]),
      der(2, serial),
      algorithm,
      cn,
      der(0x30, utc(now - 300000), utc(now + 365 * 86400000)),
      cn,
      publicKey,
    );
    const sig = await crypto.subtle.sign(rsa, keys.privateKey, data);
    const cert = der(0x30, data, algorithm, der(3, new Uint8Array([0]), new Uint8Array(sig)));
    return { pem: pem("PRIVATE KEY", privateKey), cert: pem("CERTIFICATE", cert) };
  } catch {
    throw new Error("enable_key");
  }
}

async function signer(app: App) {
  try {
    const kid = uuid(app.kid);
    const body = app.pem.trim().match(
      /^-----BEGIN PRIVATE KEY-----([A-Za-z0-9\s+/=]+)-----END PRIVATE KEY-----$/,
    );
    check(body && app.pem.length <= 16384);
    const raw = Uint8Array.from(atob(body[1].replace(/\s/g, "")), (c) => c.charCodeAt(0));
    const key = await crypto.subtle.importKey("pkcs8", raw, rsa, false, ["sign"]);
    check((key.algorithm as RsaHashedKeyAlgorithm).modulusLength >= 3072);
    const issued = Math.floor(Date.now() / 1000);
    const json = (x: Obj) => baseUrl(encoder.encode(JSON.stringify(x)));
    const msg = json({ typ: "JWT", alg: "RS256", kid }) + "." +
      json({ iss: "enablebanking.com", aud: "api.enablebanking.com", iat: issued, exp: issued + 180 });
    return msg + "." + baseUrl(new Uint8Array(await crypto.subtle.sign(rsa, key, encoder.encode(msg))));
  } catch {
    throw new Error("enable_key");
  }
}

function https(raw: string): URL {
  let url: URL;
  try {
    url = new URL(raw);
  } catch {
    throw new Error("enable_url");
  }
  check(
    raw.length <= 8192 && url.protocol === "https:" && !url.username && !url.password &&
      !raw.includes("#") && !/[\p{C}\s\\]/u.test(raw),
    "enable_url",
  );
  return url;
}

// One operation gets a bounded wall-time and byte budget. No retries or redirects.
async function client(app: App) {
  const token = await signer(app);
  const deadline = Date.now() + 85000;
  let remaining = 16 * 1024 ** 2;
  return async function request(path: string, query?: Params, body?: Obj): Promise<Obj> {
    const allowed = body
      ? (!query && (path === "/auth" || path === "/sessions"))
      : /^\/(?:application|aspsps|sessions\/[a-f0-9-]{36}|accounts\/[a-f0-9-]{36}\/(?:balances|transactions|details))$/
        .test(path);
    check(allowed, "enable_route");
    const timeout = Math.min(20000, deadline - Date.now());
    check(timeout > 0, "enable_timeout");
    const url = new URL(path, api);
    url.search = new URLSearchParams(query).toString();
    const headers = new Headers({ Authorization: "Bearer " + token, Accept: "application/json" });
    if (body) headers.set("Content-Type", "application/json");
    let response: Response;
    try {
      response = await fetch(url, {
        method: body ? "POST" : "GET",
        headers,
        body: body ? JSON.stringify(body) : undefined,
        redirect: "error",
        credentials: "omit",
        cache: "no-store",
        signal: AbortSignal.timeout(timeout),
      });
    } catch {
      throw new Error("enable_transport");
    }
    if (response.status !== 200 || !response.body) {
      await response.body?.cancel().catch(() => undefined);
      throw new Error("enable_http_" + response.status);
    }
    const reader = response.body.getReader();
    try {
      const decoder = new TextDecoder("utf-8", { fatal: true });
      let data = "", current = 0;
      while (true) {
        const chunk = await reader.read();
        if (chunk.done) break;
        current += chunk.value.byteLength;
        remaining -= chunk.value.byteLength;
        check(current <= 6 * 1024 ** 2 && remaining >= 0);
        data += decoder.decode(chunk.value, { stream: true });
      }
      return obj(JSON.parse(data + decoder.decode()));
    } catch {
      await reader.cancel().catch(() => undefined);
      throw new Error("enable_data");
    } finally {
      reader.releaseLock();
    }
  };
}
type Client = Awaited<ReturnType<typeof client>>;

async function application(app: App, callback: string, request: Client) {
  https(callback);
  check(!callback.includes("?"), "enable_application");
  const data = await request("/application");
  const services = array(data.services);
  check(
    uuid(data.kid) === uuid(app.kid) && data.environment === "PRODUCTION" && data.active === true &&
      services.length === 1 && services[0] === "AIS" && array(data.redirect_urls).includes(callback),
    "enable_application",
  );
}

export async function validate(app: App, callback: string): Promise<void> {
  await application(app, callback, await client(app));
}

async function catalogue(request: Client, country: string) {
  check(/^[A-Z]{2}$/.test(country), "enable_country");
  const data = await request("/aspsps", { country, psu_type: "personal", service: "AIS" });
  return array(data.aspsps).map(obj).filter((b) =>
    b.country === country && array(b.psu_types).includes("personal") &&
    typeof b.name === "string" && b.name.length > 0 && b.name.length <= 180 && !/\p{C}/u.test(b.name)
  );
}

export async function banks(app: App, country: string): Promise<string[]> {
  return (await catalogue(await client(app), country)).map((b) => str(b.name)).sort();
}

export async function authorize(
  app: App,
  country: string,
  name: string,
  callback: string,
  state: string,
): Promise<string> {
  check(/^[A-Za-z0-9_~-]{32,512}$/.test(state), "enable_state");
  const request = await client(app);
  await application(app, callback, request);
  const found = (await catalogue(request, country)).filter((b) => b.name === name);
  check(found.length === 1, "enable_bank");
  const seconds = found[0].maximum_consent_validity;
  check(typeof seconds === "number" && Number.isSafeInteger(seconds) && seconds > 60, "enable_consent");
  const until = Date.now() + (Math.min(seconds, 180 * 86400) - 60) * 1000;
  const result = await request("/auth", undefined, {
    aspsp: { country, name },
    state,
    redirect_url: callback,
    language: "de",
    psu_type: "personal",
    access: {
      balances: true,
      transactions: true,
      transactions_extended_history: false,
      valid_until: new Date(until).toISOString(),
    },
  });
  const raw = str(result.url, 8192);
  const url = https(raw);
  // Enable Banking is migrating its auth origin. Keep the exact URL returned
  // by /auth, including provider-owned parameters. Never rewrite the hostname.
  const sessions = url.searchParams.getAll("sessionid");
  check(
    /^https:\/\/(?:auth|tilisy)\.enablebanking\.com\/ais\/start\?/.test(raw) &&
      sessions.length === 1 && uuidRe.test(sessions[0]) &&
      ![...url.searchParams.keys()].some(k => /^(?:redirect(?:_?ur[li])?|return_?ur[li]|next|url|payment_id)$/i.test(k)),
    "enable_url",
  );
  return raw;
}

export async function exchange(
  app: App,
  code: string,
  country: string,
  name: string,
): Promise<{ session: string; expires: string; accounts: (Account & { hint: string })[] }> {
  check(
    /^[A-Z]{2}$/.test(country) && name && code && code.length <= 4096 && !/\p{C}/u.test(code),
    "enable_input",
  );
  const result = await (await client(app))("/sessions", undefined, { code });
  const bank = obj(result.aspsp);
  check(result.psu_type === "personal" && bank.country === country && bank.name === name, "enable_consent");
  const session = uuid(result.session_id);
  const expires = expiry(result);
  const accounts=await personalAccounts(array(result.accounts));
  check(accounts.length,"enable_no_accounts");
  return {session,expires,accounts};
}
async function personalAccounts(rows: unknown[],verified?:Map<string,string>) {
  const accounts: (Account & { hint: string })[] = [];
  const seen = new Set<string>();
  check(rows.length <= 200, "enable_accounts");
  for (const row of rows.map(obj)) {
    if (!row.uid || (row.usage != null && row.usage !== "PRIV")) continue;
    const uid = uuid(row.uid);
    const currency = str(row.currency, 3);
    check(/^[A-Z]{3}$/.test(currency), "enable_currency");
    const identity = verified?.get(uid) ?? await hash(str(row.identification_hash));
    check(!seen.has(uid) && !seen.has(identity + "/" + currency), "enable_accounts");
    seen.add(uid);
    seen.add(identity + "/" + currency);
    const iban = obj(row.account_id ?? {}).iban;
    const suffix = typeof iban === "string" && /^[A-Z]{2}\d{2}[A-Z0-9]{6,30}$/.test(iban)
      ? " · …" + iban.slice(-4)
      : "";
    const kind = ["CACC", "CARD", "SVGS", "LOAN", "CASH", "CRDT"].includes(String(row.cash_account_type))
      ? str(row.cash_account_type) + " · "
      : "";
    accounts.push({ uid, identity, currency, hint: kind + currency + suffix });
  }
  return accounts;
}

// A control-panel link is never a session. Only server-stored, personally
// authorized sessions can be re-opened. No user-supplied session or account IDs.
async function inventory(request: Client, session:string, name:string, country?:string) {
  const data=await request("/sessions/"+uuid(session));
  const bank=obj(data.aspsp);
  check(data.status==="AUTHORIZED" && data.psu_type==="personal" && bank.name===name &&
    (!country || bank.country===country), "enable_consent");
  const expires=expiry(data);
  const uids=array(data.accounts).map(x=>uuid(x));
  const entries=array(data.accounts_data).map(obj);
  check(uids.length<=200 && uids.length===entries.length && new Set(uids).size===uids.length,"enable_accounts");
  const identities=new Map<string,string>();
  for(const entry of entries){
    const uid=uuid(entry.uid);
    check(uids.includes(uid)&&!identities.has(uid),"enable_identity");
    identities.set(uid,await hash(str(entry.identification_hash)));
  }
  return {expires,identities};
}
export async function verifySelection(app:App, session:string,name:string,country:string|undefined,selected:Account[]){
  const {expires,identities}=await inventory(await client(app),session,name,country);
  check(selected.length>0&&selected.every(a=>identities.get(a.uid)===a.identity),"enable_identity");
  return expires;
}
export async function additionalAccounts(app:App,session:string,name:string,country:string|undefined,anchor:Account,known:string[]){
  const request=await client(app);
  const {expires,identities}=await inventory(request,session,name,country);
  check(identities.get(anchor.uid)===anchor.identity,"enable_identity");
  const missing=Array.from(identities.keys()).filter(uid=>!known.includes(uid));
  const rows:Obj[]=[];
  // Bound each explicit lookup. Do not request balances or transaction history.
  for(let i=0;i<Math.min(24,missing.length);i+=4){
    const chunk=await Promise.all(missing.slice(i,Math.min(i+4,24)).map(async uid=>{
      const details=await request("/accounts/"+uid+"/details");
      check(details.uid==null||uuid(details.uid)===uid,"enable_identity");
      if(details.identification_hash!=null){
        check(await hash(str(details.identification_hash))===identities.get(uid),"enable_identity");
      }
      return {...details,uid};
    }));
    rows.push(...chunk);
  }
  const accounts=await personalAccounts(rows,identities);
  return {expires,accounts,more:missing.length>24};
}

// Exact decimal string to signed minor units, no floating-point parsing or FX.
function minor(raw: unknown, currency: string) {
  const amount = obj(raw);
  check(amount.currency === currency && units.has(currency), "enable_currency");
  const parts = /^(-?)(\d{1,13})(?:\.(\d{1,2})0*)?$/.exec(str(amount.amount, 32));
  check(parts, "enable_amount");
  const magnitude = Number(parts[2]) * 100 + Number((parts[3] ?? "").padEnd(2, "0"));
  check(Number.isSafeInteger(magnitude) && magnitude < 1e15, "enable_amount");
  return parts[1] && magnitude ? -magnitude : magnitude;
}

function booked(rows: unknown[], currency: string) {
  let balance: number | null = null, as_of: string | null = null;
  let selected: BalanceMeta["selected"] = null;
  let best = "";
  const matches = new Set<number>();
  for (const row of rows.map(obj)) {
    if (row.balance_type !== "ITBD" && row.balance_type !== "CLBD") continue;
    const stamp = row.reference_date == null ? null : day(row.reference_date);
    const rank = (stamp ?? "0000-00-00") + (row.balance_type === "ITBD" ? "1" : "0");
    if (rank < best) continue;
    if (rank > best) matches.clear();
    best = rank;
    balance = minor(row.balance_amount, currency);
    selected = row.balance_type;
    as_of = stamp;
    matches.add(balance);
  }
  check(matches.size <= 1, "enable_balance_conflict");
  return { balance, as_of, selected };
}

// Separate evidence only. Available amounts may include credit. A retrieval
// timestamp is never a substitute for a bank reference date.
function observations(rows: unknown[], currency: string): Observation[] {
  const result: Observation[] = [];
  for (const type of ["ITBD", "CLBD", "ITAV", "CLAV"] as const) {
    const group = rows.map(obj).filter(r => r.balance_type === type);
    if (!group.length) continue;
    try {
      const entries = group.map(r => ({
        type, amount: minor(r.balance_amount, currency),
        reference_date: r.reference_date == null ? null : day(r.reference_date),
      }));
      const best = entries.sort((a,b) => (b.reference_date ?? "").localeCompare(a.reference_date ?? ""))[0];
      if (entries.every(v => v.reference_date !== best.reference_date || v.amount === best.amount)) {
        result.push(best);
      }
    } catch { /* Never surface an ambiguous supplementary value. */ }
  }
  return result;
}

function label(x: unknown) {
  if (typeof x !== "string") return "";
  return x.slice(0, 1024).replace(/\s+/gu, " ").replace(/\p{C}/gu, "")
    .replace(/\b[A-Za-z]{2}\d{2}(?: ?[A-Z0-9]){11,30}\b/g, "[account]")
    .replace(/(?:\d[ -]?){12,19}/g, "[number]").replace(/\S+@\S+/g, "[email]").trim().slice(0, 160);
}
async function transaction(row: Obj, currency: string): Promise<Transaction> {
  const debit = row.credit_debit_indicator === "DBIT";
  check(debit || row.credit_debit_indicator === "CRDT", "enable_direction");
  const amount = minor(row.transaction_amount, currency);
  check(amount >= 0, "enable_direction");
  const party = obj((debit ? row.creditor : row.debtor) ?? {});
  const merchant = label(party.name);
  const date = day(row.booking_date || row.transaction_date || row.value_date);
  const status = str(row.status, 32);
  const bank_status = ["BOOK", "CNCL", "HOLD", "PDNG", "RJCT", "SCHD"].includes(status) ? status : "OTHR";
  // transaction_id is only a transient detail locator. entry_reference is stable per account.
  let id = row.entry_reference == null ? "" : str(row.entry_reference || " ", 4096).trim();
  if (
    ["", "na", "none", "null", "notprovided", "unbekannt"].includes(
      id.toLowerCase().replace(/[^a-z0-9]/g, ""),
    )
  ) {
    id = "";
  }
  if (id && !/^[A-Za-z0-9_.:/+-]{1,160}$/.test(id)) id = "sha256:" + await hash(id);
  return {
    id: id || null,
    date,
    amount: debit ? -amount : amount,
    merchant: merchant || "Unknown",
    bank_status,
    status: bank_status === "BOOK" && id && merchant && row.booking_date && amount !== 0
      ? "booked"
      : ["HOLD", "PDNG", "SCHD"].includes(bank_status)
      ? "pending"
      : "review",
  };
}

async function verifiedAccount(app: App, session: string, account: Account) {
  const uid = uuid(account.uid), currency = account.currency;
  check(units.has(currency), "enable_currency");
  const request = await client(app);
  const data = await request("/sessions/" + uuid(session));
  check(data.status === "AUTHORIZED" && data.psu_type === "personal", "enable_consent");
  expiry(data);
  const rows = array(data.accounts_data).map(obj).filter((a) => a.uid === uid);
  check(
    array(data.accounts).includes(uid) && rows.length === 1 &&
      await hash(str(rows[0].identification_hash)) === account.identity,
    "enable_identity",
  );
  // XXX is not a currency unit. Only an explicit amount in the selected
  // wallet currency may enter the ledger. No FX conversion or guessed zero.
  const matches = (amount: unknown) =>
    account.reportedCurrency !== "XXX" || obj(amount).currency === currency;
  return { request, uid, currency, matches, access: obj(data.access) };
}

async function readBalances(context: Awaited<ReturnType<typeof verifiedAccount>>) {
  const { request, uid, currency, matches, access } = context;
  let forbidden = access.balances === false;
  let balances: unknown[] = [];
  if (!forbidden) {
    try {
      balances = array((await request("/accounts/" + uid + "/balances")).balances);
    } catch (error) {
      // A denied balance resource is different from an empty successful
      // response. Do not retry it. Rate limits and session errors still stop.
      if (!(error instanceof Error) || error.message !== "enable_http_403") throw error;
      forbidden = true;
    }
  }
  const eligible = balances.filter(b => matches(obj(b).balance_amount));
  const allowed = ["ITBD", "CLBD", "ITAV", "CLAV", "FWAV", "INFO", "OPAV", "OPBD", "OTHR", "PRCD", "VALU", "XPCD"];
  const types = [...new Set(eligible.map(raw => {
    const type = obj(raw).balance_type;
    return typeof type === "string" && allowed.includes(type) ? type : "UNKNOWN";
  }))].sort();
  const today = new Date().toISOString().slice(0, 10);
  const { balance, as_of, selected } = booked(eligible, currency);
  const future = as_of !== null && as_of > today;
  const evidence = as_of ? [] : observations(eligible,currency)
    .filter(o => !o.reference_date || o.reference_date <= today);
  const balanceMeta: BalanceMeta = {
    types, selected: future ? null : selected,
    status: forbidden ? "forbidden" : !balances.length ? "empty" : !eligible.length ? "other_currency"
      : future ? "future" : as_of ? "booked" : selected ? "undated" : evidence.length ? "available_only"
      : types.some(t => t === "ITAV" || t === "CLAV") ? "ambiguous" : "unsupported",
  };
  return {
    balance: future ? null : balance, as_of: future ? null : as_of, balanceMeta,
    observations: evidence, excluded: eligible.length !== balances.length,
  };
}

// No transaction access required. No session/identity, raw labels, or
// last_committed_transaction identifiers leave the provider adapter.
export async function inspectBalances(app: App, session: string, account: Account) {
  return readBalances(await verifiedAccount(app, session, account));
}

export async function pull(
  app: App,
  session: string,
  account: Account,
  since: string,
  until: string,
): Promise<{ balance: number | null; as_of: string | null; transactions: Transaction[]; excluded?: boolean; observations?: Observation[]; ambiguousDirection?: boolean; directionCount?: number; history?: PullHistory; balanceMeta?: BalanceMeta }> {
  check(day(since) <= day(until), "enable_date");
  const context = await verifiedAccount(app, session, account);
  const { request, uid, currency, matches, access } = context;
  check(access.transactions !== false, "enable_consent");
  const result = await readBalances(context);
  const { balance, as_of, balanceMeta, observations: evidence } = result;
  let excluded = result.excluded;
  const today = new Date().toISOString().slice(0, 10);
  // Default strategy respects both dates. "longest" ignores date_to and may
  // silently start after the requested date_from.
  const query: Params = { date_from: since, date_to: until };
  const seen = new Set<string>();
  const references = new Set<string>();
  const flags = new Set<string>();
  if (until > today) flags.add("future_range");
  const transactions: Transaction[] = [];
  let count = 0, directionCount = 0;
  for (let i = 0; i < 50; i++) {
    const page = await request("/accounts/" + uid + "/transactions", query);
    if (page.partial || page.truncated || page.error || page.has_more && page.continuation_key == null) {
      flags.add("partial_page");
    }
    const values = array(page.transactions);
    count += values.length;
    check(count <= 25000, "enable_history_limit");
    for (const raw of values) {
      const row = obj(raw);
      if (!matches(row.transaction_amount)) {
        excluded = true;
        flags.add("excluded_currency");
        continue;
      }
      try {
        const t = await transaction(row, currency);
        transactions.push(t);
        if (t.bank_status === "OTHR") flags.add("unknown_status");
        if (t.bank_status !== "BOOK") continue;
        // Only the booked account movement. Never add an FX equivalent,
        // payment fee, pending hold or balance_after_transaction to it.
        if (!row.booking_date) flags.add("missing_booking_date");
        if (t.date < since || t.date > until || t.date > today) flags.add("outside_window");
        if (!t.id) flags.add("missing_reference");
        else if (references.has(t.id)) flags.add("duplicate_reference");
        else references.add(t.id);
        if (t.status !== "booked") flags.add("review");
      } catch (e) {
        // A sign conflict cannot be resolved by guessing or taking abs().
        // Exclude the row from spending, mark the entire history incomplete.
        if (!(e instanceof Error) || e.message !== "enable_direction") throw e;
        directionCount++;
        flags.add("direction");
      }
    }
    if (page.continuation_key == null) return {
      balance, as_of, balanceMeta,
      transactions, ...(excluded ? {excluded:true} : {}), ambiguousDirection:directionCount>0, directionCount,
      history: {from: since, through: until, pages: i + 1, complete: !flags.size, flags: [...flags].sort()},
      ...(evidence.length ? {observations:evidence} : {}),
    };
    const key = str(page.continuation_key, 16384);
    check(!seen.has(key), "enable_pagination");
    query.continuation_key = key;
    seen.add(key);
  }
  throw new Error("enable_history_limit");
}
