// No network, persistence, real customers or billing. All entries stay in this document.
const copy = {
  kicker:["Offline estimate · No subscription","Offline-Rechnung · Kein Aboabschluss"],
  title:["What does Cumulus Cloud cost?","Was kostet Cumulus Cloud?"],
  about:["Can €2.99 a month cover hosting, backups and support? Compare prices up to €5. The app and self-hosting stay free.","Reichen 2,99 € im Monat für Hosting, Sicherungen und Support? Vergleiche Preise bis 5 €. App und Eigenbetrieb bleiben kostenlos."],
  balance:["Monthly balance","Ergebnis im Monat"],
  floor:["Minimum gross price","Mindestpreis brutto"],
  target:["Break-even count","Kostendeckung ab"],
  targetNote:["Zahlende Abonnenten, bis 1.000 geprüft","Zahlende Abonnenten, bis 1.000 geprüft"],
  floorNote:["Per paid account per month","Je zahlendem Konto im Monat"],
  parameters:["Assumptions","Annahmen"], reset:["Reset","Zurücksetzen"],
  channel:["Payment route","Abrechnung"], plan:["Hosting","Hosting"],
  apple:["Apple · 30%","Apple · 30 %"], reduced:["Apple · 15%","Apple · 15 %"], web:["Web · Stripe","Web · Stripe"],
  noInfo:["Use estimates only. No account data is needed. Changing the language keeps your inputs. Closing the file clears them.","Nutze nur Schätzwerte. Beim Sprachwechsel bleiben sie erhalten. Die Datei speichert keine Eingaben."],
  outlook:["Can we keep this price?","Trägt sich dieser Preis?"],
  table:["Monthly results at different subscriber counts","Monatsergebnis nach Anzahl der Abos"],
  count:["Paid","Abos"],threshold:["Minimum price","Mindestpreis"],net:["Balance","Ergebnis"],
  limits:["The first group to break even may be followed by a loss at the next pricing tier. The number of former subscribers stays fixed.","Die Zahl der ehemaligen Abos bleibt gleich. Beim nächsten Tarif für E-Mail oder Hosting kann das Ergebnis erneut negativ werden."],
  channels:["Same price, other payment routes","Gleicher Preis, andere Abrechnung"],
  eligibility:["The lower Apple rate depends on eligibility. Stripe is a separate comparison for web sales, with 1.5% + €0.25 per payment and 0.7% Billing. No alternative checkout is enabled.","Für 15 % müssen die Apple-Voraussetzungen erfüllt sein. Stripe ist eine separate Modellrechnung für Webverkäufe mit 1,5 % + 0,25 € pro Zahlung und 0,7 % für Billing. Es ist kein alternativer Checkout aktiv."],
  ledger:["Where the money goes","Wofür das Geld reicht"],
  volume:["What the server handles","Was der Server verarbeitet"],
  costNote:["30 days. Includes support and two full reads per former subscriber. The estimate covers encrypted rows, transfer, mail and backup traffic. Include offsite storage, monitoring, the gateway and incident handling in the operations allowance. Check the real provider quote before a launch.","30 Tage. Support und zwei vollständige Lesevorgänge je ehemaligem Abo sind eingerechnet. Speicher für externe Kopien, Überwachung, Gateway und Notfallbetrieb müssen aus dem Betriebsbudget bezahlt werden. Vor dem Start echte Anbieterpreise prüfen."],
  links:["Check the assumptions","Annahmen nachprüfen"],
  caveat:["Illustrative prices in EUR. No provider or store is contacted. The Free tier may pause and requires available projects. Only these links open the web.","Rechenbeispiel in Euro. Es gibt keine Verbindung zu Anbietern. Der Free-Tarif kann pausieren und setzt verfügbare Projekte voraus. Nur die folgenden Links öffnen Webseiten."],
  model:["Assumptions and formulas","Annahmen und Formeln"],font:["Inter font license","Schriftlizenz Inter"],
  users:["Paid accounts","Zahlende Konten"], price:["Gross €/month","Brutto €/Monat"],
  retained:["Former subscribers","Ehemalige Abos"], projects:["Projects incl. tests","Projekte inkl. Tests"],
  ops:["Operations €/month","Betrieb €/Monat"], annual:["Apple €/year","Apple €/Jahr"], variable:["Other €/paid account","Sonstiges €/Abo"],
  vat:["VAT %","USt. in %"], reserve:["Reserve %","Rücklage in %"], fx:["EUR per USD","EUR je USD"],
  minutes:["Minutes per account","Minuten pro Konto"],hourly:["Support €/hour","Support €/Stunde"],
  linksCount:["Links per subscriber","Zugänge pro Abo"], minimum:["Minimum €/month","Minimum €/Monat"],
  included:["Included links","Enthaltene Zugänge"], perLink:["Per extra link €","Je weiterer Zugang €"],
  checks:["Syncs per day","Abgleiche am Tag"],pulls:["With a download","Davon mit Abruf"],writes:["With an update","Davon mit Änderung"],
  bytes:["Bytes per account","Bytes je Konto"],copies:["Backups/month","Kopien pro Monat"],storedCopies:["Backups kept","Kopien im Bestand"],
  baseMB:["Other DB data in MB","Übrige Daten in MB"],otherGB:["Other transfer in GB","Übriger Transfer in GB"],
  legacy:["Full downloads %","Vollabrufe in %"],overhead:["Transfer overhead %","Netzaufschlag in %"],
  emails:["Codes per month","Codes pro Monat"],peak:["Peak day share %","Spitzentag in %"],otherMail:["Other mail/month","Weitere Mails/Monat"],otherPeak:["Other mail at peak","Davon am Spitzentag"],
  fixed:["Costs and support","Kosten und Support"],
  fixedHint:["Pro includes one project at $25. Each additional small project adds $10. The defaults assume one minute per account per month.","Pro enthält ein Projekt für 25 $. Jedes weitere kleine Projekt kostet im Modell 10 $. Voreingestellt ist eine Minute Support pro Konto und Monat."],
  bank:["Bank access","Bankanbindung"],
  bankHint:["File imports do not need a bank contract. Enter a real quote if you model automatic connections. Costs are the minimum plus extra links beyond the allowance.","Dateiimporte brauchen keinen Bankvertrag. Bei einer automatischen Anbindung braucht es ein Angebot. Wir rechnen mit Monatsminimum plus weiteren Zugängen über dem Kontingent."],
  traffic:["Sync and backups","Sync und Sicherungen"],
  trafficHint:["Checks count all devices per day and subscriber. Each check can download or write at most once. Documents range from 1 to 6,000,000 bytes.","Abgleiche gelten je Abo und Tag über alle Geräte. Jeder Abgleich kann einmal abrufen oder schreiben. Ein Dokument hat 1 bis 6.000.000 Bytes."],
  mail:["Sign-in emails","Anmeldecodes"],
  mailHint:["Per stored account, plus other usage. Above 100 a day or 3,000 a month we model $20 for 50,000, then $0.90 per extra thousand.","Je gespeichertem Konto plus sonstige Nutzung. Über 100 am Tag oder 3.000 im Monat rechnen wir mit 20 $ für 50.000 und 0,90 $ je weitere Tausend."],
  network:["Free transfer exceeded.","Transferlimit im Free-Tarif überschritten."],
  database:["Free database capacity exceeded.","Datenbank zu groß für den Free-Tarif."],
  mau:["Free active user limit exceeded.","Zu viele aktive Nutzer für den Free-Tarif."],
  projectsLimit:["More than two free projects requested.","Mehr als zwei kostenlose Projekte eingeplant."],
  archive:["Larger backup infrastructure required.","Größere Sicherungsinfrastruktur nötig."],
  noBackup:["No scheduled backup or retention.","Sicherung oder Aufbewahrung fehlt."],
  noQuote:["A bank quote is missing. No margin is assumed.","Ein Bankangebot fehlt. Ohne Preis gibt es kein belastbares Ergebnis."],
  unchecked:["On hold","Offen"], above:["Above €5","Über 5 €"],notFound:["None","Keine"],
  gross:["Gross revenue","Bruttoumsatz"],tax:["VAT","Umsatzsteuer"],fees:["Fees","Gebühren"],risk:["Reserve","Rücklage"],
  membership:["Apple membership","Apple-Mitgliedschaft"], platform:["Supabase base","Supabase-Grundpreis"],
  use:["Supabase overages","Mehrverbrauch Supabase"], labor:["Support","Support"],other:["Other costs","Sonstige Kosten"],
  networkGB:["Monthly traffic","Transfer im Monat"],dbGB:["Database","Datenbank"],storedGB:["Retained copies","Sicherungsspeicher"],
  monthMail:["Messages/month","Mails pro Monat"],dayMail:["Messages on peak day","Mails am Spitzentag"],accounts:["Bank links","Bankzugänge"],owners:["Stored accounts","Gespeicherte Konten"],
  mailTier:["Mail plan","Mailtarif"],free:["Free tier","Free-Tarif"],paid:["Paid tier","Bezahlt"],
  invalid:["Check your entries. The gross price may not exceed €5. Downloads plus updates must fit within checks. Peak mail cannot exceed monthly mail.","Bitte Eingaben prüfen. Der Bruttopreis darf höchstens 5 € betragen. Abrufe plus Änderungen dürfen die Abgleiche nicht überschreiten. Der Spitzentag darf nicht größer als der Monat sein."],
};
const groups = {
  fixed:["ops","annual","variable","fx","minutes","hourly","vat","reserve"],
  bank:["links","minimum","included","perLink"],
  traffic:["bytes","checks","pulls","writes","legacy","copies","storedCopies","overhead","baseMB","otherGB"],
  mail:["emails","peak","otherMail","otherPeak"],
};
const id = key => document.getElementById(key);
const el = (kind, label) => {
  const x = document.createElement(kind);
  if (label) x.dataset.text = label;
  return x;
};
const controls = new Map();
const addFields = (root, names) => {
  for (const name of names) {
    const label = el("label"), field = el("input");
    const [min, max, places=0] = ranges[name];
    field.id = name;
    field.type = "text";
    field.inputMode = places ? "decimal" : "numeric";
    field.maxLength = 14;
    field.autocomplete = "off";
    field.required = true;
    field.value = String(sample[name]);
    field.title = min + " – " + max;
    field.setAttribute("aria-describedby","alert");
    label.append(el("span", name === "links" ? "linksCount" : name), field);
    root.append(label);
    controls.set(name, field);
  }
};
addFields(id("primary"), ["users","price","retained","projects"]);
for (const [k, names] of Object.entries(groups)) {
  const d = el("details"), body = el("div");
  body.className = "fields";
  d.append(el("summary",k), el("p",k+"Hint"),body);
  addFields(body,names);
  id("extra").append(d);
}

let de = false;
const t = key => copy[key][de ? 1 : 0];
const txt = (en, german) => de ? german : en;
const format = (n, opts={}) => new Intl.NumberFormat(de?"de-DE":"en-IE",opts).format(n);
const money = n => !Number.isFinite(n) ? t("unchecked") : format(Math.abs(n)<0.00001 ? 0 : n,
  { style:"currency",currency:"EUR",minimumFractionDigits:2 });
const rate = v => v.flags.length ? t("unchecked") : v.floor === null ? t("above") : money(v.floor);
const sign = (node,value) => {
  if (Number.isFinite(value)) node.dataset.positive = String(value>=-1e-8);
  else delete node.dataset.positive;
};
function ledger(key, rows) {
  id(key).replaceChildren(...rows.map(([name,value,signed]) => {
    const wrap = el("div"), a = el("dt"), b = el("dd");
    a.textContent = t(name); b.textContent = value; sign(b,signed);
    wrap.append(a,b);
    return wrap;
  }));
}
function paint(key, value) {
  id(key).textContent = value;
  id(key).classList.toggle("long", value.length>12);
}
function inputValues() {
  const data = {};
  for (const [key,x] of controls) {
    const s = x.value.trim().replace(",",".");
    const [min,max,places=0] = ranges[key];
    const valid = /^\d+(?:\.\d+)?$/.test(s) && Number(s)>=min && Number(s)<=max &&
      (s.split(".")[1] || "").length <= places;
    x.setAttribute("aria-invalid",String(!valid));
    if (valid) data[key] = Number(s);
  }
  if (data.pulls + data.writes > data.checks) id("checks").setAttribute("aria-invalid","true");
  if (data.otherPeak > data.otherMail) id("otherPeak").setAttribute("aria-invalid","true");
  return data;
}
function render() {
  const c = inputValues(), channel = id("channel").value, plan = id("plan").value;
  const bad = document.querySelectorAll("input[aria-invalid=true]");
  id("output").hidden = bad.length>0;
  id("alert").hidden = !bad.length;
  if (bad.length) {
    const first = bad[0];
    id("alert").textContent = first.labels[0].textContent+" ("+first.title+"). "+t("invalid");
    for (const k of ["balance","floor","target"]) paint(k,"—");
    for (const k of ["headnote","floor-note","target-note"]) id(k).textContent = "";
    sign(id("balance"),null);
    id("headnote").textContent = id("alert").textContent;
    return;
  }
  id("alert").textContent = "";
  const result = estimate(channel,plan,c), {load,flags} = result;
  const fit = firstFit(channel,plan,c);
  const ceiling = estimate(channel,plan,{...c,price:5});
  const valid = !flags.length;
  const net = valid ? result.balance : null;
  paint("balance", money(net));
  sign(id("balance"),net);
  paint("floor", rate(result));
  paint("target", fit===null?(valid?t("notFound"):t("unchecked")):format(fit));
  id("headnote").textContent = format(c.users)+txt(" paid at "," Abos à ")+money(c.price);
  id("floor-note").textContent = t("floorNote");
  id("target-note").textContent = t("targetNote");
  let verdict;
  if(!valid) verdict = flags.map(f=>t(f==="projects"?"projectsLimit":f)).join(" ");
  else if(result.withinBudget) verdict = txt("This covers the modeled costs. The monthly surplus is ","Die modellierten Kosten sind gedeckt. Der Überschuss beträgt im Monat ")+money(net)+".";
  else if(ceiling.withinBudget) verdict = txt("At €5 per month the total surplus would be ","Bei 5 € im Monat blieben insgesamt ")+money(ceiling.balance)+txt(". A smaller group can still run at a loss."," übrig. Bei weniger Abos kann das Ergebnis wieder negativ werden.");
  else verdict = txt("Even at €5, this group would need an extra ","Selbst bei 5 € fehlen für diese Gruppe ")+money(-ceiling.balance)+txt(" each month."," im Monat.");
  if(plan==="free") verdict += txt(" Free project slots and uptime are not guaranteed."," Freie Projektplätze und dauerhafte Verfügbarkeit sind nicht garantiert.");
  id("verdict").textContent = verdict;
  id("compare").replaceChildren(...cohorts(channel,plan,c).map(v=>{
    const row=el("tr");
    if (v.users===c.users) row.setAttribute("aria-current","true");
    const count=el("th"), price=el("td"), balance=el("td");
    count.scope="row";count.textContent=format(v.users);
    price.textContent=rate(v);
    const value=v.flags.length?null:v.balance;
    balance.textContent=money(value);sign(balance,value);
    row.append(count,price,balance);
    return row;
  }));
  ledger("comparison",Object.keys(channels).map(k=>{
    const v=estimate(k,plan,c);
    const value=v.flags.length?null:v.balance;
    return [k,money(value),value];
  }));
  const items = [["gross", result.gross], ["tax", -result.tax], ["fees",-result.fees],["risk",-result.risk]];
  for(const [k,n] of Object.entries(result.costs)) items.push([k,n===null?null:-n]);
  items.push(["balance",net]);
  ledger("items",items.map(([k,n])=>[k,money(n),k==="balance"?n:null]));
  const gb=n=>format(n,{maximumFractionDigits:3})+" GB";
  ledger("capacity",[["owners",format(load.owners)],["dbGB",gb(load.dbGB)],["networkGB",gb(load.networkGB)],
    ["storedGB",gb(load.storedGB)],["monthMail",format(load.monthMail)],["dayMail",format(load.dayMail)],
    ["mailTier",load.paidMail?t("paid"):t("free")],["accounts",format(load.accounts)]]);
}
const buttons = document.querySelectorAll("[data-lang]");
function switchLanguage(lang) {
  de=lang==="de";
  document.documentElement.lang=lang;
  document.title=txt("Cumulus Cloud · Hosting costs","Cumulus Cloud · Betriebskosten");
  for (const x of document.querySelectorAll("[data-text]")) x.textContent=t(x.dataset.text);
  for (const b of buttons) b.setAttribute("aria-pressed",String(b.dataset.lang===lang));
  for (const x of controls.values()) x.value=de?x.value.replace(".",","):x.value.replace(",",".");
  render();
}
for (const b of buttons) b.addEventListener("click",()=>switchLanguage(b.dataset.lang));
id("parameters").addEventListener("submit",e=>e.preventDefault());
for(const key of ["input","change"])id("parameters").addEventListener(key,render);
id("reset").addEventListener("click",()=>{
  for (const [key,x] of controls) x.value=String(sample[key]);
  id("channel").value="apple"; id("plan").value="pro";
  switchLanguage(de?"de":"en");
});
switchLanguage(location.hash==="#de"?"de":"en");
