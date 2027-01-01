// The sample uses the same declarative requests as the native app. Pasted
// text never changes the household or becomes an executable instruction.
'use strict';
(() => {
  const ui = globalThis.KonturInterface;
  const {parse,series,prompt} = globalThis.CumulusBoards;
  const sample = globalThis.CumulusSample;
  const {months} = sample.summary;
  const latest = months.at(-1);
  const el = id => document.getElementById(id);
  const main = el('content'), sheet = el('sheet');
  const t = (en,de) => ui.language==='en'?en:de;
  const money = n => new Intl.NumberFormat(KonturLocale,{style:'currency',currency:'EUR'}).format(n/100);
  const date = (key,short=false) => new Date(key+'-01T12:00Z').toLocaleDateString(KonturLocale,{
    month: short?'short':'long',year:short?undefined:'numeric',timeZone:'UTC'
  });
  const clean = s => String(s).replace(/[&<>"']/g,x=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'})[x]);
  const category = id => ({
    takeaway:t('Food delivery','Lieferdienste'), groceries:t('Groceries','Lebensmittel'),
    coffee:t('Coffee','Cafés'), dining:t('Dining out','Auswärts essen'), sport:t('Sports','Sport'),
    shopping:'Shopping', bills:t('Bills','Rechnungen'), transit:t('Transit','Nahverkehr'),
    taxi:t('Taxis','Taxifahrten'), home:t('Housing','Wohnen'), digital:t('Digital services','Digitales'),
    travel:t('Travel','Reisen'), other:t('Other','Sonstiges')
  })[id];
  const metric = key => ({spending:t('Spending','Ausgaben'),margin:t('After expenses','Nach Ausgaben'),
    income:t('Income','Einnahmen')})[key];
  const views = () => ({start:t('Home','Start'),agent:t('Agents','Agenten'),plans:'Boards',
    month:t('Month','Monat'),design:'Design'});
  const notice = message => {el('notice').textContent=message};
  let view='start',selected=months.length-1,progress=false,income=false,reply='',preview=null;
  let boardIndex=0;
  // Only transient state. Reloading clears all imported content.
  const imports=[];
  const dashboard = () => boardIndex ? imports[boardIndex-1] : sample[ui.language];
  const getBoards = () => [sample[ui.language],...imports];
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
  art.plans='M3 3h7v7H3zM14 3h7v7h-7zM3 14h7v7H3zM14 14h7v7h-7z';
  art.month='M3 5h18v16H3zM3 10h18M8 3v4M16 3v4';
  const actions=(...buttons)=>'<div class="bd-actions">'+buttons.join('')+'</div>';
  const kicker=()=>`<div class="bd-tag">${t('Fictional household','Beispielhaushalt')} · ${date(months[0].month,true)} – ${date(latest.month,true)} 2026</div>`;
  const heading=(title,extra='')=>`<div class="bd-head"><div>${kicker()}<h1>${clean(title)}</h1></div>${extra}</div>`;
  const content=(title,body,wide=false)=>`<section class="card bd-block${wide?' bd-wide':''}"><h2>${title}</h2>${body}</section>`;
  const disclosure=()=>`<p class="bd-foot">${t('This example runs on your device. It uses fictional records only. Closing or reloading this page clears the dashboards you added.','Dieses Beispiel läuft lokal mit fiktiven Daten. Beim Schließen oder Neuladen der Seite gehen hinzugefügte Dashboards verloren.')}</p>`;
  const moneyLabel=value=>`<span class="number">${money(value)}</span>`;
  function breakdown(row,limit=Infinity){
    const rows=Object.entries(row.spending_by_category_minor).sort((a,b)=>b[1]-a[1]);
    return rows.slice(0,limit).map(([id,n])=>`<div class="bd-row">
      <span class="bd-symbol">${icon(id)}</span><span>${category(id)}
      <span aria-hidden="true" class="bd-track"><span style="width:${100*n/rows[0][1]}%"></span></span></span>
      <b>${money(n)}</b></div>`).join('');
  }
  function status(point,block){
    if(point.status==='before_start')return t('Starts ','Ab ')+date(block.start_month);
    if(point.status==='pending')return t('Provisional','Vorläufig');
    if(point.status==='missing')return t('No data','Keine Daten');
    if(point.status==='partial')return t('Partial','Unvollständig');
    if(point.status==='observed')return t('Recorded','Erfasst');
    const met=point.status==='met',label=met?t('On target','Ziel erreicht'):t('Missed','Ziel verfehlt');
    const gap=Math.abs(point.headroom_minor);
    return gap?label+' · '+money(gap)+(met?t(' to spare',' Spielraum'):t(' off',' Abweichung')):label;
  }
  function meter(block,point){
    const n=point.actual_minor,limit=block.amount_minor;
    const max=Math.max(1,n,limit)*1.12;
    return `<div class="bd-meter" aria-hidden="true"><span style="width:${Math.max(n,0)*100/max}%"></span>
             <i style="left:${limit*100/max}%"></i></div>`;
  }
  function history(points,b,expanded){
    return `<details class="bd-history" ${expanded?'open':''}><summary>${t('See all months','Alle Monate anzeigen')}</summary>
      ${[...points].reverse().map(p=>`<div class="bd-month"><span>${date(p.month)}
        <small class="${p.status==='missed'?'bd-miss':''}">${status(p,b)}</small></span><b>${money(p.actual_minor)}</b></div>`).join('')}</details>`;
  }
  function goalTitle(b){
    const title=b.kind==='budget'?t('Monthly limit','Monatslimit'):t('Monthly savings goal','Monatliches Sparziel');
    return title+(b.category?' · '+category(b.category):'');
  }
  const tracking = b=>b.kind==='savings'||b.kind==='budget';
  function block(b,expanded=false){
    if(b.kind==='note'||b.kind==='action')return content(b.kind==='note'?t('Agent analysis','Analyse des Agenten'):t('Suggested step','Empfehlung'),
      `<p class="bd-text" dir="auto">${clean(b.text)}</p>`,true);
    if(b.kind==='breakdown')return content(t('By category','Nach Kategorie')+' · '+date(latest.month),breakdown(latest),true);
    const points=series(b),point=points.at(-1);
    const month=`<small>${date(point.month)} · ${status(point,b)}</small>`;
    if(tracking(b)){
      const seen=points.filter(p=>p.status==='met'||p.status==='missed');
      const count=seen.filter(p=>p.status==='met').length;
      const summary=seen.length?t('Met in '+count+' of '+seen.length+' assessed months',count+' von '+seen.length+' gewerteten Monaten erreicht'):t('No assessed month yet','Noch kein gewerteter Monat');
      return content(goalTitle(b),month+moneyLabel(point.actual_minor)+
        `<p>${b.kind==='budget'?t('Limit','Limit'):t('Goal','Ziel')} ${money(b.amount_minor)}</p>`+
        (point.status==='before_start'?'':meter(b,point))+`<p>${summary}</p>`+history(points,b,expanded));
    }
    const max=Math.max(1,...points.map(p=>Math.abs(p.actual_minor)));
    const chart=points.map(p=>`<span><i style="height:${Math.abs(p.actual_minor)*100/max}%"></i>
      <small>${date(p.month,true)}</small></span>`).join('');
    return content(b.category?category(b.category):metric(b.measure),month+moneyLabel(point.actual_minor)+
      (b.kind==='trend'?`<div class="bd-chart" aria-hidden="true">${chart}</div>`:'')+history(points,b,false));
  }
  const basis=()=>`<p class="bd-foot">${t('Amounts come from the selected records. November has an unresolved entry and stays provisional. Transfers and pending items are excluded. Income less spending is not a bank balance.','Die Beträge stammen aus den ausgewählten Buchungen. Wegen eines offenen Postens bleibt November vorläufig. Umbuchungen und Vormerkungen zählen separat. Die Differenz ist kein Kontostand.')}</p>`;
  function start(){
    const d=dashboard(), note=d.blocks.find(b=>b.kind==='note'),goals=d.blocks.filter(tracking);
    const links=[['agent','journal',t('Ask agent','Agent fragen')],['plans','documents','Dashboards'],['month','coins',t('This month','Dieser Monat')]];
    return `<section class="hero"><div class="copy">
      <div class="eyebrow">${metric('margin')}</div>
      <h1>${money(latest.margin_minor)}</h1>
      <p class="fine">${date(latest.month)}</p><small>${t('Sample data · Provisional','Beispieldaten · Vorläufig')}</small>
      <div class="end">${btn('agent',icon('agent')+t('Ask agent','Agent fragen'),'btn main')}${btn('month',t('This month','Dieser Monat'))}</div></div>
      <span data-art="cards"></span></section>
      <div class="shortcuts">${links.map(([id,image,title])=>btn(id,'<span data-art="'+image+'"></span>'+title+icon('up'),'shortcut')).join('')}</div>
      <section class="bd-home"><div>
      <div class="bar"><h2>${t('Latest analysis','Letzte Analyse')}</h2>${btn('plans',t('Open','Öffnen')+icon('up'),'actionlink')}</div>
      <h3>${clean(d.title)}</h3>
      ${note?`<p class="bd-text">${clean(note.text)}</p>`:''}
      ${goals.slice(0,3).map(b=>{const p=series(b).at(-1);return `<div class="bd-line">
        <b>${goalTitle(b)}</b><span>${money(p.actual_minor)} / ${money(b.amount_minor)}</span></div>
        ${p.status==='before_start'?'':meter(b,p)}<small>${status(p,b)}</small>`}).join('')}
      </div>${content(metric('spending')+' · '+date(latest.month),breakdown(latest,4))}</section>
      ${disclosure()}`;
  }
  function boards(){
    const d=dashboard(),numbers=d.blocks.filter(tracking),selected=progress&&numbers.length>0;
    const controls=`<div class="bd-tabs">${['Dashboard',t('Progress','Zielverlauf')].map((s,i)=>
        `<button data-act="layout-${i}" aria-pressed="${Boolean(i)===Boolean(selected)}">${s}</button>`).join('')}</div>`;
    return heading(d.title,actions(btn('download',icon('copy')+t('Download JSON','JSON laden')),btn('agent',t('Ask agent','Agent fragen'),'btn main')))+
      `<div class="bar">${numbers.length?controls:'<span></span>'}
      ${imports.length?`<label class="bd-select">Board <select id="choose-board">${getBoards().map((d,i)=>`<option value="${i}" ${i===boardIndex?'selected':''}>${clean(d.title)}</option>`).join('')}</select></label>`:''}</div>
      <div class="bd-layout">${(selected?numbers:d.blocks).map(b=>block(b,selected)).join('')}</div>
      ${basis()}${disclosure()}${boardIndex?btn('remove',t('Remove this sample board','Dieses Beispiel-Board entfernen'),'actionlink'):''}`;
  }
  function month(){
    const row=months[selected];
    return heading(date(row.month))+`<div class="bd-strip">${months.map((m,i)=>
      `<button data-act="date-${i}" aria-pressed="${i===selected}">${date(m.month,true)}<small>2026</small></button>`).join('')}</div>
      <div class="bd-home">
      ${content(t('Spending after refunds','Ausgaben nach Erstattungen'),moneyLabel(row.spending_minor)+
        ['income','margin'].map(key=>`<div class="bd-month"><span>${metric(key)}</span><b>${money(row[key+'_minor'])}</b></div>`).join('')+
        `<small>${row.pending_or_review_excluded?t('Provisional · One entry to review','Vorläufig · Ein Posten offen'):t('Based on posted entries','Auf Basis gebuchter Umsätze')}</small>`)}
      <div><h2>${t('By category','Nach Kategorie')}</h2>${breakdown(row)}</div></div>`+basis();
  }
  function agent(){
    const t1=t('Where could I save?','Wo könnte ich sparen?');
    return heading(t('Start with a question','Stell eine Frage'))+
      `<div class="bd-layout">
      ${content(t1,`<p>${t('Take a reviewed summary to ChatGPT or another agent. Try it with six fictional months and a question about delivery costs.','Nimm eine geprüfte Zusammenfassung mit zu ChatGPT oder einem anderen Agenten. Teste es mit sechs Beispielmonaten und einer Frage zu Lieferdiensten.')}</p>
         <label class="bd-check"><input id="include-income" type="checkbox" ${income?'checked':''}>${t('Include income','Einnahmen einbeziehen')}</label>
         ${actions(btn('review',icon('copy')+t('Review before copying','Vor dem Kopieren prüfen'),'btn main'))}`)}
      ${content(t('Bring back a dashboard','Antwort als Dashboard'),`<p>${t('Try a sample reply, or paste just the JSON from your chat. Use fictional data only.','Probiere eine Beispielantwort aus oder füge nur den JSON-Teil aus dem Chat ein. Nutze ausschließlich fiktive Daten.')}</p>
         <label class="bd-input">${t('Dashboard JSON','Dashboard-JSON')}<textarea id="reply" rows="5" spellcheck="false" maxlength="20480" autocorrect="off" placeholder="{ … }"></textarea></label>
         <p id="error" role="alert"></p>${actions(btn('sample',t('Try a reply','Beispielantwort'),'btn main'),btn('preview',t('Preview JSON','JSON prüfen')))}`)}
      </div>${disclosure()}
      <details class="bd-history"><summary>${t('Connect a local agent on Mac','Lokalen Agenten am Mac verbinden')}</summary>
      <p>${t('In the Mac app open Your data and choose Agents. Add Cumulus Workspace to a compatible desktop client or choose Local MCP. Use the menu bar to enable only the summaries you need. Saving dashboards is a separate permission.','Öffne in der Mac-App Eigene Daten und dann Agenten. Richte Cumulus Workspace in einem kompatiblen Desktop-Client ein oder wähle Lokales MCP. Gib über die Menüleiste nur die gewünschten Auswertungen frei. Zum Speichern von Dashboards ist eine eigene Freigabe nötig.')}</p></details>`;
  }
  function dialog(title,body){
    el('sheetTitle').textContent=title;
    el('sheetBody').innerHTML=body;
    sheet.showModal();
    sheet.scrollTop=0;
  }
  function inspect(raw){
    let draft;
    try{draft=parse(raw)}catch{
      el('error').textContent=t('Use a new EUR dashboard with up to 12 valid blocks. Check the ID, categories and dates.','Nutze ein neues EUR-Dashboard mit bis zu 12 gültigen Blöcken. Prüfe Kennung, Kategorien und Daten.');
      el('reply').focus();return;
    }
    preview=draft;
    dialog(t('Review the reply','Antwort prüfen'),
      `<div class="bd-preview"><h3>${clean(draft.title)}</h3>
      <p>${t('Read suggestions critically. This example calculates the figures. Saving adds a separate temporary copy in this tab.','Prüfe Empfehlungen kritisch. Die Beträge berechnet die Beispiel-App. Beim Speichern entsteht eine eigene temporäre Kopie in diesem Tab.')}</p>
      ${draft.blocks.map(b=>block(b)).join('')}${basis()}
      ${imports.length<11?actions(btn('cancel',t('Cancel','Abbrechen')),btn('save',t('Save in this tab','Im Tab speichern'),'btn main')):t('Remove a temporary board first.','Entferne zuerst ein temporäres Board.')}</div>`);
  }
  function close(){ sheet.close();preview=null;el('sheetBody').replaceChildren(); }
  function render(jump){
    const labels=views();
    const nav=Object.keys(labels).filter(name=>name!=='design');
    el('nav').innerHTML=nav.map(k=>btn(k,icon(k)+labels[k],'')).join('');
    for(const node of document.querySelectorAll('header [data-act]')){
      if(node.dataset.act===view)node.setAttribute('aria-current','page');
      else node.removeAttribute('aria-current');
    }
    document.title='Cumulus · '+labels[view]+t(' · Sample data',' · Beispieldaten');
    main.innerHTML=({start,agent,plans:boards,month,design:()=>heading(t('Appearance','Darstellung'))+'<div id="look"></div>'})[view]();
    main.querySelectorAll('[data-art]').forEach(n=>n.replaceWith(window.konturDrawing(n.dataset.art)));
    if(view==='agent')el('reply').value=reply;
    if(view==='design')globalThis.KonturDesign.mount(el('look'));
    if(jump){main.focus({preventScroll:true});window.scrollTo(0,0)}
  }
  function go(next){view=next;render(true);}
  function choose(action,kind){
    const n=Number(action.split('-')[1]);
    if(kind==='date')selected=n;else progress=n===1;
    render(false);
    main.querySelector('[data-act="'+action+'"]')?.focus({preventScroll:true});
  }
  async function copy(){
    const field=el('brief');
    try{
      await navigator.clipboard.writeText(field.value);
      if(sheet.open && el('copied'))el('copied').textContent=t('Copied. Paste into the chat you trust.','Kopiert. Füge den Text im Chat deines Vertrauens ein.');
    }catch{
      if(sheet.open && el('copied')){
        field.focus();field.select();
        el('copied').textContent=t('Text selected. Copy it now.','Text ausgewählt. Jetzt kopieren.');
      }
    }
  }
  function download(){
    const a=document.createElement('a');
    const url=URL.createObjectURL(new Blob([JSON.stringify(dashboard())],{type:'application/json'}));
    a.href=url;
    a.download='Cumulus-'+dashboard().id+'.json';
    document.body.append(a);a.click();a.remove();
    setTimeout(()=>URL.revokeObjectURL(url),2000);
  }
  ui.connect(()=>!sheet.open,()=>render(false));
  el('home').addEventListener('click',()=>go('start'));
  el('settings').innerHTML=icon('design');
  el('settings').dataset.act='design';
  el('close').innerHTML=icon('close');
  el('close').addEventListener('click',close);
  sheet.addEventListener('cancel',e=>{e.preventDefault();close()});
  document.addEventListener('input',e=>{
    if(e.target.id==='reply'){reply=e.target.value;el('error').textContent=''}
    if(e.target.id==='include-income')income=e.target.checked;
  });
  document.addEventListener('change',e=>{
    if(e.target.id==='choose-board'){
      boardIndex=Number(e.target.value);progress=false;
      render(false);el('choose-board').focus();
    }
  });
  document.addEventListener('click',e=>{
    const action=e.target.closest('button[data-act]')?.dataset.act;
    if(!action)return;
    if(Object.hasOwn(views(),action))return go(action);
    if(/^date-[0-5]$/.test(action))return choose(action,'date');
    if(/^layout-[01]$/.test(action))return choose(action,'layout');
    switch(action){
    case 'review':
      dialog(t('What you share','Das gibst du weiter'),
        `<p>${t('The text below contains fictional monthly totals. Your AI provider can retain what you send.','Der folgende Text enthält fiktive Monatssummen. Dein KI-Anbieter kann gesendete Inhalte speichern.')}</p>
        <textarea readonly id="brief" rows="12" aria-label="${t('Question and summary','Frage und Auswertung')}"></textarea>
        ${actions(btn('copy',icon('copy')+t('Copy question and summary','Frage und Auswertung kopieren'),'btn main'))}<p role="status" id="copied"></p>`);
      el('brief').value=prompt(ui.language,income);return;
    case 'copy':return copy();
    case 'sample':return inspect(JSON.stringify(sample[ui.language]));
    case 'preview':return inspect(reply);
    case 'save':
      if(!preview || imports.length>=11)return;
      imports.push(preview);boardIndex=imports.length;reply='';progress=false;
      close();go('plans');notice(t('Saved in this tab.','Im Tab gespeichert.'));return;
    case 'remove':
      if(!boardIndex)return;
      dialog(t('Remove this dashboard?','Dashboard entfernen?'),
        `<p>${clean(dashboard().title)}</p>`+actions(btn('cancel',t('Cancel','Abbrechen')),btn('confirm',t('Remove','Entfernen'),'btn main')));return;
    case 'confirm':
      if(!boardIndex || view!=='plans')return;
      imports.splice(boardIndex-1,1);boardIndex=0;progress=false;close();go('plans');return;
    case 'download':return download();
    case 'cancel':return close();
    }
  });
  render(false);
})();
