'use strict';
// Strictly local comparison of the German cash statement. The PDF is never
// rendered or passed to a server. A layout mismatch invalidates the whole file.
(() => {
  const requireOK=(ok,key='pdf_layout')=>{if(!ok)throw Error(key)};
  const clean=s=>s.normalize('NFKC').replace(/[\u00ad\u200b\u200c\u200d\uFEFF]/g,'')
    .replace(/\s+/g,' ').replace(/\u2212/g,'-').trim();
  const flat=s=>clean(s).toUpperCase().replace(/\s+/g,'');
  const whole=words=>clean(words.map(w=>w.s).join(' '));
  const monthMap=['jan januar','feb februar','mär märz mrz mar maerz','apr april','mai','jun juni',
    'jul juli','aug august','sep sept september','okt oktober','nov november','dez dezember'];
  const datePart=String.raw`(\d{1,2})\.?\s*([a-zä]{3,9}|\d{1,2})\.?\s*(20\d{2})`;
  function iso(d,month,y){
    const m=Number(month)||monthMap.findIndex(g=>g.split(' ').includes(month.toLowerCase()))+1;
    requireOK(m>0&&m<13&&Number(d)>0&&Number(d)<=31,'date');
    const out=y+'-'+String(m).padStart(2,'0')+'-'+d.padStart(2,'0');
    requireOK(new Date(out+'T12:00:00Z').toISOString().slice(0,10)===out,'date');
    return out;
  }
  function cents(s){
    const m=/^(-?)\s*((?:\d{1,3}(?:\.\d{3})+|\d{1,10})),(\d{2})\s*(?:€|EUR)$/.exec(clean(s));
    requireOK(m,'amount');
    const n=Number(m[2].replace(/\./g,'')+m[3]);
    requireOK(Number.isSafeInteger(n)&&n<1e12,'amount');
    return m[1]?-n:n;
  }
  function groups(items,width,height){
    // x/y in page coordinates, y increasing downwards. Refuse combined
    // multi-column strings instead of guessing character advance widths.
    const words=[];
    for(const it of items){
      if(!it.str||!clean(it.str))continue;
      const [a,b,c,d,x,y]=it.transform;
      requireOK(it.str.length<1000&&Math.abs(b)<0.05&&Math.abs(c)<0.05&&a>0&&d>0&&
        x>=-1&&x+it.width<=width+2&&y>=-1&&y<=height+1&&it.width>0&&
        !/[\u202a-\u202e\u2066-\u2069]/.test(it.str));
      const s=clean(it.str);
      const parts=[...s.matchAll(/\S+/gu)];
      requireOK(parts.length<=128);
      // Keep amounts together if the sign, digits and currency are in one text run.
      if(/^-?\s*[\d.,]+\s*(?:€|EUR)$/.test(s)){
        words.push({x,r:x+it.width,y:height-y,s});continue;
      }
      for(const p of parts){
        const l=x+it.width*p.index/s.length;
        words.push({x:l,r:l+it.width*p[0].length/s.length,y:height-y,s:p[0]});
      }
    }
    words.sort((a,b)=>a.y-b.y||a.x-b.x);
    const lines=[];
    for(const w of words){
      const last=lines.at(-1);
      if(!last||w.y-last.y>1.8)lines.push({y:w.y,words:[w]});
      else last.words.push(w);
    }
    for(const l of lines){
      l.words.sort((a,b)=>a.x-b.x);
      l.text=whole(l.words);
      l.key=flat(l.text);
    }
    return lines;
  }
  function periods(lines){
    const header=lines.map(l=>l.text).join(' ');
    return [...header.matchAll(new RegExp(datePart+'\\s*[-–—]\\s*'+datePart,'igu'))];
  }
  function info(lines,today){
    const top=lines.findIndex(l=>l.key==='KONTOÜBERSICHT');
    requireOK(top>0&&top<80&&lines.filter(l=>l.key==='KONTOÜBERSICHT').length===1&&
      lines.slice(0,top).some(l=>/TRADEREPUBLICBANK(?:GMBH|AG)/.test(l.key)));
    const spans=periods(lines.slice(0,top));
    requireOK(spans.length===1,'pdf_period');
    const m=spans[0],start=iso(...m.slice(1,4)),end=iso(...m.slice(4,7));
    requireOK(start<=end&&end<=today,'pdf_period');
    requireOK(lines[top+1]?.key==='PRODUKTANFANGSSALDOZAHLUNGSEINGANGZAHLUNGSAUSGANGENDSALDO');
    requireOK(lines[top+3]?.key==='UMSATZÜBERSICHT');
    const summary=lines[top+2].text;
    // A Depotkonto may have the same totals and grid. It is not proof of
    // the selected cash account, even for a comparison without persistence.
    requireOK(/^Cashkonto /i.test(summary));
    const parts=summary.slice(summary.indexOf(' ')+1).split(/(?<=€|EUR)\s+/);
    requireOK(parts.length===4);
    const [opening,incoming,outgoing,closing]=parts.map(cents);
    requireOK(incoming>=0&&outgoing>=0&&opening+incoming-outgoing===closing,'pdf_amount');
    return {start,end,opening,incoming,outgoing,closing,cash:true};
  }
  function grid(line){
    const h=['DATUM','TYP','BESCHREIBUNG','ZAHLUNGSEINGANG','ZAHLUNGSAUSGANG','SALDO'];
    requireOK(line.words.length===h.length&&line.words.every((w,i)=>flat(w.s)===h[i]));
    const [day,type,desc,credit,debit,balance]=line.words;
    requireOK(line.words.every((w,i)=>i===0||w.x-line.words[i-1].r>=-0.1));
    return {dateEnd:type.x-2,typeStart:type.x-2,descStart:desc.x-2,
      amountStart:credit.x-4,second:(credit.r+debit.x)/2,third:(debit.r+balance.x)/2};
  }
  function result(pages,today){
    requireOK(Array.isArray(pages)&&pages.length&&pages.length<=32,'pdf_limit');
    const summary=info(pages[0],today);
    const items=[];
    let balance=summary.opening,incoming=0,outgoing=0,lastDay=summary.start,finished=false;
    const dateRE=new RegExp('^'+datePart+'$','iu');
    for(const [no,lines] of pages.entries()){
      // A missing marker must fail even if the surviving movements happen
      // to balance. Count repeated markers on the same text line as well.
      const pagination=lines.flatMap(l=>[...l.key.matchAll(/SEITE(\d{1,3})VON(\d{1,3})(?!\d)/g)]);
      requireOK(pagination.length===1&&pagination[0].input.endsWith(pagination[0][0])&&
        Number(pagination[0][1])===no+1&&Number(pagination[0][2])===pages.length,'pdf_rows');
      const heads=lines.map((l,i)=>l.key==='DATUMTYPBESCHREIBUNGZAHLUNGSEINGANGZAHLUNGSAUSGANGSALDO'?i:-1).filter(i=>i>=0);
      requireOK(!no||!lines.some(l=>l.key==='KONTOÜBERSICHT'));
      const cutoff=lines.findIndex(l=>/^(?:BARMITTELÜBERSICHT|GELDMARKTFONDS|TREUHANDKONTEN|HINWEISEZUMKONTOAUSZUG|HINWEISEZURKONTOFÜHRUNG)/.test(l.key));
      const boundary=heads[0]??cutoff;
      if(no&&boundary>0){
        // Continuation sheets need not repeat the period. If they do, it
        // must uniquely identify the same reporting interval.
        const spans=periods(lines.slice(0,boundary));
        requireOK(spans.length===0||spans.length===1&&
          iso(...spans[0].slice(1,4))===summary.start&&
          iso(...spans[0].slice(4,7))===summary.end,'pdf_period');
      }
      if(finished){requireOK(!heads.length&&!lines.some(l=>l.key.startsWith('DATUMTYPBESCHREIBUNG')));continue}
      if(!heads.length&&no&&cutoff>=0){finished=true;continue}
      requireOK(heads.length===1);
      const h=heads[0],g=grid(lines[h]);
      requireOK(cutoff<0||cutoff>h);
      if(cutoff>=0)finished=true;
      const tail=lines.slice(h+1,cutoff>=0?cutoff:undefined);
      const footer=tail.findIndex(l=>l.words[0].x<g.dateEnd&&/^(?:TRADEREPUBLICBANK(?:GMBH|AG)|SEITE\d+VON\d+|HINWEISE$)/.test(l.key));
      const body=footer<0?tail:tail.slice(0,footer);
      const dates=[],values=[],labels=[];
      let bits=[];
      for(const l of body){
        const datesHere=l.words.filter(w=>w.x<g.dateEnd);
        if(datesHere.length){
          bits.push(...datesHere);
          const str=whole(bits),match=dateRE.exec(str);
          requireOK(str.length<=23,'date');
          if(match){
            dates.push({date:iso(...match.slice(1,4)),y:(bits[0].y+bits.at(-1).y)/2});
            bits=[];
          }
        }
        const label=l.words.filter(w=>w.x>=g.typeStart&&w.x<g.amountStart);
        if(label.length)labels.push({y:l.y,text:whole(label)});
        const amounts=l.words.filter(w=>w.x>=g.amountStart);
        if(!amounts.length)continue;
        const debit=amounts.filter(w=>w.x>=g.second&&w.x<g.third);
        const credit=amounts.filter(w=>w.x<g.second);
        const total=amounts.filter(w=>w.x>=g.third);
        requireOK(total.length>0&&!!credit.length!==!!debit.length,'pdf_columns');
        const amount=cents(whole(credit.length?credit:debit));
        requireOK(amount>0,'pdf_amount');
        values.push({y:l.y,amount:credit.length?amount:-amount,total:cents(whole(total))});
      }
      requireOK(!bits.length&&dates.length===values.length&&values.length>0,'pdf_rows');
      for(const [i,v] of values.entries()){
        const {date,y}=dates[i];
        const lower=i?(dates[i-1].y+y)/2:-Infinity;
        const upper=i===values.length-1?Infinity:(dates[i+1].y+y)/2;
        requireOK(v.y>lower&&v.y<upper&&Math.abs(v.y-y)<22,'pdf_rows');
        requireOK(lastDay<=date&&date<=summary.end,'pdf_period');lastDay=date;
        const title=clean(labels.filter(t=>t.y>=lower&&t.y<upper).map(t=>t.text).join(' '));
        requireOK(title.length&&title.length<1200,'pdf_rows');
        // Keep references and IBANs out of the preview and any matching key.
        const merchant=title.replace(/\b[A-Za-z]{2}\d{2}(?: ?[A-Za-z0-9]){11,30}\b/g,'…')
          .replace(/\S+@\S+|(?:\d[ -]?){10,}|[a-z\d-]{18,}/gi,'…').slice(0,100);
        balance+=v.amount;
        if(v.amount>0)incoming+=v.amount;else outgoing-=v.amount;
        requireOK(balance===v.total&&incoming<=summary.incoming&&outgoing<=summary.outgoing,'pdf_amount');
        items.push({date,amount:v.amount,merchant,booked:true,safe:false,reference:null});
        requireOK(items.length<=1200,'pdf_limit');
      }
    }
    requireOK(items.length>0&&balance===summary.closing&&incoming===summary.incoming&&outgoing===summary.outgoing,'pdf_amount');
    return {title:'Trade Republic · Cashkonto',currency:'EUR',items,summary,comparisonOnly:true};
  }

  async function parse(bytes,today,alive=()=>true){
    requireOK(bytes instanceof Uint8Array&&bytes.byteLength<=2097152,'pdf_limit');
    requireOK(new TextDecoder('ascii').decode(bytes.slice(0,5))==='%PDF-');
    const known=new Set(['date','amount','pdf_layout','pdf_period','pdf_limit','pdf_columns','pdf_rows','pdf_amount','pdf_reader','pdf_locked']);
    let port,worker,load,timeout,cancel,subscribed=false,stopped=false;
    const abort=new Promise((_,reject)=>{
      cancel=()=>{stopped=true;reject(Error('pdf_reader'))};
      timeout=setTimeout(cancel,24000);
    });
    const active=()=>requireOK(!stopped&&alive(),'pdf_reader');
    const onhide=()=>{if(document.hidden)cancel()};
    const execute=async()=>{
      let lib;
      try{
        lib=await import('/pdf.min.mjs');
        active();
        port=new Worker('/pdf.worker.min.mjs',{type:'module'});
        port.addEventListener('error',e=>{e.preventDefault();cancel()});
        worker=lib.PDFWorker.create({port,verbosity:0});
        load=lib.getDocument({
          data:bytes,worker,verbosity:0,isEvalSupported:false,stopAtErrors:true,disableFontFace:true,
          useSystemFonts:false,useWorkerFetch:false,disableWorkerRendering:true,useWasm:false,
          isOffscreenCanvasSupported:false,disableAutoFetch:true,disableStream:true,disableRange:true,
          enableXfa:false,maxImageSize:1
        });
      }catch{throw Error('pdf_reader')}
      load.onPassword=update=>update(new Error('pdf_locked'));
      const doc=await load.promise;
      active();
      requireOK(doc.numPages>0&&doc.numPages<=32,'pdf_limit');
      const pages=[];
      let budget=0;
      for(let n=1;n<=doc.numPages;n++){
        const p=await doc.getPage(n);
        active();
        requireOK(p.rotate===0&&p.view[0]===0&&p.view[1]===0&&p.view[2]<=1500&&p.view[3]<=1900);
        const stream=p.streamTextContent({includeMarkedContent:false});
        const reader=stream.getReader(),items=[];
        while(true){
          const {done,value}=await reader.read();
          if(done)break;
          active();
          for(const t of value.items){
            if(typeof t.str!=='string')continue;
            budget+=t.str.length+8;
            requireOK(budget<=1100000&&items.length<8000,'pdf_limit');
            items.push(t);
          }
        }
        pages.push(groups(items,p.view[2],p.view[3]));
        p.cleanup();
      }
      active();
      return result(pages,today);
    };
    try{
      document.addEventListener('visibilitychange',onhide);subscribed=true;
      return await Promise.race([execute(),abort]);
    }catch(e){
      throw Error(known.has(e?.message)?e.message:'pdf_layout');
    }finally{
      stopped=true;clearTimeout(timeout);
      if(subscribed)document.removeEventListener('visibilitychange',onhide);
      if(load)try{load.destroy().catch(()=>{})}catch{}
      try{worker?.destroy()}catch{}
      port?.terminate();
      if(bytes.byteLength)bytes.fill(0);
    }
  }
  // The proposal stays in memory. Never pass a document, bank identifier
  // from the PDF, description or a commitment through to the balance editor.
  function recent(date,today){
    if(!/^\d{4}-\d\d-\d\d$/.test(date)||!/^\d{4}-\d\d-\d\d$/.test(today))return false;
    const age=(Date.parse(today)-Date.parse(date))/86400000;
    return age>=1&&age<=29&&new Date(date).toISOString().slice(0,10)===date;
  }
  function suggest(statement,a,version,eligible){
    const s=statement?.summary;
    if(!statement?.comparisonOnly||statement.currency!=='EUR'||!s?.cash||
       !recent(s.end,version?.day)||!Number.isSafeInteger(s.closing)||Math.abs(s.closing)>=1e12||
       !a?.linked||a.kind!=='cash'||a.currency!=='EUR'||a.balance!==null||a.unconfirmed!==true||
       eligible.length!==1||eligible[0].account!==a.account||!Number.isSafeInteger(version.seq)||
       !Number.isSafeInteger(version.base))return null;
    return {alias:a.account,currency:'EUR',as_of:s.end,amount:s.closing,
      seq:version.seq,base:version.base,day:version.day};
  }
  function current(draft,overview,today){
    const b=overview?.bank,status=overview?.status;
    if(!draft||draft.currency!=='EUR'||draft.day!==today||!recent(draft.as_of,today)||
       !Number.isSafeInteger(draft.amount)||Math.abs(draft.amount)>=1e12||
       !Number.isSafeInteger(draft.seq)||!Number.isSafeInteger(draft.base)||
       b?.stale!==false||b.revision!==draft.seq||status?.snapshot!==draft.base||
       status.cloud_snapshot!==draft.seq||!Array.isArray(b.accounts))return false;
    const same=b.accounts.filter(a=>a.provider==='trade republic'&&a.currency==='EUR');
    if(same.length!==1)return false;
    const a=same[0];
    return a.account===draft.alias&&a.account_type==='CACC'&&a.active===true&&
      !a.baseline&&a.balance===null&&!a.balance_fresh&&a.issue!=='Mögliche Dublette'&&
      a.transactions_fresh===true&&!a.shared_identity_across_currencies;
  }
  globalThis.pfTradeStatement=Object.freeze({parse,result,groups,suggest,current});
})();

