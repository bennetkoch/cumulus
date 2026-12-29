'use strict';
var ktUIText=globalThis.KonturText || String;
// A private, short-lived editor. The only persistent data is the encrypted
// owner overlay. Neither form drafts nor links or grants enter web storage.
// Only explicit, authenticated owner actions call this with a fixed format.
window.pfDownload=function(value,name,mime){
  if(!/^kontur-(?:beispiel|buchungen-[0-9-]{10})\.(?:csv|json)$/.test(name)||
    !['application/json','text/csv'].includes(mime))throw Error('download');
  const link=document.createElement('a'),url=URL.createObjectURL(new Blob([value],{type:mime+';charset=utf-8'}));
  link.href=url;link.download=name;link.referrerPolicy='no-referrer';
  document.body.append(link);
  try{link.click()}finally{link.remove();setTimeout(()=>URL.revokeObjectURL(url),30000)}
};
window.pfDesk=function({root,data,area,target,save,alive,watchFile,preview,attachment,reload,reports,statements,manage,tab,ui}){
  const {add,button,input,details,guard,displayTime:date,money,accountLabel:label,el,run,note}=ui;
  const txKind={purchase:ktUIText('Kauf'),refund:ktUIText('Erstattung'),income:ktUIText('Einnahme'),transfer:ktUIText('Eigene Umbuchung'),repayment:ktUIText('Karten- oder Kreditausgleich'),other:ktUIText('Sonstige Bewegung')};
  const stateLabel={booked:ktUIText('Gebucht'),review:ktUIText('Prüfen'),pending:ktUIText('Vorgemerkt'),ignored:ktUIText('Ausgeschlossen')};
  const reasons={manual_hold:ktUIText('Manuell zurückgestellt'),no_stable_id:ktUIText('Keine feste Buchungsreferenz'),source_review:ktUIText('Mit dem Original abgleichen'),
    possible_duplicate:ktUIText('Mögliche Dublette'),overlap:ktUIText('Überschneidung beim Import'),date_or_amount:ktUIText('Datum oder Betrag prüfen'),
    check_flow:ktUIText('Zahlungsart klären'),provider_status_changed:ktUIText('Geänderter Bankstatus'),id_conflict:ktUIText('Abweichende Daten zur selben Referenz'),stale_hold:ktUIText('Alte Vormerkung')};
  const names={journal:ktUIText('Zuordnen'),documents:ktUIText('Belege'),planning:ktUIText('Planung'),accounts:ktUIText('Salden')};
  const sym={journal:'transfer',documents:'file',planning:'calendar',accounts:'wallet'};
  const title={journal:ktUIText('Buchungen'),documents:ktUIText('Meine Belege'),planning:ktUIText('Finanzplanung'),accounts:ktUIText('Konten & Salden')};
  const icon=k=>window.pfIcon(k);
  const safe=x=>String(x||'').trim();
  const fold=x=>safe(x).toLocaleLowerCase('de-DE').normalize('NFKC').replace(/ß/g,'ss').replace(/\s+/g,' ');
  const decimal=n=>Number.isSafeInteger(n)?(n<0?'-':'')+Math.floor(Math.abs(n)/100)+','+String(Math.abs(n)%100).padStart(2,'0'):'';
  const signed=(n,c)=>Number.isSafeInteger(n)?(n>0?'+':'')+money(n,c):ktUIText('Offen');
  const artist=t=>!t.merchant||t.merchant==='Unknown'?ktUIText('Ohne Händlerangabe'):t.merchant;
  const source=t=>({enable:ktUIText('Bankabruf'),statement:ktUIText('Kartenabrechnung'),mail:ktUIText('Abrechnung'),manual:ktUIText('Manuell erfasst'),export:ktUIText('Dateiauszug'),paypal:'PayPal'}[t.source]||'Import');
  let current=data.desk,section=area,screen,count=0,notice='',txFilter={status:'review',q:'',account:'',reason:'',limit:30};
  const desk=()=>current;
  const currencies=()=>Object.keys(current.summary.currencies);
  const accounts=()=>current.accounts;
  const accountItems=(list=accounts())=>list.map(a=>[a.account,label(a.account)+' · '+a.currency]);
  const iso=a=>accounts().find(e=>e.account===a)?.currency;
  const receiptTitle=x=>x.seller+' · '+date(x.date)+' · '+money(x.amount,x.currency);
  const unique=()=> 'of-'+(++count);
  function btn(p,text,action,cls='',key){
    const b=button(p,text,cls,action);if(key)b.prepend(icon(key));return b;
  }
  function small(p,text,cls=''){return add(p,'small',cls,text)}
  function hint(p,text,danger=false){
    const hint=add(p,'div','of-hint'+(danger?' of-warn':''));
    hint.append(icon(danger?'clock':'shield'));add(hint,'span','',text);return hint;
  }
  const tag=(p,text,warn)=>add(p,'span',warn?'of-tag of-pending':'of-tag',text);
  function box(p,heading,sub){
    const x=add(p,'section','of-box');
    if(heading)add(x,'h2','',heading);
    if(sub)small(x,sub);
    return x;
  }
  const grid=p=>add(p,'div','of-grid');
  function row(p,name,sub,value,action,key,style=''){
    const r=action?btn(p,'',action,'of-row '+style):add(p,'div','of-row '+style);
    if(key){const mark=add(r,'span','of-stamp');mark.append(icon(key))}
    const copy=add(r,'span','of-copy');add(copy,'strong','',name);if(sub)small(copy,sub);
    if(value!==null&&value!==undefined&&value!=='')add(r,'strong','of-value',value);
    if(action)r.append(icon('chevron'));
    return r;
  }
  function progress(p,amount,total,description){
    const node=add(p,'progress','of-meter');node.max=total>0?total:1;node.value=Math.max(0,Math.min(node.max,amount));
    node.setAttribute('aria-label',description);if(amount>total)node.classList.add('of-exceeded');return node;
  }
  function field(p,text,value='',type='text',placeholder=''){
    const w=add(p,'div','of-field');
    const node=input(w,text,type,unique());node.value=value??'';
    if(placeholder)node.placeholder=placeholder;
    if(type==='text')node.maxLength=75;
    if(type==='date'){node.min='2000-01-01';node.max='2099-12-31'}
    return node;
  }
  function picker(p,text,opts,value){
    const w=add(p,'div','of-field'),l=add(w,'label','',text),node=add(w,'select');
    l.htmlFor=node.id=unique();
    for(const x of opts)node.add(Array.isArray(x)?new Option(x[1],x[0]):new Option(x,x));
    if(value!==undefined)node.value=value;
    return node;
  }
  function numeric(p,text,value){
    const x=field(p,text,decimal(value),'text','0,00');
    x.inputMode='decimal';x.maxLength=18;
    return x;
  }
  function minorInput(x){
    const m=/^([+-]?)(\d{1,13})(?:[.,](\d{1,2}))?$/.exec(x.value.trim());
    const n=m?(m[1]==='-'?-1:1)*(Number(m[2])*100+Number((m[3]||'').padEnd(2,'0'))):NaN;
    return Number.isSafeInteger(n)&&Math.abs(n)<1e15?n:null;
  }
  function amount(x,mode='positive'){
    const n=minorInput(x);
    if(n===null||!(mode==='signed'||n>0||n===0&&mode==='zero')){
      x.focus();guard(false,ktUIText('Bitte Betrag ')+(mode==='positive'?ktUIText('größer als null '):mode==='zero'?ktUIText('ab null '):'')+ktUIText('ohne Tausenderpunkt und mit höchstens zwei Nachkommastellen eingeben.'));
    }
    return n;
  }
  function check(p,text,checked=false){
    const l=add(p,'label','of-check'),c=add(l,'input');c.type='checkbox';c.checked=checked;
    add(l,'span','',text);return c;
  }
  function category(p,text,value=''){
    const x=field(p,text,value,'text',ktUIText('Kategorie auswählen oder eintippen'));
    const options=new Set([...current.rows.map(t=>t.category),...current.plan.rules.map(r=>r.category),...current.plan.budgets.map(b=>b.category)]);
    const list=add(x.parentNode,'datalist');list.id=unique();x.setAttribute('list',list.id);
    for(const label of [...options].filter(x=>x&&!/^Rückfrage /.test(x)).sort())add(list,'option').value=label;
    return x;
  }
  const clean=x=>{const v=x.value.trim();if(!v){x.focus();guard(false,ktUIText('Bitte „')+(x.labels?.[0]?.textContent||ktUIText('Eingabe'))+ktUIText('“ ausfüllen.'))}return v};
  function dirty(p){
    p.addEventListener('input',()=>{root.dataset.pfDirty='1'});
    p.addEventListener('change',()=>{root.dataset.pfDirty='1'});
  }
  function leave(fn){
    return ()=>{if(root.dataset.pfDirty&&!confirm(ktUIText('Ungespeicherte Änderungen verwerfen?')))return;delete root.dataset.pfDirty;return fn()};
  }
  async function commit(command,after,message=ktUIText('Gespeichert.')){
    const result=await save(command);
    if(!alive()||!root.isConnected)return;
    current=result.desk;delete root.dataset.pfDirty;notice=message;
    after(result.focus);
  }
  function tearDown(){
    root.replaceChildren();delete root.dataset.pfDirty;
    window.scrollTo(0,0);
  }
  function start(where,heading,back,subtitle){
    tearDown();section=where;
    const head=add(root,'div','of-head');
    if(back){
      btn(head,'‹ '+title[where],leave(back),'link of-return');
      const h=add(head,'h1','',heading);h.tabIndex=-1;
      if(subtitle)small(head,subtitle);
    }else{
      const h=add(head,'h1','',title[where]);h.tabIndex=-1;
      const refresh=btn(head,'',()=>reload(where),'of-refresh','refresh');refresh.setAttribute('aria-label',ktUIText('Stand aktualisieren'));
    }
    const nav=add(root,'nav','of-nav');nav.setAttribute('aria-label',ktUIText('Finanzen bearbeiten'));
    for(const [key,text] of Object.entries(names)){
      const b=btn(nav,text,leave(()=>route(key)),'',sym[key]);b.setAttribute('aria-pressed',String(key===where));
    }
    if(notice){
      const done=add(root,'div','of-done',notice);done.prepend(icon('check'));done.setAttribute('role','status');notice='';
    }
    if(current.conflicts)hint(root,ktUIText('Quelldaten haben sich geändert. ')+current.conflicts+ktUIText(' Zuordnung(en) müssen erneut geprüft werden.'),true);
    screen=add(root,'div','of-screen');
    const foot=add(root,'div','of-foot');
    small(foot,ktUIText('Privat · ')+date(current.generated,true)+ktUIText(' Uhr · Schließt bei App-Wechsel oder nach zwei Minuten ohne Eingabe.'));
    btn(foot,ktUIText('Neu laden'),leave(()=>reload(where)),'link','refresh');
    tab(where);head.querySelector('h1').focus({preventScroll:true});
    return screen;
  }
  function banner(p,label,value,description,actionText,action,kind='plus'){
    const b=add(p,'section','of-banner');
    const text=add(b,'div','of-banner-copy');
    add(text,'div','of-cap',label);add(text,'strong','of-number',value);
    if(description)small(text,description);
    if(action)btn(b,actionText,action,'of-lime',kind);
    return b;
  }
  function paginate(p,items,draw,empty=ktUIText('Keine passenden Einträge.')){
    if(!items.length){add(p,'p','of-empty',empty);return}
    const list=add(p,'div','of-rows');let limit=0;
    const more=btn(p,ktUIText('Mehr anzeigen'),()=>next(),'of-more');
    function next(){
      for(const item of items.slice(limit,limit+25))draw(list,item);
      limit+=25;more.hidden=limit>=items.length;
      more.textContent=ktUIText('Weitere anzeigen · ')+Math.max(0,items.length-limit);
    }
    next();
  }
  function txRow(p,t,fn,extra){
    const detail=extra||t.category||txKind[t.kind];
    return row(p,artist(t),[date(t.date),label(t.account),detail==='Uncategorized'?ktUIText('Ohne Kategorie'):detail].filter(Boolean).join(' · '),
      signed(t.amount,t.currency),fn,t.status==='review'?'clock':t.amount>0?'wallet':'card',t.status==='review'?'of-open':t.amount>0?'of-plus':'');
  }
  function route(where){
    if(where==='documents')return documents.list();
    if(where==='planning')return plan.list();
    if(where==='accounts')return balances();
    journal();
  }
  function journal(){
    const p=start('journal'),rows=current.rows,review=rows.filter(t=>t.status==='review'),pending=rows.filter(t=>t.status==='pending');
    banner(p,ktUIText('Zur Prüfung'),review.length+' '+(review.length===1?ktUIText('Buchung'):ktUIText('Buchungen')),
      pending.length+ktUIText(' vorgemerkt · ')+rows.filter(t=>t.status==='booked').length+ktUIText(' gebucht'),
      ktUIText('Buchung erfassen'),()=>manual(), 'plus');
    const layout=add(p,'div','of-layout');
    const main=box(layout,ktUIText('Umsätze')),controls=add(main,'div','of-tx-controls');
    const search=field(controls,ktUIText('Suche'),txFilter.q,'search',ktUIText('Händler, Kategorie, Betrag'));
    const filter=picker(controls,ktUIText('Auswahl'),[['review',ktUIText('Zur Prüfung')],['all',ktUIText('Alle aktiven')],['booked',ktUIText('Gebucht')],['automatic',ktUIText('Automatisch zugeordnet')],['manual',ktUIText('Manuell bearbeitet')],['pending',ktUIText('Vorgemerkt')],['ignored',ktUIText('Ausgeschlossen')]],txFilter.status);
    const options=details(controls,ktUIText('Konto & Prüfgrund'));options.open=!!txFilter.account||!!txFilter.reason||!!txFilter.month;
    const months=Array.from(new Set(rows.map(t=>t.date.slice(0,7)))).sort().reverse();
    const month=picker(options,ktUIText('Zeitraum'),[['',ktUIText('Alle Monate')],...months.map(m=>[m,m.slice(5)+'.'+m.slice(0,4)])],txFilter.month||'');
    const acct=picker(options,ktUIText('Konto'),[['',ktUIText('Alle Konten')],...accountItems()],txFilter.account);
    const reason=picker(options,ktUIText('Prüfgrund'),[['',ktUIText('Alle Gründe')],...Object.entries(reasons).filter(([k])=>rows.some(t=>t.reasons.includes(k)))],txFilter.reason);
    btn(main,ktUIText('Kontoauszug abgleichen'),()=>exportsView.open(),'link of-compare','upload');
    const share=details(main,ktUIText('Auswahl exportieren'));share.classList.add('of-export-help');
    const totals=small(share,'');
    const format=picker(share,ktUIText('Dateiformat'),[['csv',ktUIText('CSV · Tabelle')],['json',ktUIText('JSON · Daten')]]);
    const neutral=check(share,ktUIText('Kontokürzel durch neutrale Namen ersetzen'));
    const names=check(share,ktUIText('Händlernamen einschließen'));
    small(share,ktUIText('Lokale, unverschlüsselte Datei mit Kontokürzeln, Beträgen in Cent, Währung, Kategorien und Status. Der Downloadordner kann synchronisiert werden.'));
    let selection=[];
    const download=btn(share,ktUIText('Datei sichern'),()=>{
      guard(alive()&&share.isConnected&&selection.length>0,ktUIText('Bitte die Auswahl aktualisieren.'));
      if(!confirm(selection.length+ktUIText(' Buchungen ')+(names.checked?ktUIText('mit'):ktUIText('ohne'))+ktUIText(' Händlernamen unverschlüsselt auf diesem Gerät speichern?')))return;
      guard(alive()&&share.isConnected,ktUIText('Sitzung abgelaufen.'));
      const file=format.value;
      const aliases=new Map();
      const exported=neutral.checked?selection.map(row=>{
        if(!aliases.has(row.account))aliases.set(row.account,'account_'+(aliases.size+1));
        return {...row,account:aliases.get(row.account)};
      }):selection;
      window.pfDownload(window.KonturExchange.journal(exported,current.today,file,names.checked),
         'kontur-buchungen-'+current.today+'.'+file,file==='json'?'application/json':'text/csv');
      names.checked=false;
    },'compact');
    const grouped=add(main,'div','of-groups'),result=add(main,'div');
    const draw=()=>{
      txFilter={q:search.value,status:filter.value,account:acct.value,reason:reason.value,month:month.value};
      const q=fold(search.value);
      const filtered=rows.filter(t=>(
        filter.value==='all'?t.status!=='ignored':filter.value==='manual'?(t.changed||t.manual)&&t.status!=='ignored':
        filter.value==='automatic'?t.automatic&&t.status==='booked':t.status===filter.value)&&
        (!acct.value||t.account===acct.value)&&(!reason.value||t.reasons.includes(reason.value))&&
        (!month.value||t.date.startsWith(month.value+'-'))&&
        (!q||fold([artist(t),t.category,t.date,date(t.date),decimal(t.amount),label(t.account)].join(' ')).includes(q)));
      selection=filtered;totals.textContent=filtered.length+(filtered.length===1?ktUIText(' Buchung'):ktUIText(' Buchungen'))+ktUIText(' in dieser Auswahl.');
      download.disabled=!filtered.length;names.checked=false;
      grouped.replaceChildren();
      if(filter.value==='review'&&current.groups?.length){
        const available=new Map(filtered.map(t=>[t.id,t]));
        const sets=current.groups.map(g=>g.map(key=>available.get(key)).filter(Boolean)).filter(g=>g.length>1);
        if(sets.length){
          small(grouped,ktUIText('Gemeinsam prüfen'));
          for(const group of sets){
            const t=group[0];
            row(grouped,artist(t),label(t.account)+' · '+(t.amount<0?ktUIText('Abgänge'):ktUIText('Eingänge'))+' · '+t.currency,
              group.length+ktUIText(' Buchungen'),()=>reviewGroup(group),'transfer','of-open');
          }
          small(grouped,ktUIText('Die einzelnen Buchungen findest du auch in der Liste.'));
        }
      }
      result.replaceChildren();small(result,filtered.length+ktUIText(' Treffer'),'of-count');
      paginate(result,filtered,(list,t)=>txRow(list,t,()=>edit(t.id),t.status==='review'?t.reasons.map(x=>reasons[x]).filter(Boolean)[0]||stateLabel[t.status]:
        t.status==='booked'?t.category:stateLabel[t.status]),filter.value==='review'&&!q&&!acct.value&&!reason.value?ktUIText('Keine Buchung wartet auf deine Prüfung.'):ktUIText('Keine passenden Buchungen.'));
    };
    controls.addEventListener('input',draw);controls.addEventListener('change',draw);draw();
    const aside=add(layout,'aside');
    const auto=box(aside,ktUIText('Automatik'));
    tag(auto,current.paused?ktUIText('Pausiert'):ktUIText('Aktiv'),current.paused);
    small(auto,ktUIText('Eindeutige Fälle werden nach deinen Regeln geprüft. Manuelle Zuordnungen behalten Vorrang.'));
    btn(auto,ktUIText('Kategorien & Regeln'),()=>plan.group('rules'),'','settings');
    btn(auto,current.paused?ktUIText('Automatik fortsetzen'):ktUIText('Automatik pausieren'),()=>commit({op:'pause',paused:!current.paused},journal),'link');
    const eligible=rows.filter(t=>t.automatic&&t.status==='booked'&&!t.changed&&!t.manual&&!t.conflict&&
      !current.allocations.some(a=>a.transaction===t.id)&&!current.plan.recurring.some(s=>s.matched_id===t.id));
    if(eligible.length){
      const advanced=details(auto,ktUIText('Zuordnungen zurückstellen'));
      small(advanced,ktUIText('Beleg- und Terminzuteilungen bleiben erhalten. Zurückgestellte Einträge zählen erst nach erneuter Prüfung.'));
      btn(advanced,ktUIText('Zurückstellen & pausieren'),async()=>{
        if(confirm(eligible.length+ktUIText(' automatische Zuordnungen zur Prüfung zurückstellen und die Automatik pausieren?')))await commit({op:'pause',paused:true,reopen:true},journal);
      },'link danger');
    }
    row(box(aside,ktUIText('Abgleich')),ktUIText('Offene Belege'),ktUIText('Rechnungen & Gutschriften'),current.receipts.open,()=>documents.list(),'file');
    btn(aside,ktUIText('Zur Finanzübersicht'),reports,'link','chart');
  }
  function reviewGroup(group){
    const t=group[0],p=start('journal',ktUIText('Gemeinsam prüfen'),journal);
    const panel=box(p,artist(t),[label(t.account),source(t),t.currency].join(' · '));
    hint(panel,ktUIText('Wähle nur Buchungen, die laut Original denselben Zweck haben. Die übrigen bleiben offen. Ein ähnlicher Name allein genügt nicht.'));
    const picks=[];
    const n=add(panel,'strong','of-group-count');
    const candidates=add(panel,'div','of-group-list');
    for(const item of group){
      const pick=check(candidates,date(item.date)+' · '+signed(item.amount,item.currency));
      picks.push({item,pick});
    }
    const valid=Object.entries(txKind).filter(([k])=>k==='purchase'?t.amount<0:k==='income'||k==='refund'?t.amount>0:true);
    const reason=[...new Set(t.reasons.map(x=>reasons[x]).filter(Boolean))].join(' · ');
    if(reason)small(panel,reason);
    const kind=picker(panel,ktUIText('Gemeinsame Buchungsart'),[['',ktUIText('Bitte auswählen')],...valid]);
    const cat=category(panel,ktUIText('Gemeinsame Kategorie (optional)'));
    const verified=check(panel,ktUIText('Auswahl einzeln am Original geprüft. Keine Buchung wird doppelt erfasst.'));
    const selected=()=>picks.filter(x=>x.pick.checked).map(x=>x.item);
    small(panel,ktUIText('Du kannst 2 bis 25 Einträge gemeinsam zuordnen. Nur die Auswahl ändert sich.'));
    const payload=()=>{
      const rows=selected();
      guard(rows.length>1&&rows.length<=25,ktUIText('Wähle 2 bis 25 Buchungen aus.'));
      guard(verified.checked,ktUIText('Bitte die Auswahl erst mit dem Original vergleichen.'));
      return {op:'assign_group',ids:rows.map(t=>t.id),kind:clean(kind),evidence:true,...(cat.value.trim()?{category:cat.value.trim()}:{})};
    };
    const show=btn(panel,ktUIText('Auswahl prüfen'),async()=>{
      const cmd=payload();
      const v=await preview(cmd);
      if(!alive()||!panel.isConnected||JSON.stringify(payload())!==JSON.stringify(cmd))return;
      guard(v.count===cmd.ids.length&&v.changes.every(c=>cmd.ids.includes(c.id)&&c.kind===cmd.kind&&c.status==='booked'),
        ktUIText('Die Vorschau hat sich geändert. Bitte neu laden.'));
      results.replaceChildren();
      add(results,'h3','',v.count+ktUIText(' Buchungen als „')+txKind[cmd.kind]+'“');
      if(['transfer','repayment'].includes(cmd.kind))small(results,ktUIText('Bleibt außerhalb der Einnahmen und Ausgaben.'));
      for(const x of selected()){
        const change=v.changes.find(c=>c.id===x.id);
        row(results,date(x.date),change.category==='Uncategorized'?ktUIText('Ohne Kategorie'):change.category,signed(x.amount,x.currency));
      }
      btn(results,ktUIText('Auswahl verbindlich zuordnen'),()=>{
        guard(JSON.stringify(payload())===JSON.stringify(cmd),ktUIText('Bitte die Vorschau erneuern.'));
        return commit(cmd,journal,cmd.ids.length+ktUIText(' Buchungen zugeordnet. Einzeln rückgängig unter „Manuell bearbeitet“.'));
      },'primary','check');
      results.scrollIntoView({block:'nearest'});
    },'','eye');
    const results=add(panel,'div','of-preview');
    const update=event=>{
      results.replaceChildren();
      if(event?.target!==verified)verified.checked=false;
      const s=selected(),sum=s.reduce((n,t)=>n+t.amount,0);
      n.textContent=s.length+ktUIText(' von ')+group.length+ktUIText(' ausgewählt')+(s.length&&Number.isSafeInteger(sum)?' · '+signed(sum,t.currency):'');
      show.hidden=!s.length;
      for(const x of picks)x.pick.disabled=s.length>=25&&!x.pick.checked;
    };
    for(const e of ['input','change'])panel.addEventListener(e,update);
    dirty(panel);update();
  }
  function edit(id){
    const t=current.rows.find(t=>t.id===id);if(!t)return journal();
    const p=start('journal',ktUIText('Buchung zuordnen'),journal);
    const blocked=t.conflict||t.status==='pending'||t.date>current.today||t.source==='enable'&&t.bank_status!=='BOOK'||!t.amount;
    const links=current.allocations.filter(a=>a.transaction===id);
    const series=current.plan.recurring.find(s=>s.matched_id===id);
    const layout=add(p,'div','of-layout');
    const card=box(layout,artist(t),date(t.date)+' · '+label(t.account)+' · '+source(t));
    add(card,'div','of-total',signed(t.amount,t.currency));
    tag(card,stateLabel[t.status],t.status!=='booked');
    if(t.changed||t.manual||t.automatic)tag(card,t.changed||t.manual?ktUIText('Manuell'):ktUIText('Automatisch'));
    if(t.status==='review'&&t.reasons.length)small(card,[...new Set(t.reasons.map(x=>reasons[x]).filter(Boolean))].join(' · '));
    const update=(mode,extra={})=>commit({op:'mark',id,mode,...extra},journal);
    if(blocked)hint(card,ktUIText('Die Quelle bestätigt diese Buchung noch nicht eindeutig. Sie bleibt außerhalb der Berechnung.'),true);
    else if(series||links.length)hint(card,ktUIText('Vor einer Änderung zunächst den verknüpften Beleg oder Termin lösen.'),true);
    else if(t.status!=='ignored'){
      const form=add(card,'div');
      const valid=Object.entries(txKind).filter(([k])=>k==='purchase'?t.amount<0:k==='income'||k==='refund'?t.amount>0:true);
      const kind=picker(form,ktUIText('Buchungsart'),[['',ktUIText('Bitte auswählen')],...valid],t.status==='review'&&t.kind==='other'?'':t.kind);
      const cat=category(form,ktUIText('Kategorie (optional)'),t.explicit&&!/^Rückfrage /.test(t.category)?t.category:'');
      small(form,ktUIText('Ohne Eingabe gilt die passende Kategorieregel. Umbuchungen und Tilgungen bleiben außerhalb der Ausgaben.'));
      const caution=!t.stable||t.reasons.some(r=>['source_review','no_stable_id','date_or_amount','overlap','possible_duplicate'].includes(r));
      const evidence=caution?check(form,ktUIText('Am Original geprüft und keine doppelte Buchung.')):null;
      btn(form,ktUIText('Zuordnung speichern'),()=>{
        guard(!evidence||evidence.checked,ktUIText('Bitte den Eintrag zuerst am Original prüfen.'));
        return update('assign',{kind:clean(kind),...(cat.value.trim()?{category:cat.value.trim()}:{}),...(evidence?{evidence:true}:{})});
      },'primary','check');
      dirty(form);
      if(t.status==='booked'&&!t.held)btn(card,ktUIText('Zur Prüfung zurückstellen'),()=>update('hold'),'link');
      btn(card,ktUIText('Als Dublette ausschließen'),()=>{
        if(confirm(ktUIText('Diese Buchung aus allen Summen ausschließen? Die Originaldaten bleiben erhalten.')))return update('ignore');
      },'link danger');
    }
    if(t.changed&&!links.length&&!series)btn(card,t.status==='ignored'?ktUIText('Buchung wiederherstellen'):ktUIText('Eigene Änderung zurücknehmen'),()=>{
      if(confirm(ktUIText('Den zuletzt geprüften Stand der Quelle wiederherstellen?')))return update('reset');
    });
    const aside=add(layout,'aside');
    if(t.source==='manual'&&t.status==='booked'&&!blocked&&!series&&!links.length&&!t.changed&&!accounts().find(a=>a.account===t.account)?.linked){
      btn(box(aside,ktUIText('Eigener Eintrag')),ktUIText('Buchungsdaten korrigieren'),leave(()=>manual(t)),'','settings');
    }
    const related=box(aside,ktUIText('Verknüpfungen'));
    if(series)row(related,series.name,ktUIText('Geplanter Termin'),date(series.matched_date),leave(()=>plan.group('recurring')),'calendar');
    for(const link of links){
      const doc=current.documents.find(d=>d.id===link.document);
      if(doc)row(related,doc.seller,ktUIText('Beleg'),money(link.amount,t.currency),leave(()=>documents.show(doc.id)),'file');
    }
    if(!series&&!links.length)small(related,ktUIText('Dieser Umsatz ist noch nicht verknüpft.'));
    if(t.status==='booked'&&['purchase','refund'].includes(t.kind)){
      btn(related,ktUIText('Beleg zuordnen'),leave(()=>documents.choose(t.id)),'','file');
    }
    if(t.status!=='pending'&&!blocked&&t.status!=='ignored')btn(related,ktUIText('Regel für Händler anlegen'),leave(()=>plan.editor('rules',-1,{exact:t.merchant,account:t.account,kind:t.kind})),'','settings');
    const possible=current.rows.filter(o=>o.id!==id&&o.status!=='ignored'&&o.currency===t.currency&&Math.abs(o.amount)===Math.abs(t.amount)&&Math.abs(Date.parse(o.date)-Date.parse(t.date))<=4*86400000);
    if(possible.length){
      const compare=box(aside,ktUIText('Ähnliche Beträge'),ktUIText('Gleicher Betrag innerhalb von vier Tagen. Bitte Verwendungszweck und Richtung vergleichen.'));
      paginate(compare,possible,(list,o)=>txRow(list,o,leave(()=>edit(o.id))));
    }
  }
  function manual(existing){
    const p=start('journal',existing?ktUIText('Eintrag korrigieren'):ktUIText('Buchung erfassen'),existing?()=>edit(existing.id):journal);
    const free=accounts().filter(a=>!a.linked);
    const card=box(p,ktUIText('Manueller Eintrag'),ktUIText('Nur für Konten ohne Bankabruf. Der erfasste Saldo bleibt unverändert.'));
    if(!free.length){btn(card,ktUIText('Konto ergänzen'),newAccount);return}
    const g=grid(card);
    const account=picker(g,ktUIText('Konto'),accountItems(free),existing?.account),day=field(g,ktUIText('Buchungsdatum'),existing?.date||current.today,'date');day.max=current.today;
    const merchant=field(g,ktUIText('Händler oder Bezeichnung'),existing?.merchant),kind=picker(g,ktUIText('Buchungsart'),Object.entries(txKind),existing?.kind);
    const direction=picker(g,ktUIText('Richtung'),[['out',ktUIText('Abgang')],['in',ktUIText('Eingang')]],existing?.amount>0?'in':'out');
    const value=numeric(g,ktUIText('Betrag'),Math.abs(existing?.amount)),cat=category(card,ktUIText('Kategorie (optional)'),existing?.explicit?existing.category:'');
    const update=()=>{
      direction.disabled=['purchase','refund','income'].includes(kind.value);
      if(direction.disabled)direction.value=kind.value==='purchase'?'out':'in';
    };
    kind.addEventListener('change',update);update();dirty(card);
    const verified=check(card,existing?ktUIText('Korrektur mit dem Original abgeglichen.'):ktUIText('Betrag, Datum und Konto geprüft. Der Eintrag fehlt im bisherigen Import.'));
    btn(card,ktUIText('Buchung speichern'),()=>{
      guard(verified.checked,ktUIText('Bitte vor dem Speichern den bisherigen Import abgleichen.'));
      return commit({op:'manual',...(existing?{id:existing.id}:{}),account:account.value,date:clean(day),merchant:clean(merchant),kind:kind.value,
        amount:amount(value)*(direction.value==='in'?1:-1),...(cat.value.trim()?{category:cat.value.trim()}:{})},id=>{txFilter.status='all';edit(id)});
    },'primary','check');
  }


  function newAccount(){
    const p=start('accounts',ktUIText('Konto ergänzen'),balances);
    const card=box(p,ktUIText('Manuelles Konto'),ktUIText('Verwende ein eindeutiges Kürzel ohne Kontonummer. Den Anzeigenamen und die Reihenfolge legst du unter „Verwalten“ fest.'));
    const alias=field(card,ktUIText('Kürzel'),'','text',ktUIText('z. B. bargeld')),kind=picker(card,ktUIText('Kontoart'),Object.entries(ui.kinds)),
      currency=picker(card,ktUIText('Währung'),ui.currencies,'EUR');
    alias.maxLength=48;
    small(card,ktUIText('Kleinbuchstaben, Bindestrich und Unterstrich sind erlaubt. Keine Bank-Zugangsdaten eingeben.'));
    dirty(card);
    btn(card,ktUIText('Konto anlegen'),()=>{
      const account=clean(alias).toLowerCase();
      guard(/^[a-z][a-z0-9_-]{1,47}$/.test(account)&&!/\d{5}/.test(account),ktUIText('Bitte ein gültiges Kürzel mit 2 bis 48 Zeichen wählen.'));
      return commit({op:'account',account,currency:currency.value,kind:kind.value},id=>balance(id));
    },'primary','plus');
  }
  function balances(){
    const p=start('accounts');
    const free=accounts().filter(a=>!a.linked);
    const missing=free.filter(a=>!a.as_of||current.summary.currencies[a.currency].unusable_balances.some(b=>b.account===a.account));
    banner(p,ktUIText('Ohne Bankabruf'),free.length+ktUIText(' Konten'),missing.length+ktUIText(' ohne aktuellen bestätigten Stand'),ktUIText('Konto ergänzen'),newAccount);
    const layout=add(p,'div','of-layout');
    const box1=box(layout,ktUIText('Manuelle Salden'));
    const observations=current.evidence||[];
    const browse=btn(box1,ktUIText('App-Nachweise'),evidence.list,'ev-browse','file');
    browse.setAttribute('aria-label',ktUIText('App-Nachweise'));
    add(browse,'span','',String(observations.length));
    for(const a of free){
      const warn=missing.includes(a);
      row(box1,label(a.account),[ui.kinds[a.kind],a.as_of?date(a.as_of):a.currency,warn?ktUIText('Prüfen'):ktUIText('Bestätigt')].join(' · '),
        a.as_of&&Number.isSafeInteger(a.balance)?money(a.balance,a.currency):ktUIText('Offen'),()=>balance(a.account),'wallet',warn?'of-open':'');
    }
    if(!free.length)small(box1,ktUIText('Noch keine manuellen Konten.'));
    const side=add(layout,'aside');
    if(current.proposals?.length){
      const proposed=box(side,ktUIText('Abrechnungen prüfen'),ktUIText('Die abgelesenen Salden erst nach Abgleich mit dem Original übernehmen.'));
      for(const x of current.proposals){
        const a=accounts().find(a=>a.account===x.account&&!a.linked);if(!a)continue;
        row(proposed,label(a.account),date(x.as_of),money(x.amount,a.currency),()=>{
          if(confirm(ktUIText('Stimmt der Saldo am angegebenen Stichtag mit der Originalabrechnung überein?')))return commit({op:'proposal',id:x.id},balances);
        },'file');
      }
    }
    const banks=box(side,ktUIText('Bankverbindungen'),ktUIText('Für verknüpfte Konten erfasst du den Ausgangssaldo mit Typ und Stichtag in der Finanzübersicht.'));
    btn(banks,ktUIText('Zu den Banksalden'),reports,'','bank');
    btn(banks,ktUIText('Namen & Reihenfolge'),manage,'link','settings');
    const age=box(side,ktUIText('Alter der Salden'),ktUIText('Ältere oder durch neue Buchungen überholte Salden fließen nicht in die Liquidität ein.'));
    const n=picker(age,ktUIText('Maximales Alter'),Array.from({length:32},(_,i)=>[String(i),i===0?ktUIText('Nur heute'):i===1?ktUIText('1 Tag'):i+ktUIText(' Tage')]),String(current.plan.max_age_days));
    dirty(age);btn(age,ktUIText('Frist speichern'),()=>commit({op:'age',days:Number(n.value)},balances),'','check');
  }
  function balance(id){
    const a=accounts().find(x=>x.account===id&&!x.linked);if(!a)return balances();
    const p=start('accounts',ktUIText('Saldo erfassen'),balances);
    const card=box(p,label(a.account),ui.kinds[a.kind]+' · '+a.currency);
    if(a.as_of)row(card,ktUIText('Bisheriger Stand'),date(a.as_of),money(a.balance,a.currency));
    const g=grid(card),value=numeric(g,ktUIText('Betrag in ')+a.currency,a.balance===null?undefined:Math.abs(a.balance));
    const sign=picker(g,ktUIText('Art'),a.kind==='loan'?[['-',ktUIText('Restschuld')]]:[['+',ktUIText('Guthaben')],['-',ktUIText('Schuld / Soll')]],a.kind==='loan'||a.balance<0?'-':'+');
    const when=field(g,ktUIText('Stichtag'),current.today,'date');when.max=current.today;if(a.as_of)when.min=a.as_of;
    const source=picker(g,ktUIText('Quelle'),[['statement',ktUIText('Abrechnung')],['app',ktUIText('Bestätigter Buchsaldo in der App')],['cash',ktUIText('Gezähltes Bargeld')]].filter(([k])=>k!=='cash'||a.kind==='cash'));
    hint(card,ktUIText('Nur einen belegten Stand eintragen. Ein verfügbarer Kreditrahmen oder ein noch offener Umsatz ist kein Guthaben.'));
    const ok=check(card,ktUIText('Ich habe Vorzeichen, Betrag und Stichtag geprüft.'));dirty(card);
    btn(card,ktUIText('Saldo bestätigen'),()=>{
      guard(ok.checked,ktUIText('Bitte zuerst den Stand mit deiner Quelle abgleichen.'));
      return commit({op:'balance',account:id,amount:amount(value,'zero')*(sign.value==='-'?-1:1),source:source.value,as_of:clean(when)},balances);
    },'primary','check');
    if(a.manual&&!a.edited&&!current.rows.some(t=>t.account===id)&&!current.plan.rules.some(r=>r.account===id)&&!current.plan.recurring.some(r=>r.account===id||r.debt===id)){
      btn(card,ktUIText('Leeres Konto entfernen'),()=>{
        if(confirm(ktUIText('Dieses ungenutzte manuelle Konto entfernen?')))return commit({op:'remove_account',account:id},balances);
      },'link danger');
    }
    if(a.edited)btn(card,ktUIText('Manuellen Stand zurücknehmen'),()=>{
      if(confirm(ktUIText('Deinen manuellen Stand entfernen und auf die letzte Importgrundlage zurückgehen?')))return commit({op:'reset_balance',account:id},balances);
    },'link danger');
  }
  const ctx={...ui,root,desk,accounts,accountItems,iso,currencies,label,txKind,source,artist,date,btn,small,box,grid,start,tag,row,field,picker,
    numeric,minorInput,amount,check,category,clean,dirty,leave,commit,banner,paginate,txRow,progress,route,edit,manual,attachment,preview,alive,
    receiptTitle,fold,signed,decimal,hint,statements,watchFile,independent:data.storage,openPlan:()=>plan.list()};
  const plan=window.pfPlanning(ctx),documents=window.pfReceipts(ctx),exportsView=window.pfExportReview(ctx);
  const evidence=window.pfEvidence({...ctx,supported:ui.currencies});
  if(area==='planning'&&['rules','recurring','goals','budgets'].includes(target?.group))return plan.group(target.group);
  if(area==='accounts'&&target?.evidence)return evidence.list(target.forAccount);
  if(area==='accounts'&&target?.position)return balance(target.position);
  if(area==='journal'&&target?.reviewAccount){
    guard(accounts().filter(a=>a.account===target.reviewAccount&&a.currency===target.currency).length===1,
      ktUIText('Das Konto hat sich geändert. Bitte die Übersicht neu laden.'));
    txFilter={...txFilter,account:target.reviewAccount,status:'review'};
    return journal();
  }
  if(area==='journal'&&target?.statementAccount){
    guard(accounts().some(a=>a.account===target.statementAccount&&a.currency===target.currency&&!!a.linked===target.linked),
      ktUIText('Konto oder Währung haben sich geändert. Bitte den Stand neu laden.'));
    return exportsView.open(target.statementAccount);
  }
  if(target?.file&&target.id?.startsWith('export/')&&area==='journal'){
    return exportsView.compare(target.file,target.id.slice(7)).catch(e=>{
      if(alive()){exportsView.open();note(e.message||ktUIText('Bitte Datei prüfen.'),'error')}
    });
  }
  if(target?.file&&area==='documents'){
    const row=target.id.startsWith('tx/')?target.id.slice(3):null;
    if(!row&&target.id!=='new')return documents.show(target.id,target.file);
    return documents.capture(target.file,row).catch(()=>{
      if(alive()){documents.list();note(ktUIText('Das Foto oder PDF konnte nicht gelesen werden. Bitte die Datei und Größe prüfen.'),'error')}
    });
  }
  if(target&&area==='journal'){
    const matches=current.rows.filter(t=>t.account===target.account&&t.date===target.date&&t.currency===target.currency&&t.amount===target.amount);
    if(matches.length===1&&matches[0].status===target.status&&matches[0].merchant===target.merchant)return edit(matches[0].id);
    txFilter={status:'all',q:decimal(target.amount),account:target.account,reason:''};
    notice=ktUIText('Bitte die passende Buchung anhand von Datum und Händler auswählen.');
  }
  route(area);
};
