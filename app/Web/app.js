'use strict';
var ktUIText=globalThis.KonturText || String;
// The preview is intentionally closed to imports, accounts and external agents.
(() => {
  const doc=document, main=doc.querySelector('main'), sheet=doc.getElementById('sheet');
  const el=id=>doc.getElementById(id);
  const original=globalThis.KonturExample, model=globalThis.KonturModel;
  const data={...original,categories:original.categories.map(c=>({...c}))};
  let names=['Jun','Jul','Aug','Sep',ktUIText('Okt'),'Nov'];
  let views={start:ktUIText('Start'),month:ktUIText('Monat'),spend:ktUIText('Ausgaben'),plans:ktUIText('Szenarien'),agent:ktUIText('Agenten'),design:ktUIText('Design')};
  const byKey=k=>data.categories.find(c=>c.key===k);
  const mean=xs=>Math.trunc(xs.reduce((s,x)=>s+x,0)/xs.length);
  let fmt=[0,2].map(d=>new Intl.NumberFormat((globalThis.KonturLocale||'de-DE'),{style:'currency',currency:'EUR',maximumFractionDigits:d,minimumFractionDigits:d}));
  const eur=(c,always=false)=>fmt[always||c%100?1:0].format(c/100);
  const hits=xs=>xs.filter(x=>x>=target).length;
  const say=t=>{el('notice').textContent=t};
  let held=null,target=15000,pace=2,view='start',protect=['sport','travel'],plan,run;
  const art={
    start:'M3 11 12 3l9 8M5 10v10h5v-6h4v6h5V10',
    month:'M5 21V4c5-5 9 4 16 0v10c-7 4-11-5-16 0',
    spend:'M3 20h18M5 16V9m5 7V4m5 12v-5m5 5V7',
    plans:'M3 7h5m4 0h9M3 17h10m4 0h4M8 7a2 2 0 1 0 4 0 2 2 0 1 0-4 0m5 10a2 2 0 1 0 4 0 2 2 0 1 0-4 0',
    agent:'M9 6a3 3 0 1 1-6 0 3 3 0 0 1 6 0m12 0a3 3 0 1 1-6 0 3 3 0 0 1 6 0M15 18a3 3 0 1 1-6 0 3 3 0 0 1 6 0M9 6h6M7 9l4 6m6-6-4 6',
    design:'M4 13 3 11l2-2V6l3-1 2-2h4l2 2 3 1v3l2 2-1 3-2 1v3l-3 1-1 2h-4l-1-2-3-1v-3zM16 12a4 4 0 1 1-8 0 4 4 0 0 1 8 0',
    back:'M19 12H5m7-7-7 7 7 7',arrow:'M4 12h16m-7-7 7 7-7 7',more:'m9 5 7 7-7 7',
    plus:'M12 4v16M4 12h16',up:'M5 19 18 6M7 6h11v11',close:'M6 6l12 12M6 18 18 6',
    pen:'M15 5l4 4M4 20l1-5L17 3l4 4L9 19z',
    lock:'M5 10h14v11H5zM8 10V7a4 4 0 0 1 8 0v3',
    copy:'M9 9h11v12H9zM5 16H3V3h12v2',
    shopping:'M4 7h16v14H4zM9 10V6a3 3 0 0 1 6 0v4',
    takeaway:'M3 20V8l3-4h6l3 4M3 9h10M4 20h5m3-7h9l-1 8h-7zM17 13l2-6 3-1',
    coffee:'M3 9h14v6a6 6 0 0 1-6 6H9a6 6 0 0 1-6-6zM17 10h2a3 3 0 0 1 0 6h-2M7 3v3m5-3v3',
    taxi:'M3 12l3-6h12l3 6v7h-3v-2H6v2H3zM3 12h18M6 14h1m10 0h1M10 4h4',
    dining:'M4 3v6l3 3 3-3V3M7 3v18M18 3c-4 1-4 9-4 11h4m0-11v18',
    bills:'M5 3h14v18l-4-2-3 2-3-2-4 2zM9 8h6m-6 5h4',
    digital:'M2 4h20v13H2zM8 21h8m-4-4v4',
    groceries:'M2 4h3l2 12h12l3-9H6M8 19v1m10-1v1',
    home:'M3 11 12 3l9 8M5 10v10h14V10',
    sport:'M3 9v6m3-9v12m12-12v12m3-9v6M6 12h12',
    transit:'M5 17V6q0-3 3-3h8q3 0 3 3v11H5zm0-5h14M8 14v.3m8-.3v.3M8 17l-3 4m11-4 3 4',
    travel:'M3 12h7l-3-9h3l5 9h5l2 1.5L20 15h-5l-5 6H7l3-6H3z'
  };
  const icon=k=>'<svg class="icon" aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.65" stroke-linecap="round" stroke-linejoin="round"><path d="'+art[k]+'"/></svg>';
  const btn=(action,body,cls='btn')=>'<button class="'+cls+'" data-act="'+action+'">'+body+'</button>';
  const heading=(name,extra='')=>ktUIText('<div class="heading"><div><div class="eyebrow">Juni bis November 2026</div><h1>')+name+'</h1></div>'+extra+'</div>';
  const changeGoal=()=>btn('goal',ktUIText('Ziel ')+eur(target)+icon('pen'));
  const reset=()=>btn('reset',ktUIText('Beispiel zurücksetzen'),'actionlink');
  const protectBar=()=>'<div class="fineprint"><div class="inline">'+icon('lock')+ktUIText('<span>Geschützt · ')+(protect.map(k=>byKey(k).label).join(', ')||ktUIText('Keine Auswahl'))+'</span></div>'+btn('protect',icon('plans')+ktUIText('Prioritäten'))+'</div>';
  const paceBar=()=>'<div class="seg" role="group" aria-label="Intensität">'+[ktUIText('Sanft'),ktUIText('Ausgewogen'),ktUIText('Intensiv')].map((name,i)=>'<button data-act="pace-'+(i+1)+'" aria-pressed="'+(pace===i+1)+'">'+name+'</button>').join('')+'</div>';
  const row=(k,text,money,cls='')=>btn('category-'+k,'<span class="badge">'+icon(k)+'</span><span><strong>'+byKey(k).label+'</strong><small>'+text+'</small></span><b class="'+cls+'">'+money+'</b>'+icon('more'),'row');
  function chart(xs,goal,months=names.slice(3)) {
    const top=Math.max(1,goal,...xs)*1.09;
    return '<div class="chart">'+xs.map((n,i)=>'<div class="barline"><span class="quiet">'+months[i]+'</span><div class="track" aria-hidden="true"><i class="'+(n<goal?'missed':'')+'" style="width:'+Math.max(0,n/top*100)+'%"></i>'+(goal?'<b style="left:'+100*goal/top+'%"></b>':'')+'</div><span class="amount">'+eur(n,true)+'</span></div>').join('')+'</div>';
  }
  function score(xs,card=true) {
    return '<section class="'+(card?'side':'')+ktUIText('"><div class="bar"><h3>Rückblick</h3><span class="chip">')+hits(xs)+ktUIText(' von 3 im Ziel</span></div>')+chart(xs,target)+ktUIText('<div class="meta">Simuliert pro Monat<strong class="amount">Ø ')+eur(mean(xs),true)+'</strong></div></section>';
  }
  function shortcuts(){
    const actions=[['agent','journal',ktUIText('Agent fragen'),'Agent'],['plans','documents',ktUIText('Pläne vergleichen'),ktUIText('Vergleich')],['mix','coins',ktUIText('Kombination finden'),ktUIText('Kombinieren')]];
    return '<div class="shortcuts">'+actions.map(([dest,art,full,short])=>btn(dest,'<span data-art="'+art+'"></span><span class="full-label">'+full+'</span><span class="compact-label">'+short+'</span>'+icon('up'),'shortcut')).join('')+'</div>';
  }
  function limits() {
    return '<div class="list">'+plan.steps.map(s=>row(s.key,ktUIText('Typisch ')+eur(s.baseline)+' · Limit '+eur(s.cap),'−'+eur(s.reduction),'money')).join('')+'</div>'+
      (plan.steps.length?'':ktUIText('<p class="caption">Alle veränderbaren Bereiche sind geschützt. Du kannst die Auswahl unter Prioritäten ändern.</p>'));
  }
  function rememberButton(){
    return held?btn('month',ktUIText('Mein Monat ')+icon('arrow'),'btn main'):
      plan.steps.length?btn('pin',ktUIText('Für Dezember merken ')+icon('arrow'),'btn main'):btn('protect',ktUIText('Prioritäten ändern'),'btn main');
  }
  function month() {
    const top=ktUIText('<div class="heading"><div><div class="eyebrow">Fiktives Monatsende · Dezember 2026</div><h1>Mein Monat</h1></div></div>');
    if(!held) return top+ktUIText('<div class="panel stack"><p>Halte die Limits fest und vergleiche sie mit den Ausgaben im Beispielmonat. Dein Plan bleibt bis zum Neuladen auch dann erhalten, wenn du weitere Varianten ausprobierst.</p>')+limits()+'<div class="inline">'+rememberButton()+btn('start',ktUIText('Zurück zum Plan'))+'</div></div>';
    const gap=held.difference-held.target;
    const lines=held.lines.map(s=>'<div class="body-row"><span><strong>'+byKey(s.key).label+'</strong><small>'+eur(s.spent)+ktUIText(' ausgegeben · Limit ')+eur(s.cap)+'</small></span><b>'+eur(Math.abs(s.spent-s.cap))+(s.spent>s.cap?ktUIText(' darüber'):s.spent===s.cap?ktUIText(' Differenz'):ktUIText(' übrig'))+'</b></div>').join('');
    return top+ktUIText('<div class="columns"><section><div class="bar"><h2>Festgehaltene Limits</h2></div><div class="list">')+lines+ktUIText('</div><p class="caption note">Das Ergebnis vergleicht die Ausgaben in diesen Bereichen mit den typischen Werten von Juni bis August. Es sagt nichts über den Kontostand aus.</p></section><aside class="card"><h3>Veränderung</h3><strong class="number">')+eur(Math.abs(held.difference),true)+(held.difference<0?ktUIText(' mehr'):ktUIText(' weniger'))+'</strong><p>'+(gap<0?ktUIText('Zum Ziel fehlen ')+eur(-gap)+'.':gap===0?ktUIText('Ziel erreicht.'):eur(gap)+ktUIText(' über dem Ziel.'))+ktUIText('</p><div class="caption meta">Monatsziel<strong>')+eur(held.target)+ktUIText('</strong></div><div class="meta">Geplant<strong>')+eur(held.planned)+'</strong></div></aside></div><div class="fineprint">'+btn('unpin',ktUIText('Beispielplan lösen'),'actionlink')+btn('start',ktUIText('Zurück zum Plan ')+icon('arrow'),'btn main')+'</div>';
  }
  function start(){
    const diff=plan.planned-target;
    return ktUIText('<section class="hero"><div class="copy"><div class="eyebrow">Monatliches Sparpotenzial</div><h1>')+eur(plan.planned)+'</h1><p class="fine">'+
      (diff===0?ktUIText('Genau im Ziel'):eur(Math.abs(diff))+(diff>0?ktUIText(' über Ziel'):ktUIText(' bis zum Ziel')))+'<br>'+plan.steps.length+(plan.steps.length===1?ktUIText(' Bereich'):ktUIText(' Bereiche'))+ktUIText(' · bis ')+pace*15+ktUIText(' %</p><small>Simulation für Juni bis November 2026</small><div class="end">')+rememberButton()+changeGoal()+'</div></div><span data-art="notes"></span></section>'+
      shortcuts()+ktUIText('<div class="columns"><section><div class="bar"><h2>Monatslimits</h2>')+paceBar()+'</div>'+limits()+'</section>'+score(plan.replay)+'</div>'+
      protectBar()+'<div class="fineprint">'+btn('method',ktUIText('Wie wird das berechnet?'),'actionlink')+reset()+'</div>';
  }
  function spend(){
    const totals=names.map((_,i)=>data.categories.reduce((n,c)=>n+c.net[i],0));
    return heading(ktUIText('Ausgaben'),btn('protect',icon('plans')+ktUIText('Prioritäten')))+ktUIText('<div class="columns"><section><div class="bar"><h2>Nach Bereich</h2><span class="quiet">Ø pro Monat</span></div><div class="list">')+
      data.categories.slice().sort((a,b)=>mean(b.net)-mean(a.net)).map(c=>row(c.key,protect.includes(c.key)?ktUIText('Geschützt'):c.eligible?ktUIText('Für Limits verfügbar'):ktUIText('Im Plan unverändert'),eur(mean(c.net),true))).join('')+
      ktUIText('</div></section><aside class="stack"><div class="side"><div class="bar"><h3>Ausgaben</h3><span class="chip">6 Monate</span></div>')+chart(totals,0,names)+ktUIText('<div class="meta">Pro Monat<strong>')+eur(mean(totals),true)+ktUIText('</strong></div></div><p class="note">Ausgaben nach Erstattungen. Wähle einen Bereich, um die einzelnen Monate zu vergleichen.</p></aside></div>');
  }
  function swaps(){
    return '<div class="list">'+run.changes.map(s=>row(s.key,ktUIText('Ersatz je ')+eur(s.cost)+' · '+eur(s.count*s.cost)+ktUIText(' im Monat'),s.count+' ×')).join('')+'</div>'+
      (run.count?ktUIText('<p class="note">Im schwächsten der ersten drei Monate wären ')+eur(run.minimum,true)+ktUIText(' geblieben. Die Ersatzkosten sind abgezogen.</p>'):ktUIText('<p class="note">Keine passende Kombination für diese Prioritäten.</p>'));
  }
  function plans(){
    return heading(ktUIText('Pläne vergleichen'),changeGoal())+ktUIText('<div class="bar"><p class="note">Zwei Wege für dasselbe Ziel. Beide setzen an denselben Ausgaben an. Ihre Effekte lassen sich deshalb nicht addieren.</p>')+paceBar()+ktUIText('</div><div class="pair"><section class="card"><div><h3>Monatslimits</h3><b class="number">')+eur(plan.planned)+ktUIText('</b><small>Geplantes Sparpotenzial pro Monat</small></div>')+
      limits()+score(plan.replay,false)+ktUIText('</section><section class="card"><div><h3>Gewohnheiten</h3><b class="number">')+run.count+ktUIText(' Wechsel</b><small>Pro Monat, höchstens zehn</small></div>')+
      swaps()+score(run.net,false)+'</section></div>'+protectBar()+'<div class="fineprint">'+btn('method',ktUIText('Wie wird das berechnet?'),'actionlink')+btn('agent',ktUIText('Agent fragen ')+icon('arrow'),'btn main')+'</div>';
  }
  function mix(){
    return heading(ktUIText('Kombination finden'),changeGoal())+'<div class="columns"><section><div class="bar"><h2>'+run.count+ktUIText(' Wechsel pro Monat</h2></div>')+swaps()+'<div class="end">'+btn('plans',ktUIText('Beide Pläne vergleichen ')+icon('arrow'),'btn main')+'</div></section>'+score(run.net)+ktUIText('</div><div class="fineprint"><p class="note">Wie viele Bestellungen, Fahrten oder Restaurantbesuche möchtest du höchstens ersetzen? Die Ersatzkosten werden pro Wechsel berechnet.</p>')+
      btn('options',ktUIText('Ersatzkosten ändern'))+'</div>'+protectBar();
  }
  function brief() {
    const result=xs=>xs.map(x=>eur(x,true)).join(' / ')+' (Ø '+eur(mean(xs),true)+ktUIText(', Ziel ')+hits(xs)+ktUIText(' von 3 Mal erreicht)');
    return [ktUIText('Fiktive Monatsdaten aus Cumulus. Mein Ziel ist, ')+eur(target)+ktUIText(' im Monat zu sparen.'),
      ktUIText('Geschützt bleiben ')+(protect.map(k=>byKey(k).label).join(', ')||ktUIText('keine Bereiche'))+'.',
      ktUIText('Für die folgenden Alternativen wurden Juni bis August 2026 zur Auswahl verwendet und September bis November getrennt simuliert.'),
      ktUIText('A · Monatslimits. ')+(plan.steps.map(s=>byKey(s.key).label+' '+eur(s.cap)).join(', ')||ktUIText('Kein Limit'))+ktUIText('. Ergebnis ')+result(plan.replay)+'.',
      ktUIText('B · Je Monat ersetzen. ')+(run.changes.map(s=>s.count+' × '+byKey(s.key).label+ktUIText(' durch eine Alternative für je ')+eur(s.cost)).join(', ')||ktUIText('Keine Wechsel'))+ktUIText('. Ergebnis ')+result(run.net)+'.',
      ktUIText('Vergleiche beide Wege, ohne ihre Effekte zu addieren. Welche Annahme macht den größten Unterschied? Schlage ein kleines Experiment für die kommende Woche vor, das meine Prioritäten wahrt. Trenne Schätzung und gesicherte Beobachtung.')].join('\n\n');
  }
  function agent() {
    return heading(ktUIText('Agent fragen'),changeGoal())+ktUIText('<div class="columns"><div class="stack"><label for="brief">Dein Auftrag mit den aktuellen Beispielwerten</label><textarea readonly id="brief" spellcheck="false"></textarea><div class="inline">')+btn('copy',icon('copy')+ktUIText('Auftrag kopieren'),'btn main')+ktUIText('<span id="copyResult" role="status"></span></div></div><aside class="side stack"><h3>Was wird geteilt?</h3><p class="note">Der Auftrag enthält dein Ziel, die Bereiche und die simulierten Ergebnisse. Du entscheidest, ob du ihn in einen Chat einfügst.</p><p class="note">Diese Vorschau bleibt offline. Für den direkten Lesezugriff auf eigene Daten gibt es die lokale Mac-App mit MCP.</p>')+btn('plans',ktUIText('Pläne ansehen ')+icon('arrow'))+'</aside></div>';
  }
  const options=data.options.map(x=>({...x}));
  function modal(title,html) {
    el('sheetTitle').textContent=title;
    el('sheetBody').innerHTML=html;
    sheet.showModal();
    sheet.scrollTop=0;
  }
  function openItem(k) {
    const c=byKey(k),s=plan.steps.find(s=>s.key===k);
    modal(c.label,ktUIText('<div class="meta">Ø pro Monat<strong>')+eur(mean(c.net),true)+'</strong></div>'+
      chart(c.net,0,names)+(s?ktUIText('<p>Monatslimit ')+eur(s.cap)+ktUIText(' bei bisher ')+eur(s.baseline)+'. '+c.hint+'.</p>':'')+
      (c.eligible||protect.includes(k)?btn('toggle-'+k,protect.includes(k)?ktUIText('Schutz aufheben'):ktUIText('Bereich schützen')):ktUIText('<p class="note">Dieser Bereich bleibt bei der Berechnung unverändert.</p>')));
  }
  function goal() {
    modal(ktUIText('Monatsziel'),ktUIText('<label for="target" class="sr">Monatsziel in Euro</label><output class="number" id="amount" for="target">')+eur(target)+'</output><input id="target" type="range" step="10" min="50" max="320" value="'+(target/100)+ktUIText('"><div class="meta"><span>50 €</span><span>320 €</span></div><p class="note" id="estimate"></p>')+btn('saveGoal',ktUIText('Ziel übernehmen'),'btn main'));
    const change=()=>{
      const n=el('target').valueAsNumber*100;
      el('amount').textContent=eur(n);
      const preview=model.plan(data,n,pace,protect);
      el('estimate').textContent=ktUIText('Mit deinen aktuellen Prioritäten sind ')+eur(preview.planned)+ktUIText(' im Monat im Modell erreichbar.');
    };
    el('target').oninput=change; change();el('target').focus();
  }
  function protection() {
    modal(ktUIText('Prioritäten'),ktUIText('<p class="note">Hier markierte Bereiche bleiben in beiden Plänen unangetastet.</p><div>')+data.categories.filter(c=>c.eligible||['sport','travel'].includes(c.key)).map(c=>
      '<label class="setting-row">'+c.label+'<input type="checkbox" value="'+c.key+'" '+(protect.includes(c.key)?'checked':'')+'></label>').join('')+'</div>'+btn('saveProtection',ktUIText('Übernehmen'),'btn main'));
  }
  function optionsDialog() {
    modal(ktUIText('Wechsel planen'),ktUIText('<p class="note">Maximale Wechsel pro Monat und die Kosten für jeweils eine Alternative.</p><div class="stack">')+options.map((x,i)=>
      '<section><h3>'+byKey(x.key).label+ktUIText('</h3><label class="slider-label">Anzahl <output id="n')+i+'">'+x.max+'</output><input type="range" min="0" max="10" value="'+x.max+'" id="max'+i+ktUIText('"></label><label class="slider-label">Pro Ersatz <output id="e')+i+'">'+eur(x.cost)+'</output><input type="range" min="0" max="2500" step="10" value="'+x.cost+'" id="cost'+i+'"></label></section>').join('')+'</div>'+btn('saveOptions',ktUIText('Neu berechnen'),'btn main'));
    options.forEach((x,i)=>{
      el('max'+i).oninput=e=>{el('n'+i).textContent=e.target.value};
      el('cost'+i).oninput=e=>{el('e'+i).textContent=eur(e.target.valueAsNumber)};
    });
  }
  function render(jump=false) {
    plan=model.plan(data,target,pace,protect);
    run=model.optimize({...data,options},target,protect);
    main.innerHTML=({start,month,plans,agent,spend,mix,design:()=>heading(ktUIText('Design'))+'<div id="look"></div>'})[view]();
    if (view==='design') window.KonturDesign.mount(el('look'));
    if (view==='agent') el('brief').value=brief();
    main.querySelectorAll('[data-art]').forEach(n=>n.replaceWith(window.konturDrawing(n.dataset.art)));
    const active=view==='mix'?'plans':view;
    doc.title='Cumulus · '+views[active]+ktUIText(' · Beispieldaten');
    doc.querySelectorAll('header [data-act]').forEach(b=>{if (b.dataset.act===active) b.setAttribute('aria-current','page'); else b.removeAttribute('aria-current')});
    if(jump) { main.focus({preventScroll:true}); window.scrollTo(0,0) }
  }
  function commit() {
    sheet.close();render();
    say(ktUIText('Neuer Plan für ')+eur(target)+ktUIText(' mit ')+eur(plan.planned)+ktUIText(' Potenzial.'));
  }
  function method(){
    modal(ktUIText('So rechnet Cumulus'),ktUIText('<p>Für die Monatslimits wird der mittlere der drei Monatswerte von Juni bis August verwendet. Je nach Intensität sinkt er um bis zu 15, 30 oder 45 Prozent, abgerundet auf ganze Euro.</p><p>Der zweite Plan sucht möglichst wenige Wechsel, die das Ziel in jedem dieser drei Monate erreichen. Für eine ausgefallene Ausgabe gilt der durchschnittliche Kaufpreis abzüglich der Ersatzkosten.</p><p>Der Rückblick spielt die Pläne für September bis November durch. Die Linie zeigt dein Ziel. Bei den Limits zählt nur der Anteil über dem Limit, höchstens der gewählte Prozentsatz. Die Simulation ist keine Zusage.</p>')+btn('done',ktUIText('Verstanden'),'btn main'));
  }
  el('home').onclick=()=>{view='start';render(true)};
  function translateDemo(){
    names=['Jun','Jul','Aug','Sep',ktUIText('Okt'),'Nov'];
    views={start:ktUIText('Start'),month:ktUIText('Monat'),spend:ktUIText('Ausgaben'),plans:ktUIText('Szenarien'),agent:ktUIText('Agenten'),design:ktUIText('Design')};
    fmt=[0,2].map(d=>new Intl.NumberFormat((globalThis.KonturLocale||'de-DE'),{style:'currency',currency:'EUR',maximumFractionDigits:d,minimumFractionDigits:d}));
    data.categories.forEach((c,i)=>{c.label=ktUIText(original.categories[i].label);c.hint=ktUIText(original.categories[i].hint)});
    el('nav').innerHTML=Object.entries(views).filter(([id])=>id!=='design').map(([id,title])=>btn(id,icon(id)+title,'')).join('');
  }
  translateDemo();
  globalThis.KonturInterface?.connect(()=>!sheet.open,()=>{translateDemo();render()});
  el('settings').innerHTML=icon('design');el('settings').dataset.act='design';
  el('close').innerHTML=icon('close');el('close').onclick=()=>sheet.close();
  doc.addEventListener('click',async e=>{
    const a=e.target.closest('button[data-act]')?.dataset.act;
    if (!a) return;
    if (Object.hasOwn(views,a)||a==='mix') {view=a;render(true);return}
    if (a.startsWith('pace-')) {
      pace=Number(a.slice(5));render();
      main.querySelector('[aria-pressed="true"]').focus({preventScroll:true});
      say(ktUIText('Geplantes Sparpotenzial ')+eur(plan.planned));return;
    }
    if (a.startsWith('category-')) return openItem(a.slice(9));
    if (a.startsWith('toggle-')) {
      const k=a.slice(7);protect=protect.includes(k)?protect.filter(x=>x!==k):[...protect,k];commit();return;
    }
    switch(a){
      case 'done':return sheet.close();
      case 'method':return method();
      case 'goal':return goal();
      case 'protect':return protection();
      case 'options':return optionsDialog();
      case 'saveOptions':options.forEach((x,i)=>{x.max=el('max'+i).valueAsNumber;x.cost=el('cost'+i).valueAsNumber});return commit();
      case 'saveGoal': target=el('target').valueAsNumber*100;return commit();
      case 'saveProtection':protect=Array.from(sheet.querySelectorAll('input:checked'),n=>n.value);return commit();
      case 'pin':held=model.remember(data,plan,target);view='month';return render(true);
      case 'unpin':held=null;view='start';return render(true);
      case 'reset':held=null;target=15000;pace=2;protect=['sport','travel'];options.forEach((x,i)=>Object.assign(x,data.options[i]));view='start';return render(true);
      case 'copy':{
        const field=el('brief'),label=el('copyResult');
        try{await navigator.clipboard.writeText(field.value);label.textContent=ktUIText('Kopiert.')}
        catch{field.focus();field.select();label.textContent=ktUIText('Text ausgewählt. Jetzt kopieren.')}
      }
    }
  });
  render();
})();
