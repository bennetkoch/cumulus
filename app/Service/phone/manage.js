'use strict';
var ktUIText=globalThis.KonturText || String;
// Owner session only. Keep draft, sorting and edit state inside this view.
(() => {
  const paths = {
    bank: 'M3 9h18L12 3 3 9ZM5 12v6m5-6v6m4-6v6m5-6v6M3 21h18',
    wallet: 'M20 9V7H5a2 2 0 0 1 0-4h12v4M3 5v13q0 2 2 2h15v-5M21 10h-5a2.5 2.5 0 0 0 0 5h5z',
    card: 'M5 5h14q2 0 2 2v10q0 2-2 2H5q-2 0-2-2V7q0-2 2-2ZM3 10h18M6 15h4',
    chart: 'M3 3v18h18M7 15l4-5 3 2 6-7m-5 0h5v5',
    coins: 'M4 6a6 3 0 1 0 12 0 6 3 0 1 0-12 0M4 6v5q1 3 6 3M4 11v5q0 2 5 3M16 6v2M12 16a5 5 0 1 0 10 0 5 5 0 1 0-10 0',
    home:'M3 11l9-8 9 8M5 10v11h5v-7h4v7h5V10',
    car:'M3 16v-5l3-6h12l3 6v6H3Zm0-5h18M5 17v3m14-3v3M6 14h2m8 0h2',
    gem:'M3 9l4-5h10l4 5-9 12L3 9Zm0 0h18M12 4L9 9l3 12 3-12-3-5',
    box:'M3 7l9-4 9 4v10l-9 4-9-4V7Zm0 0 9 4 9-4m-9 4v10M7 5l10 4',
    globe:'M3 12a9 9 0 1 0 18 0 9 9 0 1 0-18 0m0 0h18M12 3q-8 9 0 18 8-9 0-18Z',
    leaf:'M4 21l11-11m-8 8Q-3 4 20 4q1 19-13 14Z',
    target:'M3 12a9 9 0 1 0 18 0 9 9 0 1 0-18 0m5 0a4 4 0 1 0 8 0 4 4 0 1 0-8 0',
  };
  const icons={bank:'Bank',wallet:ktUIText('Geldbörse'),card:ktUIText('Karte'),chart:ktUIText('Kurs'),coins:ktUIText('Münzen'),home:ktUIText('Haus'),
    car:ktUIText('Auto'),gem:ktUIText('Edelstein'),box:ktUIText('Paket'),globe:ktUIText('Welt'),leaf:ktUIText('Blatt'),target:ktUIText('Ziel')};
  const colors={mint:ktUIText('Minze'),teal:ktUIText('Petrol'),blue:ktUIText('Blau'),violet:ktUIText('Violett'),rose:'Rose',amber:ktUIText('Bernstein'),slate:ktUIText('Schiefer')};
  const kinds={cash:ktUIText('Bargeld'),securities:ktUIText('Wertpapiere'),property:ktUIText('Immobilie'),vehicle:ktUIText('Fahrzeug'),tangible:ktUIText('Sachwert'),crypto:ktUIText('Kryptowert'),other:ktUIText('Sonstiges')};
  const types={cash:ktUIText('Girokonto'),card:ktUIText('Kreditkarte'),investment:ktUIText('Anlage'),wallet:'Wallet',loan:ktUIText('Kredit')};
  const defaults={cash:'bank',wallet:'wallet',investment:'chart',card:'card',loan:'coins'};
  const assetIcons={cash:'coins',securities:'chart',property:'home',vehicle:'car',tangible:'box',crypto:'gem',other:'target'};
  const access={
    status:['Status',ktUIText('Kontokürzel, Abrufzeiten, Freigaben und Warnungen.')],
    overview:[ktUIText('Übersicht'),ktUIText('Auch Status, Salden, Vermögen, Summen, Kategorien, Namen und einzelne Beträge aus Prüfhinweisen.')],
    transactions:[ktUIText('Buchungen'),ktUIText('Einzelne Umsätze und Abrechnungszeilen mit Datum, Betrag und Händler.')],
    cash_flow:[ktUIText('Geldfluss'),ktUIText('Einnahmen und Ausgaben je Konto, Währung und Zeitraum.')],
  };
  const toolKeys=Object.keys(access);
  const codes='EUR USD GBP CHF AUD CAD NZD SEK NOK DKK PLN CZK HUF RON BGN TRY INR HKD SGD BRL CNY MXN ZAR THB AED ILS SAR MYR PHP TWD'.split(' ');
  const german=new Intl.Collator('de',{sensitivity:'base',numeric:true});
  const isName=s=>s.length<=40 && /^\p{L}[\p{L}\p{M}0-9 &’'()_+–—-]*$/u.test(s) &&
    s.replace(/[^0-9]/g,'').length<=4 &&
    !/\b(?:iban|bic|swift|pin|tan|passwort|password|token|secret|https?|www)\b/i.test(s);
  function symbol(node,d) {
    const ns='http://www.w3.org/2000/svg';
    const svg=document.createElementNS(ns,'svg'),path=document.createElementNS(ns,'path');
    svg.setAttribute('viewBox','0 0 24 24');
    svg.setAttribute('aria-hidden','true');
    svg.setAttribute('class','pm-symbol');
    path.setAttribute('d',d);svg.append(path);node.append(svg);
  }
  window.pfBadge=(parent,entry)=>{
    const badge=document.createElement('span');
    badge.className='pm-badge pm-'+(Object.hasOwn(colors,entry?.color)?entry.color:'mint');
    symbol(badge,Object.hasOwn(paths,entry?.icon)?paths[entry.icon]:paths.bank);
    parent.append(badge);
    return badge;
  };
  // Use the selected institution, never a user-chosen name or a merchant
  // string. All marks share one local asset with no per-bank request.
  const institutions=[
    ['dkb','DKB',/^(?:dkb(?: ag)?(?:[ -]+deutsche kreditbank(?: ag)?)?|deutsche kreditbank(?: ag)?(?: \(dkb\))?)$/],
    ['paypal','PayPal',/^paypal(?: europe)?$/],
    ['revolut','Revolut',/^revolut(?: bank(?: uab)?)?$/],
    ['trade','Trade Republic',/^trade republic(?: bank(?: gmbh)?)?$/],
    ['advanzia','Advanzia',/^advanzia(?: bank(?: s\.?a\.?)?)?$/],
    ['easybank','easybank',/^easybank(?: deutschland)?$/],
    ['hanseatic','Hanseatic Bank',/^hanseatic bank(?: gmbh & co kg)?$/],
    ['kfw','KfW',/^kfw$/],
  ];
  const manual={advanzia:['advanzia','card'],easybank:['easybank','card'],
    hanseatic_awa7:['hanseatic','card'],kfw:['kfw','loan']};
  function institution(source,alias,kind){
    if(source){
      const provider=String(source.provider||source.name||'').toLowerCase().trim().replace(/\s+/g,' ');
      return institutions.find(([, ,pattern])=>pattern.test(provider))?.[0]||null;
    }
    const entry=Object.hasOwn(manual,alias)&&manual[alias];
    return entry&&entry[1]===kind?entry[0]:null;
  }
  window.pfInstitution=institution;
  window.pfInstitutionName=(source,alias)=>{
    const brand=institutions.find(([id])=>id===institution(source));
    if(!brand)return null;
    const suffix=brand[0]==='revolut'&&/^revolut[-_](\d{1,3})$/i.exec(alias);
    return brand[1]+(suffix?' '+suffix[1]:'');
  };
  window.pfBankBadge=()=>null;
  function defaultName(alias) {
    if(alias==='hanseatic_awa7')return 'Hanseatic awa7';
    const parts=alias.split(/[-_]+/);
    const brands={dkb:'DKB',paypal:'PayPal',revolut:'Revolut',kfw:'KfW',advanzia:'Advanzia',traderepublic:'Trade Republic',tr:'Trade Republic',easybank:'easybank'};
    const value=parts.map(s=>Object.hasOwn(brands,s)?brands[s]:codes.includes(s.toUpperCase())?
      s.toUpperCase():s.charAt(0).toUpperCase()+s.slice(1)).join(' ').trim().slice(0,40).trim();
    return isName(value)?value:ktUIText('Konto');
  }
  function parseAmount(text) {
    const parts=/^([0-9]{1,12})(?:[,.]([0-9]{1,2}))?$/.exec(text.trim());
    return parts?Number(parts[1])*100+Number((parts[2]||'').padEnd(2,'0')):null;
  }
  window.pfManage=({workspace,accounts,aliases,prefs,save,back,ui})=>{
    const {add,button,displayTime,money}=ui;
    const meta=new Map(aliases.map(a=>[a.alias,a])),linked=new Set(accounts.map(a=>a.alias));
    const connections=new Map(accounts.map(a=>[a.alias,a]));
    const claimed=new Set(prefs.accounts.map(a=>a.alias));
    const appearance=(node,x,asset)=>{
      if(!asset&&window.pfBankBadge(node,connections.get(x.alias),x.alias,meta.get(x.alias)?.kind,x))return;
      window.pfBadge(node,x);
    };
    const draft={
      revision:prefs.revision,plugin:prefs.plugin,
      tools:prefs.tools===undefined?[...toolKeys]:[...prefs.tools],
      accounts:prefs.accounts.map(a=>({...a})),
      assets:prefs.assets.map(a=>({...a})),
    };
    for(const a of [...aliases].sort((a,b)=>Number(linked.has(b.alias))-Number(linked.has(a.alias)))){
      if (!claimed.has(a.alias)) draft.accounts.push({
        alias:a.alias,name:/^trade[-_]?republic$/i.test(a.alias)?'Trade Republic':defaultName(a.alias),icon:defaults[a.kind]||'bank',color:linked.has(a.alias)?'mint':'slate',
      });
    }
    let dirty=false,section='accounts',writing=false;
    const app=document.createElement('div');
    app.className='pm-manage';
    workspace.replaceChildren(app);
    const act=(parent,title,cls,fn)=>{
      const b=add(parent,'button',cls,title);
      b.type='button';
      b.addEventListener('click',()=>{if(!writing)fn(b)});
      return b;
    };
    function exit(){
      if (!dirty || confirm(ktUIText('Ungespeicherte Änderungen verwerfen?')))back();
    }
    function nav(){
      const row=add(app,'div','pm-head');
      act(row,ktUIText('‹ Übersicht'),'link',exit);
      add(row,'span','pm-state',dirty?ktUIText('Nicht gespeichert'):ktUIText('Persönlicher Bereich'));
      const h=add(app,'h1','',ktUIText('Verwalten'));h.tabIndex=-1;
      const tabs=add(app,'nav','report-nav pm-tabs');
      tabs.setAttribute('aria-label',ktUIText('Verwaltung'));
      for(const [id,title] of [['accounts',ktUIText('Konten')],['assets',ktUIText('Vermögen')],['plugin','Plugin'],['design',ktUIText('Design')]]){
        const b=act(tabs,title,'',()=>{section=id;home()});
        b.setAttribute('aria-pressed',String(section===id));
      }
    }
    function footer(){
      const bar=add(app,'div','pm-actions');
      const status=add(bar,'small','pm-feedback','');
      status.setAttribute('role','status');
      const btn=button(bar,ktUIText('Änderungen speichern'),'primary',async()=>{
        if (!dirty || writing || !app.isConnected) return;
        if (draft.plugin!==prefs.plugin && !confirm(draft.plugin?
          ktUIText('Dem privaten Plugin wieder Lesezugriff geben?'):ktUIText('Lesezugriff des privaten Plugins sperren? Deine persönliche Ansicht bleibt verfügbar.')))return;
        writing=true; app.inert=true;
        try{
          await save({...draft,tools:[...draft.tools],accounts:draft.accounts.map(a=>({...a})),assets:draft.assets.map(a=>({...a}))});
          if (app.isConnected) { dirty=false; back() }
        } finally { writing=false; app.inert=false }
      });
      btn.disabled=!dirty;
      bar.hidden=!dirty;
      return (notice='')=>{
        dirty=true;btn.disabled=false;bar.hidden=false;
        app.querySelector('.pm-state').textContent=ktUIText('Nicht gespeichert');
        status.textContent=notice;
      };
    }
    function pluginPanel(content,mark){
      add(content,'h2','',ktUIText('Plugin-Zugriff'));
      if(ui.agents)button(content,ktUIText('Agenten und Kontofreigaben'),'secondary',ui.agents);
      if(ui.restricted){
        add(content,'p','',ktUIText('Das ChatGPT-Profil regelt die Zugriffe. Die vier bisherigen Werkzeuge sind gesperrt. Einzelne lokale Clients verwaltest du unter Agenten.'));
        return;
      }
      add(content,'p','',ktUIText('Für die gemeinsame ChatGPT-Verbindung gelten diese Leserechte für alle Konten. Eigene MCP-Profile und ältere separate Leser sind davon unabhängig.'));
      const line=add(content,'label','pm-toggle');
      const text=add(line,'span');
      add(text,'strong','',ktUIText('Lesefreigabe'));
      const info=add(text,'small');
      const toggle=add(line,'input');toggle.type='checkbox';toggle.setAttribute('role','switch');
      toggle.checked=draft.plugin;
      const rights=add(content,'details','pm-rights');
      const summary=add(rights,'summary');
      add(summary,'span','',ktUIText('Einzelrechte'));
      const count=add(summary,'span','pm-count');
      add(rights,'p','',ktUIText('Die Freigabe gilt je Abfrage. Inhalte können sich überschneiden.'));
      const warning=add(rights,'p','pm-require');
      warning.hidden=true;warning.setAttribute('role','alert');
      const paint=()=>{
        info.textContent=draft.plugin?ktUIText('Privates Plugin aktiv'):ktUIText('Privates Plugin gesperrt');
        count.textContent=draft.tools.length+ktUIText(' von ')+toolKeys.length;
        warning.hidden=true;
      };
      const explain=()=>{
        rights.open=true;
        warning.hidden=false;
        warning.textContent=draft.plugin?ktUIText('Für ein aktives Plugin muss ein Recht ausgewählt bleiben. Mit der Lesefreigabe oben kannst du alle Zugriffe sperren.'):
          ktUIText('Wähle vor der Freigabe mindestens ein Leserecht aus.');
      };
      toggle.onchange=()=>{
        if(toggle.checked&&!draft.tools.length){toggle.checked=false;explain();return}
        draft.plugin=toggle.checked;paint();mark(ktUIText('Gilt nach dem Speichern.'));
      };
      for(const key of toolKeys){
        const [title,hint]=access[key];
        const label=add(rights,'label');
        const box=add(label,'input');box.type='checkbox';box.checked=draft.tools.includes(key);
        const caption=add(label,'span');
        add(caption,'strong','',title);
        add(caption,'small','',hint);
        box.onchange=()=>{
          if(!box.checked&&draft.plugin&&draft.tools.length===1){box.checked=true;explain();return}
          draft.tools=toolKeys.filter(k=>k===key?box.checked:draft.tools.includes(k));
          paint();mark(ktUIText('Gilt nach dem Speichern.'));
        };
      }
      paint();
      add(content,'p','pm-note',ktUIText('Deine persönliche Ansicht, die Bankabrufe und die lokalen Lesezugänge bleiben erhalten.'));
      const test=add(content,'div','pm-probe');
      add(test,'h3','',ktUIText('Verbindungsprüfung'));
      add(test,'small','',ktUIText('Prüft den Lesezugriff auf dem Server mit den gespeicherten Rechten. Die Anmeldung in einer einzelnen App wird dabei nicht geprüft.'));
      const result=add(test,'p','pm-result');
      result.hidden=true;
      result.setAttribute('role','status');
      const show=(message,ok)=>{
        if(!test.isConnected)return;
        result.hidden=false;
        result.classList.toggle('pm-failed',!ok);
        result.textContent=message;
      };
      button(test,ktUIText('Verbindung prüfen'),'',async()=>{
        if(!test.isConnected)return;
        result.hidden=true;
        try{
          const saved=await ui.checkPlugin();
          if(!saved||typeof saved.enabled!=='boolean'||typeof saved.ok!=='boolean'||
            !Array.isArray(saved.tools)||!saved.tools.every(key=>toolKeys.includes(key))||
            new Set(saved.tools).size!==saved.tools.length||(saved.enabled&&!saved.tools.length))throw Error();
          if(!saved.enabled){
            show(saved.ok?ktUIText('Die gespeicherte Sperre ist wirksam.'):ktUIText('Lesefreigabe ausgeschaltet. Die Sperre konnte nicht bestätigt werden.'),saved.ok);
            return;
          }
          const labels=saved.tools.map(k=>access[k][0]).join(', ');
          show((saved.ok?ktUIText('Lesezugriff bestätigt. '):ktUIText('Lesezugriff nicht bestätigt. '))+
            (saved.tools.length===1?ktUIText('Gespeichert ist '):ktUIText('Gespeichert sind '))+labels+'.',saved.ok);
        }catch{
          show(ktUIText('Prüfung fehlgeschlagen. Bitte erneut versuchen.'),false);
        }
      });
    }
    function home(){
      app.replaceChildren();nav();
      const content=add(app,'section','box pm-list');
      const mark=footer();
      if(section==='design'){
        content.classList.add('pm-theme');
        window.KonturDesign.mount(content);
        return;
      }
      if(section==='plugin'){
        pluginPanel(content,mark);
        return;
      }
      const assets=section==='assets',rows=draft[section];
      const top=add(content,'div','pm-head');
      add(top,'h2','',assets?ktUIText('Eigene Werte'):ktUIText('Meine Konten'));
      add(top,'span','pill',String(rows.length));
      if(assets){
        add(content,'p','',ktUIText('Eigene Schätzwerte bleiben getrennt vom Bankguthaben. Erfasse jeden Wert nur einmal.'));
        const newButton=act(content,ktUIText('＋ Wert hinzufügen'),'pm-new',()=>editor(null));
        if(rows.length>=64){newButton.disabled=true;add(content,'small','',ktUIText('Alle 64 Plätze sind belegt.'))}
      }
      const list=add(content,'div','pm-rows');
      if (!rows.length) {
        add(list,'p','pm-empty',assets?ktUIText('Noch keine Werte erfasst.'):ktUIText('Noch keine Konten zugeordnet.'));
        return;
      }
      const tools=add(content,'div','pm-tools');
      list.before(tools);
      const sort=add(tools,'select');sort.setAttribute('aria-label',ktUIText('Sortieren'));
      sort.add(new Option(ktUIText('Eigene Reihenfolge'),'manual'));
      sort.add(new Option(ktUIText('Name · A bis Z'),'name'));
      sort.add(new Option(ktUIText('Währung'),'currency'));
      sort.add(new Option(ktUIText('Typ'),'kind'));
      if(assets){
        sort.add(new Option(ktUIText('Wert je Währung ↓'),'amount'));
        sort.add(new Option(ktUIText('Neuester Stichtag'),'date'));
      } else sort.add(new Option(ktUIText('Verbundene zuerst'),'linked'));
      const label=x=>assets?x:meta.get(x.alias);
      sort.onchange=()=>{
        if(sort.value==='manual')return;
        const cmp=(a,b)=>german.compare(a,b);
        const key=sort.value;
        rows.sort((a,b)=>{
          const aa=label(a),bb=label(b);
          if(key==='linked')return Number(linked.has(b.alias))-Number(linked.has(a.alias));
          if(key==='amount')return cmp(a.currency,b.currency)||b.amount-a.amount;
          if(key==='date')return b.as_of.localeCompare(a.as_of);
          if(key==='kind')return cmp((assets?kinds:types)[aa.kind],(assets?kinds:types)[bb.kind]);
          return cmp(key==='name'?a.name:aa.currency,key==='name'?b.name:bb.currency);
        });
        mark(ktUIText('Reihenfolge angepasst.'));draw();sort.value='manual';
      };
      const move=(from,to)=>{
        if(to===from||to<0||to>=rows.length)return;
        rows.splice(to,0,rows.splice(from,1)[0]);
        mark('Position '+(to+1)+ktUIText(' von ')+rows.length);draw();
        list.children[to].querySelector('.pm-entry').focus({preventScroll:true});
        list.children[to].scrollIntoView({block:'nearest'});
      };
      function draw(){
        list.replaceChildren();
        rows.forEach((x,i)=>{
          const item=add(list,'div','pm-item');
          const grip=add(item,'span','pm-grip');
          grip.setAttribute('aria-hidden','true');
          symbol(grip,'M8 5h.1m7.9 0h.1M8 12h.1m7.9 0h.1M8 19h.1m7.9 0h.1');
          const entry=act(item,'','pm-entry',()=>editor(i));
          entry.setAttribute('aria-label',x.name+ktUIText(' bearbeiten'));
          appearance(entry,x,assets);
          const body=add(entry,'span','pm-info');
          add(body,'strong','',x.name);
          if (assets){
            add(body,'small','',kinds[x.kind]+' · '+displayTime(x.as_of));
            add(body,'span','pm-value',money(x.amount,x.currency));
          } else {
            const a=meta.get(x.alias);
            add(body,'small','',types[a.kind]+' · '+a.currency);
            add(body,'small','pm-alias',x.alias+(linked.has(x.alias)?'':ktUIText(' · Nicht verbunden')));
          }
          symbol(entry,'M15 6l3 3M4 20l4-1L20 7l-3-3L5 16z');
          const controls=add(item,'div','pm-move');
          for(const [delta,title] of [[-1,ktUIText('Nach oben')],[1,ktUIText('Nach unten')]]){
            const b=act(controls,'','',()=>move(i,i+delta));
            b.setAttribute('aria-label',title+' · '+x.name);
            symbol(b,delta<0?'M6 14l6-6 6 6':'M6 10l6 6 6-6');
            b.disabled=i+delta<0||i+delta>=rows.length;
          }
          let target=i;
          const clear=()=>{
            item.classList.remove('pm-held');
            list.querySelectorAll('.pm-before,.pm-after').forEach(n=>n.classList.remove('pm-before','pm-after'));
          };
          grip.onpointerdown=e=>{
            if(writing||!e.isPrimary||e.button!==0)return;
            grip.setPointerCapture(e.pointerId);target=i;item.classList.add('pm-held');
          };
          grip.onpointermove=e=>{
            if(!grip.hasPointerCapture(e.pointerId))return;
            clear();item.classList.add('pm-held');
            let distance=Infinity;
            [...list.children].forEach((node,j)=>{
              const rect=node.getBoundingClientRect(),value=Math.abs(e.clientY-rect.top-rect.height/2);
              if(value<distance){distance=value;target=j}
            });
            if(target!==i)list.children[target].classList.add(target<i?'pm-before':'pm-after');
            if(e.clientY<55)window.scrollBy(0,-20);
            else if(e.clientY>window.innerHeight-75)window.scrollBy(0,20);
          };
          grip.onpointerup=e=>{
            if(!grip.hasPointerCapture(e.pointerId))return;
            clear();move(i,target);
          };
          grip.onpointercancel=grip.onlostpointercapture=clear;
        });
      }
      draw();
    }
    function editor(index){
      const assets=section==='assets',rows=draft[section],isNew=index===null;
      const model=isNew?{name:'',kind:'tangible',currency:'EUR',as_of:'',icon:'box',color:'teal'}:{...rows[index]};
      const today=new Intl.DateTimeFormat('sv-SE',{timeZone:'Europe/Berlin',year:'numeric',month:'2-digit',day:'2-digit'}).format(new Date());
      app.replaceChildren();
      act(app,ktUIText('‹ Zurück'),'link back',home);
      add(app,'h1','',assets?(isNew?ktUIText('Wert hinzufügen'):ktUIText('Wert bearbeiten')):ktUIText('Konto bearbeiten'));
      const form=add(app,'section','box pm-editor');
      const preview=add(form,'div','pm-preview');
      const paint=()=>{
        preview.replaceChildren();
        appearance(preview,model,assets);
        const name=add(preview,'div');
        add(name,'strong','',model.name.trim()||(assets?ktUIText('Eigener Wert'):ktUIText('Konto')));
        add(name,'small','',assets?kinds[model.kind]:model.alias+' · '+meta.get(model.alias).currency);
      };
      const field=(parent,title,type='text')=>{
        const label=add(parent,'label','',title);
        const f=add(label,type==='select'?'select':'input');
        if(type!=='select')f.type=type;
        f.autocomplete='off';f.spellcheck=false;
        f.setAttribute('autocorrect','off');
        return f;
      };
      const name=field(form,ktUIText('Anzeigename'));name.maxLength=40;name.value=model.name;
      name.oninput=()=>{model.name=name.value;paint()};
      add(form,'small','',ktUIText('Maximal 40 Zeichen. Keine Kontonummern oder Zugangsdaten.'));
      let amount,stamp,confirmed,iconEdited=!isNew;
      if(assets){
        const fields=add(form,'div','pm-fields');
        const kind=field(fields,ktUIText('Art'),'select');
        for(const [v,l] of Object.entries(kinds))kind.add(new Option(l,v));
        kind.value=model.kind;kind.onchange=()=>{
          model.kind=kind.value;
          if(!iconEdited){
            model.icon=assetIcons[model.kind];
            form.querySelectorAll('.pm-icons button').forEach((child,i)=>{
              child.setAttribute('aria-pressed',String(Object.keys(icons)[i]===model.icon));
            });
          }
          paint();
        };
        const iso=field(fields,ktUIText('Währung'),'select');
        for(const c of codes)iso.add(new Option(c,c));
        iso.value=model.currency;
        amount=field(fields,ktUIText('Wert'));amount.inputMode='decimal';amount.placeholder='0,00';amount.maxLength=15;
        if(!isNew)amount.value=Math.floor(model.amount/100)+','+String(model.amount%100).padStart(2,'0');
        stamp=field(fields,ktUIText('Stichtag'),'date');stamp.min='2000-01-01';stamp.max=today;stamp.value=model.as_of;
        iso.onchange=()=>{model.currency=iso.value;amount.value='';confirmed.checked=false};
      }
      function options(title,items,key){
        const group=add(form,'fieldset','pm-choice');
        add(group,'legend','',title);
        const controls=add(group,'div','pm-grid pm-'+key+'s');
        for(const [id,label] of Object.entries(items)){
          const b=act(controls,'',key==='color'?'pm-'+id:'',()=>{
            if(key==='icon')iconEdited=true;
            model[key]=id;paint();
            for(const child of controls.children)child.setAttribute('aria-pressed',String(child===b));
          });
          b.title=label;b.setAttribute('aria-label',title+' · '+label);
          b.setAttribute('aria-pressed',String(id===model[key]));
          if(key==='icon')symbol(b,paths[id]);else add(b,'span','pm-swatch');
        }
      }
      options(ktUIText('Symbol'),icons,'icon');options(ktUIText('Farbe'),colors,'color');
      if(assets){
        const label=add(form,'label','consent');
        confirmed=add(label,'input');confirmed.type='checkbox';confirmed.autocomplete='off';
        add(label,'span','',ktUIText('Ich bestätige Wert, Währung und Stichtag. Der Betrag ist nicht bereits als Bankguthaben erfasst.'));
        for(const f of [stamp,amount])f.oninput=()=>{confirmed.checked=false};
      }
      const warning=add(form,'p','review-note');warning.hidden=true;warning.setAttribute('role','alert');
      const reject=(node,text)=>{warning.hidden=false;warning.textContent=text;node.focus()};
      act(form,ktUIText('Übernehmen'),'primary',()=>{
        const display=name.value.normalize('NFKC').trim().replace(/ +/g,' ');
        if(!isName(display))return reject(name,ktUIText('Bitte einen kurzen Namen mit Anfangsbuchstaben, höchstens vier Ziffern und ohne Links verwenden.'));
        model.name=display;
        if(assets){
          const value=parseAmount(amount.value);
          if(value===null)return reject(amount,ktUIText('Bitte einen Wert ab null ohne Tausenderpunkte mit höchstens zwei Nachkommastellen eingeben.'));
          if(!stamp.value||!stamp.validity.valid||stamp.value>today)return reject(stamp,ktUIText('Bitte einen gültigen Stichtag bis heute auswählen.'));
          if(!confirmed.checked)return reject(confirmed,ktUIText('Bitte den Wert und seinen Stichtag bestätigen.'));
          if(isNew)model.id=crypto.randomUUID();
          model.amount=value;model.as_of=stamp.value;
        }
        if(isNew)rows.unshift(model);else rows[index]=model;
        dirty=true;home();
      });
      if(assets&&!isNew)act(form,ktUIText('Wert entfernen'),'link danger',()=>{
        if(confirm(ktUIText('Diesen persönlichen Wert aus der Übersicht entfernen?'))){
          rows.splice(index,1);dirty=true;home();
        }
      });
      paint();window.scrollTo(0,0);
    }
    home();
  };
})();
