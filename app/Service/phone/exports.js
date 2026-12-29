'use strict';
var ktUIText=globalThis.KonturText || String;
window.pfExportReview=function({desk,start,add,box,field,btn,picker,accountItems,accounts,check,route,edit,commit,watchFile,alive,
  guard,dirty,leave,run,note,hint,row,small,tag,txRow,paginate,artist,signed,label,date,institution,reviewClosing}){
  const issues={
    connector:ktUIText('Cumulus-Datei nicht lesbar. Ein einzelnes Konto im Format kontur.statement.v1 auswählen.'),
    pdf_account:ktUIText('Wähle das verbundene Euro-Konto von Trade Republic für diesen PDF-Auszug.'),
    pdf_reader:ktUIText('Der PDF-Leser konnte die Datei nicht verarbeiten. Bitte die Seite neu laden und das PDF erneut auswählen.'),
    pdf_locked:ktUIText('Passwortgeschützte Auszüge werden nicht gelesen.'),
    pdf_layout:ktUIText('Der Aufbau ist nicht eindeutig. Bitte den deutschen Kontoauszug von Trade Republic mit Text auswählen.'),
    pdf_limit:ktUIText('Bitte einen kürzeren Kontoauszug wählen. Maximal 32 Seiten, 1.200 Bewegungen und 2 MiB.'),
    pdf_period:ktUIText('Der Zeitraum ist nicht eindeutig oder reicht in die Zukunft. Bitte einen abgeschlossenen Zeitraum wählen.'),
    pdf_amount:ktUIText('Die Salden und Bewegungen passen nicht zusammen. Der Abgleich wurde verworfen.'),
    pdf_columns:ktUIText('Ein- und Ausgänge lassen sich nicht sicher trennen. Bitte den Originalauszug prüfen.'),
    pdf_rows:ktUIText('Datum, Text und Saldo lassen sich nicht jeder Zeile zuordnen. Der gesamte Abgleich wurde verworfen.'),
    currency:ktUIText('Bitte einen Auszug in nur einer Währung wählen und die Kontowährung prüfen.'),
    account:ktUIText('Die Datei enthält mehrere Konten oder gehört nicht zum ausgewählten Konto.'),
    provider:ktUIText('Der Auszug gehört zu einer anderen Bank. Bitte das passende Konto auswählen.'),
    date:ktUIText('Datum nicht eindeutig. Bitte deutsche oder ISO-Datumsangaben verwenden.'),
    amount:ktUIText('Ein Betrag ist nicht centgenau oder nicht eindeutig lesbar.'),
    merchant:ktUIText('Eine Buchung hat keine eindeutige Bezeichnung.'),
    limit:ktUIText('Bitte einen kleineren Auszug wählen. Höchstens 2 MiB und 3.000 Zeilen.'),
    sheets:ktUIText('Bitte ein einzelnes, sichtbares Tabellenblatt ohne ausgeblendete Zeilen auswählen.'),
    active:ktUIText('Dateien mit Formeln, Makros oder aktiven Inhalten werden nicht verarbeitet.'),
    columns:ktUIText('Die Spalten passen nicht eindeutig zusammen.'),
    xlsx:ktUIText('Die Excel-Datei lässt sich nicht sicher prüfen. Bitte die Originaldatei oder CSV verwenden.'),
    reference:ktUIText('Eine Referenz ist mehrfach vorhanden oder nicht lesbar. Original prüfen.'),
    fee:ktUIText('Vorzeichen oder Gebühren lassen sich nicht mit dem Nettobetrag abstimmen.'),
    'zip-support':ktUIText('Dieser Browser kann den Auszug nicht öffnen. Bitte als CSV auswählen.')
  };
  const status={
    conflict:ktUIText('Widerspruch'),opposite:ktUIText('Vorzeichen prüfen'),ambiguous:ktUIText('Mehrdeutig'),absent:ktUIText('Nur im Auszug'),different:ktUIText('Andere Bezeichnung'),near:ktUIText('Datum prüfen'),
    unconfirmed:ktUIText('Keine bestätigte Buchung'),review:ktUIText('Im Hauptbuch zu prüfen'),similar:ktUIText('Gleiche Eckdaten'),identified:ktUIText('Mit Referenz gefunden')
  };
  const explain=e=>guard(false,issues[e.message]||ktUIText('Format nicht eindeutig. Bitte die Originaldatei mit Spaltenüberschriften wählen.'));
  const selectedAccount=(key)=>accounts().find(a=>a.account===key);
  const canReadTrade=a=>!!(a?.linked&&a.currency==='EUR'&&institution?.(a.account)==='trade');
  function open(initial){
    const p=start('journal',ktUIText('Kontoauszug abgleichen'),()=>route('journal'));
    const panel=box(p,ktUIText('Auszug auswählen'),ktUIText('Die Originaldatei bleibt in diesem Browser. Für eine Bankverbindung ist der Vergleich rein lesend.'));
    const account=picker(panel,ktUIText('Konto für den Abgleich'),[['',ktUIText('Konto auswählen')],...accountItems()]);
    const area=add(panel,'div','of-capture of-export-input');
    const input=field(area,ktUIText('CSV oder Excel auswählen'),'','file');
    input.accept='.csv,.tsv,.tab,.xlsx,.json,application/json,text/csv,text/tab-separated-values,application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
    const sheetTypes=input.accept;
    area.hidden=true;
    area.querySelector('label').prepend(window.pfIcon('upload'));
    const help=small(panel,ktUIText('Auch JSON aus einem eigenen Konnektor. Eine Währung, höchstens 2 MiB und 3.000 Zeilen.'));
    account.addEventListener('change',()=>{
      input.value='';area.hidden=!account.value;
      const trade=canReadTrade(selectedAccount(account.value));
      input.accept=sheetTypes+(trade?',.pdf,application/pdf':'');
      input.labels[0].lastChild.textContent=trade?ktUIText('PDF, CSV oder Excel auswählen'):ktUIText('CSV oder Excel auswählen');
      help.textContent=trade?
        ktUIText('Trade Republic → Profil → Dokumente → Kontoauszug. Deutsches PDF für das Euro-Cashkonto, bis 32 Seiten und 2 MiB.'):
        account.value&&selectedAccount(account.value)?.linked?
        ktUIText('Bestehende Bankverbindung. Der Abgleich fügt keine Buchungen hinzu.'):
        ktUIText('Neue Zeilen kannst du nach dem Vergleich zur Prüfung übernehmen.');
      help.textContent+=ktUIText(' Cumulus-JSON wird ebenfalls unterstützt.');
    });
    if(typeof initial==='string'&&initial&&selectedAccount(initial)){
      account.value=initial;
      account.dispatchEvent(new Event('change'));
    }
    input.addEventListener('click',()=>watchFile(input,'export/'+account.value,desk().version));
    input.addEventListener('change',()=>{
      const f=input.files?.[0];
      if(f&&alive()&&input.isConnected)run(()=>compare(f,account.value));
    });
    const formats=add(panel,'details','of-export-help');
    add(formats,'summary','',ktUIText('Tabellenformate'));
    small(formats,ktUIText('Export von PayPal, DKB, Revolut oder Finanzguru. CSV mit date, amount, currency und merchant oder ein einzelnes XLSX-Blatt ohne Formeln. Eine Währung, bis 3.000 Zeilen und 2 MiB.'));
    small(formats,ktUIText('Eigene Konnektoren als JSON im Format kontur.statement.v1. Das Kontokürzel muss genau passen. Es wird kein Code geladen.'));
    btn(formats,ktUIText('JSON-Beispiel laden'),()=>{
      const model={schema:'kontur.statement.v1',account:'demo',currency:'EUR',rows:[
        {date:'2026-03-12',amount_minor:'-345',merchant:ktUIText('Markt'),status:'booked'}]};
      window.pfDownload(window.KonturExchange.encode(model),'kontur-beispiel.json','application/json');
    },'link');
    const batches=new Map();
    for(const t of desk().rows.filter(t=>t.source==='export'&&t.importBatch)){
      const a=batches.get(t.importBatch)||[];a.push(t);batches.set(t.importBatch,a);
    }
    if(batches.size){
      const block=box(p,ktUIText('Übernommene Auszüge'),ktUIText('Bis zur ersten Zuordnung kannst du eine Auswahl vollständig zurücknehmen.'));
      for(const [batch,items] of batches){
        const key=items[0].account,n=items.filter(t=>t.status==='review').length;
        const info=box(block,label(key),date(items.at(-1).date)+' – '+date(items[0].date));
        row(info,items.length+ktUIText(' Zeilen'),n+ktUIText(' zu prüfen'));
        for(const t of items.filter(t=>t.status==='review').slice(0,3))txRow(info,t,()=>edit(t.id),ktUIText('Prüfen'));
        if(!items.some(x=>x.changed)&&!selectedAccount(key)?.linked){
          btn(info,ktUIText('Auswahl zurücknehmen'),()=>{
            if(confirm(ktUIText('Nur diese unbestätigten Zeilen entfernen? Die Originaldatei bleibt unverändert.')))
              return commit({op:'withdraw_export',batch},open,ktUIText('Auswahl zurückgenommen.'));
          },'link danger');
        }
      }
    }
  }
  async function compare(file,key){
    const account=selectedAccount(key);
    guard(account,ktUIText('Bitte zuerst ein Konto auswählen.'));
    let source,f;
    try{
      source=await window.pfExtract.parse(file,{trade:canReadTrade(account),today:desk().today,alive});
      if(!alive())return;
      const bank=institution?.(account.account)||window.pfInstitution?.(null,account.account,account.kind);
      f=await window.pfExtract.compare(source,account,desk().rows,desk().today,bank);
    }catch(e){if(alive())explain(e);return}
    if(!alive())return;
    const p=start('journal',ktUIText('Auszug prüfen'),()=>open(key));
    const headline=box(p,source.title+' · '+label(key),source.currency+
      (f.start?' · '+date(f.start)+' – '+date(f.end):''));
    const totals=new Map();
    if(f.previewOnly)hint(headline,ktUIText('Nur Vorschau. Der Auszug lässt sich diesem Konto nicht eindeutig zuordnen. Bitte Teilkonto und Währung im Original prüfen. Es werden keine Buchungen übernommen.'));
    for(const t of f.checked)totals.set(t.reason,1+(totals.get(t.reason)||0));
    for(const [key,name] of Object.entries(status))if(totals.has(key))row(headline,name,'',totals.get(key));
    if(f.extra.length)row(headline,ktUIText('Nur im Hauptbuch'),ktUIText('Kein genauer Treffer im Zeitraum'),f.extra.length);
    if(source.comparisonOnly){
      const s=source.summary;
      row(headline,ktUIText('Anfangssaldo'),date(s.start),signed(s.opening,'EUR'));
      row(headline,ktUIText('Zahlungseingänge'),'',signed(s.incoming,'EUR'));
      row(headline,ktUIText('Zahlungsausgänge'),'',signed(-s.outgoing,'EUR'));
      row(headline,ktUIText('Endsaldo laut PDF'),date(s.end),signed(s.closing,'EUR'));
      hint(headline,ktUIText('Die Rechnung stimmt für ')+source.items.length+(source.items.length===1?ktUIText(' Bewegung.'):ktUIText(' Bewegungen.'))+ktUIText(' Konto und Zeitraum im Original prüfen. Der Endsaldo gilt nur für das Cashkonto und bleibt beim Vergleich ungespeichert.'));
      const proposal=window.pfTradeStatement.suggest(source,account,desk().version,accounts().filter(canReadTrade));
      if(proposal&&reviewClosing){
        btn(headline,ktUIText('Endsaldo als Referenz prüfen'),leave(()=>reviewClosing(proposal)),'compact','wallet');
        small(headline,ktUIText('Öffnet einen Entwurf für dieses Konto. Erst deine Bestätigung speichert einen Ausgangssaldo.'));
      }
    }else hint(headline,ktUIText('Der Zeitraum reicht von der ersten bis zur letzten gebuchten Zeile der Datei. Gleiche Beträge oder Namen sind Hinweise. Sie belegen weder die Identität noch die Vollständigkeit.'));
    const report=box(p,ktUIText('Einträge vergleichen'),ktUIText('Die Originaldatei wird nach Verlassen der Ansicht verworfen.'));
    const filter=picker(report,ktUIText('Treffer anzeigen'),[['all',ktUIText('Alle Einträge')],...Object.entries(status).filter(([k])=>totals.has(k)),...(f.extra.length?[['extra',ktUIText('Nur im Hauptbuch')]]:[])]);
    const rows=add(report,'div'),selections=new Set(),eligible=f.checked.filter(t=>t.eligible);
    const actions=add(p,'section','of-box');
    const caption=add(actions,'h2','',ktUIText('Zur Prüfung übernehmen'));
    if(!eligible.length||account.linked)actions.hidden=true;
    if(account.linked)small(report,ktUIText('Bankkonto verbunden. Der Vergleich speichert keine Werte.'));
    else small(report,ktUIText('Du kannst nur neue, eindeutig lesbare Zeilen übernehmen. Ähnliche Beträge innerhalb von vier Tagen, offene oder unsichere Zeilen bleiben zur Einzelprüfung.'));
    const confirmed=check(actions,ktUIText('Ich habe Konto, Vorzeichen und alle ausgewählten Zeilen im Original geprüft.'));
    const review=add(actions,'div');
    small(actions,ktUIText('Bis zu 100 neue Zeilen. Übertragen werden nur Konto, Währung, Datum, Betrag und kurze Bezeichnung. Jede Zeile bleibt zunächst offen.'));
    const save=btn(actions,ktUIText('Auswahl zur Prüfung übernehmen'),()=>{
      guard(selections.size&&selections.size<=100&&confirmed.checked,ktUIText('Bitte die Auswahl und die Originaldatei bestätigen.'));
      const values=[...selections].map(({date,amount,merchant})=>({date,amount,merchant}));
      return commit({op:'export_rows',account:key,currency:account.currency,rows:values,evidence:true},
        open,ktUIText('Zur Prüfung übernommen. Keine Ausgabe und kein Saldo wurden geändert.'));
    },'primary','check');
    function update(){
      caption.textContent=selections.size+ktUIText(' zur Prüfung ausgewählt');save.hidden=!selections.size;
      confirmed.checked=false;
      review.replaceChildren();
      for(const x of selections)row(review,x.merchant,date(x.date),signed(x.amount,account.currency));
    }
    function draw(){
      rows.replaceChildren();
      if(filter.value==='extra'){
        paginate(rows,f.extra,(list,t)=>txRow(list,t,leave(()=>edit(t.id)),ktUIText('Nur im Hauptbuch')));
        return;
      }
      const ordered=Object.keys(status).flatMap(k=>filter.value==='all'||filter.value===k?f.checked.filter(x=>x.reason===k):[]);
      paginate(rows,ordered,(list,t)=>{
        const block=add(list,'div','of-line-check');
        row(block,t.merchant,date(t.date),signed(t.amount,source.currency));
        tag(block,status[t.reason],!['identified','similar'].includes(t.reason));
        if(t.reason==='opposite')hint(block,ktUIText('Gleicher Tag und Betrag mit anderem Vorzeichen. Das kann eine Erstattung oder eine andere Bewegung sein. Im Original prüfen.'));
        if(t.eligible){
          const choice=check(block,ktUIText('Zur Prüfung auswählen'),selections.has(t));
          choice.addEventListener('change',()=>{
            if(choice.checked&&selections.size>=100){choice.checked=false;note(ktUIText('Bitte höchstens 100 Zeilen auswählen.'),'error');return}
            if(choice.checked)selections.add(t);else selections.delete(t);
            update();
          });
          dirty(block);
        }
        for(const candidate of t.related)txRow(block,candidate,leave(()=>edit(candidate.id)),ktUIText('Im Hauptbuch'));
        if(t.counter.length){
          hint(block,ktUIText('Mögliche Gegenbewegung auf der Karte. Erst anhand beider Originale bestätigen.'));
          for(const c of t.counter)txRow(block,c,leave(()=>edit(c.id)),ktUIText('Gegenbewegung prüfen'));
        }
      });
    }
    filter.addEventListener('change',draw);dirty(actions);update();draw();
    btn(p,ktUIText('Andere Datei wählen'),leave(()=>open(key)),'link','upload');
  }
  return {open,compare};
};
