import { initialPreferences, type Preferences } from "./preferences.ts";
import type { PayProof } from "./reporting.ts";
import * as eb from "./enable.ts";
import { type Baseline, type Coverage, baselineView, createBaseline, historyStart, refreshBaseline, trackCoverage } from "./baseline.ts";
import type { Statement } from "./mail.ts";
export const ORIGIN = "https://kontur.example.invalid";
export const CALLBACK =
  "https://__PROJECT_REF__.supabase.co/functions/v1/finance";
export const REGION = "eu-central-1";

// Browsers cannot set the routing header. Only forward the minimum required
// fields to this same project, with no cookies, caller-supplied URL or redirect.
export async function relayReturn(params: URLSearchParams, send = fetch) {
  const state = params.get("state");
  const code = params.has("error") ? null : params.get("code");
  assert(
    state && /^[a-f0-9]{64}$/.test(state) &&
      params.getAll("state").length === 1,
  );
  assert(params.getAll("code").length <= 1 && (!code || code.length <= 4096));
  const result = await send(CALLBACK + "/return", {
    method: "POST",
    headers: { "content-type": "application/json", "x-region": REGION },
    redirect: "error",
    credentials: "omit",
    signal: AbortSignal.timeout(40000),
    body: JSON.stringify({ state, code }),
  });
  assert(result.status === 200 || result.status === 401);
  const data = await result.json();
  assert(typeof data.ok === "boolean");
  return result.status === 200 && data.ok === true;
}
const DAY = 86400000;
type Account = eb.Account & { hint: string };
type Pending = {
  country?: string;
  confirmedAt?: number;
  id: string;
  name: string;
  session: string;
  accounts: Account[];
  expires: string;
  deadline: number;
};
type Source = {
  account: string;
  currency: string;
  as_of: string | null;
  balance: number | null;
  transactions: eb.Transaction[];
  last: string | null;
  issue: string | null;
  observations?: eb.Observation[];
  baseline?: Baseline;
  coverage?: Coverage;
  history?: eb.PullHistory;
  missingBooked?: { from: string; through: string; count: number };
  // Internal, bounded proof for adjacent provider closes. Never publish the
  // historical amounts. Only a discrepancy period may leave collector state.
  closes?: {day:string; amount:number}[];
  closingMismatch?: {from:string; through:string};
  balanceRegressed?: boolean;
  balanceMeta?: eb.BalanceMeta;
  balanceCheckedAt?: string;
  excluded?: boolean;
  ambiguousDirection?: boolean;
  directionCount?: number;
  failure?: string;
  expires: string;
};
type Link = {
  country?: string;
  name: string;
  session: string;
  account: Account;
  attempts: number[];
};
type Alias = {
  alias: string;
  currency: string;
  kind: string;
  custom?: boolean;
};
export type State = {
  office?: import("./office.ts").Office;
  control?: import("./control.ts").Control;
  app: eb.App;
  keys: Record<string, string>;
  aliases: Alias[];
  pending: Pending[];
  oauth:
    | {
      name: string;
      country: string;
      check: string;
      deadline: number;
      redirect?: string;
    }
    | null;
  lastFailure?: "empty" | "cancelled" | "exchange" | null;
  connections: Record<string, Link>;
  sources: Record<string, Source>;
  identities: Record<string, string>;
  statements: Statement[];
  mail: boolean;
  mailLast: string | null;
  mailIssue: string | null;
  mailAttempt: number;
  paypal?: boolean;
  paypalLast?: string | null;
  paypalAttempt?: number;
  paypalIssue?: string | null;
  paypalProof?: PayProof;
  preferences?: Preferences;
  questions?: Record<string,string>;
};
export function assert(ok: unknown, msg = "input"): asserts ok {
  if (!ok) throw new Error(msg);
}
export const now = () => new Date().toISOString();
export const hex = (b: Uint8Array) =>
  Array.from(b, (n) => n.toString(16).padStart(2, "0")).join("");
export const token = () => hex(crypto.getRandomValues(new Uint8Array(32)));
export const digest = async (value: string) =>
  hex(
    new Uint8Array(
      await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value)),
    ),
  );
export function binary(s: string) {
  // Avoid the intermediate number array for multi-megabyte encrypted PDFs.
  const raw=atob(s),bytes=new Uint8Array(raw.length);
  for(let i=0;i<raw.length;i++)bytes[i]=raw.charCodeAt(i);
  return bytes;
}
export function b64(b: Uint8Array) {
  let text = "";
  for (let i = 0; i < b.length; i += 16384) {
    text += String.fromCharCode(...b.subarray(i, i + 16384));
  }
  return btoa(text);
}
export async function crypt(
  secret: string,
  purpose: string,
  value: unknown,
  read = false,
) {
  assert(/^[a-f0-9]{64}$/.test(secret));
  const k = Uint8Array.from(secret.match(/../g)!, (x) => parseInt(x, 16));
  const key = await crypto.subtle.importKey("raw", k, "AES-GCM", false, [
    "encrypt",
    "decrypt",
  ]);
  const additionalData = new TextEncoder().encode("PFL/" + purpose);
  if (read) {
    const buf = binary(String(value));
    assert(buf[0] === 80 && buf[1] === 70 && buf[2] === 76);
    const plain = await crypto.subtle.decrypt(
      { name: "AES-GCM", iv: buf.slice(3, 15), additionalData },
      key,
      buf.slice(15),
    );
    return JSON.parse(new TextDecoder().decode(plain));
  }
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const body = await crypto.subtle.encrypt(
    { name: "AES-GCM", iv, additionalData },
    key,
    new TextEncoder().encode(JSON.stringify(value)),
  );
  const bytes = new Uint8Array(15 + body.byteLength);
  bytes.set([80, 70, 76]);
  bytes.set(iv, 3);
  bytes.set(new Uint8Array(body), 15);
  return b64(bytes);
}
export function initial(
  app: eb.App,
  keys: Record<string, string>,
  aliases: Alias[],
): State {
  assert(keys && Object.keys(keys).length === 2 && keys.anchor !== keys.portal);
  for (const r of ["anchor", "portal"]) {
    assert(typeof keys[r] === "string" && /^[a-f0-9]{64}$/.test(keys[r]));
  }
  assert(Array.isArray(aliases) && aliases.length > 0 && aliases.length <= 50);
  for (const a of aliases) {
    assert(
      a && typeof a.alias === "string" && typeof a.currency === "string" &&
        /^[a-z][a-z0-9_-]{1,47}$/.test(a.alias) &&
        !Object.hasOwn(Object.prototype, a.alias) &&
        !/\d{5}/.test(a.alias) && /^[A-Z]{3}$/.test(a.currency) &&
        ["cash", "card", "loan", "wallet", "investment"].includes(a.kind),
    );
  }
  assert(new Set(aliases.map((a) => a.alias)).size === aliases.length);
  return {
    app,
    keys,
    aliases,
    pending: [],
    oauth: null,
    connections: {},
    sources: {},
    identities: {},
    statements: [],
    mail: false,
    mailLast: null,
    mailIssue: null,
    mailAttempt: 0,
  };
}
// Seed imports can add unrelated, unlinked cards after the initial bootstrap.
// Extend the name registry only. Keep all credentials, IDs, approvals, custom
// flags, display order and existing provider mappings exactly as they were.
export function includeInventory(s: State, accounts: {account:string;currency:string;kind:string}[]) {
  const union = [...s.aliases], known = new Map(union.map(a=>[a.alias,a]));
  const added = new Set<string>();
  for (const {account:alias,currency,kind} of accounts) {
    const item=known.get(alias);
    if(item){
      assert(item.kind===kind&&item.currency===currency,"desk_source");
      continue;
    }
    assert(alias!=="prototype"&&!added.has(alias)&&eb.supportedCurrency(currency),"desk_source");
    union.push({alias,currency,kind});added.add(alias);
  }
  if(!added.size)return;
  initial(s.app,s.keys,union);
  s.aliases=union;
}
const accountType=(hint?:string)=>hint?.match(/^(CACC|CARD|SVGS|LOAN|CASH|CRDT) · /)?.[1]??null;

export function clean(s: State) {
  s.pending = s.pending.filter((p) =>
    p.deadline > Date.now() && Date.parse(p.expires) > Date.now()
  );
  if (s.oauth && !(s.oauth.deadline > Date.now())) s.oauth = null;
}
function supplemental(s:State) {
  return {
    paypal: s.paypal === true, paypalLast: s.paypalLast ?? null,
    paypalIssue: s.paypalIssue ?? null, paypalMatches: s.paypalProof?.length ?? 0,
  };
}
// Same lower bounds for collection and display. The four attempts are a
// rolling window, never a calendar-day reset. Do not expose attempt timestamps.
const PERIOD = 6 * 3600000;
const PHASE = 17 * 60000; // private-finance-sync: 17 */6 * * * (UTC).
const BOUNDARY_MS = 8000;
function gate(attempts:number[], issue:string|null, at:number, hours=6) {
  const recent = attempts.filter(t=>t>at-DAY).sort((a,b)=>a-b);
  const daily = recent.length >= 4 ? recent[recent.length-4]+DAY : 0;
  const jitter = issue === "Abruf nicht bestätigt" ? 0 : 3000;
  const cooldown = recent.length ? recent[recent.length-1]+Math.max(6,hours)*3600000-jitter : 0;
  return {recent, earliest:Math.max(daily,cooldown), daily};
}
export function cadence(s:State,key:string) {
  const v=s.control?.cadence?.[key];
  if(key==="$mail")return v===0||v===48||v===72?v:24;
  return v===0||v===12||v===24?v:6;
}
export function pullWindow(attempts:number[], issue:string|null, expires:string, at=Date.now(),hours=6) {
  const end=Date.parse(expires);
  const {recent,earliest,daily}=gate(attempts,issue,at,hours);
  if(hours===0)return {state:"paused",used:recent.length,eligible_at:null,next_run:null};
  const state=!(end>at)?"expired":earliest<=at?"ready":daily>at?"daily":"cooldown";
  // A nominal run may start slightly ahead of a rolling boundary. Only
  // the authenticated collector can wait for it, and sync checks it again.
  const target=Math.max(at+1,earliest-BOUNDARY_MS);
  const slot=Math.ceil((target-PHASE)/PERIOD)*PERIOD+PHASE;
  const iso=(v:number)=>new Date(v).toISOString();
  return {state, used:recent.length,
    eligible_at:earliest>at&&earliest<end?iso(earliest):null,
    next_run:Math.max(slot,earliest)<end?iso(Math.max(slot,earliest)):null};
}
export function boundaryDelay(s:State, at=Date.now()) {
  let delay=0;
  for(const [name,c] of Object.entries(s.connections)){
    const src=s.sources[name];
    const hours=cadence(s,name);if(!hours)continue;
    const {earliest}=gate(c.attempts,src.issue,at,hours);
    if(earliest>at && earliest< Date.parse(src.expires) && earliest-at<=BOUNDARY_MS)
      delay=Math.max(delay,earliest-at);
  }
  return delay;
}
export function status(s: State) {
  clean(s);
  const seenSessions = new Set<string>();
  return {
    callback: CALLBACK,
    ...supplemental(s),
    appearance: s.preferences?.accounts ?? [],
    hostedRestricted:!!s.control?.hosted,
    cert: s.app.cert,
    registered: !!s.app.kid,
    aliases: s.aliases,
    now: now(),
    lastFailure: s.lastFailure ?? null,
    waiting: s.oauth
      ? {
        name: s.oauth.name,
        country: s.oauth.country,
        deadline: s.oauth.deadline,
        resumable: !!s.oauth.redirect,
      }
      : null,
    accounts: Object.entries(s.connections).map(([alias, c]) => {
      const src = s.sources[alias];
      const lookup = !seenSessions.has(c.session) && Date.parse(src.expires)>Date.now();
      if (lookup) seenSessions.add(c.session);
      return {
        alias,
        name: c.name,
        country: c.country,
        currency: c.account.currency,
        expires: src.expires,
        schedule: pullWindow(c.attempts,src.issue,src.expires,Date.now(),cadence(s,alias)),
        last: src.last,
        issue: reportedIssue(src),
        lookup,
        accountType: accountType(c.account.hint),
        balanceTypes: src.observations?.map(o => o.type),
        excluded: src.excluded === true,
        ambiguousDirection: src.ambiguousDirection === true,
        failure: src.failure,
      };
    }),
    pending: s.pending.map((p) => ({
      id: p.id,
      name: p.name,
      country: p.country,
      expires: p.expires,
      accounts: p.accounts.map((a, index) => ({
        index,
        currency: a.currency,
        hint: a.hint,
      })),
    })),
    mail: s.mail,
    mailLast: s.mailLast,
    mailIssue: s.mailIssue,
    statements: s.statements.length,
  };
}
// Report session and account relationships without disclosing any identifiers.
// No name, suffix, balance or alternative identification hash is a merge key.
function inventory(s: State) {
  const links=Object.entries(s.connections);
  const institutions=new Set<string>(),sessions=new Set<string>(),primary=new Set<string>(),units=new Set<string>();
  const items=links.map(([alias,c])=>{
    const bank=JSON.stringify([c.country,c.name]);
    const key=JSON.stringify([bank,c.account.identity]);
    const unit=JSON.stringify([key,c.account.currency]);
    const duplicate=units.has(unit);
    institutions.add(bank); sessions.add(c.session); primary.add(key); units.add(unit);
    const same=links.filter(([,other])=>other.name===c.name && other.country===c.country &&
      other.account.identity===c.account.identity);
    const type=accountType(c.account.hint);
    const provider=/^(Revolut|PayPal|DKB|Trade Republic|Advanzia)(?:\s|$)/i.exec(c.name)?.[1]?.toLowerCase()??"other";
    return {alias,provider,type,duplicate,multipleCurrencies:same.some(([,o])=>o.account.currency!==c.account.currency)};
  });
  return {institutions:institutions.size,consents:sessions.size,identities:primary.size,rows:links.length,
    duplicateRows:links.length-units.size,items};
}
export function feed(s: State, revision: number) {
  return {
    revision,
    generated: now(),
    inventory: inventory(s),
    // Disable every legacy MCP path before the first restricted hosted grant.
    // Old workers fail closed, while the paired owner view remains independent.
    preferences: s.control?.hosted ? {...(s.preferences??initialPreferences()),plugin:false,tools:[]} :
      s.preferences ?? initialPreferences(),
    ...(s.control?.hosted?{hostedRestricted:true}:{}),
    ...supplemental(s),
    setup: {
      registered: !!s.app.kid,
      waiting: !!s.oauth,
      pending: s.pending.reduce((n, p) => n + p.accounts.length, 0),
      connected: Object.keys(s.connections).length,
      lastFailure: s.lastFailure ?? null,
    },
    accounts: Object.values(s.sources).map((source) => {
      const a = s.aliases.find((e) => e.alias === source.account);
      const {account,currency,as_of,balance,transactions,last,issue,expires,observations,
        excluded,ambiguousDirection,failure,balanceMeta,balanceCheckedAt}=source;
      const baseline = s.connections[account] ? baselineView(source) : null;
      return {account,currency,as_of,balance,transactions,last,issue:reportedIssue(source),expires,
        ...(source.missingBooked ? {missingBooked:source.missingBooked} : {}),
        ...(source.closingMismatch ? {closingMismatch:source.closingMismatch} : {}),
        ...(source.balanceRegressed ? {balanceRegressed:true} : {}),
        ...(observations ? {observations} : {}),
        ...(excluded !== undefined ? {excluded} : {}),
        ...(ambiguousDirection !== undefined ? {ambiguousDirection} : {}),
        ...(source.directionCount!==undefined && !failure ? {directionCount:source.directionCount} : {}),
        ...(failure ? {failure} : {}),
        ...(balanceMeta ? {balanceMeta,balanceCheckedAt} : {}),
        ...(baseline ? {baseline} : {}),
        ...(source.history ? {history:source.history} : {}),
        ...(s.connections[account] ? {schedule:pullWindow(s.connections[account].attempts,issue,expires,Date.now(),cadence(s,account))} : {}),
        ...(a ? {kind:a.kind} : {})};
    }),
    statements: s.statements,
    mail: s.mail,
    mailLast: s.mailLast,
    mailIssue: s.mailIssue,
  };
}
// The paired owner can record a dated reference, never edit a provider balance.
export async function setBaseline(s: State, body: Record<string,unknown>, remove=false) {
  const {alias,currency,expected,confirmed,amount,kind,source,as_of,observed_at}=body;
  const keys=["action","alias","currency","expected","confirmed"];
  if (!remove) keys.push("amount","kind","source","as_of","observed_at");
  assert(Object.keys(body).every(k=>keys.includes(k)) && confirmed===true &&
    typeof alias==="string" && Object.hasOwn(s.connections,alias) &&
    Object.hasOwn(s.sources,alias) && typeof currency==="string","baseline");
  const src=s.sources[alias], link=s.connections[alias], time=Date.now();
  assert(src.account===alias && src.currency===currency && link.account.currency===currency &&
    s.identities[alias]===link.account.identity && Date.parse(src.expires)>time,"baseline");
  assert(expected===(src.baseline?.confirmed_at ?? null),"reference_changed");
  if (remove) {
    assert(!!src.baseline,"baseline");
    delete src.baseline;
  } else {
    assert((kind==="booked" || kind==="available") &&
      (source==="bank_app" || source==="statement") &&
      typeof amount==="number" && typeof as_of==="string" &&
      (observed_at===undefined || typeof observed_at==="string"),"baseline");
    const next=await createBaseline(src,{kind,source,amount,as_of,currency,observed_at},time);
    assert(next.kind!=="booked" || next.review_by>new Intl.DateTimeFormat("sv-SE",
      {timeZone:"Europe/Berlin"}).format(time),"baseline");
    src.baseline=next;
  }
  delete src.coverage;
}
export function newAlias(
  s: State,
  id: string,
  index: number,
  alias: string,
  kind: string,
) {
  clean(s);
  const p = s.pending.find((x) => x.id === id);
  assert(p && Number.isInteger(index) && p.accounts[index]);
  const currency = p.accounts[index].currency;
  assert(eb.supportedCurrency(currency) && alias !== "prototype");
  const updated = [...s.aliases, { alias, currency, kind, custom: true }];
  initial(s.app, s.keys, updated);
  s.aliases = updated;
}
// Resolve already-issued consents as well as future ones. The provider's
// placeholder stays attached to the link, not to the amounts in the ledger.
function mappedAccount(s: State, p: Pending, index: number, alias: string): Account {
  const a = p.accounts[index];
  const target = s.aliases.find(e=>e.alias===alias);
  assert(Number.isInteger(index) && a && target && eb.supportedCurrency(target.currency));
  if (a.currency !== "XXX") {
    assert(a.currency === target.currency);
    return a;
  }
  assert(p.name === "PayPal" && target.kind === "wallet" && alias === "paypal" && target.currency === "EUR", "identity");
  return {...a, reportedCurrency:"XXX", currency:target.currency};
}
export function mapAccounts(
  s: State,
  id: string,
  items: { alias: string; index: number }[],
) {
  clean(s);
  const p = s.pending.find((p) => p.id === id);
  assert(
    p && Array.isArray(items) && items.length &&
      items.length <= p.accounts.length,
  );
  // Preflight the full selection. A bad later mapping must never partly renew a consent.
  const used = new Set<string>(), selected = new Set<string>();
  for (const { alias, index } of items) {
    const a = mappedAccount(s,p,index,alias);
    assert(!used.has(alias) && !items.some(x => x.index===index && x.alias!==alias));
    used.add(alias);
    const identity = a.identity + "/" + a.currency;
    assert(a.identity && !selected.has(identity), "identity");
    selected.add(identity);
    assert(
      !s.identities[alias] || s.identities[alias] === a.identity,
      "identity",
    );
    assert(
      !Object.keys(s.identities).some((k) =>
        k !== alias && s.identities[k] === a.identity &&
        s.sources[k]?.currency === a.currency
      ),
      "identity",
    );
  }
  for (const { alias, index } of items) {
    const a = mappedAccount(s,p,index,alias);
    s.identities[alias] = a.identity;
    s.connections[alias] = {
      account: a,
      name: p.name,
      country: p.country,
      session: p.session,
      attempts: s.connections[alias]?.attempts || [],
    };
    s.sources[alias] ??= {
      account: alias,
      currency: a.currency,
      transactions: [],
      last: null,
      issue: null,
      balance: null,
      as_of: null,
      expires: p.expires,
    };
    s.sources[alias].expires = p.expires;
    s.sources[alias].issue = null;
  }
  const remaining = p.accounts.filter((_, i) =>
    !items.some((x) => x.index === i)
  );
  s.pending = s.pending.filter((x) => x.id !== id);
  if (remaining.length) {
    s.pending.push({ ...p, id: crypto.randomUUID(), accounts: remaining });
  }
}
export function stash(
  s: State,
  name: string,
  country: string | undefined,
  result: { session: string; expires: string; accounts: Account[] },
) {
  const expiry = Date.parse(result.expires);
  assert(expiry > Date.now() && result.accounts.length > 0);
  const fresh = new Set(
    result.accounts.map((a) => a.identity + "/" + a.currency),
  );
  // A newer consent for the same account supersedes that entry only.
  s.pending = s.pending.flatMap((p) => {
    const remaining = p.accounts.filter((a) =>
      !fresh.has(a.identity + "/" + a.currency)
    );
    if (remaining.length === p.accounts.length) return [p];
    return remaining.length
      ? [{ ...p, id: crypto.randomUUID(), accounts: remaining }]
      : [];
  });
  s.pending.push({
    id: crypto.randomUUID(),
    name,
    country,
    ...result,
    deadline: expiry,
    confirmedAt: Date.now(),
  });
  s.lastFailure = null;
}
export async function restore(
  s: State,
  alias: string,
  lookup = eb.additionalAccounts,
) {
  clean(s);
  assert(typeof alias === "string" && Object.hasOwn(s.connections, alias));
  const link = s.connections[alias];
  assert(Date.parse(s.sources[alias].expires) > Date.now(), "expired");
  const known = Object.values(s.connections).filter((l) =>
    l.session === link.session
  ).map((l) => l.account.uid);
  for (const p of s.pending) {
    if (p.session === link.session) {
      known.push(...p.accounts.map((a) => a.uid));
    }
  }
  const result = await lookup(
    s.app,
    link.session,
    link.name,
    link.country,
    link.account,
    known,
  );
  const accounts = result.accounts.filter((a) =>
    !Object.values(s.connections).some((l) =>
      l.account.identity === a.identity && l.account.currency === a.currency
    ) &&
    !s.pending.some((p) =>
      p.accounts.some((b) =>
        b.identity === a.identity && b.currency === a.currency
      )
    )
  );
  if (accounts.length) {
    assert(s.pending.length < 16);
    stash(s, link.name, link.country, {
      session: link.session,
      accounts,
      expires: result.expires,
    });
  }
  return { added: accounts.length, more: result.more };
}
export async function confirmMapping(
  s: State,
  id: string,
  items: { alias: string; index: number }[],
  verify = eb.verifySelection,
) {
  clean(s);
  const p = s.pending.find((p) => p.id === id);
  assert(
    p && Array.isArray(items) && items.length &&
      items.length <= p.accounts.length,
  );
  const selected = items.map((x) => {
    assert(Number.isInteger(x.index) && p.accounts[x.index]);
    return p.accounts[x.index];
  });
  if (!p.confirmedAt || Date.now() - p.confirmedAt > 30 * 60000) {
    const verified = await verify(
      s.app,
      p.session,
      p.name,
      p.country,
      selected,
    );
    p.expires = new Date(Math.min(Date.parse(p.expires), Date.parse(verified)))
      .toISOString();
    p.deadline = Date.parse(p.expires);
    // Other, unselected accounts have not been checked on this request.
  }
  mapAccounts(s, id, items);
}
export function addStatement(s: State, x: Statement) {
  assert(
    x.as_of <= now().slice(0, 10) &&
      x.transactions.every((t) => t.status === "review"),
  );
  const previous = s.statements.findIndex(a => a.key === x.key);
  if (previous !== -1) {
    if (x.verification?.summary && !s.statements[previous].verification?.summary) {
      s.statements[previous] = x;
    }
    return;
  }
  assert(!s.statements.some((a) => a.as_of === x.as_of), "conflict");
  s.statements.push(x);
}
export function combine(old: eb.Transaction[], fresh: eb.Transaction[]) {
  // Preserve altered references so that the ledger's normal conflict review still applies.
  const seen = new Map<string, number>(), rows: eb.Transaction[] = [];
  for (const input of [old, fresh]) {
    const counts = new Map<string, number>();
    for (const t of input) {
      const signature = JSON.stringify([t.id, t.date, t.amount, t.merchant]);
      const c = t.id ? 0 : (counts.get(signature) || 0);
      counts.set(signature, c + 1);
      const key = signature + "/" + c;
      const i = seen.get(key);
      if (i === undefined) {
        seen.set(key, rows.length);
        rows.push(t);
      } else if (t.status !== "pending" || rows[i].status === "pending") {
        rows[i] = t;
      }
    }
  }
  assert(rows.length <= 100000, "capacity");
  return rows;
}
// A cumulative journal is not evidence that the provider repeated a row in
// the last response. Compare the fresh pages *before* unioning them with
// history. Keep only aggregate dates and a count, never another ID list.
function reportedIssue(src: Source) {
  return src.missingBooked && !src.failure && (!src.issue ||
      ["Saldo prüfen", "Weitere Währungen prüfen"].includes(src.issue))
    ? "Historie prüfen"
    : src.issue;
}
function omissions(
  src: Source,
  from: string,
  through: string,
  page: Awaited<ReturnType<typeof eb.pull>>,
): Source["missingBooked"] {
  const h = page.history;
  const prior = src.missingBooked;
  if (!h?.complete || h.flags.length || h.from !== from || h.through !== through ||
    page.excluded || page.ambiguousDirection || !Number.isSafeInteger(h.pages) ||
    h.pages < 1 || h.pages > 50 ||
    (prior && (prior.from < from || prior.through > through))) return prior;
  const observed = new Set<string>();
  for (const t of page.transactions) {
    // A terminal reversal is explicitly reported, not an omitted row.
    // A new hold cannot erase a previously booked movement.
    if (t.id && ["BOOK", "CNCL", "RJCT"].includes(t.bank_status)) observed.add(t.id);
  }
  const lost = new Set<string>();
  let first = through, last = from;
  for (const old of src.transactions) {
    if (!old.id || old.bank_status !== "BOOK" || !old.amount || old.date < from ||
      old.date > through || observed.has(old.id)) continue;
    lost.add(old.id);
    if (old.date < first) first = old.date;
    if (old.date > last) last = old.date;
  }
  return lost.size ? {from:first,through:last,count:lost.size} : undefined;
}
// A source can reissue a movement with another reference. Hold a NEW
// candidate only when its old counterpart was not repeated in this pull.
// Neither an amount nor a label alone establishes an identity.
function protectReplacements(
  src: Source,
  from: string,
  through: string,
  incoming: eb.Transaction[],
) {
  const seen = new Set<string>(), prior = new Set<string>(), blocked = new Set<string>();
  const exact = new Set<string>(), near = new Set<string>();
  for (const t of incoming) {
    if (t.id && ["BOOK", "CNCL", "RJCT"].includes(t.bank_status)) seen.add(t.id);
  }
  for (const t of src.transactions) {
    if (!t.id || t.bank_status !== "BOOK" || !t.amount) continue;
    prior.add(t.id);
    if (t.possibleReplacement) blocked.add(t.id);
    if (seen.has(t.id) || t.date < from || t.date > through) continue;
    exact.add(t.date + "/" + t.amount);
    if (t.merchant && t.merchant !== "Unknown") {
      near.add(JSON.stringify([Date.parse(t.date), t.amount, t.merchant.toLowerCase()]));
    }
  }
  if (!exact.size && !blocked.size) return incoming;
  return incoming.map((t): eb.Transaction => {
    if (!t.id || t.bank_status !== "BOOK" || !t.amount) return t;
    let suspect = blocked.has(t.id);
    if (!prior.has(t.id) && t.date >= from && t.date <= through) {
      suspect = exact.has(t.date + "/" + t.amount);
      if (!suspect && near.size && t.merchant && t.merchant !== "Unknown") {
        const day = Date.parse(t.date), merchant = t.merchant.toLowerCase();
        for (let d = -4; d <= 4 && !suspect; d++) {
          suspect = near.has(JSON.stringify([day + d * DAY, t.amount, merchant]));
        }
      }
    }
    return suspect ? {...t,status:"review",possibleReplacement:true} : t;
  });
}
// A CLBD dated today may still change. Validate only closed intervals
// (opening day, closing day] using the new pull, never the cumulative journal.
// An unverified interval is neither a pass nor evidence of a missing charge.
function checkCloses(src:Source,p:Awaited<ReturnType<typeof eb.pull>>,from:string,through:string){
  const h=p.history;
  if(!h?.complete || h.flags.length || h.from!==from || h.through!==through ||
    !Number.isSafeInteger(h.pages)||h.pages<1||h.pages>50||p.excluded||
    p.ambiguousDirection||src.ambiguousDirection||src.missingBooked)return;
  const closes=new Map((src.closes??[]).map(x=>[x.day,x.amount]));
  function add(meta:eb.BalanceMeta|undefined,date:string|null,value:number|null){
    if(meta?.status==="booked"&&meta.selected==="CLBD"&&meta.types.includes("CLBD")&&
      date&&date>=from&&date<=through&&value!==null&&Number.isSafeInteger(value))closes.set(date,value);
  }
  if(!src.issue&&!src.failure&&!src.excluded&&src.balanceCheckedAt&&src.last&&
    Math.abs(Date.parse(src.balanceCheckedAt)-Date.parse(src.last))<=300000)
    add(src.balanceMeta,src.as_of,src.balance);
  if(!src.as_of || (p.as_of && p.as_of>=src.as_of)) add(p.balanceMeta,p.as_of,p.balance);
  const entries=[...closes].sort(([a],[b])=>a.localeCompare(b));
  src.closes=entries.slice(-14).map(([day,amount])=>({day,amount}));
  const settled=entries.filter(([date])=>date>=from&&date<through);
  if(settled.length<2)return;
  const booked=new Map<string,bigint>(), seen=new Set<string>(), other=new Set<string>();
  for(const t of p.transactions){
    if(t.bank_status!=="BOOK"){
      if(!["PDNG","SCHD","HOLD","CNCL","RJCT"].includes(t.bank_status))return;
      if(t.id)other.add(t.id);
      continue;
    }
    if(!t.id||seen.has(t.id)||t.status!=="booked"||!t.amount||t.possibleReplacement||
      !Number.isSafeInteger(t.amount)||t.date<from||t.date>through)return;
    seen.add(t.id);
    booked.set(t.date,(booked.get(t.date)??0n)+BigInt(t.amount));
  }
  if([...other].some(k=>seen.has(k)))return;
  const unresolved=src.closingMismatch;
  if(unresolved && (!settled.some(([d])=>d===unresolved.from)||
      !settled.some(([d])=>d===unresolved.through)))return;
  for(let i=1;i<settled.length;i++){
    const [left,opening]=settled[i-1], [right,closing]=settled[i];
    let expected=BigInt(opening);
    for(const [d,delta] of booked)if(left<d&&d<=right)expected+=delta;
    if(expected!==BigInt(closing)){
      src.closingMismatch={from:left,through:right};
      return;
    }
  }
  delete src.closingMismatch;
}
export async function sync(
  s: State,
  mail: () => Promise<Statement[]>,
  pull = eb.pull,
) {
  clean(s);
  const start = Date.now();
  const jobs = Object.entries(s.connections).filter(([alias, c]) => {
    const src = s.sources[alias];
    if (!(Date.parse(src.expires) > start)) {
      src.issue = "Freigabe abgelaufen";
      return false;
    }
    const hours=cadence(s,alias);if(!hours)return false;
    const {recent,earliest}=gate(c.attempts,src.issue,start,hours);
    c.attempts=recent;
    return start>=earliest;
  });
  const tasks = jobs.map(async ([alias, c]) => {
    const src = s.sources[alias];
    c.attempts.push(start);
    src.observations = [];
    src.ambiguousDirection ??= false;
    delete src.failure;
    const earliest = start - 88 * DAY;
    const last = src.last ? Date.parse(src.last) : start - 78 * DAY;
    try {
      // Recheck unresolved days on the usual schedule and in the same
      // request. Keep the existing 88-day ceiling and the per-account gate.
      const revisit=src.missingBooked ? Date.parse(src.missingBooked.from) : last;
      const since = historyStart(src,new Date(Math.max(earliest, Math.min(last - 10 * DAY, revisit))).toISOString()
        .slice(0, 10),start);
      const until=now().slice(0,10);
      const p = await pull(
        s.app,
        c.session,
        c.account,
        since,
        until,
      );
      const gap = omissions(src, since, until, p);
      const transactions = protectReplacements(src,since,until,p.transactions);
      const extra = [
        ...(gap ? ["missing_previous"] : []),
        ...(transactions.some(t=>t.possibleReplacement) ? ["possible_replacement"] : []),
      ];
      const history = extra.length && p.history
        ? {...p.history, complete:false, flags:[...p.history.flags, ...extra]}
        : p.history;
      const combined = combine(src.transactions, transactions);
      checkCloses(src,{...p,transactions,history},since,until);
      if (src.baseline?.kind==="booked") src.coverage=await trackCoverage(src,since,until,{...p,transactions,history});
      else delete src.coverage;
      if (gap) src.missingBooked=gap;
      else delete src.missingBooked;
      src.transactions = combined;
      src.history=history;
      const regressed=!!(src.as_of&&p.as_of&&p.as_of<src.as_of);
      src.balanceRegressed=regressed;
      // Do not attach the proof from a different date to a retained value.
      src.balanceMeta=regressed?undefined:p.balanceMeta;
      src.balanceCheckedAt=regressed?undefined:now();
      src.observations = p.observations ?? [];
      src.excluded = !!p.excluded;
      src.ambiguousDirection ||= !!p.ambiguousDirection;
      // Count this pull only. Never clear an earlier unresolved omission
      // because a later, shorter window happens to contain no sign conflicts.
      src.directionCount=p.directionCount;
      if (
        p.as_of && p.balance !== null && (!src.as_of || p.as_of >= src.as_of)
      ) {
        src.as_of = p.as_of;
        src.balance = p.balance;
      }
      src.issue = src.ambiguousDirection ? "Buchungsrichtung prüfen"
        : last < earliest || src.issue === "Historie prüfen"
        ? "Historie prüfen"
        : regressed || p.balance === null || !p.as_of
        ? "Saldo prüfen"
        : p.excluded
        ? "Weitere Währungen prüfen"
        : null;
      src.last = now();
      if (src.baseline) src.baseline=await refreshBaseline(src);
    } catch (err) {
      delete src.coverage;
      delete src.history;
      const code = err instanceof Error ? err.message : "";
      src.failure = /^enable_(?:http_(?:400|401|403|404|409|422|429|500|502|503|504)|currency|amount|date|direction|consent|balance_conflict|identity|data|transport|timeout|pagination|history_limit)$/.test(code)
        ? code : "other";
      src.issue = "Abruf nicht bestätigt";
    }
  });
  const mailHours=cadence(s,"$mail");
  if (s.mail && mailHours && start - s.mailAttempt > (mailHours===24?20:mailHours-0.01) * 3600000) {
    s.mailAttempt = start;
    tasks.push((async () => {
      try {
        const rows = await mail();
        const staged = { ...s, statements: [...s.statements] };
        for (const row of rows) addStatement(staged, row);
        s.statements = staged.statements;
        s.mailIssue = rows.length ? null : "Keine aktuelle Rechnung gefunden";
        s.mailLast = now();
      } catch {
        s.mailIssue = "Mailabruf nicht bestätigt";
      }
    })());
  }
  await Promise.all(tasks);
}

// The reporting endpoint may only corroborate a posted entry of this specific wallet.
// There is no reporting-only transaction import and no balance or payment scope.
export async function syncReporting(s: State, collect: (rows:eb.Transaction[])=>Promise<PayProof>) {
  const hours=cadence(s,"$paypal");
  if (!s.paypal || !hours || !cadence(s,"paypal") || Date.now()-(s.paypalAttempt??0)<(hours===6?5:hours-0.01)*3600000) return;
  s.paypalAttempt=Date.now();
  s.paypalProof=[];
  try {
    const src=s.sources.paypal;
    assert(s.connections.paypal?.name==="PayPal" && src?.currency==="EUR" &&
      s.aliases.some(a=>a.alias==="paypal" && a.kind==="wallet") &&
      src.last && Date.now()-Date.parse(src.last)<DAY && Date.parse(src.expires)>Date.now() && !src.failure);
    s.paypalProof=await collect(src.transactions);
    s.paypalLast=now();
    s.paypalIssue=null;
  } catch {
    s.paypalIssue="PayPal-Abgleich nicht bestätigt";
  }
}
