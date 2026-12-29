'use strict';
// Parse an owner's single-account export inside the signed-in browser.
// No network, storage, HTML interpolation or execution of spreadsheet formulas.
(() => {
  const bad=(ok,reason='format')=>{if(!ok)throw Error(reason)};
  const text=v=>String(v??'').trim();
  const name=s=>text(s).normalize('NFKC').toLocaleLowerCase('de-DE').replaceAll('ä','ae').replaceAll('ö','oe')
    .replaceAll('ü','ue').replaceAll('ß','ss').replaceAll('€','eur').replace(/[^a-z0-9]/g,'');
  const label=s=>text(s).normalize('NFKC').replace(/\s+/g,' ').toLocaleLowerCase('de-DE').replaceAll('ß','ss');
  const formats={paypal:'PayPal',revolut:'Revolut',standard:'Standard',dkb:'DKB',guru:'Finanzguru'};
  const completed=['completeddate','abgeschlossenam','abschlussdatum','datumdesabschlusses','abgeschlossen'];
  const limit=2097152;
  function day(s){
    s=text(s);
    let d;
    if(/^20\d\d-\d\d-\d\d(?:[T ](?:[01]\d|2[0-3]):[0-5]\d(?::[0-5]\d(?:\.\d{1,6})?)?(?:Z|[+-]\d\d:\d\d)?)?$/.test(s)) d=s.slice(0,10);
    else {
      const g=/^(\d{1,2})\.(\d{1,2})\.(\d\d|20\d\d)(?: (?:[01]?\d|2[0-3]):[0-5]\d(?::[0-5]\d)?)?$/.exec(s);
      bad(g,'date');
      d=g[3].padStart(4,'20')+'-'+g[2].padStart(2,'0')+'-'+g[1].padStart(2,'0');
    }
    bad(Number.isFinite(Date.parse(d))&&new Date(d).toISOString().slice(0,10)===d,'date');
    return d;
  }
  function cents(s){
    s=text(s).replace('−','-');
    bad(s.length<=32,'amount');
    if(/^[+-]?\d{1,3}(?:\.\d{3})+,\d{1,2}$/.test(s))s=s.replaceAll('.','');
    if(/^[+-]?\d{1,3}(?:,\d{3})+\.\d{1,2}$/.test(s))s=s.replaceAll(',','');
    const m=/^([+-]?)(\d{1,13})(?:[.,](\d{1,2}))?$/.exec(s);
    bad(m,'amount');
    const n=(m[1]==='-'?-1:1)*(Number(m[2])*100+Number((m[3]||'').padEnd(2,'0')));
    bad(Number.isSafeInteger(n)&&Math.abs(n)<=1e14,'amount');
    return n;
  }
  function identify(header){
    const h=new Set(header.map(name)),all=(...x)=>x.every(i=>h.has(i)),any=(...x)=>x.some(i=>h.has(i));
    if(all('datum','netto','waehrung','status','typ')||all('date','net','currency','status','type'))return 'paypal';
    if(all('buchungsdatum','betrageur')&&any('zahlungsempfaengerin','belegdatum','umsatztyp','beschreibung'))return 'dkb';
    if(any(...completed)&&any('currency','waehrung')&&any('amount','betrag')&&any('state','status'))return 'revolut';
    if(all('buchungstag','betrag')&&any('referenzkonto','namereferenzkonto'))return 'guru';
    if(all('date','amount','currency','merchant'))return 'standard';
    return null;
  }
  function csv(input,separator){
    const lines=[];
    let quoted=false,closed=false,cell='',row=[],total=0;
    const flush=()=>{
      bad(++total<=120000&&cell.length<=8192&&row.length<128,'limit');
      row.push(cell.trim());cell='';closed=false;
    };
    const end=()=>{
      flush();
      if(row.some(Boolean)){bad(lines.length<3030,'limit');lines.push(row)}
      row=[];
    };
    for(let i=0;i<input.length;i++){
      const c=input[i];
      if(quoted){
        if(c==='"'&&input[i+1]==='"'){cell+='"';i++}
        else if(c==='"'){quoted=false;closed=true}
        else cell+=c;
      } else if(c===separator)flush();
      else if(c==='\n'||c==='\r'){end();if(c==='\r'&&input[i+1]==='\n')i++}
      else if(closed){bad(c===' '||c==='\t')}
      else if(c==='"'){bad(!cell);quoted=true}
      else cell+=c;
    }
    bad(!quoted);end();
    return lines;
  }
  function table(rows){
    const index=rows.slice(0,30).findIndex(r=>identify(r));
    bad(index>=0&&rows.length>index+1&&rows.length-index<=3001);
    const h=rows[index].map(name),format=identify(rows[index]);
    bad(!['currency/waehrung','state/status','amount/betrag','net/netto','product/produkt','typ/type','gebuehr/fee','brutto/gross',
        'datum/date',completed.join('/')].some(group=>group.split('/').filter(x=>h.includes(x)).length>1),'columns');
    bad(h.filter(Boolean).length===new Set(h.filter(Boolean)).size,'columns');
    const revolutRefs=['transactionid','transaktionsid','buchungsid','id'];
    const accounts=['account','konto','accountid','kontoid','accountalias','kontoalias','referenzkonto','namereferenzkonto'];
    const feeUnits=['feecurrency','gebuehrenwaehrung','gebuehrwaehrung'];
    if(format==='revolut')for(const group of [revolutRefs,accounts,feeUnits,['description','beschreibung']])
      bad(group.filter(k=>h.includes(k)).length<=1,'columns');
    const units=new Set(),selectors=new Map(),refs=new Set();
    const items=[];
    for(const row of rows.slice(index+1)){
      bad(row.length<=h.length||row.slice(h.length).every(v=>!text(v)),'columns');
      const get=(...keys)=>{
        for(const key of keys){const i=h.indexOf(key);if(i>=0&&text(row[i]))return text(row[i])}
        return '';
      };
      const unit=get('currency','waehrung').toUpperCase()||(format==='dkb'&&!h.some(x=>['currency','waehrung'].includes(x))?'EUR':'');
      bad(/^[A-Z]{3}$/.test(unit)&&(!['dkb'].includes(format)||unit==='EUR'),'currency');
      units.add(unit);bad(units.size===1,'currency');
      for(const key of [...accounts,'produkt','product']){
        if(!h.includes(key))continue;
        const value=get(key);bad(value&&(!selectors.has(key)||selectors.get(key)===value),'account');
        selectors.set(key,value);
      }
      const state=name(get('status','state'));
      let booked=['completed','abgeschlossen','gebucht','booked','posted'].includes(state)||
        (!h.includes('status')&&!h.includes('state')&&(['standard','guru'].includes(format)||format==='dkb'&&h.includes('belegdatum')));
      let date,amount,merchant,reference='',hint='';
      if(format==='standard'){
        date=get('date');amount=cents(get('amount'));merchant=get('merchant');reference=get('id');
      }else if(format==='dkb'){
        date=get('buchungsdatum');amount=cents(get('betrageur'));
        merchant=(amount<0?get('zahlungsempfaengerin','zahlungsempfaenger'):get('zahlungspflichtiger','zahlungspflichtige'))||get('beschreibung','verwendungszweck');
      }else if(format==='guru'){
        date=get('buchungstag');amount=cents(get('betrag'));
        merchant=get('beguenstigterauftraggeber','auftraggeberbeguenstigter','empfaenger','verwendungszweck');
      }else if(format==='revolut'){
        date=get(...completed)||(!booked?get('starteddate','gestartetam','startdatum','gestartet','datumdesbeginns'):'');
        merchant=get('description','beschreibung');
        const fee=cents(get('fee','gebuehr'));
        bad(!get(...feeUnits)||get(...feeUnits).toUpperCase()===unit,'currency');
        const gross=cents(get('amount','betrag'));
        bad(fee>=0&&(gross<0||gross>fee||gross===0&&fee===0),'fee');
        amount=gross-fee;
        if(['topup','aufladung'].includes(name(get('type','typ')))){
          bad(!booked||amount>0,'fee');
          if(amount>0)hint='funding';
        }
        // Used for repetitions in this file only, never as a bank reference.
        reference=get(...revolutRefs);
      }else{
        date=get('datum','date');amount=cents(get('netto','net'));
        const gross=get('brutto','gross'),fee=get('gebuehr','fee');
        if(gross||fee)bad(gross&&fee&&cents(gross)+cents(fee)===amount,'fee');
        const effect=name(get('guthabenauswirkung','auswirkungaufguthaben','balanceimpact'));
        if(effect){
          const plus=['credit','gutschrift'].includes(effect),minus=['debit','lastschrift','belastung'].includes(effect);
          if(!plus&&!minus)booked=false;
          else bad((amount>=0||!plus)&&(amount<=0||!minus),'fee');
        }
        if(/waehrung|currency|hold|reservierung|autorisierung|authorization/.test(name(get('typ','type'))))booked=false;
        reference=get('transaktionscode','transaktionsid','transactionid');
        merchant=get('name','typ','type');
      }
      if(reference&&['na','unknown','unbekannt','none','null','notprovided'].includes(name(reference)))reference='';
      if(reference){bad(/^[a-z0-9_.:/+\-]{1,160}$/i.test(reference)&&!refs.has(reference),'reference');refs.add(reference)}
      bad(Number.isSafeInteger(amount)&&Math.abs(amount)<=1e14,'amount');
      merchant=text(merchant).normalize('NFKC').replace(/\s+/g,' ');
      bad(merchant&&merchant.length<=320&&!/[\p{C}\p{Zl}\p{Zp}]/u.test(merchant),'merchant');
      const safe=merchant.length<=90&&!/^[=+@-]|[<>@]|(?:\d[ -]?){6,}|(?:https?:|www\.)|\b(?:pin|passwort|password|tan|secret|iban|token)\b/iu.test(merchant)
        &&!Object.hasOwn(Object.prototype,merchant)&&merchant!=='prototype';
      const display=merchant.replace(/\S*@\S*|\S*\d{5,}\S*|(?:\d[ -]?){6,}|(?:https?:|www\.)\S*/gi,'…').slice(0,90);
      items.push({date:day(date),amount,booked:booked&&!!amount,merchant:display,safe,reference:format==='revolut'?'':reference,hint});
    }
    const declared=['standard','revolut'].includes(format)?
      [...new Set(accounts.map(k=>selectors.get(k)).filter(Boolean))]:[];
    bad(declared.length<=1,'account');
    return {items,format,title:formats[format],currency:[...units][0],declared:declared[0]||null};
  }
  function decode(data){
    let s;
    try{s=new TextDecoder(data[0]===255&&data[1]===254?'utf-16le':'utf-8',{fatal:true}).decode(data)}
    catch{s=new TextDecoder('windows-1252').decode(data)}
    bad(!s.includes('\0')&&!s.includes('\uFFFD'));
    const options=[];let why='format';
    for(const sep of [';',',','\t']){
      try{
        const rows=csv(s,sep);
        if(rows.slice(0,30).some(identify))options.push(rows);
      }catch(e){if(e.message==='limit')why='limit'}
    }
    bad(options.length===1,why);return table(options[0]);
  }


  // Bank XLSX subset only. Never evaluate formula cells or fetch linked files.
  // Read the selected XML parts in bounded buffers, no archive extraction.
  const crcLookup=Array.from({length:256},(_,x)=>{
    for(let i=0;i<8;i++)x=(x&1)?0xedb88320^(x>>>1):x>>>1;
    return x>>>0;
  });
  const checksum=bytes=>{
    let n=0xffffffff;
    for(const b of bytes)n=crcLookup[(n^b)&255]^(n>>>8);
    return (n^0xffffffff)>>>0;
  };
  async function parts(data){
    const v=new DataView(data.buffer,data.byteOffset,data.byteLength),u16=i=>v.getUint16(i,true),u32=i=>v.getUint32(i,true);
    const utf=new TextDecoder('utf-8',{fatal:true});
    const end=data.length-22;
    bad(end>=30&&u32(end)===0x06054b50&&!u16(end+20)&&!u16(end+4)&&!u16(end+6),'xlsx');
    const n=u16(end+10);let p=u32(end+16),total=0;
    bad(n>0&&n<=160&&n===u16(end+8)&&p+u32(end+12)===end,'xlsx');
    const directory=p,files=new Map();
    for(let i=0;i<n;i++){
      bad(p+46<=end&&u32(p)===0x02014b50,'xlsx');
      const m=u16(p+10),packed=u32(p+20),size=u32(p+24),length=u16(p+28),local=u32(p+42);
      const file=utf.decode(data.subarray(p+46,p+46+length));
      bad(length>0&&length<256&&/^[\w./\[\] -]+$/.test(file)&&!file.includes('..')&&!file.startsWith('/')&&!files.has(file),'xlsx');
      bad(!/vbaProject|macrosheets|externalLinks|embeddings|\.bin$|calcChain/i.test(file),'active');
      bad((m===0||m===8)&&!(u16(p+8)&1)&&u32(local)===0x04034b50&&m===u16(local+8)&&!(u16(local+6)&1),'xlsx');
      bad(utf.decode(data.subarray(local+30,local+30+u16(local+26)))===file,'xlsx');
      const pos=local+30+u16(local+26)+u16(local+28);
      total+=size;
      bad(pos+packed<=directory&&size<=8*limit&&total<=16*limit,'limit');
      files.set(file,{pos,packed,size,m,crc:u32(p+16)});
      p+=46+length+u16(p+30)+u16(p+32);
    }
    bad(p===end&&files.has('[Content_Types].xml')&&files.has('xl/workbook.xml'),'xlsx');
    const sheets=[...files.keys()].filter(f=>/^xl\/worksheets\/[^/]+\.xml$/i.test(f));
    bad(sheets.length===1,'sheets');
    async function read(file,cap){
      const f=files.get(file);
      bad(f&&f.size<=cap,'limit');
      const source=data.subarray(f.pos,f.pos+f.packed);
      let result=source;
      if(f.m===8){
        let stream;
        try{stream=new Blob([source]).stream().pipeThrough(new DecompressionStream('deflate-raw'))}
        catch{throw Error('zip-support')}
        result=new Uint8Array(f.size);
        const reader=stream.getReader();
        let off=0;
        try{
          while(true){
            const {value,done}=await reader.read();if(done)break;
            bad(off+value.length<=f.size,'limit');result.set(value,off);off+=value.length;
          }
        }finally{try{await reader.cancel()}catch{}}
        bad(off===f.size,'xlsx');
      }
      bad(result.length===f.size&&checksum(result)===f.crc,'xlsx');
      const raw=utf.decode(result).replace(/^\s*<\?xml\s+[^?]{1,220}\?>/,'');
      bad(!/<[!?]|<\s*(?:\w+:)?(?:script|object|iframe|f|hyperlink|import|include)\b|(?:data|javascript):|http:\/\/www\.w3\.org\/1999\/xhtml/i.test(raw),'active');
      bad((raw.match(/</g)||[]).length<=240000,'limit');
      const doc=new DOMParser().parseFromString(raw,'application/xml');
      bad(!doc.querySelector('parsererror')&&/^http:\/\/(schemas\.openxmlformats\.org\/spreadsheetml\/2006|purl\.oclc\.org\/ooxml\/spreadsheetml)\/main$/.test(doc.documentElement.namespaceURI),'xlsx');
      return doc;
    }
    const nodes=(x,n)=>Array.from(x.getElementsByTagNameNS('*',n));
    const book=await read('xl/workbook.xml',262144);
    const booksheets=nodes(book,'sheet');
    bad(booksheets.length===1&&(!booksheets[0].hasAttribute('state')||booksheets[0].getAttribute('state')==='visible'),'sheets');
    bad(!nodes(book,'workbookPr').some(n=>['true','1'].includes(n.getAttribute('date1904'))),'date');
    const strings=files.has('xl/sharedStrings.xml')?nodes(await read('xl/sharedStrings.xml',limit),'si')
      .map(n=>nodes(n,'t').map(t=>t.textContent).join('')):[];
    const sheet=await read(sheets[0],4*limit);
    bad(sheet.documentElement.localName==='worksheet'&&!nodes(sheet,'f').length&&!nodes(sheet,'hyperlink').length,'active');
    const output=[];let prev=0,count=0,heads=[];
    for(const row of nodes(sheet,'row')){
      const seq=Number(row.getAttribute('r'));
      bad(seq>prev&&seq<=1000000&&Number.isSafeInteger(seq)&&output.length<3030,'limit');prev=seq;
      bad(!['1','true'].includes(row.getAttribute('hidden')),'sheets');
      const cells=[];
      for(const cell of nodes(row,'c')){
        const ref=/^([A-Z]{1,2})(\d+)$/.exec(cell.getAttribute('r')||'');
        bad(ref&&Number(ref[2])===seq&&++count<=60000,'xlsx');
        const col=[...ref[1]].reduce((n,c)=>n*26+c.charCodeAt(0)-64,0)-1;
        bad(col>=cells.length&&col<128,'columns');
        const t=cell.getAttribute('t')||'n',vv=nodes(cell,'v');
        bad(vv.length<2,'xlsx');
        let value=vv[0]?.textContent??'';
        if(t==='s'){
          bad(/^\d{1,6}$/.test(value)&&Number(value)<strings.length,'xlsx');
          value=strings[Number(value)];
        }else if(t==='inlineStr')value=nodes(cell,'t').map(a=>a.textContent).join('');
        else if(t==='n'&&value&&['date','datum','buchungsdatum','buchungstag','starteddate','gestartetam','startdatum',...completed].includes(heads[col])){
          const serial=Number(value);
          bad(/^\d{5}(?:\.\d+)?$/.test(value)&&serial>=36526&&serial<73051,'date');
          value=new Date(Date.UTC(1899,11,30)+Math.floor(serial)*86400000).toISOString().slice(0,10);
        }else bad(['n','str','d','b'].includes(t),'xlsx');
        bad(value.length<=8192,'limit');
        while(cells.length<col)cells.push('');
        cells.push(value.trim());
      }
      if(cells.some(Boolean)){
        if(!heads.length&&identify(cells))heads=cells.map(name);
        output.push(cells);
      }
    }
    return table(output);
  }
  async function parse(file,context={}){
    bad(file?.size>0&&file.size<=limit,'limit');
    const bytes=new Uint8Array(await file.arrayBuffer());
    if(/\.json$/i.test(file.name??'')||bytes[0]===123){
      const v=globalThis.KonturExchange.decode(bytes);
      const values=table([['date','amount','currency','merchant','status','account'],...v.rows.map(r=>{
        const n=Number(r.amount_minor),u=Math.abs(n);
        return [r.date,(n<0?'-':'')+Math.floor(u/100)+'.'+String(u%100).padStart(2,'0'),v.currency,r.merchant,r.status,v.account];
      })]);
      return {...values,title:'Cumulus · Konnektor'};
    }
    if(bytes[0]===37&&bytes[1]===80&&bytes[2]===68&&bytes[3]===70){
      bad(context.trade===true&&typeof context.today==='string','pdf_account');
      return globalThis.pfTradeStatement.parse(bytes,context.today,context.alive);
    }
    if(bytes[0]===80&&bytes[1]===75&&bytes[2]===3&&bytes[3]===4)return parts(bytes);
    return decode(bytes);
  }

  async function bankKey(alias,reference){
    const input=JSON.stringify([alias,'enable',['bank',reference]]);
    const bytes=await crypto.subtle.digest('SHA-256',new TextEncoder().encode(input));
    return Array.from(new Uint8Array(bytes,0,8),b=>b.toString(16).padStart(2,'0')).join('');
  }
  function same(t){return t.date+'/'+t.amount}
  function many(rows,key){
    const grouped=new Map();
    for(const row of rows){const k=key(row),a=grouped.get(k)||[];a.push(row);grouped.set(k,a)}
    return grouped;
  }
  const nearby=(date,n)=>new Date(Date.parse(date)+n*86400000).toISOString().slice(0,10);
  async function compare(file,a,all,today,institution=null){
    bad(a&&file.currency===a.currency,'currency');
    bad(!file.declared||file.declared===a.account,'account');
    const branded=['revolut','dkb','paypal'].includes(file.format);
    bad(!branded||!institution||institution===file.format,'provider');
    const previewOnly=branded&&(!institution||file.format==='revolut'&&!file.declared);
    bad(!file.comparisonOnly||a.linked&&a.currency==='EUR','pdf_account');
    const ledger=all.filter(t=>t.account===a.account&&t.currency===a.currency);
    const byId=many(ledger.filter(t=>t.source==='enable'&&t.stable),t=>t.id);
    const index=many(ledger,same),byFile=many(file.items,same);
    const checked=[],seen=new Set(),dates=[];
    const counter=many(all.filter(t=>t.currency===a.currency&&t.account!==a.account&&t.status!=='ignored'&&
       t.account==='advanzia'&&t.status==='booked'&&t.amount<0&&!t.conflict&&/revolut/i.test(t.merchant)),same);
    function neighbours(map,x,sign=1){
      const rows=[];
      for(let i=-4;i<=4;i++)rows.push(...(map.get(nearby(x.date,i)+'/'+(x.amount*sign))||[]));
      return rows;
    }
    for(const r of file.items){
      const {reference,...x}=r;
      const booked=x.booked&&x.date<=today;
      if(booked)dates.push(x.date);
      const hits=index.get(same(x))||[];
      const refs=reference?byId.get(await bankKey(a.account,reference)):undefined;
      const exact=refs?.length===1?refs[0]:undefined;
      const reversed=neighbours(index,x,-1).filter(t=>t.status!=='ignored');
      const opposite=reversed.filter(t=>t.status==='booked'&&!t.conflict);
      const fileOpposite=neighbours(byFile,x,-1);
      const possible=neighbours(index,x);
      const other=neighbours(byFile,x);
      const tags=x.hint==='funding'&&booked&&x.amount>0?neighbours(counter,x,-1):[];
      let reason;
      if(!booked)reason='unconfirmed';
      else if(refs?.length>1)reason='ambiguous';
      else if(exact){
        seen.add(exact.id);
        reason=exact.date!==r.date||exact.amount!==r.amount||exact.conflict||exact.status==='ignored'?'conflict':
          exact.status==='booked'?'identified':'review';
      }else if((byFile.get(same(x))||[]).length>1||hits.length>1)reason='ambiguous';
      else if(hits.length===1){
        const t=hits[0];
        reason=t.status==='ignored'||t.conflict?'conflict':
          t.status!=='booked'?'review':label(x.merchant)===label(t.merchant)?'similar':'different';
      }else if(opposite.length)reason='opposite';
      else if(reversed.length||fileOpposite.length)reason='review';
      else if(possible.length||other.length>1)reason='near';
      else reason='absent';
      if(booked&&!exact)for(const t of hits)seen.add(t.id);
      const linked=refs|| (hits.length?hits:opposite.length?opposite:reversed.length?reversed:possible);
      checked.push({...x,reason,related:linked.slice(0,6),counter:tags.slice(0,6),eligible:reason==='absent'&&!a.linked&&x.safe&&!file.comparisonOnly&&!previewOnly});
    }
    dates.sort();
    const start=file.comparisonOnly?file.summary.start:dates[0],end=file.comparisonOnly?file.summary.end:dates[dates.length-1];
    const extra=ledger.filter(t=>t.status==='booked'&&start&&t.date>=start&&t.date<=end&&!seen.has(t.id));
    return {checked,extra,start,end,previewOnly};
  }
  globalThis.pfExtract=Object.freeze({parse,compare});
})();
