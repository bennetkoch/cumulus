'use strict';
var ktUIText=globalThis.KonturText || String;
window.pfReceipts=function({
  desk,add,details,button,guard,btn,small,box,grid,start,tag,row,field,picker,numeric,minorInput,amount,clean,dirty,leave,
  commit,banner,paginate,txRow,progress,edit,attachment,alive,receiptTitle,fold,signed,decimal,hint,
  statements,watchFile,independent:storage,artist,label,date,money,currencies,run
}){
  let selected='open',query='';
  const LIMIT=2*1024**2;
  const active=d=>!d.archived;
  const docs=()=>desk().documents;
  const allocations=()=>desk().allocations;
  const lookup=id=>docs().find(d=>d.id===id);
  const transaction=id=>desk().rows.find(t=>t.id===id);
  const rest=d=>Math.abs(d.amount)-d.allocated;
  const missing=(t,doc)=>Math.abs(t.amount)-allocations().filter(l=>l.transaction===t.id&&l.document!==doc).reduce((v,l)=>v+l.amount,0);
  const allowed=(d,t)=>active(d)&&t?.status==='booked'&&!t.conflict&&d.currency===t.currency&&
    (d.amount>0&&t.kind==='purchase'&&t.amount<0||d.amount<0&&t.kind==='refund'&&t.amount>0);
  const type=d=>d.amount<0?ktUIText('Gutschrift'):ktUIText('Rechnung');
  const size=n=>n<1048576?Math.max(1,Math.round(n/1024))+' KiB':(n/1048576).toFixed(1).replace('.',',')+' MiB';
  const title=d=>d.seller+(d.reference?' · '+d.reference:'');
  const status=d=>d.archived?ktUIText('Archiviert'):d.problem?ktUIText('Zuordnung prüfen'):rest(d)===0?ktUIText('Abgeglichen'):d.allocated?ktUIText('Teilbetrag offen'):ktUIText('Offen');
  const meta=d=>[date(d.date),type(d),status(d)].join(' · ');
  const entry=(p,d,fn)=>row(p,title(d),meta(d),money(d.amount,d.currency),fn,'file',d.problem||!!rest(d)&&active(d)?'of-open':'');
  function list(){
    const p=start('documents');
    const r=desk().receipts;
    banner(p,ktUIText('Belegabgleich'),r.open+ktUIText(' offen'),r.documents+(r.documents===1?ktUIText(' Beleg · '):ktUIText(' Belege · '))+r.allocations+(r.allocations===1?ktUIText(' Zuordnung'):ktUIText(' Zuordnungen')),ktUIText('Beleg erfassen'),()=>editor());
    captureButton(p);
    const layout=add(p,'div','of-layout');
    const main=box(layout,ktUIText('Belegarchiv'));
    const controls=add(main,'div','of-tx-controls');
    const search=field(controls,ktUIText('Suche'),query,'search',ktUIText('Händler oder Kurzname'));
    const filter=picker(controls,ktUIText('Anzeigen'),[['open',ktUIText('Offen & teilweise')],['all',ktUIText('Alle aktiven')],['done',ktUIText('Abgeglichen')],['credit',ktUIText('Gutschriften')],['archive',ktUIText('Archiviert')]],selected);
    const results=add(main,'div');
    function draw(){
      selected=filter.value;query=search.value;
      const relevant=docs().filter(d=>(selected==='archive'?d.archived:active(d)&&
        (selected==='all'||selected==='credit'&&d.amount<0||selected==='open'&&(rest(d)||d.problem)||selected==='done'&&!d.problem&&!rest(d)))&&
          fold([title(d),date(d.date),decimal(d.amount)].join(' ')).includes(fold(query)));
      results.replaceChildren();small(results,relevant.length+(relevant.length===1?ktUIText(' Beleg'):ktUIText(' Belege')),'of-count');
      paginate(results,relevant,(l,d)=>entry(l,d,()=>show(d.id)),selected==='open'?ktUIText('Keine offenen Belege für diese Auswahl.'):ktUIText('Keine passenden Belege.'));
    }
    controls.addEventListener('input',draw);controls.addEventListener('change',draw);draw();
    const side=add(layout,'aside');
    const archive=box(side,ktUIText('Dateien'));
    const n=docs().reduce((v,d)=>v+d.files.length,0);
    const used=docs().flatMap(d=>d.files).reduce((v,f)=>v+4*Math.ceil((4*Math.ceil(f.size/3)+75)/3),0);
    const limit=storage?.limit||96*1024*1024;
    small(archive,n+(n===1?ktUIText(' Anhang · '):ktUIText(' Anhänge · '))+(used?'ca. '+size(used):'0 MiB')+ktUIText(' von ')+size(limit));
    progress(archive,used,limit,ktUIText('Belegspeicher'));
    small(archive,ktUIText('Anhänge sind nur für den Inhaber zugänglich. Profile dürfen nach Freigabe vollständig zugeordnete Belegdaten lesen.'));
    const imp=box(side,ktUIText('Kartenabrechnungen'),ktUIText('Advanzia-PDFs und Mailabruf haben einen eigenen Eingang.'));
    btn(imp,ktUIText('Abrechnung oder Mailabruf'),statements,'','upload');
  }
  function captureButton(p,id){
    const captureBox=add(p,'div','of-capture');
    const scan=field(captureBox,ktUIText('Neuer Beleg aus Foto oder PDF'),'','file');
    scan.accept='image/*,application/pdf,.pdf';
    scan.parentNode.querySelector('label').prepend(window.pfIcon('upload'));
    scan.addEventListener('click',()=>watchFile(scan,id?'tx/'+id:'new',desk().version));
    scan.addEventListener('change',()=>{
      const file=scan.files?.[0];
      if(file&&alive()&&scan.isConnected)run(()=>capture(file,id));
    });
  }
  async function capture(file,id){
    const encoded=await fileData(file);
    if(!alive())return;
    if(id){
      const t=transaction(id);
      guard(t&&t.status==='booked'&&!t.conflict&&['purchase','refund'].includes(t.kind)&&missing(t)>0,
        ktUIText('Bitte die Buchung und den offenen Betrag erneut prüfen.'));
    }
    editor(null,id,null,encoded);
  }
  function editor(id,fromTx,creditFor,file){
    const src=id?lookup(id):null,t=fromTx?transaction(fromTx):null,parent=creditFor?lookup(creditFor):null;
    const p=start('documents',src?ktUIText('Beleg bearbeiten'):ktUIText('Beleg erfassen'),()=>src?show(src.id):t?choose(t.id):parent?show(parent.id):list());
    const card=box(p,ktUIText('Belegdaten'),file?ktUIText('Datei und Beleg werden gemeinsam gespeichert. Prüfe die Angaben am Original.'):ktUIText('Die Zuordnung erzeugt keine zusätzliche Ausgabe. Fotos oder PDFs kannst du nach dem Speichern ergänzen.'));
    if(file){
      p.closest('.of-root').dataset.pfDirty='1';
      const picture=file.type==='image/jpeg';
      const panel=add(card,'div','of-preview');
      const fileHint=small(panel,(picture?ktUIText('Foto · JPEG'):ktUIText('PDF-Datei'))+' · '+size(atob(file.content).length)+ktUIText(' · Noch nicht hochgeladen'));
      if(picture){
        const raw=atob(file.content);
        const bytes=Uint8Array.from(raw,c=>c.charCodeAt(0));
        const view=add(panel,'div','of-photo-view');
        createImageBitmap(new Blob([bytes],{type:'image/jpeg'})).then(bitmap=>{
          try{
            if(!alive()||!view.isConnected)return;
            const canvas=add(view,'canvas');
            canvas.width=bitmap.width;canvas.height=bitmap.height;
            canvas.setAttribute('aria-label',ktUIText('Gewähltes Foto'));
            canvas.getContext('2d').drawImage(bitmap,0,0);
            const zoom=btn(panel,ktUIText('Vergrößern'),()=>{
              zoom.setAttribute('aria-pressed',String(view.classList.toggle('of-zoom')));
            },'link');
            zoom.setAttribute('aria-pressed','false');
          }finally{bitmap.close()}
        }).catch(()=>{if(view.isConnected){view.remove();fileHint.textContent=ktUIText('Foto bereit. Vorschau nicht verfügbar.')}});
      }
    }
    const suggestion=t?.merchant||'';
    const personal=/[\p{C}\p{Zl}\p{Zp}<>@]|(?:\d[ -]?){6,}|(?:https?:|www\.)|\b(?:pin|passwort|password|tan|secret|iban|token)\b/iu;
    const safeName=suggestion.length<=90&&suggestion!=='Unknown'&&!personal.test(suggestion.normalize('NFKC'));
    const seller=field(card,ktUIText('Händler'),src?.seller??parent?.seller??(safeName?suggestion:''));
    seller.maxLength=90;
    const g=grid(card);
    const day=field(g,ktUIText('Belegdatum'),src?.date||t?.date||desk().today,'date');day.max=desk().today;
    const kind=picker(g,ktUIText('Belegart'),[['bill',ktUIText('Rechnung / Kassenbon')],['credit',ktUIText('Gutschrift')]],src?.amount<0||t?.kind==='refund'||parent?'credit':'bill');
    const value=numeric(g,ktUIText('Betrag'),src?Math.abs(src.amount):t?missing(t):undefined);
    const units=[...new Set([...currencies(),...docs().map(d=>d.currency),...'EUR USD GBP CHF AUD CAD NZD SEK NOK DKK PLN CZK HUF RON BGN TRY INR HKD SGD BRL CNY MXN ZAR THB AED ILS SAR MYR PHP TWD'.split(' ')])];
    const currency=picker(g,ktUIText('Währung'),units,src?.currency||parent?.currency||t?.currency||'EUR');
    const original=picker(card,ktUIText('Ursprüngliche Rechnung'),[['',ktUIText('Original auswählen')]]);
    const ref=field(card,ktUIText('Kurzname (optional)'),src?.reference||'','text',ktUIText('z. B. Einkauf morgens'));
    ref.maxLength=48;
    small(card,ktUIText('Bei zwei gleich hohen Belegen pro Händler und Tag unterschiedliche Kurznamen vergeben. Keine Konto- oder Kartendaten eintragen.'));
    function draw(){
      const prev=original.value||src?.original||creditFor;
      original.parentNode.hidden=kind.value!=='credit';
      original.replaceChildren(new Option(ktUIText('Original auswählen'),''));
      for(const d of docs().filter(a=>a.id!==src?.id&&active(a)&&a.currency===currency.value&&a.amount>0)){
        original.add(new Option(receiptTitle(d)+(d.reference?' · '+d.reference:''),d.id));
      }
      if(prev)original.value=prev;
    }
    kind.addEventListener('change',draw);currency.addEventListener('change',draw);draw();
    let portion;
    if(t){
      kind.disabled=true;currency.disabled=true;
      const selected=box(card,ktUIText('Zu dieser Buchung'));
      txRow(selected,t);
      portion=numeric(selected,ktUIText('Davon zuordnen in ')+t.currency,missing(t));
      const after=small(selected,'');
      after.setAttribute('aria-live','polite');
      const cap=missing(t);
      let adjusted=false;
      function split(){
        const cents=minorInput(value);
        if(!adjusted)portion.value=cents>0?decimal(Math.min(cents,cap)):'';
        const share=minorInput(portion);
        if(!(share>0&&cents>0&&share<=cents&&share<=cap)){
          after.textContent=ktUIText('Höchstens der Belegbetrag und der offene Buchungsbetrag von ')+money(cap,t.currency)+ktUIText(' sind möglich.');
          return;
        }
        const result=(n)=>n?money(n,t.currency)+ktUIText(' offen'):ktUIText('abgeglichen');
        after.textContent=ktUIText('Nach dem Speichern · Buchung ')+result(cap-share)+ktUIText(' · Beleg ')+result(cents-share)+'.';
      }
      portion.addEventListener('input',()=>{adjusted=true;split()});
      value.addEventListener('input',split);split();
    }
    dirty(card);
    btn(card,t?ktUIText('Speichern und zuordnen'):file?ktUIText('Beleg und Anhang speichern'):ktUIText('Beleg speichern'),()=>{
      const n=amount(value);
      const cmd={op:'document',seller:clean(seller),date:clean(day),currency:currency.value,
        amount:kind.value==='credit'?-n:n,...(src?{id:src.id}:{}),...(ref.value.trim()?{reference:ref.value.trim()}:{}),
        ...(kind.value==='credit'?{original:clean(original)}:{}),...(file?{file}:{})};
      if(t){
        const share=amount(portion);
        guard(share<=n&&share<=missing(t),ktUIText('Der Teilbetrag ist höher als der Beleg oder der offene Buchungsbetrag.'));
        cmd.allocation={transaction:t.id,amount:share};
      }
      return commit(cmd,key=>show(key),t?ktUIText('Beleg gespeichert und zugeordnet.'):ktUIText('Beleg gespeichert.'));
    },'primary','check');
  }
  function show(id,selectedFile){
    const d=lookup(id);if(!d)return list();
    const p=start('documents',title(d),list);
    const layout=add(p,'div','of-layout'),card=box(layout,type(d),date(d.date)+' · '+d.currency);
    add(card,'div','of-total',money(d.amount,d.currency));
    tag(card,status(d),d.problem||!!rest(d));
    progress(card,d.allocated,Math.abs(d.amount),ktUIText('Abgleich des Belegs'));
    small(card,money(d.allocated,d.currency)+ktUIText(' zugeordnet · ')+money(rest(d),d.currency)+ktUIText(' offen'));
    const links=allocations().filter(l=>l.document===id);
    if(d.problem)hint(card,ktUIText('Der Umsatz hat sich geändert. Bitte den bisherigen Abgleich prüfen und gegebenenfalls lösen.'),true);
    for(const l of links){
      const t=transaction(l.transaction);
      row(card,t?artist(t):ktUIText('Buchung nicht verfügbar'),t?date(t.date)+' · '+label(t.account):ktUIText('Zuordnung prüfen'),
        money(l.amount,d.currency),t&&allowed(d,t)?()=>link(id,t.id):null,'link');
      const actions=add(card,'div','of-inline');
      if(t)btn(actions,ktUIText('Buchung ansehen'),()=>edit(t.id),'link');
      btn(actions,ktUIText('Zuordnung lösen'),()=>{
        if(confirm(ktUIText('Den Teilbetrag wieder öffnen? Beleg und Buchung bleiben erhalten.')))return commit({op:'unlink',document:id,transaction:l.transaction},()=>show(id));
      },'link danger');
    }
    if(active(d)&&rest(d)>0&&!d.problem)btn(card,ktUIText('Umsatz auswählen'),()=>chooseTransaction(id),'primary','link');
    const parent=lookup(d.original),children=docs().filter(c=>c.original===d.id);
    if(parent)row(card,ktUIText('Originalrechnung'),title(parent),money(parent.amount,d.currency),()=>show(parent.id),'file');
    for(const c of children)entry(card,c,()=>show(c.id));
    const side=add(layout,'aside');
    const files=box(side,ktUIText('Anhänge'));attachments(files,d,selectedFile);
    const actions=box(side,ktUIText('Beleg verwalten'));
    if(!d.archived&&d.amount>0)btn(actions,ktUIText('Gutschrift erfassen'),()=>editor(null,null,d.id),'','plus');
    if(active(d)&&!links.length&&!children.length)btn(actions,ktUIText('Belegdaten bearbeiten'),()=>editor(id));
    if(!links.length&&!children.some(active))btn(actions,d.archived?ktUIText('Wiederherstellen'):ktUIText('Ins Archiv verschieben'),()=>{
      if(!d.archived&&!confirm(ktUIText('Den Beleg archivieren? Anhänge bleiben erhalten.')))return;
      return commit({op:'archive',document:id,archived:!d.archived},()=>{selected=d.archived?'all':'archive';list()});
    },'link');
    else small(actions,ktUIText('Vor dem Bearbeiten oder Archivieren zuerst die bestehenden Zuordnungen lösen und aktive Gutschriften prüfen.'));
  }
  function choose(id){
    const t=transaction(id);
    const p=start('documents',ktUIText('Beleg zuordnen'),()=>edit(id));
    const card=box(p,artist(t),date(t.date)+' · '+signed(t.amount,t.currency));
    if(missing(t)<=0){hint(card,ktUIText('Dieser Umsatz ist vollständig zugeordnet.'));return}
    captureButton(card,id);
    btn(card,ktUIText('Neuen Beleg erfassen'),()=>editor(null,id),'','plus');
    const q=field(card,ktUIText('Beleg suchen'),'','search',ktUIText('Händler oder Kurzname')),list=add(card,'div');
    const draw=()=>{
      list.replaceChildren();
      const candidates=docs().filter(d=>allowed(d,t)&&rest(d)>0&&!d.problem&&fold(title(d)).includes(fold(q.value)));
      paginate(list,candidates,(p,d)=>entry(p,d,()=>link(d.id,t.id)),ktUIText('Kein offener Beleg mit passender Währung und Richtung.'));
    };
    q.addEventListener('input',draw);draw();
  }
  function chooseTransaction(id){
    const d=lookup(id),p=start('documents',ktUIText('Umsatz auswählen'),()=>show(id));
    const card=box(p,title(d),date(d.date)+' · '+money(rest(d),d.currency)+ktUIText(' offen'));
    const search=field(card,ktUIText('Suchen'),'','search',ktUIText('Händler, Datum, Konto oder Betrag'));
    const list=add(card,'div');
    const rank=t=>Number(missing(t)===rest(d))*8+Number(fold(d.seller).split(' ').some(w=>w.length>=4&&fold(artist(t)).includes(w)))*4+
      Number(Math.abs(Date.parse(t.date)-Date.parse(d.date))<=7*86400000)*2;
    const candidates=desk().rows.filter(t=>allowed(d,t)&&missing(t)>0&&!allocations().some(l=>l.document===id&&l.transaction===t.id)).sort((a,b)=>rank(b)-rank(a));
    small(card,ktUIText('Passende Beträge erscheinen zuerst. Erst deine Bestätigung verbindet die Einträge.'));
    const draw=()=>{
      list.replaceChildren();
      paginate(list,candidates.filter(t=>fold([t.merchant,date(t.date),label(t.account),decimal(t.amount)].join(' ')).includes(fold(search.value))),
        (p,t)=>txRow(p,t,()=>link(id,t.id),ktUIText('Offen ')+money(missing(t),t.currency)),
        ktUIText('Kein passender gebuchter Umsatz. Prüfe zuerst vorgemerkte und offene Buchungen.'));
    };
    search.addEventListener('input',draw);draw();
  }
  function link(id,tx){
    const d=lookup(id),t=transaction(tx);
    if(!allowed(d,t))return show(id);
    const prev=allocations().find(a=>a.document===id&&a.transaction===tx);
    const mx=Math.min(rest(d)+(prev?.amount??0),missing(t,d.id));
    const p=start('documents',ktUIText('Betrag zuordnen'),()=>show(id));
    const card=box(p,ktUIText('Beleg und Buchung'));
    entry(card,d);txRow(card,t);
    for(const [i,f] of d.files.entries())photoPreview(card,d,f,i);
    const value=numeric(card,ktUIText('Teilbetrag in ')+d.currency,prev?.amount??mx);dirty(card);
    small(card,ktUIText('Bis zu ')+money(mx,d.currency)+ktUIText(' möglich. Du kannst einen Beleg auf mehrere Umsätze aufteilen.'));
    btn(card,ktUIText('Zuordnung bestätigen'),()=>{
      const n=amount(value);guard(n<=mx,ktUIText('Der Teilbetrag ist höher als der verfügbare Rest.'));
      return commit({op:'link',document:id,transaction:tx,amount:n},()=>show(id),ktUIText('Beleg und Buchung abgeglichen.'));
    },'primary','link');
  }
  const read=async blob=>new Promise((resolve,reject)=>{
    const f=new FileReader();
    f.onload=()=>resolve(String(f.result).split(',')[1]);
    f.onerror=f.onabort=()=>reject(new Error('file'));
    f.readAsDataURL(blob);
  });
  async function fileData(f){
    guard(f&&f.size>0&&f.size<=24*1024**2,ktUIText('Bitte eine PDF-Datei bis 2 MiB oder ein Bild bis 24 MiB auswählen.'));
    if(f.type==='application/pdf'||/\.pdf$/i.test(f.name)){
      guard(f.size<=LIMIT&&await f.slice(0,5).text()==='%PDF-',ktUIText('Bitte ein PDF bis 2 MiB auswählen.'));
      return {type:'application/pdf',content:await read(f)};
    }
    guard(/^image\/(jpeg|png|webp|hei[cf])$/i.test(f.type),ktUIText('Bitte ein Foto oder ein PDF auswählen.'));
    let image;
    try{image=await createImageBitmap(f)}catch{guard(false,ktUIText('Dieses Bild lässt sich nicht öffnen. Bitte als JPEG oder PNG auswählen.'))}
    try{
      guard(image.width*image.height<=52000000&&image.width>0&&image.height>0,ktUIText('Bitte ein kleineres Foto wählen.'));
      const canvas=document.createElement('canvas');
      const scale=Math.min(1,2400/Math.max(image.width,image.height));
      canvas.width=Math.max(1,Math.round(image.width*scale));canvas.height=Math.max(1,Math.round(image.height*scale));
      const c=canvas.getContext('2d',{alpha:false});c.fillStyle='white';c.fillRect(0,0,canvas.width,canvas.height);
      c.drawImage(image,0,0,canvas.width,canvas.height);
      for(const quality of [.88,.77,.61]){
        const jpeg=await new Promise(resolve=>canvas.toBlob(resolve,'image/jpeg',quality));
        if(jpeg&&jpeg.size<=LIMIT){canvas.width=canvas.height=1;return {type:'image/jpeg',content:await read(jpeg)}}
      }
      guard(false,ktUIText('Dieses Bild ist zu groß. Bitte den Ausschnitt verkleinern.'));
    }finally{image.close()}
  }
  async function bytesFor(d,f){
    const file=await attachment(d.id,f.id);
    guard(file.type===f.type&&alive(),ktUIText('Diese Datei ist nicht mehr verfügbar.'));
    const raw=atob(file.content);
    guard(raw.length===f.size&&raw.length<=LIMIT);
    const bytes=new Uint8Array(raw.length);
    for(let j=0;j<raw.length;j++)bytes[j]=raw.charCodeAt(j);
    return bytes;
  }
  // Render only decoded raster pixels inside the masked editor. No inline
  // document viewers, third-party URLs, navigation or browser storage.
  function photoPreview(p,d,f,i){
    if(!['image/jpeg','image/png'].includes(f.type))return;
    const panel=add(p,'div','of-photo'),name=ktUIText('Foto ')+(i+1);
    const open=btn(panel,name+ktUIText(' ansehen'),async()=>{
      const bytes=await bytesFor(d,f);
      guard(alive()&&panel.isConnected);
      let bitmap;
      try{bitmap=await createImageBitmap(new Blob([bytes],{type:f.type}))}
      catch{guard(false,ktUIText('Das Bild lässt sich nicht als Vorschau anzeigen.'))}
      try{
        if(!alive()||!panel.isConnected)return;
        guard(bitmap.width*bitmap.height<=52000000&&bitmap.width>0&&bitmap.height>0,ktUIText('Bild zu groß für die Vorschau.'));
        const ratio=Math.min(1,2400/Math.max(bitmap.width,bitmap.height));
        const canvas=document.createElement('canvas');
        canvas.width=Math.max(1,Math.round(bitmap.width*ratio));canvas.height=Math.max(1,Math.round(bitmap.height*ratio));
        canvas.setAttribute('aria-label',ktUIText('Belegvorschau · ')+name);
        canvas.getContext('2d').drawImage(bitmap,0,0,canvas.width,canvas.height);
        const view=add(panel,'div','of-photo-view');
        view.append(canvas);open.hidden=true;
        const tools=add(panel,'div','of-inline');
        const zoom=btn(tools,ktUIText('Vergrößern'),()=>{
          const active=view.classList.toggle('of-zoom');
          zoom.setAttribute('aria-pressed',String(active));
          if(!active)view.scrollTo(0,0);
        },'link');
        zoom.setAttribute('aria-pressed','false');
        btn(tools,ktUIText('Foto schließen'),()=>{
          canvas.width=canvas.height=1;view.remove();tools.remove();open.hidden=false;open.focus({preventScroll:true});
        },'link');
        panel.scrollIntoView({block:'nearest'});
      }finally{bitmap.close()}
    },'link','eye');
  }
  function attachments(p,d,selectedFile){
    for(const [i,f] of d.files.entries()){
      const ext=f.type==='application/pdf'?'pdf':f.type==='image/jpeg'?'jpg':'png';
      row(p,ktUIText('Anhang ')+(i+1),ktUIText('Als ')+ext.toUpperCase()+ktUIText(' sichern'),size(f.size),async()=>{
        const bytes=await bytesFor(d,f);
        const url=URL.createObjectURL(new Blob([bytes],{type:'application/octet-stream'}));
        const a=add(p,'a');a.href=url;a.download=ktUIText('Beleg-')+(i+1)+'.'+ext;a.rel='noreferrer';a.click();a.remove();
        setTimeout(()=>URL.revokeObjectURL(url),15000);
      },'file');
      photoPreview(p,d,f,i);
      btn(p,ktUIText('Anhang ')+(i+1)+ktUIText(' entfernen'),()=>{
        if(confirm(ktUIText('Diese Datei endgültig aus dem verschlüsselten Speicher entfernen? Sichere sie bei Bedarf vorher.')))return commit({op:'remove_file',document:d.id,id:f.id},()=>show(d.id));
      },'link danger');
    }
    if(!d.files.length)small(p,ktUIText('Noch keine Anhänge.'));
    if(d.archived||d.files.length>=6)return;
    const pick=field(p,ktUIText('Foto oder PDF'),'','file');pick.accept='image/*,application/pdf,.pdf';
    small(p,ktUIText('Bis zu 6 Dateien. PDFs bis 2 MiB bleiben unverändert. Fotos speichert das iPhone als komprimierte JPEG-Kopie ohne Standortdaten.'));
    const ready=selectedFile?hint(p,ktUIText('Datei ausgewählt. Bitte prüfe den Beleg und tippe zum Hochladen auf „Anhang speichern“.')):null;
    if(ready){p.closest('.of-root').dataset.pfDirty='1';ready.scrollIntoView({block:'center'})}
    pick.addEventListener('click',()=>watchFile(pick,d.id,desk().version));
    const upload=btn(p,ktUIText('Anhang speichern'),async()=>{
      const file=pick.files?.[0]||selectedFile;guard(file,ktUIText('Bitte zuerst eine Datei auswählen.'));
      const encoded=await fileData(file);
      guard(alive());
      await commit({op:'file',document:d.id,...encoded},()=>show(d.id),ktUIText('Anhang verschlüsselt gespeichert.'));
    },'','upload');
    upload.hidden=!selectedFile;pick.addEventListener('change',()=>{selectedFile=null;ready?.remove();upload.hidden=!pick.files?.length});
    dirty(p);
  }
  return {list,show,choose,capture};
};
