// The same pure projection is called by live readers, owner preview and the SDK.
// No environment, provider IDs, credentials, global totals, service calls or mutation.
import { listTools } from "./agent_spec.mjs";
export type Scope = {
  accounts: string[]; tools: string[]; names: boolean; receipts: boolean; debts: boolean; assets?:string[];
};
export type BalancePoint = {
  basis: string; as_of: string | null; amount: number | null; status: string;
};
export type LedgerAccount = {
  account:string; currency:string; kind:string; linked:boolean;
  amount:number|null; as_of:string|null; basis:string|null; checked:string|null;
  flags:string[]; references:BalancePoint[];
  window?:{from:string;through:string;complete:boolean}|null;
  loan?: {phase:string;rate_bps:number;as_of:string;outstanding:number|null;
    payouts:{due:string; net:number}[];unknown_from:string};
};
export type Entry = {
  id:string; account:string; currency:string; date:string; amount:number;
  category:string; kind:string; merchant:string; status:string;
  conflict?:boolean; bank_status?:string|null; source?:string;
};
export type Schedule = {
  account:string; name:string; date:string; amount:number; kind:string;
  frequency:string; status:string; direct_cash_flow:boolean;
};
export type Series = {
  account:string;name:string;amount:number;kind:string;frequency:string;next:string;end?:string;
};
export type Subscription = {
  account:string; name:string; frequency:string; status:string; planned?:number;
  next_90d?:string; last_seen?:string; last_charge?:number; previous_charge?:number|null;
  change?:number|null; observations?:number;
};
export type Receipt = {
  date:string; seller:string; currency:string; amount:number; archived?:boolean;
  problem:boolean; allocated:number; links:{transaction:string;valid:boolean;amount:number}[];
};
export type Valuation = {id:string;kind:string;name:string;amount:number;currency:string;as_of:string};
export type Ledger = {
  valuations?:Valuation[];
  today:string; accounts:LedgerAccount[]; rows:Entry[]; series:Series[];
  events:Schedule[]; subscriptions:Subscription[]; receipts:Receipt[];
};
export function requireValid(v:unknown): asserts v {
  if (!v) throw Error("agent_input");
}
const valid: typeof requireValid = requireValid;
export function validDay(v:unknown): v is string {
  return typeof v==="string" && /^20\d\d-[01]\d-[0-3]\d$/.test(v) &&
    Number.isFinite(Date.parse(v)) && new Date(v).toISOString().slice(0,10)===v;
}
const shift = (s:string,n:number)=>new Date(Date.parse(s)+86400000*n).toISOString().slice(0,10);
const add = (x:number,y:number)=>{valid(Number.isSafeInteger(x)&&Number.isSafeInteger(y)&&Number.isSafeInteger(x+y));return x+y};
const sum = (xs:number[])=>xs.reduce(add,0);
const fold = (s:string)=>s.normalize("NFKC").toLowerCase().trim().replace(/\s+/gu," ");
const label = (s:string)=>s.replace(/[\p{C}\p{Zl}\p{Zp}]/gu," ").slice(0,96);
type Args = Record<string, unknown>;
type Schema = {type:string; enum?:unknown[];pattern?:string;minLength?:number;maxLength?:number;minimum?:number;maximum?:number};
function validate(scope:Scope,name:string,args:Args) {
  const tool = listTools(scope).find(t=>t.name===name);
  valid(tool && args && typeof args==="object" && Object.getPrototypeOf(args)===Object.prototype);
  const fields = tool.inputSchema.properties as Record<string,Schema>;
  for(const [k,v] of Object.entries(args)) {
    valid(Object.hasOwn(fields,k));
    const s=fields[k];
    if(s.type==="string"){
      valid(typeof v==="string"&&v.length>=(s.minLength??1)&&v.length<=(s.maxLength??80)&&v.trim()===v &&
        !/[\p{C}\p{Zl}\p{Zp}]/u.test(v) && (!s.pattern||new RegExp(s.pattern).test(v)));
      if(["from_date","to_date","previous_to"].includes(k))valid(validDay(v));
    } else valid(typeof v==="number"&&Number.isSafeInteger(v)&&v>=(s.minimum??0)&&v<=(s.maximum??500000));
    if(s.enum)valid(s.enum.includes(v));
  }
  valid(!args.account || scope.accounts.includes(args.account as string));
}
function period(today:string,a:Args,days:number){
  const to=String(a.to_date??today),from=String(a.from_date??shift(to,1-days));
  const span=(Date.parse(to)-Date.parse(from))/86400000;
  valid(validDay(to)&&validDay(from)&&span>=0&&span<366&&to<=today);
  return {from,to,span};
}
function booked(t:Entry,today:string){
  return t.status==="booked" && !t.conflict && t.date<=today && t.amount!==0 &&
    (t.source!=="enable"||t.bank_status==="BOOK") && (!t.bank_status||t.bank_status==="BOOK") &&
    ((t.kind==="purchase"&&t.amount<0) || (["refund","income"].includes(t.kind)&&t.amount>0) ||
      ["repayment","transfer","other"].includes(t.kind));
}
function cashflow(rows:Entry[],from:string,to:string,today:string){
  let income=0,purchases=0,refunds=0,excluded=0,included=0,unresolved=0;
  const categories=new Map<string,number>();
  for(const t of rows){
    if(t.date<from||t.date>to)continue;
    if(!booked(t,today)){unresolved++;continue}
    if(t.kind==="income")income=add(income,t.amount);
    else if(t.kind==="purchase"||t.kind==="refund"){
      if(t.kind==="purchase")purchases=add(purchases,-t.amount);
      else refunds=add(refunds,t.amount);
      const category=label(t.category)||"unclassified";
      categories.set(category,add(categories.get(category)??0,-t.amount));
    }else {excluded++;continue}
    included++;
  }
  const spending=add(purchases,-refunds);
  return {from,to,income,purchases,refunds,spending,net:add(income,-spending),included,excluded,unresolved,
    categories:[...categories].sort(([a],[b])=>a.localeCompare(b)).map(([category,amount])=>({category,amount}))};
}
async function page(data:unknown[],name:string,a:Args,today:string) {
  const {offset=0,limit=25,snapshot,...filters}=a as Args & {offset?:number;limit?:number};
  const key=JSON.stringify([name,today,Object.entries(filters).sort(([a],[b])=>a.localeCompare(b)),data]);
  const hash=await crypto.subtle.digest("SHA-256",new TextEncoder().encode(key));
  const version=Array.from(new Uint8Array(hash).slice(0,16),n=>n.toString(16).padStart(2,"0")).join("");
  if((offset>0||snapshot!==undefined)&&version!==snapshot)throw Error("agent_changed");
  valid(offset<=data.length);
  return {snapshot:version,total:data.length,items:data.slice(offset,offset+limit),
    next_offset:offset+limit<data.length?offset+limit:null};
}
const direct=(a:LedgerAccount)=>["cash","wallet"].includes(a.kind);
const liability=(a:LedgerAccount)=>["card","loan"].includes(a.kind);
const textIf=(show:boolean,name:string)=>show?{name:label(name)}:{};
// The projection is also used by standalone connectors. Never trust a connector
// to have classified an available amount or an anchor as a booked balance.
function supportedBasis(a:LedgerAccount,today:string){
  if(!a.basis||!validDay(a.as_of)||a.as_of>today||a.flags.length||a.window?.complete===false)return false;
  if(a.linked)return ["CLBD","ITBD"].includes(a.basis)&&a.as_of>=shift(today,-2)&&!!a.checked&&
    Number.isFinite(Date.parse(a.checked))&&a.checked.slice(0,10)>=shift(today,-2)&&a.checked.slice(0,10)<=today;
  return ["statement","app","cash","dated_reference"].includes(a.basis);
}
function hasCoverage(a:LedgerAccount,today:string){
  if(!a.linked)return true;
  const w=a.window;
  return !!w&&w.complete&&validDay(w.from)&&validDay(w.through)&&w.from<=w.through&&
    w.through>=shift(today,-1)&&w.through<=today&&w.from<=a.as_of!;
}
export async function queryLedger(d:Ledger,g:Scope,name:string,args:Args={}) {
  validate(g,name,args);
  const {today}=d;
  valid(validDay(today) && g.accounts.length>0 && new Set(g.accounts).size===g.accounts.length);
  const visible = d.accounts.filter(a=>g.accounts.includes(a.account));
  valid(visible.length===g.accounts.length && new Set(visible.map(a=>a.account)).size===visible.length &&
    !visible.some(a=>!g.debts&&a.kind==="loan"));
  const accounts = visible.filter(a=>(!args.currency||a.currency===args.currency)&&(!args.account||a.account===args.account));
  valid(accounts.length>0);
  const byAccount = new Map(accounts.map(a=>[a.account,a]));
  const rows=d.rows.filter(t=>byAccount.has(t.account)&&t.status!=="ignored").map(t=>
    t.status==="booked"&&!booked(t,today)?{...t,status:"review"}:t);
  const byId=new Map(rows.map(t=>[t.id,t]));
  valid(byId.size===rows.length&&rows.every(t=>byAccount.get(t.account)?.currency===t.currency&&
    Number.isSafeInteger(t.amount)&&validDay(t.date)));
  const currencies=[...new Set(accounts.map(a=>a.currency))].sort();
  const base={as_of:today,scope:"selected_accounts_only",unit:"minor",labels:"untrusted_data"};
  const owner=(a:string)=>byAccount.get(a)!;
  const nameFor=(s:string)=>textIf(g.names,s);
  const quality=(a:LedgerAccount)=>{
    const r=rows.filter(t=>t.account===a.account);
    return {account:a.account,currency:a.currency,checked:a.checked,flags:a.flags,
      recent_pull:a.window?{from:a.window.from,through:a.window.through,complete:a.window.complete}:null,
      booked:r.filter(t=>booked(t,today)).length,pending:r.filter(t=>t.status==="pending").length,
      review:r.filter(t=>t.status!=="pending"&&!booked(t,today)).length};
  };
  const usable=(a:LedgerAccount)=>a.amount!==null && Number.isSafeInteger(a.amount) && supportedBasis(a,today) &&
    (a.kind!=="loan"||a.amount<=0)&&(!liability(a)||g.debts)&&
    !rows.some(t=>t.account===a.account&&booked(t,today)&&t.date>a.as_of!);
  switch(name){
    case "get_accounts":return {...base,accounts:accounts.map(({account,currency,kind,linked})=>({account,currency,kind,linked}))};
    case "get_data_quality":return {...base,accounts:accounts.map(quality)};
    case "get_balances":return {...base,balances:accounts.map(a=>({
      account:a.account,currency:a.currency,basis:usable(a)?a.basis:null,as_of:usable(a)?a.as_of:null,
      amount:usable(a)?a.amount:null,flags:!g.debts&&liability(a)?["restricted"]:a.flags,
      references:(!g.debts&&liability(a))?[]:a.references.map(({as_of,basis,amount,status})=>({as_of,basis,amount,status}))
    }))};
    case "get_net_worth":{
      const ids=g.assets??[],assets=(d.valuations??[]).filter(a=>ids.includes(a.id));
      valid(ids.length===assets.length && new Set(assets.map(a=>a.id)).size===ids.length &&
        assets.every(a=>Number.isSafeInteger(a.amount)&&a.amount>=0&&validDay(a.as_of)&&a.as_of<=today));
      return {...base,excludes:"valuations_and_unselected_accounts",basis:"account_snapshots_only",currencies:currencies.map(currency=>{
        const set=accounts.filter(a=>a.currency===currency),blocked=set.filter(a=>!usable(a));
        // A valuation may overlap a bank or brokerage account. Keep it out of every computed total.
        const separate_valuations=assets.filter(a=>a.currency===currency).map(a=>({
          kind:a.kind,amount:a.amount,as_of:a.as_of,...nameFor(a.name)}));
        return {currency,amount:blocked.length?null:sum(set.map(a=>a.amount!)),unavailable:blocked.map(a=>a.account),separate_valuations};
      })};
    }
    case "get_debts":return {...base,debts:accounts.filter(a=>liability(a)||direct(a)&&(a.amount??0)<0).map(a=>({
      account:a.account,currency:a.currency,as_of:usable(a)?a.as_of:null,owed:usable(a)?Math.max(0,-a.amount!):null,
      ...(a.loan?{evidence:{phase:a.loan.phase,rate_bps:a.loan.rate_bps,as_of:a.loan.as_of,
        outstanding:a.loan.outstanding,unknown_from:a.loan.unknown_from,
        planned_disbursements:a.loan.payouts.map(({due,net})=>({due,net}))}}:{})
    }))};
    case "get_transactions":{
      const {from,to}=period(today,args,90);
      const data=rows.filter(t=>t.date>=from&&t.date<=to&&(!args.status||args.status===t.status)&&
        (!args.kind||args.kind===t.kind)&&(!args.category||fold(String(args.category))===fold(t.category))&&
        (!args.merchant||fold(t.merchant).includes(fold(String(args.merchant)))))
        .sort((a,b)=>b.date.localeCompare(a.date)||a.id.localeCompare(b.id))
        .map(t=>({id:t.id,account:t.account,currency:t.currency,date:t.date,amount:t.amount,status:t.status,kind:t.kind,
          category:label(t.category),...(g.names?{merchant:label(t.merchant)}:{})}));
      return {...base,from,to,...await page(data,name,args,today)};
    }
    case "get_receipts":{
      const {from,to}=period(today,args,90);
      const data=d.receipts.filter(r=>!r.archived&&!r.problem&&validDay(r.date)&&r.date>=from&&r.date<=to&&r.links.length>0&&
        r.allocated>0&&r.allocated===Math.abs(r.amount)&&new Set(r.links.map(l=>l.transaction)).size===r.links.length&&
        sum(r.links.map(l=>l.amount))===r.allocated&&r.links.every(l=>{
          const t=byId.get(l.transaction);
          return l.valid&&t&&t.currency===r.currency&&booked(t,today)&&l.amount>0&&l.amount<=Math.abs(t.amount)&&
            (r.amount>0?t.kind==="purchase":t.kind==="refund");
        })).map(r=>({date:r.date,currency:r.currency,amount:r.amount,
          ...(g.names?{seller:label(r.seller)}:{}),transactions:r.links.map(l=>l.transaction).sort()}))
        .sort((a,b)=>b.date.localeCompare(a.date)||a.transactions[0].localeCompare(b.transactions[0]));
      return {...base,from,to,...await page(data,name,args,today)};
    }
    case "get_recurring_expenses":return {...base,items:d.series.filter(s=>byAccount.has(s.account)&&s.frequency!=="once"&&
      (!s.end||s.end>=today)&&s.amount<0&&(!["repayment"].includes(s.kind)||g.debts))
      .map(s=>({account:s.account,currency:owner(s.account).currency,amount:s.amount,kind:s.kind,frequency:s.frequency,
        anchor:s.next,end:s.end??null,...nameFor(s.name)}))};
    case "get_subscriptions":return {...base,items:d.subscriptions.filter(s=>byAccount.has(s.account)).map(s=>({
      account:s.account,currency:owner(s.account).currency,frequency:s.frequency,status:s.status,planned:s.planned??null,
      next_90d:s.next_90d??null,last_seen:s.last_seen??null,last_charge:s.last_charge??null,change:s.change??null,
      observations:s.observations??null,...nameFor(s.name)}))};
    case "get_cashflow":
    case "compare_periods":{
      const comparison=name==="compare_periods";
      const {from,to,span}=period(today,args,comparison?30:90);
      const previousTo=String(args.previous_to??shift(from,-1)),previousFrom=shift(previousTo,-span);
      valid(!comparison||validDay(previousFrom)&&previousTo<from);
      return {...base,coverage:"observed_only",currencies:currencies.map(currency=>{
        const entries=rows.filter(t=>t.currency===currency),current=cashflow(entries,from,to,today);
        const flags=[...new Set(accounts.filter(a=>a.currency===currency).flatMap(a=>a.flags))];
        if(comparison){
          const previous=cashflow(entries,previousFrom,previousTo,today);
          return {currency,current,previous,flags,change:{spending:add(current.spending,-previous.spending),
            income:add(current.income,-previous.income),net:add(current.net,-previous.net)}};
        }
        const months=[];
        for(let day=from;day<=to;){
          const next=new Date(Date.UTC(+day.slice(0,4),+day.slice(5,7),1)).toISOString().slice(0,10);
          months.push(cashflow(entries,day,next>to?to:shift(next,-1),today));day=next;
        }
        return {currency,current,months,flags};
      })};
    }
    case "simulate_cashflow":{
      const delta=Number(args.adjustment??0),through=shift(today,Number(args.days??30));
      valid(!delta||args.currency!==undefined);
      return {...base,through,scenario_only:true,currencies:currencies.map(currency=>{
        const cash=accounts.filter(a=>a.currency===currency&&direct(a)),ids=new Set(cash.map(a=>a.account));
        const movements=d.events.filter(e=>ids.has(e.account)&&e.direct_cash_flow&&e.date>=today&&
          e.date<=through&&e.status!=="matched");
        const blocked=!cash.length||cash.some(a=>!usable(a)||!hasCoverage(a,today)||quality(a).review||quality(a).pending)||
          movements.some(e=>e.status!=="planned"||!validDay(e.date)||e.date<=today||
            (!g.debts&&e.kind==="repayment")||!Number.isSafeInteger(e.amount)||e.amount===0||
            !["income","expense","subscription","repayment"].includes(e.kind)||(e.kind==="income")!==(e.amount>0)||
            // A nearby matching charge could already be part of the opening balance.
            rows.some(t=>t.account===e.account&&booked(t,today)&&t.amount===e.amount&&t.date>=shift(e.date,-2)));
        if(blocked)return {currency,opening:null,closing:null,low:null,reason:"incomplete_or_restricted"};
        const opening=sum(cash.map(a=>a.amount!));
        let closing=add(opening,delta),low=closing,low_on=today;
        for(const item of movements.sort((a,b)=>a.date.localeCompare(b.date)||a.amount-b.amount)){
          closing=add(closing,item.amount);if(closing<low){low=closing;low_on=item.date}
        }
        return {currency,opening,adjustment:delta,closing,low,low_on,events:movements.length};
      })};
    }
    default:throw Error("agent_input");
  }
}
