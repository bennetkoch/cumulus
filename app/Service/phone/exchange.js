'use strict';
// Kontur's offline extension boundary. A connector produces one inert document
// for one local alias. No URL, executable module, owner session, ID or secret.
(() => {
  const maxBytes=2*1024*1024, version='kontur.statement.v1';
  const units=new Set(('EUR USD GBP CHF AUD CAD NZD SEK NOK DKK PLN CZK HUF RON BGN '+
    'TRY INR HKD SGD BRL CNY MXN ZAR THB AED ILS SAR MYR PHP TWD').split(' '));
  const record=o=>!!o&&typeof o==='object'&&Object.getPrototypeOf(o)===Object.prototype;
  const exact=(o,names)=>record(o)&&Object.keys(o).length===names.length&&names.every(n=>Object.hasOwn(o,n));
  const check=(v,k='connector')=>{if(!v)throw Error(k)};
  const format=['schema','account','currency','rows'];
  const cols=['date','amount_minor','merchant','status'];
  const alias=s=>typeof s==='string'&&/^[a-z][a-z0-9_-]{1,47}$/.test(s)&&!/\d{5}/.test(s)&&
    s!=='prototype'&&!Object.hasOwn(Object.prototype,s);
  const validDate=s=>typeof s==='string'&&/^20\d\d-\d\d-\d\d$/.test(s)&&Number.isFinite(Date.parse(s))&&
    new Date(s).toISOString().slice(0,10)===s;
  function validate(input){
    check(exact(input,format)&&input.schema===version);
    check(alias(input.account),'account');check(units.has(input.currency),'currency');
    check(Array.isArray(input.rows)&&input.rows.length>0&&input.rows.length<=3000,'limit');
    for(const r of input.rows){
      check(exact(r,cols));
      check(validDate(r.date),'date');
      check(typeof r.amount_minor==='string'&&/^-?[1-9][0-9]{0,13}$/.test(r.amount_minor),'amount');
      check(['booked','pending','review'].includes(r.status));
      check(typeof r.merchant==='string'&&r.merchant.length<=90&&r.merchant.trim().length>0&&
       !/[\p{C}\p{Zl}\p{Zp}]/u.test(r.merchant)&&!/^(\s*[=+\-@])|[<>@]|(?:\d[ -]?){6,}|(?:https?:|www\.)|\b(?:pin|passwort|password|tan|secret|iban|token)\b/iu.test(r.merchant.normalize('NFKC')),'merchant');
    }
    return input;
  }
  function encode(input){
    const result=JSON.stringify(validate(input));
    check(new TextEncoder().encode(result).length<=maxBytes,'limit');
    return result;
  }
  // All leaves in this format are strings. Counting object keys in the original
  // bytes also rejects duplicate fields, including keys written as escapes.
  function decode(bytes){
    check(bytes instanceof Uint8Array&&bytes.length>0&&bytes.length<=maxBytes,'limit');
    const raw=new TextDecoder('utf-8',{fatal:true}).decode(bytes),data=validate(JSON.parse(raw));
    const keys=Array.from(raw.matchAll(/"(?:[^"\\]|\\.)*"(\s*:)?/gu),m=>!!m[1]).filter(Boolean).length;
    check(keys===format.length+data.rows.length*cols.length,'columns');
    return data;
  }
  // Pure declarative mapping. Never evaluate a user's expressions or URLs.
  function adapt(rows,map){
    const keys=['account','currency',...cols];
    check(exact(map,keys)&&new Set(Object.values(map)).size===keys.length&&
      Object.values(map).every(k=>typeof k==='string'&&k.length<=64&&k.trim()&&
        !['prototype','constructor','__proto__'].includes(k)),'columns');
    check(Array.isArray(rows)&&rows.length>0&&rows.length<=3000,'limit');
    const account=rows[0]?.[map.account],currency=rows[0]?.[map.currency];
    const items=rows.map(r=>{
      check(record(r)&&keys.every(k=>Object.hasOwn(r,map[k])),'columns');
      check(r[map.account]===account,'account');check(r[map.currency]===currency,'currency');
      const amount=r[map.amount_minor];
      check(typeof amount==='string'||Number.isSafeInteger(amount),'amount');
      return {date:r[map.date],merchant:r[map.merchant],status:r[map.status],amount_minor:String(amount)};
    });
    return validate({schema:version,account,currency,rows:items});
  }
  const safe=s=>{
    const value=s.replace(/[\p{C}\p{Zl}\p{Zp}]/gu,' ');
    return '"'+(/^\s*[=+\-@]/u.test(value.normalize('NFKC'))?"'":"")+value.replaceAll('"','""')+'"';
  };
  function journal(rows,date,file='csv',names=false){
    check(validDate(date)&&['csv','json'].includes(file)&&typeof names==='boolean'&&Array.isArray(rows)&&rows.length>0);
    const values=rows.map(t=>{
      check(alias(t.account)&&validDate(t.date)&&units.has(t.currency)&&Number.isSafeInteger(t.amount)&&
        [t.kind,t.category,t.status].every(v=>typeof v==='string')&&(!names||typeof t.merchant==='string'));
      return {date:t.date,account:t.account,currency:t.currency,amount_minor:t.amount,status:t.status,kind:t.kind,
        category:t.category,...(names?{merchant:t.merchant}:{})};
    });
    if(file==='json')return JSON.stringify({schema:'kontur.journal.v1',as_of:date,rows:values},null,2)+'\n';
    const header=Object.keys(values[0]);
    return '\uFEFF'+[header.join(';'),...values.map(r=>header.map(k=>
       k==='amount_minor'?String(r[k]):safe(r[k])).join(';'))].join('\r\n')+'\r\n';
  }
  globalThis.KonturExchange=Object.freeze({decode,encode,adapt,journal,version});
})();
