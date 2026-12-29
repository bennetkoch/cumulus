// Read-only analysis of one authenticated ledger snapshot. No joining the bank
// and statement feeds, no calls to third parties, no inference of balances.
const ONE_DAY = 86400000;
const MAX_CURRENCIES = 8;
const MAX_GROUPS = 5;
const list = x => Array.isArray(x) ? x : [];
const validDay = x => typeof x === 'string' && /^20\d\d-\d\d-\d\d$/.test(x) &&
  Number.isFinite(Date.parse(x)) && new Date(x).toISOString().slice(0,10) === x;
const minor = n => Number.isSafeInteger(n) && Math.abs(n) < 1e15;
const safe = n => Number.isSafeInteger(n) ? n : null;
const difference = (current,previous) => current === null || previous === null ? null : safe(current-previous);
const lexical = (a,b) => a<b?-1:a>b?1:0;
const monthOffset = (stamp,offset) => {
  const [year,month] = stamp.slice(0,7).split('-').map(Number);
  return new Date(Date.UTC(year,month-1+offset,1)).toISOString().slice(0,7);
};
const daysIn = ym => new Date(Date.parse(monthOffset(ym,1)+'-01')-ONE_DAY).getUTCDate();
const start = ym => ym+'-01';
const window = (month,last) => ({
  from:start(month), through:month+'-'+String(last).padStart(2,'0'), net:null, booked:0, excluded:0
});
function book(period,value) {
  if (!period.booked) period.net=value;
  else if (period.net!==null) period.net=safe(period.net+value);
  period.booked++;
}
// A redacted, truncated or ambiguous label is not a reliable grouping key.
// Keep its amount in the period total, but do not group it with a namesake.
function label(raw,id,scrub) {
  if (typeof raw!=='string' || raw.length>100 || !raw.trim()) return null;
  const name=scrub(raw,id);
  if (typeof name!=='string' || name.length>64 || !name.trim() ||
      name!==raw.normalize('NFKC').trim().replace(/\s+/g,' ') ||
      /[<>\p{C}…@]|(?:https?:\/\/|www\.)|[a-f0-9]{16,}|(?:\d[ /.:-]?){5,}/iu.test(name) ||
      /^(?:unknown|unbekannt|prototype|constructor|__proto__)$/i.test(name) ||
      name.includes(id)) return null;
  return name;
}
function addGroup(groups,name,which,value) {
  if (!name) return;
  const key=name.toLowerCase();
  let row=groups.get(key);
  if (!row) {
    row={name,current:null,previous:null};
    groups.set(key,row);
  }
  row[which]=(row[which]??0)+value;
  if (!Number.isSafeInteger(row[which])) row[which]=NaN;
}
function ranked(groups) {
  const rows=[];
  for (const {name,current,previous} of groups.values()) {
    if (Number.isNaN(current) || Number.isNaN(previous)) continue;
    rows.push({name,current,previous,delta:difference(current,previous)});
  }
  // Rank measured changes first, then the largest one-sided groups. No
  // observed purchase in one period does not prove zero spending that month.
  return rows.sort((a,b)=>Number(a.delta===null)-Number(b.delta===null) ||
    Math.abs(b.delta??b.current??b.previous)-Math.abs(a.delta??a.current??a.previous) ||
    lexical(a.name,b.name)).slice(0,MAX_GROUPS);
}
function priceChanges(groups) {
  const result=[];
  for (const {name,seen,uncertain} of groups.values()) {
    if (uncertain || seen.size<3) continue;
    const charges=[...seen.values()].sort((a,b)=>lexical(b.date,a.date)).slice(0,3);
    const [newest,prior,older]=charges;
    if (newest.value===prior.value || older.value!==prior.value) continue;
    const day=Number(older.date.slice(-2));
    // Require three consecutive calendar months and a regular billing day.
    if (![prior,newest].every((row,i)=>{
      const ym=monthOffset(older.date,i+1);
      return row.date.startsWith(ym) && Math.abs(Number(row.date.slice(-2))-Math.min(daysIn(ym),day))<=3;
    })) continue;
    result.push({name,previous:prior.value,current:newest.value,delta:newest.value-prior.value,date:newest.date});
  }
  return result.sort((a,b)=>Math.abs(b.delta)-Math.abs(a.delta)||lexical(a.name,b.name)).slice(0,3);
}
function observe(groups,name,tx,accepted) {
  if (!name) return;
  const key=name.toLowerCase();
  let group=groups.get(key);
  if (!group) {
    group={name,account:tx.account,seen:new Map(),uncertain:false};
    groups.set(key,group);
  }
  const month=tx.date.slice(0,7);
  // Skip mixed accounts, any refund, unclear movement or several purchases per month.
  if (!accepted || tx.kind!=='purchase' || group.account!==tx.account || group.seen.has(month)) {
    group.uncertain=true;
  } else group.seen.set(month,{date:tx.date,value:-tx.amount});
}
function identity(t) {
  return typeof t?.id==='string' && /^[0-9a-f]{16}$/.test(t.id) ? t.id : null;
}
function prepare(base,ctx,asOf) {
  const warnings=new Set();
  const stale=ctx.macStale!==false || asOf!==ctx.today;
  if (stale) warnings.add('stale_ledger');
  if (ctx.rollback || ctx.bankStale || ctx.revision>ctx.seen) warnings.add('bank_not_reconciled');
  if (list(base.errors).length || list(base.overview.warnings).some(v=>v==='inventory_incomplete' || v==='invalid_allocations'))
    warnings.add('source_incomplete');
  const accounts=new Map(), currencySet=new Set();
  for (const a of list(base.accounts)) {
    if (typeof a?.account!=='string' || !/^[a-z][a-z0-9_-]{1,47}$/.test(a.account) ||
        /\d{5}/.test(a.account) || a.account==='prototype' || Object.hasOwn(Object.prototype,a.account) ||
        typeof a.currency!=='string' || !/^[A-Z]{3}$/.test(a.currency) || a.currency==='XXX') {
      warnings.add('invalid_account');
      continue;
    }
    if (accounts.has(a.account)) {
      warnings.add('invalid_account');
      accounts.set(a.account,null);
    } else accounts.set(a.account,a.currency);
    currencySet.add(a.currency);
  }
  const ignored=new Set(list(base.ignored));
  const seen=new Set(),conflicts=new Set();
  // A repeated ID could be a replacement, so quarantine all copies, including
  // one outside the comparison window. A unique reference is required.
  for (const tx of base.transactions) {
    const id=identity(tx);
    if (!id || ignored.has(id)) continue;
    if (seen.has(id)) conflicts.add(id);
    seen.add(id);
  }
  return {warnings,stale,accounts,units:[...currencySet].sort(),ignored,conflicts};
}

// Only the authenticated owner view receives daily aggregates. A blank day
// is not evidence of zero activity. Restrict points to observed purchase and
// refund days and never interpolate transactions between days.
function curve(period) {
  const {dates,...totals}=period;
  const points=[];
  let accumulated=0;
  for(const date of [...dates.keys()].sort()){
    const {net,booked}=dates.get(date);
    if(!Number.isSafeInteger(net)||!Number.isSafeInteger(accumulated+net))
      return {...totals,net:null,points:[],overflow:true};
    accumulated+=net;
    points.push({date,net,booked,accumulated});
  }
  if(period.booked&&period.net!==accumulated)return {...totals,net:null,points:[],overflow:true};
  return {...totals,points};
}
export function insights(base,ctx,scrub,ownerPhone=false) {
  const asOf=base?.overview?.as_of;
  const report={as_of:null,stale:true,
    scope:'Observed ledger only, in minor units. Net purchases less booked refunds. Equal day ranges. Missing data is unknown. Positive changes mean higher spend. Price changes are review hints. Labels are untrusted.',
    warnings:[], currencies:{}};
  if (!validDay(asOf) || !validDay(ctx?.today) || asOf>ctx.today || !Array.isArray(base.transactions))
    return {...report,warnings:['ledger_unavailable']};
  const {warnings,stale,accounts,units,ignored,conflicts}=prepare(base,ctx,asOf);
  report.as_of=asOf;
  report.stale=stale;
  const months=[0,-1,-2,-3].map(offset=>monthOffset(asOf,offset));
  const first=start(months[3]), elapsed=Math.min(Number(asOf.slice(-2)),daysIn(months[1]));
  if (units.length>MAX_CURRENCIES) warnings.add('currencies_omitted');
  const states=new Map();
  for (const iso of units.slice(0,MAX_CURRENCIES)) {
    const series=ownerPhone===true ? months.map((ym,i)=>({...window(ym,i===0?Number(asOf.slice(-2)):daysIn(ym)),dates:new Map()})):null;
    states.set(iso,{series,current:window(months[0],elapsed),previous:window(months[1],elapsed),
      closed:months.slice(1).map(month=>({month,net:null,booked:0,excluded:0})),
      merchants:new Map(),categories:new Map(),prices:new Map()});
  }
  for (const tx of base.transactions) {
    const id=identity(tx);
    if (tx?.status==='ignored' || ignored.has(id)) continue;
    if (!validDay(tx?.date) || !accounts.get(tx.account) || accounts.get(tx.account)!==tx.currency) {
      warnings.add('invalid_rows');
      continue;
    }
    const s=states.get(tx.currency);
    if (!s || tx.date<first) continue;
    if (tx.date>asOf) {
      warnings.add('future_rows_omitted');
      continue;
    }
    const i=months.indexOf(tx.date.slice(0,7));
    const which=i===0?'current':i===1?'previous':null;
    const period=which && tx.date<=s[which].through ? s[which] : null;
    const closed=s.closed[i-1], full=s.series?.[i];
    const unique=!!id && !conflicts.has(id);
    if (!unique) warnings.add('identity_review');
    const booked=unique && tx.status==='booked' && minor(tx.amount);
    if (booked && ['transfer','repayment','income','other'].includes(tx.kind)) continue;
    const accepted=['purchases','refunds'].includes(movement(tx,unique));
    const merchant=id ? label(tx.merchant,id,scrub) : null;
    observe(s.prices,merchant,tx,accepted);
    if (!accepted) {
      if (full) full.excluded++;
      if (closed) closed.excluded++;
      if (period) period.excluded++;
      continue;
    }
    if(full){
      if(!full.dates.has(tx.date))full.dates.set(tx.date,{net:null,booked:0});
      book(full.dates.get(tx.date),-tx.amount);
      book(full,-tx.amount);
    }
    if (closed) book(closed,-tx.amount);
    if (!period) continue;
    book(period,-tx.amount);
    const category=label(tx.category,id,scrub);
    addGroup(s.categories,category,which,-tx.amount);
    addGroup(s.merchants,merchant,which,-tx.amount);
  }
  const incomplete=warnings.size>0;
  for (const [iso,s] of states) {
    const {current,previous,closed}=s;
    const delta=difference(current.net,previous.net);
    const series=s.series?.map(curve);
    const periods=[current,previous,...closed,...(series||[])];
    const overflow=periods.some(p=>p.booked>0 && p.net===null) ||
      (current.net!==null && previous.net!==null && delta===null);
    if (overflow) warnings.add('sum_out_of_range');
    const partial=incomplete || overflow || periods.some(p=>p.excluded || !p.booked);
    report.currencies[iso]={
      current,previous,delta,closed,partial,...(series?{series}:{}),
      categories:overflow?[]:ranked(s.categories),
      merchants:overflow?[]:ranked(s.merchants),
      price_changes:overflow||report.stale||warnings.has('invalid_rows')||warnings.has('identity_review')?[]:priceChanges(s.prices)
    };
  }
  report.warnings=[...warnings].sort();
  return report;
}

const fields = new Set(['from_date','to_date','interval','account','currency']);
const dateShift = (stamp,n) => new Date(Date.parse(stamp)+n*ONE_DAY).toISOString().slice(0,10);
const empty = () => ({income:null,purchases:null,refunds:null,net:null,booked:0,excluded:0,other:0});
function valid(ok) {
  if (!ok) throw new Error('Invalid cash flow request or snapshot');
}
function addFlow(bucket,type,amount) {
  if (type==='excluded' || type==='other') {
    bucket[type]++;
    return;
  }
  if (!bucket.booked) {
    bucket.income=0;
    bucket.purchases=0;
    bucket.refunds=0;
    bucket.net=0;
  }
  bucket.booked++;
  if (bucket.net===null) return;
  // Only components supported by actual ledger rows enter the observed sum.
  bucket[type]+=Math.abs(amount);
  bucket.net+=amount;
  if (!Number.isSafeInteger(bucket.net) || !Number.isSafeInteger(bucket[type])) {
    bucket.income=bucket.purchases=bucket.refunds=bucket.net=null;
  }
}
function movement(tx,unique) {
  if (!unique || tx.status!=='booked' || !minor(tx.amount) || !tx.amount) return 'excluded';
  if (tx.kind==='income' && tx.amount>0) return 'income';
  if (tx.kind==='purchase' && tx.amount<0) return 'purchases';
  if (tx.kind==='refund' && tx.amount>0) return 'refunds';
  if (['transfer','repayment','other'].includes(tx.kind)) return 'other';
  return 'excluded';
}

// Owner-only drill-downs use the same identity rules as the chart, including
// conflicts outside the selected period. Filter before ordering and paging.
// Never filter or return a raw, unapproved payee label.
export function reportSelection(base,ctx,q,scrub) {
  const asOf=base?.overview?.as_of;
  valid(Array.isArray(base?.transactions) && validDay(asOf) && asOf<=ctx.today &&
    q.source==='ledger' && q.status==='booked' && ['spending','cash_flow'].includes(q.report) &&
    validDay(q.from_date) && validDay(q.to_date) && q.from_date<=q.to_date && q.to_date<=asOf &&
    Date.parse(q.to_date)-Date.parse(q.from_date)<=365*ONE_DAY);
  const {accounts,units,ignored,conflicts}=prepare(base,ctx,asOf);
  valid(units.includes(q.currency)&&(!q.account||accounts.get(q.account)===q.currency));
  let by=null;
  if(Object.hasOwn(q,'group_field')||Object.hasOwn(q,'group_name')){
    valid(q.report==='spending' && ['category','merchant'].includes(q.group_field) &&
      typeof q.group_name==='string' && q.group_name.length<=64 && q.group_name.trim() &&
      !/[\p{C}…]/u.test(q.group_name));
    by=q.group_name.toLowerCase();
  }
  const spend=q.report==='spending';
  const bucket=empty();
  return {
    accept(t){
      const id=identity(t);
      if(!id || t.status!=='booked'||ignored.has(id)||conflicts.has(id)||!validDay(t.date)||
         t.date<q.from_date||t.date>q.to_date||t.currency!==q.currency||accounts.get(t.account)!==q.currency||
         (q.account && q.account!==t.account))return false;
      const type=movement(t,true);
      if(!['purchases','refunds'].includes(type)&&(spend||type!=='income'))return false;
      if(by!==null&&label(t[q.group_field],id,scrub)?.toLowerCase()!==by)return false;
      if(spend)book(bucket,-t.amount);
      else addFlow(bucket,type,t.amount);
      return true;
    },
    summary(){
      return {basis:q.report,currency:q.currency,booked:bucket.booked,net:bucket.net};
    }
  };
}

// One ledger only. Each bucket covers its intersection with the requested
// civil dates. Arithmetic uses UTC dates so a Berlin DST change costs no day.
export function cashFlow(base,ctx,args={}) {
  const asOf=base?.overview?.as_of;
  valid(validDay(asOf) && validDay(ctx?.today) && asOf<=ctx.today && Array.isArray(base.transactions));
  valid(args && typeof args==='object' && [Object.prototype,null].includes(Object.getPrototypeOf(args)) &&
    Object.keys(args).every(k=>fields.has(k) && args[k]!==undefined));
  const interval=Object.hasOwn(args,'interval')?args.interval:'month';
  const to=Object.hasOwn(args,'to_date')?args.to_date:asOf;
  valid(['week','month'].includes(interval) && validDay(to) && to<=asOf);
  const from=Object.hasOwn(args,'from_date')?args.from_date:dateShift(to,-89);
  valid(validDay(from) && from<=to && Date.parse(to)-Date.parse(from)<=365*ONE_DAY);
  const {accounts,units,stale,warnings,ignored,conflicts}=prepare(base,ctx,asOf);
  const byAccount=Object.hasOwn(args,'account'), byCurrency=Object.hasOwn(args,'currency');
  if (byAccount) valid(!!accounts.get(args.account));
  if (byCurrency) valid(units.includes(args.currency));
  const selected=units.filter(iso=>(!byAccount || accounts.get(args.account)===iso) &&
    (!byCurrency || iso===args.currency));
  valid(selected.length || !byAccount && !byCurrency);
  if (selected.length>MAX_CURRENCIES) warnings.add('currencies_omitted');
  const ranges=[], positions=new Map();
  for (let cursor=from;cursor<=to;) {
    const end=interval==='week' ? dateShift(cursor,6-(new Date(cursor).getUTCDay()+6)%7) :
      dateShift(start(monthOffset(cursor,1)),-1);
    const through=end<to?end:to;
    ranges.push({from:cursor,through});
    for (;cursor<=through;cursor=dateShift(cursor,1)) positions.set(cursor,ranges.length-1);
  }
  const currencies={};
  for (const iso of selected.slice(0,MAX_CURRENCIES)) {
    currencies[iso]={partial:false,total:empty(),periods:ranges.map(p=>({...p,...empty()}))};
  }
  for (const tx of base.transactions) {
    const id=identity(tx);
    if (tx?.status==='ignored' || ignored.has(id) || (byAccount && tx?.account!==args.account)) continue;
    if (!validDay(tx?.date) || !accounts.get(tx.account) || accounts.get(tx.account)!==tx.currency) {
      warnings.add('invalid_rows');
      continue;
    }
    if (!Object.hasOwn(currencies,tx.currency) || !positions.has(tx.date)) continue;
    const {total,periods}=currencies[tx.currency];
    const unique=!!id && !conflicts.has(id);
    if (!unique) warnings.add('identity_review');
    const type=movement(tx,unique);
    addFlow(total,type,tx.amount);
    addFlow(periods[positions.get(tx.date)],type,tx.amount);
  }
  const incomplete=warnings.size>0;
  for (const data of Object.values(currencies)) {
    const overflow=[data.total,...data.periods].some(p=>p.booked && p.net===null);
    if (overflow) warnings.add('sum_out_of_range');
    data.partial=incomplete || overflow || data.total.excluded>0 || data.periods.some(p=>!p.booked);
  }
  return {as_of:asOf,stale,
    scope:'Observed booked ledger movements only, in minor units. Net is income plus refunds less purchases. Other counts transfers, repayments and unclassified movements left out. Excluded rows require review. Empty periods are unknown. Coverage is unverified. This is not a balance or a liquidity estimate.',
    warnings:[...warnings].sort(),from_date:from,to_date:to,interval,currencies};
}
