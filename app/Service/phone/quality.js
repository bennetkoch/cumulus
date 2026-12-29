'use strict';
var ktUIText=globalThis.KonturText || String;
// Counts and dates only. Fetch rows through the existing authenticated flow
// exclusively after the owner explicitly selects a day, period or issue.
window.pfQuality=function({panel,overview,ui,drill,openDesk}){
  const q=overview?.quality;
  if(!q?.totals||!Array.isArray(q.accounts)||!Array.isArray(q.issues))return;
  const {add,button,details,displayTime,accountLabel=(alias=>alias)}=ui;
  const names={
    stale_bank:[ktUIText('Bankdaten veraltet'),ktUIText('Den nächsten erfolgreichen Abruf abwarten. Vergleiche sind ausgesetzt.')],
    no_bank:[ktUIText('Keine Bankverbindung sichtbar'),ktUIText('In der Übersicht die verbundenen Konten prüfen.')],
    ledger_day_pending:[ktUIText('Tageswechsel läuft'),ktUIText('Der Bankabruf hat einen eigenen Zeitplan. Die Tagesauswertung erscheint nach der nächsten Neuberechnung.')],
    missing_card_balance:[ktUIText('Kartenstand offen'),ktUIText('Bitte den datierten Saldo aus der letzten Abrechnung hinterlegen. Der Kreditrahmen zählt nicht als Guthaben.')],
    balance_regressed:[ktUIText('Älterer Saldo geliefert'),ktUIText('Der Stichtag liegt vor dem letzten bestätigten Stand. Die aktuelle Liquidität bleibt offen.')],
    close_difference:[ktUIText('Tagesabschlüsse weichen ab'),ktUIText('Die gebuchten Bewegungen zwischen zwei Banksalden erklären die Differenz nicht vollständig. Bitte den Zeitraum mit dem Auszug vergleichen.')],
    possible_settlement:[ktUIText('Vormerkung mit möglicher Buchung'),ktUIText('Für die Vormerkung gibt es einen passenden gebuchten Betrag innerhalb von sieben Tagen. Die Zuordnung ist offen. Die Vormerkung wird nicht erneut abgezogen.')],
    mail_issue:[ktUIText('Abruf der Abrechnungen prüfen'),ktUIText('Den letzten Eingang unter „Abrechnung oder Mailabruf“ mit der Rechnung vergleichen.')],
    paypal_issue:[ktUIText('PayPal-Zusatzdaten fehlen'),ktUIText('Den separaten Lesezugang prüfen. Der Bankabruf läuft unabhängig davon.')],
    inactive:[ktUIText('Freigabe inaktiv'),ktUIText('In der Übersicht die Bankverbindung prüfen und bei Bedarf erneut freigeben.')],
    renew:[ktUIText('Freigabe endet bald'),ktUIText('In den nächsten 14 Tagen erneuern, damit der Abruf weiterläuft.')],
    no_read:[ktUIText('Bankabruf ohne Bestätigung'),ktUIText('Letzten Abruf unter „Bankzugänge“ prüfen.')],
    rate_limit:[ktUIText('Abruflimit erreicht'),ktUIText('Den nächsten planmäßigen Abruf abwarten.')],
    access_denied:[ktUIText('Lesezugriff abgelehnt'),ktUIText('Bankfreigabe und Kontoberechtigung prüfen.')],
    duplicate_account:[ktUIText('Doppelte Verbindung möglich'),ktUIText('Kontozuordnung prüfen, bevor du Salden vergleichst.')],
    direction:[ktUIText('Buchungsrichtung unklar'),ktUIText('Einzelne Umsätze fehlen möglicherweise. Den Auszug mit den Buchungen vergleichen.')],
    prior_direction:[ktUIText('Frühere Buchungsrichtung offen'),ktUIText('Im jüngsten Abruf gab es keinen neuen Vorzeichenkonflikt. Frühere Auslassungen bleiben bis zum Abgleich mit dem Originalauszug offen.')],
    currency:[ktUIText('Währung ausgelassen'),ktUIText('Die Bank liefert weitere oder uneindeutige Währungen. Die Kontozuordnung prüfen.')],
    history_gap:[ktUIText('Früherer Zeitraum offen'),ktUIText('Den Zeitraum zwischen den Abrufen mit dem Bankauszug abgleichen.')],
    partial_page:[ktUIText('Bankabruf unvollständig'),ktUIText('Die Bank hat nicht alle Seiten bestätigt. Den nächsten Abruf prüfen.')],
    no_window:[ktUIText('Abrufzeitraum unbekannt'),ktUIText('Für den letzten Abruf liegt noch keine Prüfung des Zeitraums vor.')],
    old_window:[ktUIText('Zeitraum veraltet'),ktUIText('Die letzte Abfrage reicht nicht bis gestern.')],
    bad_window:[ktUIText('Zeitraum ungeklärt'),ktUIText('Die Bankantwort erlaubt keinen sicheren Abgleich des gesamten Zeitraums.')],
    bank_row_missing:[ktUIText('Buchung nicht erneut geliefert'),ktUIText('Im letzten vollständigen Vergleich fehlte eine frühere Buchung oder ihre feste Kennung. Das Hauptbuch bleibt unverändert. Prüfe den Auszug und den nächsten Abruf.')],
    source_review:[ktUIText('Bankzeilen zu prüfen'),ktUIText('Mindestens einer gebuchten Zeile fehlen eindeutige Angaben. Die Fortschreibung bleibt bis zum vollständigen Abgleich ausgesetzt.')],
    bank_reference:[ktUIText('Bankkennung fehlt'),ktUIText('Eine Buchung ohne stabile Kennung lässt sich nicht sicher wiedererkennen.')],
    bank_duplicate:[ktUIText('Doppelte Bankkennung'),ktUIText('Die Bank hat dieselbe Kennung mehrfach geliefert. Den Auszug prüfen.')],
    bank_conflict:[ktUIText('Widersprüchliche Bankkennung'),ktUIText('Mehrere Bankzeilen mit gleicher Kennung weichen voneinander ab.')],
    bank_status:[ktUIText('Bankstatus unklar'),ktUIText('Den endgültigen Buchungsstatus im Auszug prüfen.')],
    bank_date:[ktUIText('Buchungsdatum prüfen'),ktUIText('Ein Datum fehlt oder liegt außerhalb des erwarteten Zeitraums.')],
    reference_due:[ktUIText('Saldoabgleich fällig'),ktUIText('Unter „Konten“ einen neueren belegten Ausgangssaldo bestätigen.')],
    balance_mismatch:[ktUIText('Salden weichen ab'),ktUIText('Fortschreibung angehalten. Den Buchsaldo mit dem Auszug vergleichen.')],
    late_posting:[ktUIText('Nachträgliche Buchung'),ktUIText('Die Bank hat frühere Buchungen geändert. Einen neuen Abgleich vornehmen.')],
    replay_blocked:[ktUIText('Fortschreibung angehalten'),ktUIText('Die Grundlage für die Berechnung unter „Konten“ prüfen.')],
    balance_denied:[ktUIText('Kein Zugriff auf den Buchsaldo'),ktUIText('Den Buchsaldo bei Bedarf anhand eines Auszugs hinterlegen.')],
    available_only:[ktUIText('Nur Verfügbarkeit gemeldet'),ktUIText('Dieser Betrag kann Kredit enthalten. Für den Buchsaldo einen Auszug verwenden.')],
    book_balance_missing:[ktUIText('Kein aktueller API-Buchsaldo'),ktUIText('Unter „Konten“ den letzten Beleg oder einen fortgeschriebenen Saldo prüfen.')],
    unknown_account:[ktUIText('Konto unbekannt'),ktUIText('Die Kontenzuordnung im Hauptbuch prüfen.')],
    ledger_currency:[ktUIText('Währung im Hauptbuch prüfen'),ktUIText('Abweichende Währungen sind aus dem Kalender ausgenommen.')],
    ledger_invalid:[ktUIText('Ungültige Buchungsdaten'),ktUIText('Unklare Beträge, Daten oder Status sind aus dem Kalender ausgenommen.')],
    ledger_reference:[ktUIText('Kennung im Hauptbuch fehlt'),ktUIText('Beim Abgleich mit dem Auszug auf mögliche Doppelbuchungen achten.')],
    ledger_conflict:[ktUIText('Kennung mehrfach belegt'),ktUIText('Die betroffenen Buchungen mit dem Auszug abgleichen.')],
    excluded_copy:[ktUIText('Doppelte Quelle abgeglichen'),ktUIText('Der Bankeintrag stimmt mit dem gesicherten PayPal-Nachweis überein. Die zweite Kopie ist bereits ausgeschlossen.')],
    ledger_duplicate:[ktUIText('Mögliche Dublette'),ktUIText('Ähnliche Buchungen oder überlappende Quellen einzeln prüfen.')],
    changed_status:[ktUIText('Buchungsstatus geändert'),ktUIText('Im Auszug prüfen, ob die Buchung endgültig ist.')],
    old_pending:[ktUIText('Lange vorgemerkt'),ktUIText('Seit mindestens 14 Tagen vorgemerkt. Den endgültigen Status prüfen.')],
    ledger_gap:[ktUIText('Keine passende Zeile im Hauptbuch'),ktUIText('Für gespeicherte Bankbuchungen fehlt eine eindeutige Entsprechung. Den Zeitraum mit dem Auszug vergleichen.')],
    quiet_spell:[ktUIText('Ungewöhnliche Buchungspause'),ktUIText('An 10 abgeschlossenen Tagen gab es keine Zeile, davor an mindestens 20 von 28 Tagen Buchungen. Das kann normal sein.')],
    outlier:[ktUIText('Ungewöhnlich hoher Kauf'),ktUIText('Mindestens viermal so hoch wie jeder der sechs ähnlichen Käufe zuvor. Den Beleg prüfen.')]
  };
  const root=add(panel,'section','pfq');
  const heading=panel.querySelector('h2');
  if(heading)heading.after(root);else panel.prepend(root);
  const icon=(node,key)=>{if(window.pfIcon)node.prepend(window.pfIcon(key))};
  const textDate=d=>displayTime(d,false);
  const range=(a,b)=>a===b?textDate(a):textDate(a)+' – '+textDate(b);
  const banks=new Map((overview.bank?.accounts||[]).map(a=>[a.account,a]));
  const head=add(root,'div','pfq-head');
  icon(head,'shield');
  const lead=add(head,'div');
  add(lead,'strong','',q.totals.bank_accounts?
    (overview.status?.transactions_fresh??[...banks.values()].filter(a=>a.transactions_fresh).length)+ktUIText(' von ')+q.totals.bank_accounts+ktUIText(' Umsatzabrufen aktuell'):ktUIText('Keine Bankabfrage verfügbar'));
  const confirmed=q.totals.windows;
  const coverage=confirmed===0?ktUIText('Noch kein Abrufzeitraum bestätigt'):confirmed===1?
    ktUIText('Ein Abrufzeitraum bestätigt'):confirmed+ktUIText(' Abrufzeiträume bestätigt');
  add(lead,'small','',ktUIText('Stand ')+textDate(q.today)+' · '+coverage+ktUIText('. Ob eine Buchung fehlt, zeigt der Auszugsvergleich.'));
  const filters=add(root,'div','pfq-filters');
  const pick=(node,label,items)=>{
    const field=add(node,'select');
    field.setAttribute('aria-label',label);
    for(const [k,v] of items)add(field,'option','',v).value=k;
    return field;
  };
  const account=pick(filters,ktUIText('Konto für die Prüfung'),[['',ktUIText('Alle Konten')],...q.accounts.map(a=>[a.account,accountLabel(a.account)])]);
  const levels=[['error',ktUIText('Fehler')],['warning',ktUIText('Prüffälle')],['info',ktUIText('Hinweise')]];
  let level='';
  const summary=add(root,'div','pfq-summary');
  summary.setAttribute('aria-live','polite');
  const actions=add(root,'div','pfq-actions');
  actions.setAttribute('role','group');
  const office=overview.status?.automation?.office===true && !!openDesk;
  const accountView=new Map((overview.mac?.accounts||[]).map(a=>[a.account,a]));
  const list=add(root,'div','pfq-list');
  const body=add(root,'div','pfq-body');
  const filtered=()=>q.accounts.filter(a=>!account.value||a.account===account.value);
  const args=()=>account.value?{account:account.value}:{};
  function alerts(){
    const all=q.issues.filter(i=>!account.value||!i.account||i.account===account.value);
    const items=all.filter(i=>!level||i.level===level);
    summary.replaceChildren();list.replaceChildren();
    for(const [k,label] of levels){
      const total=all.filter(i=>i.level===k).length;
      const caption=total===1?({error:ktUIText('Fehler'),warning:ktUIText('Prüffall'),info:ktUIText('Hinweis')})[k]:label;
      const chip=button(summary,total+' '+caption,'pfq-chip pfq-'+k,()=>{
        level=level===k?'':k;alerts();
        summary.children[levels.findIndex(r=>r[0]===k)]?.focus({preventScroll:true});
      });
      chip.setAttribute('aria-pressed',String(level===k));
    }
    if(!items.length)add(list,'p','',level?ktUIText('Keine passenden Meldungen.'):ktUIText('Keine Auffälligkeit bei den geprüften Daten.'));
    const groups=new Map();
    for(const item of items){
      const key=item.level+'/'+item.code;
      if(!groups.has(key))groups.set(key,[]);
      groups.get(key).push(item);
    }
    let target=list;
    [...groups.values()].forEach((group,index)=>{
      if(index===5)target=details(list,(groups.size-5)+ktUIText(' weitere Themen'));
      const i=group[0];
      const [title,hint]=Object.hasOwn(names,i.code)?names[i.code]:[ktUIText('Daten prüfen'),ktUIText('Quelle und Abrechnung vergleichen.')];
      const entry=details(target,title);
      entry.className='pfq-alert pfq-'+i.level;
      const line=entry.querySelector('summary');
      const severity={error:ktUIText('Fehler'),warning:ktUIText('Prüffall'),info:ktUIText('Hinweis')}[i.level];
      const label=x=>[accountLabel(x.account)||ktUIText('Gesamt'),x.count>1?x.count+' ×':null,x.from?range(x.from,x.through):null].filter(Boolean).join(' · ');
      const accounts=new Set(group.map(x=>x.account).filter(Boolean));
      add(line,'small','',severity+' · '+(group.length===1?label(i):accounts.size>1?accounts.size+ktUIText(' Konten'):group.length+ktUIText(' Meldungen')));
      add(entry,'p','',hint);
      for(const x of group){
        if(x.account&&!account.value&&q.accounts.some(row=>row.account===x.account)){
          const select=button(entry,'','pfq-member',()=>{
            account.value=x.account;level='';refresh();
            filters.scrollIntoView({block:'start'});
            account.focus({preventScroll:true});
          });
          add(select,'span','',group.length>1?label(x):ktUIText('Konto prüfen'));
          select.setAttribute('aria-label',accountLabel(x.account)+ktUIText(' prüfen · ')+title);
          icon(select,'chevron');
        }else if(group.length>1)add(entry,'small','pfq-member',label(x));
        if(x.account&&x.from&&x.through){
          const fields={account:x.account,from_date:x.from,to_date:x.through};
          if(x.code==='outlier')Object.assign(fields,{status:'booked',kind:'purchase'});
          if(x.code==='old_pending')fields.status='pending';
          button(entry,ktUIText('Zeitraum im Hauptbuch öffnen'),'link',()=>drill(fields));
        }
      }
    });
  }
  const monthName=new Intl.DateTimeFormat((globalThis.KonturLocale||'de-DE'),{month:'long',year:'numeric',timeZone:'UTC'});
  function calendar(node,rows){
    const dates=new Map();
    for(const a of rows)for(const [d,b,p,r] of a.days){
      const sum=dates.get(d)||[0,0,0];sum[0]+=b;sum[1]+=p;sum[2]+=r;dates.set(d,sum);
    }
    const months=[];
    const first=new Date(q.today.slice(0,7)+'-01T00:00Z');
    for(let i=0;i<13&&first.toISOString().slice(0,7)>=q.calendar_from.slice(0,7);i++){
      months.push([first.toISOString().slice(0,7),monthName.format(first)]);
      first.setUTCMonth(first.getUTCMonth()-1);
    }
    const header=add(node,'div','pfq-month');
    const title=add(header,'h3','',ktUIText('Hauptbuch'));icon(title,'calendar');
    const picker=pick(header,ktUIText('Monat im Hauptbuch'),months);
    const content=add(node,'div');
    function draw(){
      content.replaceChildren();
      const ym=picker.value, first=new Date(ym+'-01T00:00Z');
      const last=new Date(Date.UTC(first.getUTCFullYear(),first.getUTCMonth()+1,0)).getUTCDate();
      const grid=add(content,'div','pfq-grid');
      for(const d of [ktUIText('Mo'),ktUIText('Di'),ktUIText('Mi'),ktUIText('Do'),ktUIText('Fr'),ktUIText('Sa'),ktUIText('So')])add(grid,'span','pfq-week',d);
      for(let j=0;j<(first.getUTCDay()+6)%7;j++)add(grid,'span');
      let booked=0,pending=0,review=0,n=0;
      for(let i=1;i<=last;i++){
        const day=ym+'-'+String(i).padStart(2,'0'),sum=dates.get(day);
        const outside=day<q.calendar_from||day>q.today;
        if(!sum){
          const blank=add(grid,'span','pfq-day'+(outside?' pfq-outside':''),i);
          blank.setAttribute('aria-label',textDate(day)+(outside?ktUIText(' · außerhalb der Ansicht'):ktUIText(' · keine Zeile beobachtet')));
          continue;
        }
        booked+=sum[0];pending+=sum[1];review+=sum[2];n++;
        const b=button(grid,i,'pfq-day pfq-present'+(sum[2]?' pfq-open':''),()=>drill({...args(),from_date:day,to_date:day}));
        b.setAttribute('aria-label',textDate(day)+' · '+sum[0]+ktUIText(' gebucht, ')+sum[1]+ktUIText(' vorgemerkt, ')+sum[2]+ktUIText(' offen'));
      }
      add(content,'small','pfq-legend',ktUIText('Grün · Zeilen vorhanden   /   Orange · Prüfung offen'));
      add(content,'small','',n+ktUIText(' Tage mit Einträgen · ')+booked+ktUIText(' gebucht · ')+pending+ktUIText(' vorgemerkt · ')+review+ktUIText(' offen'));
      const from=ym+'-01'<q.calendar_from?q.calendar_from:ym+'-01';
      const end=ym+'-'+last,through=end>q.today?q.today:end;
      add(content,'small','',range(from,through)+ktUIText(' · Ein leerer Tag belegt keine Lücke.'));
      if(n)button(content,ktUIText('Zeitraum öffnen'),'link',()=>drill({...args(),from_date:from,to_date:through}));
    }
    picker.addEventListener('change',draw);draw();
  }
  function choices(rows){
    actions.replaceChildren();
    const a=account.value&&rows[0];
    const b=a&&banks.get(a.account);
    const ledger=a&&accountView.get(a.account);
    const iso=b?.currency||ledger?.currency;
    const caption=a?accountLabel(a.account):ktUIText('Alle Konten');
    actions.setAttribute('aria-label',caption+ktUIText(' · Aktionen'));
    const valid=iso&&/^[A-Z]{3}$/.test(iso)&&iso!=='XXX'&&(!ledger||ledger.currency===iso);
    const link=(name,fn)=>{
      const el=button(actions,name,'',fn);
      el.setAttribute('aria-label',name+' · '+caption);
    };
    const review=a?a.review:q.totals.review;
    if(review){
      const name=review===1?ktUIText('1 offene Buchung'):review+ktUIText(' offene Buchungen');
      if(office&&(!a||ledger&&valid))link(name,()=>openDesk('journal',a?{reviewAccount:a.account,currency:iso}:undefined));
      else link(name,()=>drill({...args(),status:'review'}));
    }
    if(valid&&a){
      if(office&&ledger&&!!b===a.bank)link(ktUIText('Auszug abgleichen'),()=>openDesk('journal',
        {statementAccount:a.account,currency:iso,linked:!!b}));
      if(b?.active&&!b.balance_fresh&&b.issue!=='Mögliche Dublette'&&ui.accounts?.some(x=>x.account===a.account)&&ui.baseline)
        link(ktUIText('Ausgangssaldo'),()=>ui.baseline(a.account));
      if(office&&ledger&&!b)link(ktUIText('Saldo erfassen'),()=>openDesk('accounts',{position:a.account}));
    }
    actions.hidden=!actions.childElementCount;
  }
  function refresh(){
    alerts();body.replaceChildren();
    const rows=filtered();choices(rows);
    if(!rows.length)return;
    const source=details(body,ktUIText('Bankzugänge und Abgleich'));
    source.open=!!account.value;
    for(const a of rows){
      const bank=banks.get(a.account),w=a.window,c=a.comparison;
      const row=add(source,'div','pfq-source');
      add(row,'strong','',accountLabel(a.account));
      if(bank){
        add(row,'small','',ktUIText('Abruf ')+displayTime(bank.last,true)+ktUIText(' · Freigabe bis ')+textDate(bank.expires));
        const planned=ui.nextRead?.(bank.schedule);
        if(planned)add(row,'small','',planned);
        add(row,'small','',w?ktUIText('Angefragt ')+range(w.from,w.through)+' · '+w.pages+(w.pages===1?ktUIText(' Seite'):ktUIText(' Seiten'))+
          (w.complete?ktUIText(' · alle Seiten bestätigt'):ktUIText(' · eingeschränkt')):ktUIText('Kein bestätigter Abrufzeitraum.'));
      }else add(row,'small','',ktUIText('Nur Hauptbuch'));
      add(row,'small','',a.first?ktUIText('Einträge ')+range(a.first,a.last):ktUIText('Im Hauptbuch keine Einträge beobachtet.'));
      if(c){
        add(row,'small','',ktUIText('Im Abrufzeitraum verglichen · ')+c.checked+ktUIText(' Bankzeilen · ')+c.booked+ktUIText(' gebucht · ')+c.review+ktUIText(' offen · ')+c.unmatched+ktUIText(' ohne Treffer'));
        add(row,'small','',c.by_reference?ktUIText('Vergleich nach Kennung, Tag, Währung und Betrag.'):ktUIText('Mengenvergleich nach Tag, Währung und Betrag. Gleiche Werte können zu verschiedenen Buchungen gehören.'));
      }else if(bank)add(row,'small','',ktUIText('Kein sicherer Vergleich mit dem Hauptbuch möglich.'));
      if(w&&c?.checked)button(row,ktUIText('Abrufzeitraum öffnen'),'link',()=>drill({account:a.account,from_date:w.from,to_date:w.through}));
    }
    calendar(body,rows);
  }
  account.addEventListener('change',()=>{level='';refresh()});
  refresh();
  return id=>{
    account.value=id&&q.accounts.some(a=>a.account===id)?id:'';
    level='';refresh();
  };
};
