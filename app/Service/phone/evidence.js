'use strict';
var ktUIText=globalThis.KonturText || String;
// Evidence stays inside the masked owner workspace. No bank or ledger mutation.
window.pfEvidence=function(ctx) {
  const {desk,accounts,label,guard,route,add,date,money,btn,box,grid,row,field,picker,numeric,amount,check,
    clean,dirty,commit,start,small,hint,tag,details}=ctx;
  const {berlin,instants}=window.pfObservedTime;
  const kinds={display:ktUIText('App-Anzeige'),available:ktUIText('Verfügbarer Betrag'),card:ktUIText('Kartensaldo'),wallet:ktUIText('Wallet-Guthaben'),
    debt:ktUIText('Restschuld'),pay_later:ktUIText('Ratenkredit'),fund:ktUIText('Fondsvermögen'),pending:ktUIText('Vormerkung'),
    scheduled:ktUIText('Angekündigte Belastung'),unavailable:ktUIText('Stand offen')};
  const sources={bank_app:ktUIText('Bank-App'),owner:ktUIText('Eigene Angabe'),statement:ktUIText('Abrechnung')};
  const allowed={display:['cash','wallet'],available:['cash','wallet','card'],card:['card'],wallet:['wallet'],debt:['loan','card'],fund:['investment']};
  const reasons={identity:ktUIText('Zuordnung offen'),scope:ktUIText('Kontoprofil prüfen'),maintenance:ktUIText('Wartung'),awaiting:ktUIText('Beleg fehlt'),separate:ktUIText('Separates Vermögen'),confirmed:ktUIText('Zugeordnet')};
  const amountText=x=>Number.isSafeInteger(x.amount)?money(x.amount,x.currency):ktUIText('Offen');
  const stamp=x=>{
    const a=berlin(Date.parse(x.start)),b=berlin(Date.parse(x.end));
    return date(x.start,true)+(a===b?'':a.slice(0,10)===b.slice(0,10)?'–'+b.slice(-5):' – '+date(x.end,true))+ktUIText(' Uhr');
  };
  const pending=x=>!['confirmed','separate'].includes(x.reason);
  const pickAccount=(p,cc,k)=>{
    const opts=accounts().filter(a=>a.currency===cc&&allowed[k]?.includes(a.kind));
    return picker(p,ktUIText('Konto'),[['',ktUIText('Noch offen')],...opts.map(a=>[a.account,label(a.account)+' · '+a.currency])]);
  };
  function list(forAccount){
    const p=start('accounts',ktUIText('App-Nachweise'),()=>route('accounts'));
    const items=desk().evidence||[],open=items.filter(pending).length;
    const head=add(p,'div','ev-bar');
    small(head,items.length+ktUIText(' Nachweise · ')+open+ktUIText(' offen'));
    btn(head,ktUIText('Nachweis erfassen'),create,'primary compact','plus');
    const body=add(p,'div','of-layout');
    const panel=box(body,ktUIText('Beobachtungen'));
    const filter=picker(panel,ktUIText('Ansicht'),[['all',ktUIText('Alle Nachweise')],['open',ktUIText('Offene Zuordnungen')],['confirmed',ktUIText('Zugeordnet')],
      ['fund',ktUIText('Fondsvermögen')],['scheduled',ktUIText('Vormerkungen & Termine')]]);
    if(forAccount&&items.some(x=>x.account===forAccount)){
      filter.add(new Option(label(forAccount),'selected'));filter.value='selected';
    }
    const result=add(panel,'div','ev-list');
    function render(){
      result.replaceChildren();
      const shown=items.filter(x=>filter.value==='all'||filter.value==='selected'&&x.account===forAccount||filter.value==='open'&&pending(x)||
        filter.value==='confirmed'&&x.reason==='confirmed'||filter.value==='fund'&&x.kind==='fund'||
        filter.value==='scheduled'&&['scheduled','pending'].includes(x.kind));
      for(const x of shown)row(result,x.label,[kinds[x.kind],x.reason==='confirmed'?date(x.start):reasons[x.reason]].join(' · '),
        amountText(x),()=>show(x),null,pending(x)?'of-open':'');
      if(!shown.length)small(result,ktUIText('Keine passenden Nachweise.'));
    }
    filter.onchange=render;render();
    const aside=add(body,'aside');
    const info=box(aside,ktUIText('Abgleich'),ktUIText('Eine App-Anzeige gilt zum abgelesenen Zeitpunkt. Sie ändert weder den Buchsaldo noch die Prognose.'));
    small(info,ktUIText('Bei mehreren Konten mit gleichem Betrag prüfe die Kontokennung in der Bank-App. Kreditrahmen und offene Vormerkungen bleiben separat.'));
    btn(info,ktUIText('Konten & Salden'),()=>route('accounts'),'link','wallet');
  }
  function show(x){
    const p=start('accounts',ktUIText('Nachweis'),list);
    const panel=box(p,x.label);
    tag(panel,kinds[x.kind],pending(x));
    row(panel,x.loan?ktUIText('Kapitalsaldo'):ktUIText('Anzeige'),x.loan?ktUIText('Verbindlichkeit'):x.currency,amountText(x));
    row(panel,ktUIText('Quelle'),x.loan&&x.source==='bank_app'?ktUIText('Kreditportal'):sources[x.source],null);
    row(panel,ktUIText('Abgelesen'),stamp(x)+' · Berlin',null);
    if(x.effective)row(panel,x.kind==='scheduled'?ktUIText('Angekündigt für'):ktUIText('Vorgemerkt am'),date(x.effective),null);
    if(x.account)row(panel,ktUIText('Konto'),label(x.account),null);
    if(x.loan){
      const l=x.loan;
      const percent=new Intl.NumberFormat((globalThis.KonturLocale||'de-DE'),{minimumFractionDigits:2,maximumFractionDigits:2});
      row(panel,ktUIText('Auszahlungsphase'),ktUIText('Vertrag vom ')+date(l.contracted),percent.format(l.rate_bps/100)+' %');
      row(panel,ktUIText('Maximale Zusage'),ktUIText('Kreditrahmen'),money(l.ceiling,x.currency));
      hint(panel,ktUIText('Der Kapitalsaldo wurde im Portal abgelesen. Der Stichtag des Kontoauszugs ist offen. Der Kreditrahmen zählt nicht als Guthaben.'));
      const schedule=box(p,ktUIText('Auszahlungsplan'));
      row(schedule,ktUIText('Gewünschter Betrag'),ktUIText('Vor Abzügen'),money(l.requested,x.currency));
      for(const pay of l.payouts)row(schedule,date(pay.due),ktUIText('Netto laut Plan'),money(pay.net,x.currency));
      row(schedule,ktUIText('Ab ')+date(l.unknown_from),ktUIText('Kein Nettobetrag ausgewiesen'),ktUIText('Offen'));
      hint(schedule,ktUIText('Geplante Kreditauszahlungen. Erst der tatsächliche Eingang zählt für den Kontostand. Keine automatische Fortschreibung.'));
    }
    else if(x.kind==='unavailable')hint(panel,ktUIText('Kein bestätigter Stand. ')+(x.reason==='maintenance'?ktUIText('Onlinezugang in Wartung.'):ktUIText('Bitte den nächsten Beleg prüfen.')),true);
    else if(x.kind==='scheduled'||x.kind==='pending')hint(panel,ktUIText('Nur ein Hinweis zum Abgleich. Diese Zeile erzeugt keine weitere Buchung.'));
    else if(x.kind==='fund')hint(panel,ktUIText('Als Anlage getrennt ausgewiesen. Dieses Vermögen ist kein Kontoguthaben.'));
    else if(x.kind==='pay_later')hint(panel,ktUIText('Ratenverbindlichkeiten sind vom Wallet getrennt. Das Kontoprofil muss separat überprüft werden.'),x.reason==='scope');
    else hint(panel,ktUIText('Historischer Nachweis. Eine Zuordnung verändert keine Buchung, Prognose oder Fortschreibung.'));
    if(!x.account&&allowed[x.kind]){
      const allowedChoice=pickAccount(panel,x.currency,x.kind);
      if(allowedChoice.options.length<2){
        small(panel,ktUIText('Kein passendes Konto mit dieser Währung und Art. Ein zusätzliches Konto lässt sich unter „Salden“ erfassen.'));
      }else{
        const verified=check(panel,x.reason==='scope'?ktUIText('Privates Profil, Kennung und Währung stimmen mit der Freigabe überein.'):ktUIText('Ich habe Kontoart, Währung und eindeutige Kennung am Original geprüft.'));
        dirty(panel);
        btn(panel,ktUIText('Zuordnung bestätigen'),()=>{
          guard(verified.checked&&allowedChoice.value,ktUIText('Bitte wähle das Konto aus und prüfe die Zuordnung am Original.'));
          return commit({op:'match_observation',id:x.id,account:allowedChoice.value,verified:true},list,ktUIText('Nachweis zugeordnet. Beträge bleiben unverändert.'));
        },'primary','check');
      }
    }
    if(x.matched)btn(panel,ktUIText('Zuordnung lösen'),()=>{
      if(confirm(ktUIText('Die Zuordnung lösen und den Nachweis behalten?')))return commit({op:'match_observation',id:x.id,verified:true,account:null},list);
    },'link danger');
    if(x.manual&&!x.matched)btn(panel,ktUIText('Nachweis löschen'),()=>{
      if(confirm(ktUIText('Diesen eigenen Nachweis entfernen? Die Kontostände bleiben erhalten.')))return commit({op:'withdraw_observation',id:x.id,verified:true,account:null},list);
    },'link danger');
  }
  function create(){
    const p=start('accounts',ktUIText('Nachweis erfassen'),list);
    const panel=box(p,ktUIText('App oder Abrechnung'),ktUIText('Nur den abgelesenen Betrag übernehmen. Keine Konto- oder Kartennummern eingeben.'));
    const title=field(panel,ktUIText('Bezeichnung'),'','text',ktUIText('z. B. Reisekonto'));title.maxLength=60;
    const g=grid(panel);
    const kind=picker(g,ktUIText('Art'),Object.entries(kinds).filter(([k])=>allowed[k]||k==='pay_later'));
    const cc=picker(g,ktUIText('Währung'),ctx.supported,'EUR');
    const value=numeric(g,ktUIText('Betrag'));
    const sign=picker(g,ktUIText('Vorzeichen'),[['+',ktUIText('Plus')],['-',ktUIText('Minus')]]);
    const accountArea=add(panel,'div');let account;
    const source=picker(panel,ktUIText('Quelle'),Object.entries(sources));
    const time=grid(panel);
    const when=field(time,ktUIText('Datum'),desk().today,'date'),clock=field(time,ktUIText('Uhrzeit in Berlin'),'','time');when.max=desk().today;
    const checked=check(panel,ktUIText('Ich habe Betrag, Zeitpunkt, Währung und gegebenenfalls das Konto am Original geprüft.'));
    function refresh(){
      accountArea.replaceChildren();account=pickAccount(accountArea,cc.value,kind.value);
      accountArea.hidden=kind.value==='pay_later';
      const debt=['debt','pay_later'].includes(kind.value);
      sign.value=debt?'-':'+';
      sign.disabled=debt||['wallet','fund'].includes(kind.value);
      checked.checked=false;
    }
    kind.onchange=cc.onchange=refresh;refresh();dirty(panel);
    btn(panel,ktUIText('Nachweis speichern'),()=>{
      const name=clean(title),number=amount(value,'zero')*(sign.value==='-'?-1:1);
      const local=clean(when)+'T'+clean(clock).slice(0,5),times=instants(local);
      guard(times.length===1,ktUIText('Die Uhrzeit ist wegen der Zeitumstellung ungültig oder mehrdeutig. Bitte den eindeutigen Belegzeitpunkt verwenden.'));
      const at=new Date(times[0]).toISOString();
      guard(Date.parse(at)<=Date.now(),ktUIText('Der Zeitpunkt liegt in der Zukunft.'));
      guard(checked.checked,ktUIText('Bitte die Angaben am Original prüfen und bestätigen.'));
      return commit({op:'observe',label:name,account:account.value||null,currency:cc.value,amount:number,kind:kind.value,
        start:at,end:at,source:source.value,verified:true},list,ktUIText('Nachweis gespeichert. Buchsaldo und Prognose bleiben unverändert.'));
    },'primary','check');
  }
  return {list};
};
