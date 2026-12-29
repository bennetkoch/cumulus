'use strict';
var ktUIText=globalThis.KonturText || String;
// Projections only, in memory for this view. No URLs, HTML interpolation or saved searches.
window.pfReports=function({panels,overview,ui,loadFlow,loadQuestions,drill,openDesk,onOpenJournal}){
  const {add,button,details,figure,money,displayTime,cloudRead,accountLabel=(alias=>alias)}=ui;
  const {mac,insights,status,review}=overview;
  const automation=status.automation, cloud=automation?.active===true||automation?.office===true;
  const cloudMail=automation?.mail===true||status.cloud_mail_enabled===true||overview.statements?.enabled===true;
  const reportDay=cloud?insights?.as_of:mac.as_of;
  const {head,balances,plan,journal}=panels;
  const signed=(n,c)=>(n>0?'+':'')+money(n,c);
  const span=(a,b)=>displayTime(a)+' – '+displayTime(b);
  const info=add(head.querySelector('.pf-source-info')||head,'div','report-metrics');
  for(const [n,hint] of [[status.transactions_fresh,ktUIText('Abrufe aktuell')],[status.api_book_balances,ktUIText('Buchsalden')],[status.renew_soon,ktUIText('Bald erneuern')]]){
    const stat=add(info,'div');add(stat,'strong','',String(n));add(stat,'span','',hint);
  }
  const tabs=add(head.parentNode,'nav','report-nav');
  tabs.setAttribute('aria-label',ktUIText('Finanzbereiche'));
  head.after(tabs);
  const makePanel=name=>{
    const panel=add(head.parentNode,'section','box report-panel');
    add(panel,'h2','',name);
    plan.before(panel);
    return panel;
  };
  const compare=makePanel(ktUIText('Ausgaben im Vergleich')),checks=makePanel(ktUIText('Daten prüfen'));
  if(openDesk){
    button(checks,ktUIText('Offene Buchungen zuordnen'),'primary',()=>openDesk('journal'));
    button(checks,ktUIText('Belege abgleichen'),'',()=>openDesk('documents'));
    button(checks,ktUIText('Manuelle Salden prüfen'),'',()=>openDesk('accounts'));
    if(automation?.office)button(checks,ktUIText('App-Nachweise abgleichen'),'',()=>openDesk('accounts',{evidence:true}));
  }
  const sections=[[ktUIText('Konten'),balances],[ktUIText('Umsätze'),journal],[ktUIText('Berichte'),compare],[ktUIText('Planung'),plan],[ktUIText('Prüfen'),checks]];
  function pick(index){
    for(const [i,[,panel]] of sections.entries()){
      panel.hidden=i!==index;
      tabs.children[i].setAttribute('aria-pressed',String(i===index));
    }
  }
  for(const [i,[label,panel]] of sections.entries()){
    const b=button(tabs,label,'',()=>{pick(i);if(i===1)return onOpenJournal?.()});
    panel.id='report-'+i;b.setAttribute('aria-controls',panel.id);
  }
  pick(0);
  const openRows=async args=>{
    const origin=args.back==='chart'?0:2;
    const previous=document.activeElement,top=window.scrollY;
    const returnTo=()=>{
      pick(origin);window.scrollTo(0,top);
      const target=previous?.isConnected&&sections[origin][1].contains(previous)?previous:tabs.children[origin];
      target.focus({preventScroll:true});
    };
    pick(1);tabs.scrollIntoView({block:'start'});
    await drill({...args,returnTo});
  };
  const selectQuality=window.pfQuality?.({panel:checks,overview,ui,drill:openRows,openDesk});
  const checkSources=id=>{
    pick(4);selectQuality?.(id);
    tabs.scrollIntoView({block:'start'});
    tabs.children[4].focus({preventScroll:true});
  };
  window.pfPortfolio?.({panel:balances,overview,ui,drill:openRows,checkSources});
  window.pfPositions?.({panel:balances,overview,ui,drill:openRows,checkSources,openDesk});
  function meter(parent,n,max,label){
    if(!Number.isSafeInteger(n)||!Number.isSafeInteger(max)||max<=0)return;
    const m=add(parent,'meter','report-meter');
    m.min=0;m.max=max;m.value=Math.max(0,Math.min(max,n));m.setAttribute('aria-label',label);
  }
  const codes=Object.keys(insights?.currencies||{}).sort((a,b)=>a==='EUR'?-1:b==='EUR'?1:a.localeCompare(b));
  if(codes.length){
    const picker=add(add(compare,'label','',ktUIText('Währung')),'select');
    for(const c of codes)picker.add(new Option(c,c));
    const content=add(compare,'div');
    function draw(){
      const iso=picker.value;
      const {current,previous,delta,categories,merchants,closed,partial}=insights.currencies[iso];
      content.replaceChildren();
      add(content,'small','',(cloud?ktUIText('Cloud-Hauptbuch vom '):ktUIText('Hauptbuch vom '))+displayTime(insights.as_of)+ktUIText(' · Käufe abzüglich gebuchter Erstattungen'));
      if(partial||insights.stale)add(content,'p','review-note',insights.stale?
        ktUIText('Älterer Datenstand. Prüfe vor einem Vergleich die Quellen.'):ktUIText('Die Daten sind unvollständig. Die Beträge zeigen nur ausgewertete Buchungen.'));
      const maximum=Math.max(0,current.net||0,previous.net||0);
      for(const [i,p] of [current,previous].entries()){
        const caption=span(p.from,p.through);
        figure(content,caption,p.booked+ktUIText(' ausgewertet · ')+p.excluded+ktUIText(' ausgelassen'),money(p.net,iso));
        meter(content,p.net,maximum,caption);
        if(i===0)content.lastElementChild.classList.add('report-current');
      }
      if(Number.isSafeInteger(delta))add(content,'p','report-difference',delta===0?ktUIText('Gleich hohe Ausgaben'):money(Math.abs(delta),iso)+(delta>0?ktUIText(' mehr'):ktUIText(' weniger'))+ktUIText(' als im Vergleichszeitraum'));
      else add(content,'small','',ktUIText('Für die Differenz fehlen Buchungen in mindestens einem Zeitraum.'));
      const inspect=(p,group,net=p.net)=>openRows({currency:iso,from_date:p.from,to_date:p.through,status:'booked',
        report:'spending',net,count:group?undefined:p.booked,group});
      if(Number.isSafeInteger(current.net))button(content,ktUIText('Buchungen zum Zeitraum'),'link',()=>inspect(current));
      if(Number.isSafeInteger(previous.net))button(content,ktUIText('Vergleichszeitraum ansehen'),'link',()=>inspect(previous));
      for(const [title,rows] of [[ktUIText('Kategorien'),categories],[ktUIText('Händler'),merchants]]){
        const d=details(content,title+ktUIText(' im Vergleich'));d.open=title===ktUIText('Kategorien');
        if(!rows.length)add(d,'small','',ktUIText('Noch keine eindeutig zugeordneten Buchungen.'));
        for(const row of rows){
          figure(d,row.name,ktUIText('Vorher ')+money(row.previous,iso)+(row.delta!=null?ktUIText(' · Änderung ')+signed(row.delta,iso):''),money(row.current,iso));
          const group={group_field:title===ktUIText('Kategorien')?'category':'merchant',group_name:row.name};
          const links=add(d,'div','pf-report-links');
          for(const [p,value,caption] of [[current,row.current,ktUIText('Aktuell')],[previous,row.previous,ktUIText('Vorher')]]){
            if(!Number.isSafeInteger(value))continue;
            const b=button(links,caption,'link report-link',()=>inspect(p,group,value));
            b.setAttribute('aria-label',caption+' · '+row.name+ktUIText(' anzeigen'));
          }
        }
      }
      const past=details(content,ktUIText('Letzte drei volle Monate'));
      for(const p of closed)figure(past,p.month,p.booked+ktUIText(' ausgewertet · ')+p.excluded+ktUIText(' ausgelassen'),money(p.net,iso));
    }
    picker.addEventListener('change',draw);
    draw();
  }else add(compare,'p','',ktUIText('Für den Vergleich fehlen Daten im Hauptbuch.'));
  if(reportDay && codes.length){
    const flow=details(compare,ktUIText('Einnahmen und Ausgaben nach Zeitraum'));
    const grid=add(flow,'div','filters');
    const date=(label,value)=>{
      const field=add(add(grid,'label','',label),'input');field.type='date';field.max=reportDay;field.value=value;field.autocomplete='off';return field;
    };
    const start=date(ktUIText('Von'),new Date(Date.parse(reportDay)-89*86400000).toISOString().slice(0,10));
    const end=date(ktUIText('Bis'),reportDay);
    const unit=add(add(grid,'label','',ktUIText('Intervall')),'select');
    unit.add(new Option(ktUIText('Monat'),'month'));unit.add(new Option(ktUIText('Woche'),'week'));
    const account=add(add(grid,'label','',ktUIText('Konto')),'select');account.add(new Option(ktUIText('Alle'),''));
    for(const a of mac.accounts||[])if(a.account)account.add(new Option(accountLabel(a.account)+' · '+a.currency,a.account));
    const out=add(flow,'div');out.setAttribute('aria-live','polite');
    let version=0;
    grid.addEventListener('input',()=>{version++;out.replaceChildren()});
    grid.addEventListener('change',()=>{version++;out.replaceChildren()});
    const show=button(flow,ktUIText('Bericht laden'),'primary',async()=>{
      out.replaceChildren();
      const range=Date.parse(end.value)-Date.parse(start.value);
      if(!Number.isFinite(range)||range<0||range>365*86400000||end.value>reportDay){
        add(out,'p','review-note',ktUIText('Wähle höchstens 366 Tage bis zum Stand des Hauptbuchs.'));return;
      }
      const args={from_date:start.value,to_date:end.value,interval:unit.value};
      if(account.value)args.account=account.value;
      const id=++version, report=await loadFlow(args);
      if(id!==version || !out.isConnected)return;
      add(out,'p','',ktUIText('Nur gebuchte Einnahmen, Käufe und Erstattungen. Umbuchungen und Tilgungen sind ausgenommen.'));
      for(const [iso,c] of Object.entries(report.currencies)){
        const {total:t}=c;
        add(out,'h3','',iso);
        if(c.partial||report.stale)add(out,'small','review-note',ktUIText('Unvollständige Erfassung. Der Bericht kann Lücken enthalten.'));
        figure(out,ktUIText('Netto'),t.booked+ktUIText(' ausgewertet · ')+(t.excluded+t.other)+ktUIText(' ausgelassen'),money(t.net,iso));
        for(const [key,label] of [['income',ktUIText('Einnahmen')],['purchases',ktUIText('Käufe')],['refunds',ktUIText('Erstattungen')]])
          figure(out,label,'',money(t[key],iso));
        for(const p of c.periods.slice().reverse()){
          const d=details(out,span(p.from,p.through)+' · '+money(p.net,iso));
          add(d,'small','',ktUIText('Einnahmen ')+money(p.income,iso)+ktUIText(' · Käufe ')+money(p.purchases,iso)+ktUIText(' · Erstattungen ')+money(p.refunds,iso));
          if(Number.isSafeInteger(p.net))button(d,ktUIText('Buchungen ansehen'),'link',()=>openRows({currency:iso,account:args.account,
            from_date:p.from,to_date:p.through,status:'booked',report:'cash_flow',net:p.net,count:p.booked}));
        }
      }
    });
    out.before(show);
  }
  const explanation={consent_inactive:ktUIText('Freigabe inaktiv'),renew_within_14_days:ktUIText('Freigabe läuft bald ab'),last_read_unconfirmed:ktUIText('Abruf prüfen'),
    no_read:ktUIText('Erster Abruf fehlt'),direction:ktUIText('Buchungsrichtung unklar'),currency:ktUIText('Andere Währungen ausgelassen'),history_gap:ktUIText('Zeitraum unvollständig'),
    duplicate:ktUIText('Mögliche Dublette'),balance_denied:ktUIText('Kein Zugriff auf Salden'),no_current_book_balance:ktUIText('Buchsaldo fehlt'),
    reference_due:ktUIText('Abgleich fällig'),replay_blocked:ktUIText('Fortschreibung angehalten')};
  const queue=overview.review_queue;
  if(queue?.questions){
    const personal=add(checks,'section','questions');
    add(personal,'h3','',queue.questions===1?ktUIText('Eine Rückfrage zum Zweck'):queue.questions+ktUIText(' Rückfragen zum Zweck'));
    add(personal,'p','',ktUIText('Für die Zuordnung reichen Kürzel und Zweck im privaten Chat. Namen und Beträge kannst du hier lassen.'));
    const items=add(personal,'div');items.setAttribute('aria-live','polite');
    const ask=button(personal,ktUIText('Rückfragen anzeigen'),'primary',async()=>{
      items.replaceChildren();
      const data=await loadQuestions({source:'ledger',status:'review',query:ktUIText('Rückfrage'),limit:50,
        snapshot:status.snapshot,cloud_snapshot:status.cloud_snapshot});
      if(!items.isConnected)return;
      const rows=data.rows.filter(r=>/^Rückfrage [A-Z]{1,2} · Zweck offen$/.test(r.category))
        .sort((a,b)=>a.category.localeCompare(b.category,'de'));
      if(rows.length!==queue.questions){add(items,'p','review-note',ktUIText('Bitte die Übersicht neu öffnen.'));return}
      for(const r of rows)figure(items,r.category.split(' ')[1]+' · '+(r.merchant||ktUIText('Ohne Händlerangabe')),
        displayTime(r.date)+' · '+accountLabel(r.account),money(r.amount,r.currency));
      ask.hidden=true;
    });
  }
  add(checks,'p','',ktUIText('Die erste und letzte beobachtete Buchung belegen keine lückenlose Historie.'));
  if(cloud){
    if(status.ledger_stale||!automation.as_of)add(checks,'p','review-note',ktUIText('Der Cloud-Abgleich ist nicht aktuell. Bitte den nächsten Abruf prüfen.'));
  }else if(status.ledger_stale||mac.cloud_revision<status.cloud_snapshot){
    add(checks,'p','review-note',ktUIText('Das Hauptbuch ist älter als der aktuelle Bankstand. Bitte den nächsten Abruf prüfen.'));
  }
  if(status.mail_permission_required&&!cloudMail)add(checks,'p','review-note',ktUIText('Advanzia · Apple Mail auf dem Mac wartet auf Freigabe. Für den Abruf ohne Mac unter „Abrechnung oder Mailabruf“ iCloud einrichten.'));
  if(queue?.total){
    const q=details(checks,queue.total+ktUIText(' offene Buchungen'));q.open=true;
    add(q,'small','',ktUIText('Nach wichtigstem Prüfgrund gruppiert. Öffne „Offene Buchungen zuordnen“, um deine Auswahl zu bestätigen.'));
    for(const g of queue.groups){
      const action=button(q,'','queue-row',()=>openRows({account:g.account,currency:g.currency,status:'review',review_reason:g.reason}));
      const caption=add(action,'span');add(caption,'strong','',ui.reasonNames[g.reason]);add(caption,'small','',accountLabel(g.account)+' · '+g.currency);
      add(action,'span','pill',String(g.rows));
    }
    if(queue.more)button(q,ktUIText('Alle offenen Buchungen'),'link',()=>openRows({status:'review'}));
  }
  if(automation){
    const info=details(checks,cloud?ktUIText('Cloud-Abgleich aktiv'):ktUIText('Cloud-Abgleich aus'));
    info.open=!!(automation.mail_issue||automation.paypal_issue);
    if(cloud){
      add(info,'small','',ktUIText('Hauptbuch · ')+displayTime(automation.as_of,true));
      if(Number.isSafeInteger(automation.rules)&&Number.isSafeInteger(automation.new_rows)){
        add(info,'small','',automation.rules+ktUIText(' Regeln · ')+automation.new_rows+ktUIText(' zusätzliche Buchungen seit dem letzten Basisimport'));
      }
    }
    add(info,'small','',ktUIText('Planungsstand · ')+displayTime(mac.generated,true));
    if(automation.office&&!automation.active)add(info,'small','review-note',ktUIText('Automatische Zuordnungen pausiert.'));
    if(typeof cloudRead==='function'){
      add(info,'small',cloudMail&&automation.mail_issue?'review-note':'','iCloud · '+cloudRead(cloudMail,automation.mail_last,automation.mail_issue));
      if(typeof automation.paypal==='boolean'){
        add(info,'small',automation.paypal&&automation.paypal_issue?'review-note':'',
          ktUIText('PayPal-Zusatzdaten · ')+cloudRead(automation.paypal,automation.paypal_last,automation.paypal_issue,automation.paypal_matches));
      }
    }
  }
  add(checks,'h3','',ktUIText('Bankzugänge'));
  for(const a of status.accounts){
    const row=details(checks,accountLabel(a.account)+' · '+(a.alerts.length?a.alerts.length+ktUIText(' Hinweise'):ktUIText('Aktuell')));
    add(row,'small','',ktUIText('Letzter Abruf ')+displayTime(a.last_read,true)+ktUIText(' · Freigabe bis ')+displayTime(a.expires));
    const planned=ui.nextRead?.(a.schedule);
    if(planned)add(row,'small','',planned);
    add(row,'small','',a.first_observed?ktUIText('Beobachtete Buchungen vom ')+displayTime(a.first_observed)+ktUIText(' bis ')+displayTime(a.last_observed):ktUIText('Keine eindeutig gebuchte Zeile beobachtet.'));
    for(const k of a.alerts)add(row,'p','review-note',explanation[k]||ktUIText('Quelle prüfen'));
  }
  add(checks,'h3','',ktUIText('Mögliche Preisänderungen'));
  let changed=0;
  for(const iso of codes)for(const p of insights.currencies[iso].price_changes||[]){
    figure(checks,p.name,displayTime(p.date)+ktUIText(' · vorher ')+money(p.previous,iso),money(p.current,iso));
    button(checks,ktUIText('Umsätze prüfen'),'link report-link',()=>openRows({query:p.name,currency:iso}));changed++;
  }
  if(!changed)add(checks,'small','',ktUIText('Keine belastbaren Hinweise im ausgewerteten Zeitraum.'));
  add(checks,'h3','',ktUIText('Umbuchungen und Dubletten'));
  if(!review)add(checks,'small','',ktUIText('Der nächste Hauptbuchabgleich liefert die Vorschläge.'));
  else{
    add(checks,'p','',ktUIText('Prüfvorschläge vom ')+displayTime(review.as_of)+ktUIText('. Zum Prüfen „Offene Buchungen zuordnen“ öffnen. Beträge bleiben unverändert.'));
    add(checks,'small','',review.transfer_count+ktUIText(' Paare · ')+review.duplicate_count+ktUIText(' Dublettengruppen · ')+review.ambiguous_rows+ktUIText(' mehrdeutige Zeilen'));
    for(const v of [...review.transfers,...review.duplicates]){
      const label={transfer:ktUIText('Umbuchung'),repayment:ktUIText('Tilgung'),duplicate:ktUIText('Mögliche Dublette')}[v.kind];
      figure(checks,label,v.accounts.map(accountLabel).join(' · ')+' · '+[...new Set(v.dates.map(d=>displayTime(d)))].join(' / '),money(v.amount,v.currency));
      const dates=v.dates.slice().sort();
      button(checks,ktUIText('Treffer prüfen'),'link report-link',()=>openRows({from_date:dates[0],to_date:dates.at(-1),currency:v.currency,
        min_amount:Math.abs(v.amount),max_amount:Math.abs(v.amount)}));
    }
  }
  const schedule=add(plan,'div','planning');
  plan.querySelector('small').after(schedule);
  for(const [iso,c] of Object.entries(mac.currencies)){
    if(c.goals?.length){
      const section=details(schedule,ktUIText('Sparziele · ')+iso);section.open=true;
      for(const g of c.goals){
        const rate=g.status==='reached'?ktUIText('Ziel erreicht'):g.status==='overdue'?ktUIText('Termin verstrichen'):money(g.monthly_needed,iso)+ktUIText(' pro Monat');
        figure(section,g.name,ktUIText('Bis ')+displayTime(g.due)+' · '+rate,money(g.remaining,iso)+ktUIText(' offen'));
        meter(section,g.saved,g.target,g.name);
        add(section,'small','',ktUIText('Stand ')+displayTime(g.as_of)+' · '+money(g.saved,iso)+ktUIText(' von ')+money(g.target,iso));
      }
      if(c.goals_omitted)add(section,'small','',ktUIText('Alle Sparziele findest du unter „Finanzplanung bearbeiten“.'));
    }
    if(c.upcoming?.length){
      const section=details(schedule,ktUIText('Zahlungskalender · ')+iso);section.open=true;
      const later=details(section,ktUIText('Weitere Termine'));
      for(const [i,t] of c.upcoming.entries()){
        const status={planned:ktUIText('Geplant'),matched:ktUIText('Abgeglichen'),review:ktUIText('Zuordnung prüfen'),due_today:ktUIText('Am Stichtag fällig')}[t.status];
        figure(i<5?section:later,t.name,displayTime(t.date)+' · '+accountLabel(t.account)+' · '+status+(t.direct_cash_flow?'':ktUIText(' · über Karte')),money(t.amount,iso));
      }
      if(c.upcoming.length>5)section.append(later);else later.remove();
      if(c.upcoming_omitted)add(section,'small','',ktUIText('Alle Termine findest du unter „Finanzplanung bearbeiten“.'));
    }
  }
};
