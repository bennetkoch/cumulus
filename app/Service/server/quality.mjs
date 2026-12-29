// A read-only consistency report for the authenticated projection. Never copy
// rows, labels, references, amounts, raw provider errors or arbitrary flags.
const DAY = 86400000;
const list = a => Array.isArray(a) ? a : [];
const day = s => typeof s === 'string' && /^20\d\d-\d\d-\d\d$/.test(s) &&
  Number.isFinite(Date.parse(s)) && new Date(s).toISOString().slice(0,10) === s ? s : null;
const shift = (s,n) => new Date(Date.parse(s)+n*DAY).toISOString().slice(0,10);
const safeAlias = s => typeof s === 'string' && /^[a-z][a-z0-9_-]{1,47}$/.test(s) &&
  !/\d{5}/.test(s) && s !== 'prototype' && !Object.hasOwn(Object.prototype,s);
const stable = s => typeof s === 'string' && s.length<=512 && s.trim()===s &&
  !/^(?:|na|none|null|notprovided|unbekannt)$/i.test(s.replace(/[^a-z0-9]/gi,''));
const levels = ['error','warning','info'];
const status = ['booked','pending','review'];
const issueNames = new Map([
  ['partial_page','partial_page'],['excluded_currency','currency'],['direction','direction'],
  ['missing_reference','bank_reference'],['duplicate_reference','bank_duplicate'],
  ['unknown_status','bank_status'],['outside_window','bank_date'],
  ['future_range','bank_date'],['missing_booking_date','bank_date'],['review','source_review'],
  ['missing_previous','bank_row_missing'],['possible_replacement','source_review']
]);
function windowInfo(raw,today,fresh,flag){
  if(!raw){
    if(fresh) flag('info','no_window');
    return null;
  }
  const {from,through,pages,flags,complete}=raw;
  if(!day(from)||!day(through)||from>through||through>today||!Number.isSafeInteger(pages)||
    pages<1||pages>50||!Array.isArray(flags)){
    flag('error','bad_window');
    return null;
  }
  const known = new Set(flags.map(f=>issueNames.get(f)).filter(Boolean));
  for(const name of known) flag(name==='source_review'?'warning':'error',name);
  if(!known.size && (complete!==true||flags.length)) flag('error','bad_window');
  if(fresh && through<shift(today,-1))flag('warning','old_window');
  return {from,through,pages,complete:complete===true&&!flags.length};
}

// Only compare a recent, repeated, tightly clustered purchase pattern within
// one account and currency. Ignore any group with a refund, hold or open item.
function outliers(rows,today,blocked,flag){
  const start=shift(today,-180), recent=shift(today,-30), groups=new Map();
  for(const t of rows){
    if(!day(t.date)||t.date<start||t.date>today||typeof t.merchant!=='string'||t.merchant.length>72)continue;
    const key=t.merchant.normalize('NFKC').toLowerCase().trim();
    if(key.length<4||!/[\p{L}]/u.test(key)||/[<>@…\p{C}]|\d{5}|^(?:unknown|unbekannt|paypal|revolut|kartenzahlung|lastschrift)$/u.test(key))continue;
    const group=groups.get(key)||[];
    if(groups.get(key)===null)continue;
    if(t.kind!=='purchase'||t.status!=='booked'||!Number.isSafeInteger(t.amount)||t.amount>=0||
      !stable(t.id)||blocked.has(t.id)||list(t.reasons).length){
      groups.set(key,null);continue;
    }
    group.push(t);groups.set(key,group);
  }
  for(const group of groups.values()){
    if(!group||group.length<7)continue;
    const last=group.slice().sort((a,b)=>b.date.localeCompare(a.date)).slice(0,7);
    if(last[0].date<recent||new Set(last.map(t=>t.date)).size<7)continue;
    const prior=last.slice(1).map(t=>-t.amount), high=Math.max(...prior);
    if(high<=Math.min(...prior)*1.2 && -last[0].amount>=high*4)flag('warning','outlier',last[0].date);
  }
}

// Compare eligible bank records to ledger observations, once per line.
// Identical signed amounts on the same day can be distinct purchases.
// A counted match is weaker than a verified provider identity.
function compare(src,ctx,row,rows,conflicts,flag){
  const w=row.window;
  if(!w||!w.complete||!src.currency||src.currency==='XXX'||!Array.isArray(src.transactions))return;
  const mapped=ctx.bankIds instanceof Map;
  if(!mapped&&ctx.ignored?.size)return;
  const eligible=t=>t&&day(t.date)&&t.date>=w.from&&t.date<=w.through&&Number.isSafeInteger(t.amount);
  const key=(t,id)=>JSON.stringify([mapped?id:null,t.date,t.amount]);
  const bucket=new Map(),seen=new Set(),duplicates=new Set();
  for(const t of rows){
    if(!eligible(t)||t.currency!==src.currency||!stable(t.id)||conflicts.has(t.id)||
      list(t.reasons).some(r=>['no_stable_id','id_conflict','provider_status_changed'].includes(r)||
        (!ctx.resolved?.has(t.id)&&['possible_duplicate','overlap'].includes(r)))||
      !['booked','review'].includes(t.status))continue;
    const k=key(t,t.id),n=bucket.get(k)||{booked:0,review:0};
    n[t.status]++;bucket.set(k,n);
  }
  for(const t of src.transactions){
    if(!t||!stable(t.id))continue;
    if(seen.has(t.id))duplicates.add(t.id);
    seen.add(t.id);
  }
  const counts={by_reference:mapped,checked:0,booked:0,review:0,unmatched:0};
  for(const t of src.transactions){
    if(!eligible(t)||!stable(t.id)||duplicates.has(t.id)||t.status!=='booked'||t.bank_status!=='BOOK')continue;
    const id=mapped?ctx.bankIds.get(t):null;
    if(mapped&&(!id||ctx.ignored?.has(id)))continue;
    counts.checked++;
    const n=bucket.get(key(t,id));
    if(n?.booked){n.booked--;counts.booked++}
    else if(n?.review){n.review--;counts.review++}
    else {counts.unmatched++;flag('warning','ledger_gap',t.date)}
  }
  row.comparison=counts;
}

function inspectBank(a,src,ctx,row,flag){
  if(!a.active)flag('error','inactive');
  else if(Date.parse(a.expires)<=ctx.now+14*DAY)flag('warning','renew');
  if(a.issue==='Mögliche Dublette')flag('error','duplicate_account');
  else if(a.active&&!a.transactions_fresh&&!ctx.bankStale)flag('error',
    src.failure==='enable_http_429'?'rate_limit':
    ['enable_pagination','enable_history_limit'].includes(src.failure)?'partial_page':
    ['enable_consent','enable_http_401','enable_http_403'].includes(src.failure)?'access_denied':'no_read');
  const direction=a.direction_rows_excluded||a.issue==='Buchungsrichtung prüfen'||src.ambiguousDirection;
  if(direction){
    const h=src.history;
    if(a.transactions_fresh&&day(h?.from)&&day(h?.through)&&h.from<=h.through&&h.through<=ctx.today&&
      list(h.flags).includes('direction')&&Number.isSafeInteger(src.directionCount)&&src.directionCount>0&&src.directionCount<=25000)
      flag('error','direction',h.from,{through:h.through,count:src.directionCount});
    else flag('error',src.directionCount===0&&a.transactions_fresh?'prior_direction':'direction');
  }
  if(a.currency_rows_excluded||a.issue==='Weitere Währungen prüfen')flag('error','currency');
  if(src.balanceRegressed===true)flag('warning','balance_regressed');
  const interval=src.closingMismatch;
  if(day(interval?.from)&&day(interval?.through)&&interval.from<interval.through&&interval.through<ctx.today)
    flag('error','close_difference',interval.from,{through:interval.through,count:1});
  const gap=src.missingBooked;
  if(gap&&day(gap.from)&&day(gap.through)&&gap.from<=gap.through&&gap.through<=ctx.today&&
     Number.isSafeInteger(gap.count)&&gap.count>0&&gap.count<=100000){
    flag('error','bank_row_missing',gap.from,gap);
  }else if(a.issue==='Historie prüfen')flag('error','history_gap');
  const baseline=a.baseline;
  if(baseline?.reason==='balance_mismatch')flag('error','balance_mismatch');
  else if(baseline?.reason==='late_posting')flag('error','late_posting');
  else if(baseline?.review_by<=ctx.today)flag('warning','reference_due');
  else if(baseline?.kind==='booked'&&baseline.reason&&baseline.reason!=='awaiting_closed_day')flag('warning','replay_blocked');
  if(!a.balance_fresh&&a.transactions_fresh)flag('info',
    a.balance_info?.status==='forbidden'?'balance_denied':a.balance_info?.status==='available_only'?'available_only':'book_balance_missing');
  if(ctx.rollback)return;
  row.window=windowInfo(src.history,ctx.today,a.transactions_fresh,flag);
  if((gap||direction||src.failure||src.excluded||a.currency_rows_excluded||a.issue==='Mögliche Dublette')&&row.window)
    row.window.complete=false;
  if(!a.transactions_fresh||ctx.bankStale)return;
  const refs=new Map();
  for(const t of list(src.transactions)){
    if(!t||t.status==='pending')continue;
    if(!stable(t.id))flag('error','bank_reference',day(t.date));
    else {
      const first=refs.get(t.id);
      if(first)flag('error',first.date===t.date&&first.amount===t.amount&&first.bank_status===t.bank_status?
        'bank_duplicate':'bank_conflict',day(t.date));
      else refs.set(t.id,t);
    }
    if(!day(t.date)||t.date>ctx.today)flag('error','bank_date');
  }
}

// This is a lead for review, never a merge. A provider can use a different
// reference and a different label when it books a card hold. Require a real
// posted counterpart within the confirmed window, even if its *category*
// is still under review. Refuse many-to-one matches and short-circuit ties.
function pendingLeads(src,rows,ctx,w,ignored,conflicts,flag){
  if(!(ctx.bankIds instanceof Map)||!w?.complete||!src||src.failure||src.ambiguousDirection||
     src.missingBooked||src.excluded||ctx.rollback||ctx.bankStale)return;
  const posted=new Map(),holds=new Map(),ledger=new Map(rows.map(t=>[t.id,t]));
  const add=(map,date,amount)=>{const k=date+'/'+amount;map.set(k,(map.get(k)||0)+1)};
  for(const t of rows){
    if(t.status!=='pending'||!day(t.date)||t.date<w.from||t.date>w.through||
      !Number.isSafeInteger(t.amount)||!t.amount||t.currency!==src.currency)continue;
    add(holds,t.date,t.amount);
  }
  if(!holds.size)return;
  for(const t of list(src.transactions)){
    if(!t||t.bank_status!=='BOOK'||t.status!=='booked'||!stable(t.id)||!day(t.date)||
      t.date<w.from||t.date>w.through||!t.amount||!Number.isSafeInteger(t.amount))continue;
    const id=ctx.bankIds.get(t),row=ledger.get(id);
    if(!id||!row||ignored.has(id)||conflicts.has(id)||!['booked','review'].includes(row.status)||
      row.currency!==src.currency||row.date!==t.date||row.amount!==t.amount||
      list(row.reasons).some(r=>['no_stable_id','possible_duplicate','overlap','id_conflict','provider_status_changed'].includes(r)))continue;
    add(posted,t.date,t.amount);
  }
  let first=w.through,last=w.from,count=0;
  for(const [key,n] of holds){
    if(n!==1)continue;
    const [date,amount]=key.split('/');
    let hits=0,match='';
    for(let d=0;d<=7;d++){
      const after=shift(date,d),k=after+'/'+amount;
      if(posted.has(k)){hits+=posted.get(k);match=after}
    }
    if(hits!==1)continue;
    let candidates=0;
    for(let d=0;d<=7;d++)candidates+=holds.get(shift(match,-d)+'/'+amount)||0;
    if(candidates!==1)continue;
    if(date<first)first=date;
    if(match>last)last=match;
    count++;
  }
  if(count)flag('info','possible_settlement',first,{through:last,count});
}

// An old overlap does not disappear on a matching amount. Only an authenticated
// archived counterpart AND the unchanged current bank observation allow us to
// report it as already accounted for. Keep the original reasons in the ledger.
function verifiedCopies(base,ctx,account,rows,source,ignored){
  const done=new Set(), proofs=base?.resolved_copies;
  if(account!=='paypal'||!ctx.office||ctx.rollback||ctx.bankStale||!proofs||
    !(ctx.bankIds instanceof Map)||source?.currency!=='EUR'||source.failure||source.excluded||source.ambiguousDirection||source.missingBooked||
    (source.history&&(source.history.complete!==true||list(source.history.flags).length)))return done;
  const seen=new Map(),refs=new Map(),amounts=new Map();
  const key=t=>t.date+'|'+t.amount;
  for(const t of rows)seen.set(key(t),(seen.get(key(t))||0)+1);
  for(const t of list(source.transactions)){
    if(!t)continue;
    amounts.set(key(t),(amounts.get(key(t))||0)+1);
    const id=ctx.bankIds.get(t);
    if(id)refs.set(id,refs.has(id)?null:t);
  }
  const archived=new Set(),reused=new Set();
  for(const id of Object.values(proofs)){if(archived.has(id))reused.add(id);archived.add(id)}
  for(const row of rows){
    const id=Object.hasOwn(proofs,row.id)&&proofs[row.id], observed=refs.get(row.id);
    if(!id||id===row.id||!ignored.has(id)||reused.has(id)||!observed||observed.bank_status!=='BOOK'||
       !stable(observed.id)||!['booked','review'].includes(observed.status)||!day(observed.date)||
       !Number.isSafeInteger(observed.amount)||!observed.amount||observed.date>ctx.today||
       (observed.currency&&observed.currency!=='EUR')||
       list(row.reasons).some(r=>['no_stable_id','id_conflict','provider_status_changed'].includes(r))||
       row.status!=='booked'||observed.date!==row.date||observed.amount!==row.amount||
       row.currency!=='EUR'||seen.get(key(row))!==1||amounts.get(key(row))!==1)continue;
    done.add(row.id);
  }
  return done;
}
export function quality(base,feed,accounts,ctx){
  const today=day(ctx.today), start=shift(today,-365), oldPending=shift(today,-14), yesterday=shift(today,-1);
  const issues=[], result=[], known=new Map(), ledger=new Map(), ids=new Set(), conflicts=new Set();
  const totals={errors:0,warnings:0,info:0,booked:0,pending:0,review:0,windows:0,bank_accounts:0};
  function reporter(account){
    const items=new Map();
    return (level,code,date,period)=>{
      let item=items.get(code);
      if(!item){
        item={account,level,code};
        items.set(code,item);issues.push(item);
      }
      if(period){
        item.from=date;item.through=period.through;item.count=period.count;
      }else if(day(date)){
        item.count=(item.count||0)+1;
        if(!item.from||item.from>date)item.from=date;
        if(!item.through||item.through<date)item.through=date;
      }
    };
  }
  const global=reporter(null);
  if(ctx.rollback||ctx.bankStale)global('error','stale_bank');
  if(ctx.office&&day(feed?.book?.version?.day)&&feed.book.version.day<today)global('info','ledger_day_pending');
  if(!list(accounts).length)global('warning','no_bank');
  if(feed?.mail===true&&feed.mailIssue)global('warning','mail_issue');
  if(feed?.paypal===true&&feed.paypalIssue)global('warning','paypal_issue');
  const bank=new Map(list(accounts).filter(a=>safeAlias(a?.account)).map(a=>[a.account,a]));
  const sources=new Map(list(feed?.accounts).map(a=>[a?.account,a]));
  for(const a of [...bank.values(),...list(base?.accounts)]){
    if(!safeAlias(a?.account))continue;
    if(known.has(a.account)&&known.get(a.account)!==a.currency)known.set(a.account,null);
    else known.set(a.account,a.currency);
  }
  const ignored=ctx.ignored||new Set(list(base?.ignored));
  for(const t of list(base?.transactions)){
    if(!t||ignored.has(t.id)||t.status==='ignored')continue;
    if(!known.has(t.account)){global('error','unknown_account');continue}
    if(stable(t.id)){
      if(ids.has(t.id))conflicts.add(t.id);
      ids.add(t.id);
    }
    if(!ledger.has(t.account))ledger.set(t.account,[]);
    ledger.get(t.account).push(t);
  }
  for(const [account,currency] of known){
    const a=bank.get(account),rows=ledger.get(account)||[],flag=reporter(account);
    if(!a){
      const entry=list(base?.accounts).find(x=>x?.account===account);
      if(entry?.kind==='card'&&(!Number.isSafeInteger(entry.balance)||!day(entry.as_of)))
        flag('warning','missing_card_balance');
    }
    const row={account,bank:!!a,window:null,booked:0,pending:0,review:0,first:null,last:null,days:[]};
    const resolved=a?.transactions_fresh?verifiedCopies(base,ctx,account,rows,sources.get(account),ignored):new Set();
    if(a){
      totals.bank_accounts++;
      inspectBank(a,sources.get(account)||{},ctx,row,flag);
      if(row.window?.complete&&row.window.through>=yesterday&&a.transactions_fresh&&!ctx.bankStale&&!ctx.rollback)totals.windows++;
    }
    const days=new Map();
    for(const t of rows){
      const date=day(t.date),i=status.indexOf(t.status);
      if(!date||date>today||i<0||!Number.isSafeInteger(t.amount)){
        if(t.status!=='pending'||!date||!Number.isSafeInteger(t.amount))flag('error','ledger_invalid');
        continue;
      }
      if(!currency||t.currency!==currency||currency==='XXX'){flag('error','ledger_currency',date);continue}
      if(!stable(t.id)||list(t.reasons).includes('no_stable_id'))flag('warning','ledger_reference',date);
      if(conflicts.has(t.id)||list(t.reasons).includes('id_conflict'))flag('error','ledger_conflict',date);
      else if(list(t.reasons).some(r=>r==='possible_duplicate'||r==='overlap')){
        if(resolved.has(t.id))flag('info','excluded_copy',date);
        else flag('warning','ledger_duplicate',date);
      }
      if(list(t.reasons).includes('provider_status_changed'))flag('warning','changed_status',date);
      if(t.status==='pending'&&date<=oldPending)flag('warning','old_pending',date);
      if(!row.first||date<row.first)row.first=date;
      if(!row.last||date>row.last)row.last=date;
      row[t.status]++;totals[t.status]++;
      if(date>=start){
        const counts=days.get(date)||[date,0,0,0];
        counts[i+1]++;days.set(date,counts);
      }
    }
    row.days=[...days.values()].sort((x,y)=>x[0].localeCompare(y[0]));
    if(currency&&currency!=='XXX'&&rows.every(t=>t.currency===currency))outliers(rows,today,conflicts,flag);
    if(row.window?.complete&&a.transactions_fresh&&!ctx.bankStale){
      if(currency&&currency===a.currency&&currency===sources.get(account)?.currency)
        pendingLeads(sources.get(account),rows,ctx,row.window,ignored,conflicts,flag);
      if(currency&&currency===a.currency&&currency===sources.get(account)?.currency)
        compare(sources.get(account),{bankIds:ctx.bankIds,ignored,resolved},row,rows,conflicts,flag);
      // A long quiet spell after frequent movement merits checking, never
      // an assertion that postings are missing. Ignore the open day.
      const cutoff=shift(today,-10),earlier=shift(cutoff,-28);
      const booked=row.days.filter(d=>d[1]&&d[0]<today);
      if(row.window.from<=cutoff&&row.window.through>=yesterday&&
        booked.filter(d=>d[0]>=earlier&&d[0]<cutoff).length>=20&&
        !row.days.some(d=>d[0]>=cutoff&&d[0]<today))flag('info','quiet_spell');
    }
    result.push(row);
  }
  issues.sort((x,y)=>levels.indexOf(x.level)-levels.indexOf(y.level));
  for(const i of issues)totals[i.level==='error'?'errors':i.level==='warning'?'warnings':'info']++;
  return {today,calendar_from:start,totals,issues,accounts:result,
    scope:'Observed ledger rows by day. A complete response covers pagination for the last requested window only. No guarantee of uninterrupted history.'};
}
