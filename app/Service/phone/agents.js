'use strict';
var ktUIText=globalThis.KonturText || String;
// The paired owner's control surface. No profile, report, query or access key
// enters a URL, external asset request, analytics stream or browser storage.
window.pfAgents=function({root,current,initial,alive,preview,binding,save,remoteUrl,reload,manage,desk,files,balance,ui}){
  const {add,button,input,guard,displayTime:date,accountLabel:label,money,kinds,bankBadge,leaveEditor}=ui;
  const panels={agents:ktUIText('Zugriff'),sources:ktUIText('Quellen'),rules:ktUIText('Regeln'),health:ktUIText('Prüfung'),audit:ktUIText('Protokoll'),extensions:ktUIText('Werkzeuge')};
  const states={active:ktUIText('Aktiv'),paused:ktUIText('Pausiert'),expired:ktUIText('Abgelaufen'),changed:ktUIText('Zuordnung prüfen'),disabled:ktUIText('Gesperrt')};
  const flagNames={paused:ktUIText('Abruf pausiert'),expired:ktUIText('Freigabe abgelaufen'),stale:ktUIText('Abruf veraltet'),direction:ktUIText('Buchungsrichtung offen'),
    gap:ktUIText('Frühere Buchung fehlt'),duplicate:ktUIText('Mögliche Dublette'),unconfirmed:ktUIText('Buchsaldo offen'),discrepancy:ktUIText('Salden weichen ab'),
    balance_stale:ktUIText('Saldo veraltet'),newer_bookings:ktUIText('Neuere Buchungen'),provider_error:ktUIText('Abruf fehlgeschlagen'),
    incomplete:ktUIText('Buchungen unvollständig'),currency:ktUIText('Währung offen'),reconnect:ktUIText('Kein aktiver Abruf'),available_only:ktUIText('Nur verfügbarer Betrag'),
    empty:ktUIText('Kein Saldo geliefert'),undated:ktUIText('Stichtag fehlt'),unsupported:ktUIText('Unklarer Saldotyp'),forbidden:ktUIText('Saldo nicht freigegeben'),
    other_currency:ktUIText('Andere Währung'),future:ktUIText('Saldo in der Zukunft'),ambiguous:ktUIText('Mehrere Salden')};
  const help={get_accounts:ktUIText('Kürzel, Art und Währung'),get_balances:ktUIText('Buchsalden und getrennte Beobachtungen'),
    get_transactions:ktUIText('Einzelne Buchungen und Kategorien'),get_cashflow:ktUIText('Einnahmen, Ausgaben und Erstattungen'),
    get_recurring_expenses:ktUIText('Geplante regelmäßige Belastungen'),get_subscriptions:ktUIText('Bestätigte Abos und mögliche Serien'),
    get_net_worth:ktUIText('Summe der ausgewählten Konten je Währung'),get_debts:ktUIText('Schulden und belegte Kreditkonditionen'),
    get_receipts:ktUIText('Vollständig zugeordnete Belegdaten ohne Dateien'),get_data_quality:ktUIText('Aktualität, Lücken und offene Einträge'),
    simulate_cashflow:ktUIText('Prognose mit Anfangswert und Testbetrag'),compare_periods:ktUIText('Zwei gleich lange Zeiträume')};
  const all=current.sources, tools=current.catalog.map(t=>({...t,title:ktUIText(t.title)})), site=current.profiles.find(p=>p.id==='site');
  const issues=x=>x.review>0||x.flags.length;
  const todo=all.filter(issues), count=all.reduce((n,a)=>n+a.review,0);
  const active=current.profiles.filter(p=>p.status==='active').length;
  const num=(n,s,p=globalThis.KonturLocale==='en-GB'?s+'s':s+'e')=>n+' '+(n===1?s:p);
  const datePlus=n=>new Date(Date.parse(current.version.day)+86400000*n).toISOString().slice(0,10);
  const title=k=>tools.find(t=>t.name===k)?.title??(k==='tools/list'?ktUIText('Werkzeugliste'):ktUIText('Unbekannte Anfrage'));
  const who=a=>a.name||label(a.account)||a.account;
  const icon=(p,key)=>p.append(window.pfIcon(key));
  const txt=(p,s)=>add(p,'p','ka-note',s);
  const small=(p,s)=>add(p,'small','',s);
  const box=(p,h)=>{const card=add(p,'section','ka-card');if(h)add(card,'h2','',h);return card};
  const buttons=p=>add(p,'div','ka-actions');
  const btn=(p,title,fn,kind='',symbol='')=>{
    const b=button(p,title,'ka-btn '+kind,fn);
    if(symbol)b.prepend(window.pfIcon(symbol));return b;
  };
  const jump=(p,head,sub,action,symbol='chevron')=>{
    const b=btn(p,'',action,'ka-row'),s=add(b,'span','ka-copy');
    add(s,'strong','',head);if(sub)small(s,sub);
    icon(b,symbol);return b;
  };
  const toolsBar=(p,t,description)=>{const c=add(p,'div','ka-heading');add(c,'h2','',t);if(description)txt(c,description);return c};
  const choose=(p,label,opts,selected)=>{
    const host=add(p,'label','ka-field',label),e=add(host,'select');e.setAttribute('aria-label',label);
    for(const [value,title] of opts){const o=add(e,'option','',title);o.value=value}
    if(selected!=null)e.value=String(selected);return e;
  };
  const check=(p,name,desc,on)=>{
    const l=add(p,'label','ka-select'),e=add(l,'input');e.type='checkbox';e.checked=!!on;e.setAttribute('aria-label',name);
    const s=add(l,'span','ka-copy');add(s,'strong','',name);if(desc)small(s,desc);return e;
  };
  const status=(p,s,ok)=>add(p,'span','ka-status '+(ok?'ka-green':''),s);
  const line=(p,name,value)=>{const r=add(p,'div','ka-tr');add(r,'span','',name);add(r,'strong','',value);return r};
  const badge=(p,key)=>{const b=add(p,'div','ka-glyph');icon(b,key);return b};
  let section,main;
  function leave(fn){return ()=>{if(leaveEditor())return fn()}}
  function draw(sectionKey,sub){
    section=sectionKey;root.replaceChildren();delete root.dataset.pfDirty;window.scrollTo(0,0);
    const h=add(root,'div','ka-header'),text=add(h,'div');
    if(sub)btn(text,ktUIText('Zurück'),leave(()=>open('agents')),'ka-back','arrow');
    else small(text,ktUIText('Cumulus  /  Nur lesen'));
    add(text,'h1','',sub||ktUIText('Agenten'));
    if(!sub){
      const reloadBtn=btn(h,'',()=>reload(section),'ka-icon','refresh');reloadBtn.setAttribute('aria-label',ktUIText('Zugriffe aktualisieren'));
      const nav=add(root,'nav','ka-tabs');nav.setAttribute('aria-label',ktUIText('Agenten verwalten'));
      for(const [k,t] of Object.entries(panels)){
        const b=btn(nav,t,()=>open(k));if(k===section)b.setAttribute('aria-current','page');
      }
      const currentTab=nav.querySelector('[aria-current]');
      if(currentTab)nav.scrollLeft=Math.max(0,currentTab.offsetLeft-nav.offsetLeft-18);
    }
    main=add(root,'div','ka-layout');
    const lead=add(main,'div','ka-lead'),aside=add(main,'aside','ka-side');
    return [lead,aside];
  }
  function open(k){
    const [lead,side]=draw(k);
    return ({agents:profiles,sources,rules,health,audit,extensions})[k](lead,side);
  }
  function profileCard(p,g){
    const card=box(p),head=add(card,'div','ka-id');
    badge(head,g.id==='site'?'agents':'shield');
    const info=add(head,'div','ka-copy');
    add(info,'h2','',g.name);small(info,g.id==='site'?ktUIText('ChatGPT · gemeinsame Verbindung'):(g.remoteUntil?'Cloud · ':'MCP · ')+g.fingerprint.slice(0,10));
    status(head,states[g.status],g.status==='active');
    const meta=add(card,'div','ka-meta');
    for(const t of [num(g.accounts.length,ktUIText('Konto'),ktUIText('Konten')),num(g.tools.length,ktUIText('Werkzeug')),ktUIText('Bis ')+date(g.until)])add(meta,'span','',t);
    const tags=[g.names&&ktUIText('Namen'),g.debts&&ktUIText('Kreditdetails'),g.receipts&&ktUIText('Belegdaten')].filter(Boolean);
    if(g.assets?.length)tags.push(num(g.assets.length,ktUIText('eigene Bewertung'),ktUIText('eigene Bewertungen')));
    txt(card,(tags.length?tags.join(' · '):ktUIText('Ohne Händlernamen, Kreditdetails und Belege')));
    const b=buttons(card);
    if(g.status==='active')btn(b,ktUIText('Ansicht testen'),()=>test(g),'','eye');
    btn(b,ktUIText('Bearbeiten'),()=>editor(g),'','settings');
    if(g.status==='active'||g.status==='paused')btn(b,g.active?ktUIText('Pausieren'):ktUIText('Fortsetzen'),()=>{
      if(confirm(g.active?ktUIText('Lesezugriff für dieses Profil vorübergehend sperren?'):ktUIText('Zugriff mit den gespeicherten Rechten wieder freigeben?')))
        return save({task:g.active?'pause':'resume',id:g.id},'agents');
    });
    btn(b,ktUIText('Widerrufen'),()=>{if(confirm(ktUIText('Zugriff von „')+g.name+ktUIText('“ widerrufen? Der Client erhält keine neuen Daten. Bereits abgerufene Daten können beim Anbieter verbleiben.')))return save({task:'revoke',id:g.id},'agents')},'ka-danger');
  }
  // A fixed, text-only projection for apps without a compatible connector.
  // Do not interpolate account identifiers, categories, labels or provider text.
  function summaryText(data){
    guard(data?.coverage==='observed_only'&&data.unit==='minor'&&Array.isArray(data.currencies)&&data.currencies.length);
    const lines=[ktUIText('Ausgabenvergleich · ausgewählte Konten'),
      ktUIText('Nur erfasste Buchungen. Bei Lücken keine vollständige Aussage möglich. Währungen getrennt betrachten.')];
    for(const {currency,current,previous,flags} of data.currencies){
      guard(/^[A-Z]{3}$/.test(currency)&&Array.isArray(flags));
      lines.push('',currency+(flags.length?ktUIText(' · Datenqualität prüfen'):''));
      for(const part of [current,previous]){
        const {from,to,purchases,refunds,spending,unresolved,included,excluded}=part;
        guard([from,to].every(v=>/^\d{4}-\d{2}-\d{2}$/.test(v))&&
          [purchases,refunds,spending,unresolved,included,excluded].every(Number.isSafeInteger));
        lines.push(from+ktUIText(' bis ')+to);
        if(included===0)lines.push(ktUIText('Keine auswertbaren Einträge. Die Ausgaben sind unbekannt.'));
        else lines.push(ktUIText('Käufe ')+money(purchases,currency)+ktUIText(' · Erstattungen ')+money(refunds,currency)+ktUIText(' · Nettoausgaben ')+money(spending,currency));
        lines.push(unresolved+ktUIText(' ungeklärt oder vorgemerkt · ')+excluded+ktUIText(' weitere ausgenommen'));
      }
    }
    return lines.join('\n');
  }
  function once(){
    const [p,s]=draw('agents',ktUIText('Einmaliger Vergleich'));
    const card=box(p,ktUIText('Konten auswählen'));
    txt(card,ktUIText('Für Gemini und andere Chats ohne Connector. Du siehst den gesamten Text vor dem Kopieren. Es entsteht kein dauerhafter Zugriff.'));
    const picks=all.filter(a=>a.kind!=='loan').map(a=>[a.account,check(card,who(a),a.account+' · '+a.currency,false)]);
    const days=choose(card,ktUIText('Zeitraum'),[[7,ktUIText('7 Tage')],[30,ktUIText('30 Tage')],[90,ktUIText('90 Tage')]],30);
    const out=box(s,ktUIText('Vergleich mit dem Vorzeitraum'));
    txt(out,ktUIText('Enthalten sind Käufe, Erstattungen und Hinweise zur Datenqualität. Kontonamen, Salden, Einkünfte und einzelne Buchungen bleiben privat.'));
    const result=add(out,'div','ka-once');result.setAttribute('aria-live','polite');
    let seq=0;
    const selected=()=>picks.filter(([,check])=>check.checked).map(([name])=>name);
    const load=btn(buttons(card),ktUIText('Vergleich anzeigen'),async()=>{
      const request=++seq,accounts=selected(),span=Number(days.value);
      guard(alive()&&accounts.length&&[7,30,90].includes(span));
      result.replaceChildren();
      const name='compare_periods';
      const data=await preview({name,scope:{accounts,assets:[],tools:[name],names:false,receipts:false,debts:false},
        args:{from_date:datePlus(1-span),to_date:current.version.day}});
      if(request!==seq||!alive()||!result.isConnected)return;
      const text=summaryText(data);
      add(result,'pre','',text);
      const msg=txt(result,ktUIText('Die Zwischenablage kann mit anderen Geräten synchronisiert werden. Nach dem Einfügen sieht dein Anbieter diese Summen.'));
      const copy=btn(buttons(result),ktUIText('Vergleich kopieren'),async()=>{
        guard(request===seq&&alive()&&copy.isConnected);
        if(!confirm(ktUIText('Die angezeigten Finanzdaten in die Zwischenablage kopieren? Es wird nichts automatisch gesendet.')))return;
        guard(request===seq&&alive()&&copy.isConnected);
        try{await navigator.clipboard.writeText(text)}
        catch{guard(false,ktUIText('Kopieren nicht möglich. Prüfe die Berechtigung für die Zwischenablage.'))}
        msg.textContent=ktUIText('Kopiert. Füge den Text in deinem persönlichen Chat ein und überschreibe anschließend die Zwischenablage.');
      },'primary','copy');
      result.scrollIntoView({block:'nearest'});
    },'primary','eye');
    const reset=()=>{seq++;result.replaceChildren();load.disabled=!selected().length};
    card.addEventListener('change',reset);card.addEventListener('input',reset);reset();
  }
  function address(p){
    const host=add(p,'div','ka-endpoint');
    const button=btn(host,ktUIText('Serveradresse kopieren'),async()=>{
      guard(alive()&&button.isConnected);
      try{await navigator.clipboard.writeText(remoteUrl+'?forceFunctionRegion=eu-central-1')}
      catch{guard(false,ktUIText('Kopieren nicht möglich. Markiere die Serveradresse im Feld.'))}
      note.textContent=ktUIText('Serveradresse kopiert.');
    },'','copy');
    const details=add(host,'details','ka-detail');
    add(details,'summary','',ktUIText('Adresse anzeigen'));
    add(details,'code','',remoteUrl+'?forceFunctionRegion=eu-central-1');
    const note=small(host,'');note.setAttribute('role','status');
  }
  function connect(p){
    const panel=box(p);panel.classList.add('ka-service');
    const head=add(panel,'div','ka-id');badge(head,'shield');
    const h=add(head,'div','ka-copy');add(h,'h2','',ktUIText('Ohne Mac'));small(h,ktUIText('Remote MCP · Nur lesen'));
    txt(panel,ktUIText('Claude und andere Clients mit API-Schlüssel. Nutze ausschließlich deinen persönlichen Account. Trage zuerst die Serveradresse beim Anbieter ein. Erstelle anschließend hier den Zugang.'));
    const actions=buttons(panel);
    btn(actions,ktUIText('Cloud-Zugang erstellen'),()=>editor(null,false,true),'primary','plus');
    address(panel);
    const how=add(panel,'details','ka-detail');
    add(how,'summary','',ktUIText('So verbindest du deinen Agenten'));
    txt(how,ktUIText('Claude im persönlichen Webkonto → Connectors → „+ Add“ → „Add custom connector“. Serveradresse einfügen. „API key“ und „Authorization: Bearer“ wählen. Nur den Schlüssel ohne Präfix einfügen. In der Claude-App mit demselben Konto im Chat unter „+“ → „Connectors“ aktivieren.'));
    txt(how,ktUIText('ChatGPT und unterstützte Codex-Cloud-Aufgaben können ein bereits eingerichtetes privates Plugin nutzen. Eine lokale Codex-Sitzung läuft weiterhin auf ihrem Computer. Die mobile Gemini-App kann eigene Server mit API-Schlüssel derzeit nicht direkt einbinden.'));
    txt(how,ktUIText('Codex CLI unterstützt eine HTTPS-Adresse und bearer_token_env_var. Bei Gemini CLI nutze httpUrl und einen Authorization-Header aus einer geschützten Umgebungsvariable.'));
  }
  // Only the verifier goes to the owner endpoint. Never render the bearer,
  // put it in a URL, or retain it outside the one-time copy screen.
  async function pairRemote(command){
    const hex=bytes=>Array.from(bytes,x=>x.toString(16).padStart(2,'0')).join('');
    const random=n=>hex(crypto.getRandomValues(new Uint8Array(n)));
    command.id=random(16);
    let credential='ktr1_'+command.id+'_'+random(32);
    const material=new TextEncoder().encode('kontur-mcp/1/'+remoteUrl+'/'+credential);
    try{
      command.key='mcp1:'+hex(new Uint8Array(await crypto.subtle.digest('SHA-256',material)));
      guard(alive()&&root.isConnected);
      await save(command,'agents',()=>handover(command.name,command.until,credential));
    }finally{material.fill(0);credential=''}
  }
  function handover(name,until,secret){
    const [p,s]=draw('agents',ktUIText('Zugang erstellt'));
    const card=box(p,name);
    status(card,ktUIText('Aktiv bis ')+date(until),true);
    txt(card,ktUIText('Kopiere den Schlüssel jetzt direkt in das Feld „API key“ deines persönlichen Connectors. Bei „Authorization: Bearer“ das Wort Bearer weglassen.'));
    const info=txt(card,ktUIText('Beim Wechseln der App oder nach 90 Sekunden verschwindet die Kopieroption. Der Schlüssel ist danach nicht erneut abrufbar.'));
    info.setAttribute('role','status');
    const row=buttons(card);
    card.dataset.ktHandover='';
    const copy=btn(row,ktUIText('Schlüssel kopieren'),async()=>{
      guard(alive()&&copy.isConnected&&secret&&Date.now()<deadline,ktUIText('Die Zeit zum Kopieren ist abgelaufen.'));
      try{await navigator.clipboard.writeText(secret)}
      catch{guard(false,ktUIText('Zugriff auf die Zwischenablage fehlt. Erlaube das Kopieren in Safari oder widerrufe diesen Zugang.'))}
      clear(ktUIText('Kopiert. Jetzt im privaten Connector einfügen und die Zwischenablage danach überschreiben.'));
    },'primary','copy');
    const release=()=>{clear();return reload('agents')};
    btn(row,ktUIText('Fertig'),release);
    const back=root.querySelector('.ka-back');
    if(back)back.remove();
    const infoCard=box(s,ktUIText('Schlüssel verloren?'));
    txt(infoCard,ktUIText('Widerrufe diesen Zugang und lege ein neues Profil an. Ein Schlüssel ermöglicht bis zum Ablauf oder Widerruf die freigegebenen Abfragen. Niemals in einen Chat oder in eine URL einfügen.'));
    address(infoCard);
    const deadline=Date.now()+90000;
    const timer=setTimeout(()=>clear(ktUIText('Zeit abgelaufen. Ohne kopierten Schlüssel bitte den Zugang widerrufen.')),90000);
    const observer=new MutationObserver(()=>{if(!card.isConnected)clear()});
    const hide=()=>{if(document.hidden)clear()};
    const exit=()=>clear();
    function clear(message){
      secret='';
      clearTimeout(timer);observer.disconnect();
      document.removeEventListener('visibilitychange',hide);
      window.removeEventListener('pagehide',exit);
      delete card.dataset.ktHandover;copy.remove();infoCard.querySelector('.ka-endpoint')?.remove();if(message)info.textContent=message;
    }
    observer.observe(document.body,{subtree:true,childList:true});
    document.addEventListener('visibilitychange',hide);
    window.addEventListener('pagehide',exit);
  }
  function profiles(p,s){
    if(!site){
      const card=box(p);card.classList.add('ka-service');
      const info=add(card,'div','ka-id');badge(info,'agents');
      const header=add(info,'div','ka-copy');add(header,'h2','','ChatGPT');small(header,ktUIText('Private Verbindung'));
      const live=!current.hosted&&current.master&&current.legacyTools.length>0;
      status(info,live?ktUIText('Aktiv'):ktUIText('Gesperrt'),live);
      if(current.hosted)txt(card,ktUIText('Kein aktives Profil. Lege die Begrenzungen für diesen Zugang fest.'));
      else txt(card,live?ktUIText('Bisherige Freigabe für alle Konten mit ')+num(current.legacyTools.length,ktUIText('Werkzeug'),ktUIText('Werkzeugen'))+ktUIText('. Alle Nutzer dieses Zugangs teilen sich dieselben Rechte.'):
        ktUIText('Der Zugriff ist aus. Lege zuerst fest, welche Konten und Werkzeuge du freigeben möchtest.'));
      const bar=buttons(card);
      btn(bar,ktUIText('Konten und Rechte wählen'),()=>editor(null,true),'primary','shield');
      if(!current.hosted)btn(bar,ktUIText('Bisherige Rechte'),manage);
    }
    for(const g of current.profiles)profileCard(p,g);
    if(remoteUrl){
      connect(p);
      jump(box(p),ktUIText('Einmaliger Vergleich'),ktUIText('Gemini und andere Chats · Ausgaben ohne dauerhaften Zugriff'),once);
    }
    const addClient=box(p);
    const b=jump(addClient,ktUIText('MCP-Client verbinden'),ktUIText('Lokaler Client mit öffentlichem Kopplungscode'),()=>editor(null,false),'plus');
    b.classList.add('ka-new');
    txt(addClient,ktUIText('Für jeden Client ein eigener Schlüssel. Auf dem Mac kannst du das Profil direkt anlegen. Hier genügt der öffentliche Kopplungscode.'));
    const activeSite=!current.hosted&&current.master&&current.legacyTools.length>0;
    const board=box(s);board.classList.add('ka-board');
    small(board,ktUIText('Datenzugriff'));
    const n=active+(activeSite?1:0);
    add(board,'strong','ka-total',num(n,ktUIText('aktiver Zugang'),ktUIText('aktive Zugänge')));
    line(board,ktUIText('Konten im Bestand'),all.length);
    line(board,ktUIText('Buchungen zur Prüfung'),count);
    jump(board,ktUIText('Abrufe ansehen'),ktUIText('Individuelle Profile'),()=>open('audit'));
    const settings=box(s,'ChatGPT');
    txt(settings,ktUIText('Der Hauptschalter betrifft ausschließlich die gemeinsame ChatGPT-Verbindung. Lokale Profile bleiben unabhängig.'));
    btn(settings,current.master?ktUIText('ChatGPT sperren'):ktUIText('ChatGPT einschalten'),()=>{
      if(confirm(current.master?ktUIText('Alle Abrufe über die gemeinsame ChatGPT-Verbindung sperren?'):
        current.hosted?ktUIText('Das eingeschränkte ChatGPT-Profil aktivieren, sofern es gültig ist?'):ktUIText('Die bisherigen Rechte für alle Konten wieder aktivieren?')))return save({task:'master',enabled:!current.master},'agents');
    },current.master?'ka-danger':'');
    const side=box(s);jump(side,ktUIText('Werkzeugkatalog'),num(tools.length,ktUIText('Werkzeug'))+ktUIText(' · Vorschau'),()=>open('extensions'));
    jump(side,ktUIText('Datenqualität'),num(todo.length,ktUIText('Konto'),ktUIText('Konten'))+ktUIText(' mit Hinweisen'),()=>open('health'));
    txt(s,ktUIText('Nur Lesezugriff. Ein Modellanbieter kann freigegebene Daten verarbeiten. Zahlungen und Bankzugangsdaten sind ausgeschlossen.'));
  }
  function editor(g,hosted=g?.id==='site',remote=!!g?.remoteUntil){
    const [p,s]=draw('agents',g?ktUIText('Zugriff bearbeiten'):hosted?ktUIText('ChatGPT einrichten'):remote?ktUIText('Cloud-Zugang erstellen'):ktUIText('MCP-Client verbinden'));
    const card=box(p,ktUIText('Profil'));
    if(hosted)txt(card,ktUIText('Ein gemeinsames Profil für alle Aufrufe dieser ChatGPT-Verbindung. Die Freigabe gilt nur für deine Auswahl.'));
    if(remote){
      txt(card,ktUIText('Jeder mit dem Schlüssel kann die ausgewählten Daten lesen. Verwende für jeden Anbieter einen eigenen Zugang in deinem persönlichen Konto.'));
      if(!g){
        small(card,ktUIText('Bis zu 30 Kalendertage. Der Schlüssel lässt sich nach der Freigabe einmal kopieren. Hinterlege zuerst die Serveradresse.'));
        address(card);
      }else small(card,ktUIText('Dieser Schlüssel ist längstens bis ')+date(g.remoteUntil)+ktUIText(' gültig. Für einen neuen Schlüssel lege ein neues Profil an.'));
    }
    let code;
    if(!g&&!hosted&&!remote){
      code=input(card,ktUIText('Öffentlicher Kopplungscode'),'text','ka-pair');code.maxLength=172;code.placeholder='kontur1.…';
      small(card,ktUIText('Aus der Cumulus-App oder dem lokalen MCP-Client. Hier gehören ausschließlich öffentliche Kopplungscodes hinein.'));
    }
    const top=add(card,'div','ka-pair');
    const name=input(add(top,'div'),ktUIText('Profilname'),'text','ka-name');
    name.value=g?.name??(hosted?'ChatGPT':remote?'Claude':'');name.maxLength=40;name.placeholder=ktUIText('Mein Agent');
    const until=input(add(top,'div'),ktUIText('Gültig bis einschließlich'),'date','ka-expiry');
    until.min=current.version.day;until.max=g?.remoteUntil??datePlus(remote?29:365);until.value=g?.until??datePlus(remote?6:29);
    const permissions=box(p,ktUIText('Sensible Felder'));
    const names=check(permissions,ktUIText('Händler- und Plannamen'),ktUIText('Auch Suche nach Händler und Verkäufer im Beleg.'),g?.names);
    const debts=check(permissions,ktUIText('Kreditdetails'),ktUIText('Kreditkonten, Kartensalden und Konditionen.'),g?.debts);
    const receipts=check(permissions,ktUIText('Belegdaten'),ktUIText('Nur vollständig verknüpfte Belege. Ohne Dateien.'),g?.receipts);
    const accounts=box(p,ktUIText('Konten'));
    txt(accounts,ktUIText('Nur die hier ausgewählten Konten werden lesbar. Später hinzugefügte Konten bleiben privat.'));
    const picks=all.map(a=>{
      const e=check(accounts,who(a),a.account+' · '+kinds[a.kind]+' · '+a.currency,g?.accounts.includes(a.account));
      const pic=add(e.parentElement,'span','ka-institution');
      if(!bankBadge(pic,a))icon(pic,a.kind==='card'?'card':'wallet');
      e.before(pic);
      return [a,e];
    });
    const bulk=buttons(accounts);
    btn(bulk,ktUIText('Alle aktuellen Konten'),()=>{for(const [,e] of picks)if(!e.disabled)e.checked=true;refresh(true)});
    btn(bulk,ktUIText('Leeren'),()=>{for(const [,e] of picks)e.checked=false;refresh(true)});
    const toolCard=box(p,ktUIText('Werkzeuge'));
    txt(toolCard,ktUIText('Eine Vorauswahl ersetzt nur die Werkzeuge. Konten und sensible Felder wählst du selbst.'));
    const sets=[
      ['Status',['get_accounts','get_data_quality']],
      [ktUIText('Ausgaben'),['get_cashflow','compare_periods','get_recurring_expenses','get_subscriptions','get_data_quality']],
      [ktUIText('Liquidität'),['get_balances','get_cashflow','get_recurring_expenses','simulate_cashflow','get_data_quality']]
    ];
    const shortcuts=buttons(toolCard);
    const pickTools=tools.map(t=>[t.name,check(toolCard,t.title,help[t.name],g?g.tools.includes(t.name):['get_accounts','get_data_quality'].includes(t.name))]);
    for(const [label,list] of sets)btn(shortcuts,label,()=>{
      for(const [n,e] of pickTools)e.checked=!e.disabled&&list.includes(n);
      refresh(true);
    });
    const valuesCard=box(p,ktUIText('Eigene Bewertungen'));
    const values=(current.assets??[]).map(v=>[v,check(valuesCard,v.name,v.currency,(g?.assets??[]).includes(v.id))]);
    valuesCard.hidden=!values.length;
    if(values.length)txt(valuesCard,ktUIText('Nur mit „Nettovermögen“ und einem Konto derselben Währung. Bewertungen werden separat angezeigt. Dieselbe Anlage kann bereits in einem Bankkonto enthalten sein.'));
    const review=box(s,ktUIText('Freigabe'));review.classList.add('ka-review');
    const snapshot=add(review,'div'),output=add(review,'div','ka-preview');
    const quick=add(root,'nav','ka-steps');main.before(quick);quick.setAttribute('aria-label',ktUIText('Zum Abschnitt'));
    const steps=[[ktUIText('Profil'),card],[ktUIText('Konten'),accounts],[ktUIText('Werkzeuge'),toolCard],[ktUIText('Prüfen'),review]].map(([t,el])=>
      btn(quick,t,()=>el.scrollIntoView({block:'start'})));
    const bar=buttons(review);
    const draft=()=>({accounts:picks.filter(([,e])=>e.checked&&!e.disabled).map(([a])=>a.account),
      assets:values.filter(([,e])=>e.checked&&!e.disabled).map(([a])=>a.id),
      tools:pickTools.filter(([,e])=>e.checked&&!e.disabled).map(([n])=>n),names:names.checked,debts:debts.checked,receipts:receipts.checked});
    const accept=btn(bar,g?ktUIText('Änderungen freigeben'):ktUIText('Zugriff freigeben'),async()=>{
      const v=draft();
      guard(name.value.trim().length&&until.value>=until.min&&until.value<=until.max,ktUIText('Bitte einen Namen und ein gültiges Ablaufdatum eingeben.'));
      guard(v.accounts.length&&v.tools.length,ktUIText('Wähle mindestens ein Konto und ein Werkzeug.'));
      const command={task:'grant',id:g?.id??'site',name:name.value.trim(),until:until.value,scope:v};
      if(!g&&!hosted&&!remote){
        const m=/^kontur1\.([a-f0-9]{32})\.(04[a-f0-9]{128})$/.exec(code.value.trim());
        guard(m,ktUIText('Den vollständigen öffentlichen Kopplungscode aus dem MCP-Client einsetzen.'));
        command.id=m[1];command.key=m[2];
      }
      const more=[v.names&&ktUIText('Namen'),v.debts&&ktUIText('Kreditdetails'),v.receipts&&ktUIText('Belegdaten'),v.assets.length&&num(v.assets.length,ktUIText('Bewertung'),ktUIText('Bewertungen'))].filter(Boolean);
      if(!confirm('„'+command.name+ktUIText('“ bis ')+date(until.value)+ktUIText(' für ')+num(v.accounts.length,ktUIText('Konto'),ktUIText('Konten'))+ktUIText(' und ')+
        num(v.tools.length,ktUIText('Werkzeug'))+ktUIText(' freigeben? ')+(more.length?ktUIText('Enthalten sind ')+more.join(', ')+'. ':'')+
        (hosted?ktUIText('Der Zugriff ist auf deine Auswahl beschränkt.'):ktUIText('Der Client kann die freigegebenen Daten an seinen Anbieter senden.'))))return;
      if(!g&&remote){
        guard(remoteUrl&&window.isSecureContext&&typeof navigator.clipboard?.writeText==='function',ktUIText('Zum Kopieren des Schlüssels öffne die Seite in Safari über HTTPS.'));
        return pairRemote(command);
      }
      if(!g&&hosted)command.key=await binding();
      guard(alive());
      await save(command,'agents');
    },'primary','check');
    btn(bar,ktUIText('Abbrechen'),leave(()=>open('agents')));
    const refresh=event=>{
      if(event)root.dataset.pfDirty='yes';
      const block=(e,v)=>{e.disabled=v;if(v)e.checked=false};
      for(const [a,e] of picks)block(e,a.kind==='loan'&&!debts.checked);
      for(const [n,e] of pickTools)block(e,n==='get_debts'&&!debts.checked||n==='get_receipts'&&!receipts.checked);
      const canValue=pickTools.some(([id,t])=>id==='get_net_worth'&&t.checked);
      for(const [a,e] of values)block(e,!canValue||!picks.some(([b,c])=>c.checked&&a.currency===b.currency));
      const v=draft();snapshot.replaceChildren();output.replaceChildren();
      steps[1].textContent=ktUIText('Konten · ')+v.accounts.length;
      steps[2].textContent=ktUIText('Tools · ')+v.tools.length;
      line(snapshot,ktUIText('Konten'),v.accounts.length+' / '+all.length);
      line(snapshot,ktUIText('Werkzeuge'),v.tools.length+' / '+tools.length);
      if(v.assets.length)line(snapshot,ktUIText('Bewertungen'),v.assets.length);
      if(v.tools.includes('simulate_cashflow'))small(snapshot,ktUIText('Simulationen enthalten den Anfangssaldo der ausgewählten Zahlungskonten.'));
      if(v.tools.includes('get_net_worth'))small(snapshot,ktUIText('Bei einem einzigen Konto zeigt die Summe dessen Saldo.'));
      accept.disabled=!v.accounts.length||!v.tools.length;
      if(!accept.disabled)probe(output,{scope:v},v.tools);
      else txt(snapshot,ktUIText('Wähle mindestens ein Konto und ein Werkzeug.'));
    };
    p.addEventListener('input',refresh);p.addEventListener('change',refresh);refresh();
    txt(s,ktUIText('Auch einzelne Kontensummen können einen Saldo erkennen lassen. Kategorien und Kontokürzel gehören zu den freigegebenen Daten.'));
    if(hosted&&!current.master)txt(s,ktUIText('ChatGPT ist gesperrt. Nach dem Speichern musst du den Hauptschalter separat aktivieren.'));
  }
  function test(g){
    const [p,s]=draw('agents',ktUIText('Ansicht dieses Agents'));
    const view=box(p,g.name);txt(view,ktUIText('Die Antwort stammt aus derselben Abfrage wie der echte Abruf. Die Vorschau bleibt in deiner privaten Ansicht.'));
    probe(view,{id:g.id},g.tools);
    const permissions=box(s,ktUIText('Auswahl'));
    for(const alias of g.accounts){const a=all.find(a=>a.account===alias);if(a)line(permissions,who(a),a.currency)}
    for(const a of current.assets??[])if(g.assets?.includes(a.id))line(permissions,a.name,ktUIText('Bewertung · ')+a.currency);
    btn(permissions,ktUIText('Berechtigungen bearbeiten'),()=>editor(g),'','settings');
  }
  function probe(p,subject,names){
    const tool=choose(p,ktUIText('Werkzeug'),names.map(n=>[n,title(n)]));
    const values=add(p,'div','ka-args'),area=add(p,'div','ka-response');
    area.setAttribute('aria-live','polite');
    const scope=subject.scope||current.profiles.find(g=>g.id===subject.id);
    const subset=all.filter(a=>scope.accounts.includes(a.account));
    const units=[...new Set(subset.map(a=>a.currency))];
    const setup=()=>{
      values.replaceChildren();area.replaceChildren();
      const n=tool.value,today=current.version.day;
      const controls=add(values,'div','ka-options');
      const paged=n==='get_transactions'||n==='get_receipts',sim=n==='simulate_cashflow';
      const dates=paged||n==='get_cashflow'||n==='compare_periods';
      const account=!['get_accounts','get_net_worth','simulate_cashflow'].includes(n)&&subset.length>1?
        choose(controls,ktUIText('Konto im Test'),[['',ktUIText('Alle freigegebenen Konten')],...subset.map(a=>[a.account,who(a)+' · '+a.currency])]):null;
      const currency=units.length>1||sim?choose(controls,ktUIText('Währung im Test'),
        [...(sim?[]:[['',ktUIText('Alle Währungen')]]),...units.map(v=>[v,v])]):null;
      const days=dates||sim?choose(controls,sim?ktUIText('Ausblick'):ktUIText('Zeitraum im Test'),
        (sim?[30,60,90]:[7,30,90,180,365]).map(d=>[String(d),sim?d+ktUIText(' Tage'):ktUIText('Letzte ')+d+ktUIText(' Tage')]),sim||n==='compare_periods'?30:90):null;
      const state=n==='get_transactions'?choose(controls,ktUIText('Status im Test'),
        [['',ktUIText('Alle Buchungen')],['booked',ktUIText('Gebucht')],['pending',ktUIText('Vorgemerkt')],['review',ktUIText('Zu prüfen')]]):null;
      const term=n==='get_transactions'&&scope.names?input(controls,ktUIText('Händler im Test'),'text','ka-merchant'):null;
      if(term){term.maxLength=64;term.placeholder='Optional'}
      const delta=sim?input(controls,ktUIText('Einmaliger Betrag'),'text','ka-adjust'):null;
      if(delta){delta.placeholder=ktUIText('z. B. −120,00');delta.maxLength=14;delta.inputMode='text';small(controls,ktUIText('Minus für eine Ausgabe. Die Simulation speichert nichts.'))}
      const opt=add(values,'details');add(opt,'summary','',ktUIText('Eigene Parameter · JSON'));
      const node=add(opt,'textarea');node.setAttribute('aria-label',ktUIText('Parameter als JSON'));node.rows=3;node.spellcheck=false;
      txt(opt,ktUIText('Änderungen an den Feldern oben ersetzen eigene Parameter.'));
      let pending=0;
      const remove=()=>{pending++;area.replaceChildren()};
      const update=()=>{
        remove();
        if(currency&&account?.value){
          currency.value=subset.find(x=>x.account===account.value).currency;currency.disabled=true;
        }else if(currency)currency.disabled=false;
        const args={};
        if(account?.value)args.account=account.value;
        if(currency?.value)args.currency=currency.value;
        if(dates){args.from_date=datePlus(1-Number(days.value));args.to_date=today}
        if(paged)args.limit=5;
        if(state?.value)args.status=state.value;
        if(term?.value.trim())args.merchant=term.value.trim();
        if(sim){
          args.days=Number(days.value);
          const raw=delta.value.trim().replace(/\u2212/g,'-');
          const m=/^([+-]?)(\d{1,8})(?:[,.](\d{1,2}))?$/.exec(raw);
          const cents=m?(Number(m[2])*100+Number((m[3]||'').padEnd(2,'0')))*(m[1]==='-'?-1:1):0;
          const invalid=raw&&(!m||Math.abs(cents)>1000000000);
          delta.setAttribute('aria-invalid',String(!!invalid));
          if(invalid){txt(area,ktUIText('Einen Betrag mit höchstens zwei Nachkommastellen eingeben.'));node.value='';return}
          if(cents)args.adjustment=cents;
        }
        node.value=JSON.stringify(args,null,2);
      };
      controls.addEventListener('input',update);controls.addEventListener('change',update);
      node.addEventListener('input',remove);update();
      async function request(args,back=[]){
        const seq=++pending,before=node.value;
        area.replaceChildren();
        const data=await preview({...subject,name:n,args});
        if(seq!==pending||!alive()||!node.isConnected||n!==tool.value||node.value!==before)return;
        add(area,'small','',title(n)+' · '+date(data.as_of));
        const rows=data.accounts||data.balances||data.items||data.currencies||data.debts||[];
        for(const a of rows.slice(0,5)){
          const amount=a.amount??a.current?.net??a.owed??a.closing??a.last_charge??a.planned;
          const right=Number.isSafeInteger(amount)?money(amount,a.currency):a.flags?.length||a.reason?ktUIText('Prüfen'):
            'amount' in a||'owed' in a||'closing' in a?ktUIText('Kein Wert'):a.currency;
          const left=a.merchant??a.seller??a.name??a.account??a.date??a.currency;
          line(area,left,right);
          if(a.date)small(area,date(a.date)+(a.status==='pending'?ktUIText(' · Vorgemerkt'):a.status==='review'?ktUIText(' · Prüfen'):''));
          if(a.basis)small(area,(a.basis==='CLBD'||a.basis==='ITBD'?ktUIText('Buchsaldo · '):ktUIText('Referenz · '))+a.basis+(a.as_of?' · '+date(a.as_of):''));
          if(a.current)small(area,ktUIText('Einnahmen ')+money(a.current.income,a.currency)+ktUIText(' · Ausgaben ')+money(a.current.spending,a.currency));
          if(Number.isSafeInteger(a.change?.spending))small(area,ktUIText('Veränderung der Ausgaben ')+money(a.change.spending,a.currency));
          if(n==='get_subscriptions'){
            small(area,(a.status==='confirmed'?ktUIText('Bestätigtes Abo'):ktUIText('Mögliche Serie'))+' · '+(a.last_seen?ktUIText('Zuletzt am ')+date(a.last_seen):ktUIText('Planbetrag')));
            if(Number.isSafeInteger(a.change)&&a.change!==0)small(area,ktUIText('Preisänderung ')+(a.change>0?'+':'')+money(a.change,a.currency));
            if(a.next_90d)small(area,ktUIText('Geplant für ')+date(a.next_90d));
          }
          const ref=a.references?.[0];
          if(Number.isSafeInteger(ref?.amount)){
            const type=ref.status==='available_may_include_credit'?ktUIText('Verfügbar, ggf. inkl. Kredit'):
              ref.status==='derived_not_booked'?ktUIText('Abgeleitet'):ktUIText('Beobachtung');
            small(area,type+' · '+money(ref.amount,a.currency)+(ref.as_of?' · '+date(ref.as_of):''));
          }
          if(a.reason==='incomplete_or_restricted')small(area,ktUIText('Keine belastbare Berechnung mit dieser Datenlage oder Freigabe.'));
          if(a.review||a.pending)small(area,(a.review||0)+ktUIText(' zu prüfen · ')+(a.pending||0)+ktUIText(' vorgemerkt'));
          if(a.flags?.length)small(area,a.flags.map(f=>flagNames[f]??ktUIText('Daten prüfen')).join(' · '));
        }
        if(!rows.length)txt(area,ktUIText('Keine passenden Einträge.'));
        if(rows.length>5)small(area,ktUIText('Weitere Einträge in der vollständigen Antwort.'));
        if(paged&&Number.isInteger(data.total)&&data.total>0){
          const first=(args.offset||0)+1;
          small(area,rows.length?first+'–'+(first+rows.length-1)+ktUIText(' von ')+data.total:ktUIText('Keine weiteren Einträge.'));
          const b=buttons(area);
          if(back.length)btn(b,ktUIText('Vorherige Seite'),()=>request(back.at(-1),back.slice(0,-1)));
          if(Number.isInteger(data.next_offset))btn(b,ktUIText('Nächste Seite'),()=>request({...args,snapshot:data.snapshot,offset:data.next_offset},[...back,{...args,snapshot:data.snapshot}]));
        }
        const json=add(area,'details');add(json,'summary','',ktUIText('Vollständige Antwort'));
        add(json,'pre','',JSON.stringify(data,null,2));
      }
      btn(values,ktUIText('Vorschau laden'),()=>{
        let args;try{args=JSON.parse(node.value)}catch{}
        guard(node.value.length<=2000&&args&&Object.getPrototypeOf(args)===Object.prototype,
          delta&&!node.value?ktUIText('Betrag prüfen.'):ktUIText('Gültiges JSON-Objekt als Parameter verwenden.'));
        return request(args);
      },'','eye');
    };
    tool.onchange=setup;setup();
  }
  function infoRow(p,a){
    const row=add(p,'div','ka-id'),pic=add(row,'div','ka-institution');
    if(!bankBadge(pic,a))icon(pic,a.kind==='card'?'card':'wallet');
    const info=add(row,'span','ka-copy');add(info,'strong','',who(a));
    small(info,[kinds[a.kind],a.currency,a.account].join(' · '));return row;
  }
  function cadence(host,id,hours,mail){
    const bar=add(host,'div','ka-cadence');
    const opts=(mail?[24,48,72,0]:[6,12,24,0]).map(n=>[n,n?ktUIText('Alle ')+n+ktUIText(' Std.'):ktUIText('Pausiert')]);
    const pick=choose(bar,ktUIText('Abruf'),opts,hours);
    const commit=btn(bar,ktUIText('Übernehmen'),()=>{
      const n=Number(pick.value);
      if(n!==hours&&confirm(n?ktUIText('Für diese Quelle den Abstand auf ')+n+ktUIText(' Stunden setzen?'):ktUIText('Automatische Abrufe für diese Quelle pausieren? Die Bankfreigabe bleibt bestehen.')))
        return save({task:'cadence',account:id,hours:n},'sources');
    });
    commit.hidden=true;
    pick.onchange=()=>{commit.hidden=Number(pick.value)===hours};
  }
  function sources(p,s){
    const linked=all.filter(a=>a.linked),bank=box(p,'Open Banking');
    txt(bank,num(linked.length,ktUIText('Konto'),ktUIText('Konten'))+ktUIText(' · Enable Banking · Lesend'));
    for(const a of linked){
      const d=add(bank,'details','ka-detail'),head=add(d,'summary'),row=infoRow(head,a);
      status(row,a.frequency===0?ktUIText('Pausiert'):a.frequency+ktUIText(' Std.'),a.frequency!==0);
      line(d,ktUIText('Letzter Abruf'),a.checked?date(a.checked,true):ktUIText('Offen'));
      line(d,ktUIText('Freigabe bis'),a.expires?date(a.expires):ktUIText('Offen'));
      if(a.window)line(d,ktUIText('Letzter Zeitraum'),date(a.window.from)+' – '+date(a.window.through));
      if(a.flags.length)txt(d,a.flags.map(f=>flagNames[f]||ktUIText('Prüfen')).join(' · '));
      cadence(d,a.account,a.frequency,false);
    }
    if(!linked.length)txt(bank,ktUIText('Noch keine aktive Verbindung.'));
    txt(bank,ktUIText('Die Cloud prüft alle sechs Stunden, welche Konten fällig sind. Banklimits und auslaufende Freigaben haben Vorrang.'));
    const manual=box(p,ktUIText('Weitere Konten'));
    for(const a of all.filter(a=>!a.linked)){
      const row=infoRow(manual,a);
      status(row,num(a.rows,ktUIText('Eintrag'),ktUIText('Einträge')),false);
    }
    btn(manual,ktUIText('Konto oder Saldo erfassen'),()=>desk('accounts'),'','plus');
    const filesPanel=box(s,ktUIText('Abrechnungen'));
    for(const a of current.auxiliary){
      const card=add(filesPanel,'div','ka-aux'),mail=a.id==='$mail';
      add(card,'h3','',mail?'iCloud Mail':ktUIText('PayPal-Abgleich'));
      txt(card,mail?ktUIText('Advanzia-Abrechnungen aus dem freigegebenen Postfach.'):ktUIText('Zusatzdaten für den Abgleich bereits gebuchter Umsätze.'));
      status(card,!a.enabled?ktUIText('Aus'):a.frequency===0?ktUIText('Pausiert'):a.issue?ktUIText('Prüfen'):ktUIText('Aktiv'),a.enabled&&a.frequency>0&&!a.issue);
      if(a.checked)small(card,ktUIText('Letzter Abruf am ')+date(a.checked,true));
      if(a.enabled)cadence(card,a.id,a.frequency,mail);
    }
    btn(filesPanel,ktUIText('Abrufe einrichten'),files,'','file');
    const more=box(s,ktUIText('Dateien und Anlagen'));
    jump(more,ktUIText('Auszug abgleichen'),ktUIText('CSV, Karten- und Bankauszüge'),()=>desk('journal'));
    jump(more,ktUIText('Depot, Krypto oder Sachwert'),ktUIText('Wert und Stichtag erfassen'),manage);
    jump(more,ktUIText('Beleg zuordnen'),ktUIText('Rechnung oder Gutschrift'),()=>desk('documents'));
    txt(s,ktUIText('Die Abrufpause speichert alle bisherigen Daten. Deaktivierte Quellen werden durch eine Zeitplaneinstellung nicht freigeschaltet.'));
  }
  function rules(p,s){
    const proc=current.processing,c=box(p,ktUIText('Automatische Zuordnung'));
    status(c,proc.paused?ktUIText('Pausiert'):ktUIText('Aktiv'),!proc.paused);
    txt(c,ktUIText('Beim Abgleich werden eindeutige Buchungen geprüft und Kategorieregeln angewandt. Eigene Entscheidungen haben Vorrang. Unklare Fälle bleiben zur Prüfung offen.'));
    btn(c,proc.paused?ktUIText('Automatik fortsetzen'):ktUIText('Automatik pausieren'),()=>{
      if(confirm(proc.paused?ktUIText('Automatische Zuordnung fortsetzen?'):ktUIText('Automatische Zuordnung pausieren? Gespeicherte Zuordnungen bleiben erhalten.')))
        return save({task:'automation',paused:!proc.paused},'rules');
    });
    const list=box(p,ktUIText('Kategorieregeln'));
    for(const [i,r] of proc.rules.entries()){
      const row=add(list,'div','ka-tr');
      const t=add(row,'span','ka-copy');add(t,'strong','',String(i+1)+'. '+r.category);
      small(t,(r.exact?ktUIText('Genau „')+r.exact:ktUIText('Enthält „')+r.contains)+'“'+(r.account?' · '+label(r.account):''));
    }
    if(!proc.rules.length)txt(list,ktUIText('Noch keine eigenen Regeln. Die erste passende Regel gewinnt.'));
    btn(list,ktUIText('Regeln bearbeiten'),()=>desk('planning',{group:'rules'}),'primary','settings');
    const dates=box(s,ktUIText('Termine & Abos'));
    line(dates,ktUIText('Gespeicherte Serien'),proc.recurring);
    jump(dates,ktUIText('Serien verwalten'),ktUIText('Betrag, Turnus und nächste Fälligkeit'),()=>desk('planning',{group:'recurring'}));
    jump(dates,ktUIText('Ausgaben planen'),ktUIText('Budgets, Ziele und Vorschau'),()=>desk('planning'));
    const review=box(s);jump(review,ktUIText('Zuordnungen prüfen'),num(count,ktUIText('offene Buchung'),ktUIText('offene Buchungen')),()=>desk('journal'));
    txt(s,ktUIText('Die Rechenregeln laufen im gemeinsamen Datenbestand. Dein Agent kann Ergebnisse lesen, aber keine Regel aktivieren.'));
  }
  function health(p,s){
    const open=box(p,ktUIText('Datenqualität'));
    txt(open,ktUIText('Letzte Prüfung am ')+date(current.generated,true)+ktUIText(' Uhr. Ein erfolgreicher Abruf allein bestätigt keinen Buchsaldo.'));
    const choice=choose(open,ktUIText('Anzeigen'),[['issues',ktUIText('Mit Hinweisen')],['all',ktUIText('Alle Konten')],['review',ktUIText('Offene Buchungen')],['balance',ktUIText('Fehlender Buchsaldo')]]);
    const list=add(open,'div','ka-findings');
    function show(){
      list.replaceChildren();
      const matches=all.filter(a=>choice.value==='all'||(choice.value==='issues'?issues(a):choice.value==='review'?a.review:!a.basis));
      for(const a of matches){
        const row=add(list,'section','ka-finding');
        const info=infoRow(row,a);
        status(info,issues(a)?ktUIText('Prüfen'):ktUIText('Aktuell'),!issues(a));
        const quick=add(row,'div','ka-meta');
        for(const t of [a.rows+ktUIText(' Einträge'),a.pending+ktUIText(' vorgemerkt'),a.review+ktUIText(' offen')])add(quick,'span','',t);
        if(a.flags.length)txt(row,a.flags.map(f=>flagNames[f]||ktUIText('Quelle prüfen')).join(' · '));
        if(a.window)small(row,ktUIText('Letzter Abruf vom ')+date(a.window.from)+ktUIText(' bis ')+date(a.window.through)+(a.window.complete?ktUIText(' · Seiten vollständig'):ktUIText(' · Lücken prüfen')));
        const b=buttons(row);
        if(a.review)btn(b,ktUIText('Buchungen prüfen'),()=>desk('journal',{reviewAccount:a.account,currency:a.currency}));
        btn(b,ktUIText('Saldo abgleichen'),()=>balance(a));
        btn(b,ktUIText('Auszug vergleichen'),()=>desk('journal',{statementAccount:a.account,currency:a.currency,linked:a.linked}));
      }
      if(!matches.length)txt(list,ktUIText('Keine Treffer für diesen Filter.'));
    }
    choice.onchange=show;show();
    const rollup=box(s,ktUIText('Bestand'));
    line(rollup,ktUIText('Offene Buchungen'),count);
    line(rollup,ktUIText('Vorgemerkt'),all.reduce((n,a)=>n+a.pending,0));
    line(rollup,ktUIText('Konten mit Lücken'),all.filter(a=>a.flags.includes('gap')||a.flags.includes('incomplete')).length);
    line(rollup,ktUIText('Zuordnungskonflikte'),current.processing.conflicts);
    line(rollup,ktUIText('Belege mit Konflikten'),current.processing.receipts);
    jump(rollup,ktUIText('Belege prüfen'),ktUIText('Aufteilungen und offene Posten'),()=>desk('documents'));
    jump(rollup,ktUIText('Quellen verwalten'),ktUIText('Abruf und Ablaufdaten'),()=>open('sources'));
    txt(s,ktUIText('Beobachtungen, verfügbare Beträge und Kreditrahmen werden nicht als gebuchtes Guthaben addiert. Summen mit ungeklärten Salden bleiben offen.'));
  }
  function audit(p,s){
    const log=box(p,ktUIText('Letzte Abrufe'));
    txt(log,ktUIText('Anfragen über einzelne Profile und das eingeschränkte ChatGPT-Profil. Die bisherige gemeinsame Verbindung und separate Leser sind hier nicht erfasst.'));
    const filter=choose(log,ktUIText('Profil'),[['',ktUIText('Alle Profile')],...current.profiles.map(g=>[g.id,g.name]),['revoked',ktUIText('Widerrufene Profile')]]);
    const list=add(log,'div');
    function refresh(){
      list.replaceChildren();
      for(const e of current.activity.filter(e=>!filter.value||filter.value===(e.id||'revoked'))){
        const row=add(list,'div','ka-tr'),item=add(row,'span','ka-copy');
        const name=current.profiles.find(g=>g.id===e.id)?.name??ktUIText('Widerrufen');
        add(item,'strong','',title(e.operation));small(item,name+' · '+date(e.at,true));
        status(row,e.allowed?ktUIText('Freigegeben'):ktUIText('Abgelehnt'),e.allowed);
      }
      if(!list.children.length)txt(list,ktUIText('Keine Abrufe in dieser Auswahl.'));
    }
    filter.onchange=refresh;refresh();
    const info=box(s,ktUIText('Datensparsam'));
    txt(info,ktUIText('Bis zu 80 aktuelle Aufrufe aus den letzten 30 Tagen. Angezeigt werden Profil, Werkzeug, Zeit und Ergebnis. Beträge, Abfrageparameter und Antworten bleiben außerhalb des Protokolls.'));
    txt(info,ktUIText('Drosselung pro Profil bei 40 Anfragen pro Minute oder 400 innerhalb von 24 Stunden. Gemeinsam höchstens 1.200 pro 24 Stunden.'));
    jump(info,ktUIText('Zugriffe verwalten'),ktUIText('Profile pausieren oder widerrufen'),()=>open('agents'));
  }
  function extensions(p,s){
    const allTools=box(p,ktUIText('Werkzeugkatalog'));
    txt(allTools,ktUIText('Alle Beträge sind ganzzahlige Centbeträge je Währung. Namen aus Bankdaten sind unbestätigte Texte.'));
    for(const t of tools){
      const r=add(allTools,'div','ka-tr'),body=add(r,'span','ka-copy');
      add(body,'strong','',t.title);small(body,help[t.name]);add(body,'code','',t.name);
    }
    const bridge=box(s,ktUIText('Eigener MCP-Client'));
    txt(bridge,ktUIText('Auf dem Mac unter Agenten ein Profil anlegen. Die dortige Konfiguration enthält nur den Programmpfad und die Profilkennung.'));
    btn(bridge,ktUIText('Öffentlichen Code verbinden'),()=>editor(null,false),'primary','plus');
    const data=box(s,ktUIText('Daten übernehmen'));
    jump(data,ktUIText('Datei abgleichen'),ktUIText('Buchungen prüfen und importieren'),()=>desk('journal'));
    jump(data,ktUIText('Manuelles Konto'),ktUIText('Auch Anlagen und Kreditkarten'),()=>desk('accounts'));
    const contract=add(data,'details','ka-detail');
    add(contract,'summary','',ktUIText('Eigener Konnektor'));
    txt(contract,ktUIText('Pro Datei genau ein Kontokürzel und eine Währung. Nur gebuchte, eindeutige Einträge können für manuelle Konten übernommen werden. Bankkonten werden ausschließlich verglichen.'));
    const sample=window.KonturExchange.encode({schema:'kontur.statement.v1',account:'demo',currency:'EUR',
      rows:[{date:'2026-03-12',amount_minor:'-345',merchant:ktUIText('Markt'),status:'booked'}]});
    add(contract,'pre','',JSON.stringify(JSON.parse(sample),null,2));
    btn(contract,ktUIText('JSON-Beispiel laden'),()=>window.pfDownload(sample,'kontur-beispiel.json','application/json'));
    txt(data,ktUIText('Die lokale Schnittstelle akzeptiert signierte Leseanfragen. Fremde Plug-ins erhalten weder einen Bankzugang noch einen Datenbankschlüssel.'));
  }
  if(initial==='compare'&&remoteUrl)once();
  else if(initial==='remote'&&remoteUrl)editor(null,false,true);
  else if(initial==='chatgpt')editor(site??null,true);
  else open(Object.hasOwn(panels,initial)?initial:'agents');
};
