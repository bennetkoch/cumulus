'use strict';
var ktUIText=globalThis.KonturText || String;
// All rendering is local. No saved values, tracking or third party chart library.
window.pfPortfolio = function({panel, overview, ui, drill, checkSources}) {
  const {add,button,displayTime,money}=ui;
  const {insights,quality,prefs}=overview;
  const currencies=Object.entries(insights?.currencies||{}).filter(([,v])=>v?.current && Array.isArray(v.closed));
  if(!currencies.length&&!prefs?.assets?.length)return;
  const group=add(panel,'div','pf-overview');
  panel.prepend(group);
  if(currencies.length){
    const grid=add(group,'div','po-grid');
    const plot=add(grid,'div','po-plot');
    const line=add(plot,'div','po-top');
    add(line,'strong','',ktUIText('Nettoausgaben'));
    const select=add(line,'select');
    select.setAttribute('aria-label',ktUIText('Währung der Ausgaben'));
    for(const [c] of currencies)select.add(new Option(c,c));
    if(currencies.some(([c])=>c==='EUR'))select.value='EUR';
    if(currencies.length===1)select.hidden=true;
    const figure=add(plot,'div');
    const draw=()=>{
      const iso=select.value;
      const {current,closed,partial,series}=insights.currencies[iso];
      figure.replaceChildren();
      const data=Array.isArray(series)&&series.length ? [...series].reverse() :
        [...closed].reverse().map(x=>({...x,from:x.month+'-01',through:new Date(Date.UTC(+x.month.slice(0,4),+x.month.slice(5),0)).toISOString().slice(0,10)})).concat(current);
      const metric=add(figure,'strong','po-num');
      const detail=add(figure,'small','po-detail');
      const graph=add(figure,'div','po-graph'),options=add(figure,'div','po-options');
      const sub=add(figure,'div','po-sub');
      const hint=add(sub,'small','po-help');
      function showRows(running){
        const p=data[selected],point=p.points?.[dayIndex];
        const count=point?running?p.points.slice(0,dayIndex+1).reduce((n,v)=>n+v.booked,0):point.booked:p.booked;
        const net=point?running?point.accumulated:point.net:p.net;
        return drill({currency:iso,status:'booked',from_date:point&&!running?point.date:p.from,
          to_date:point?.date||p.through,report:'spending',net,count,back:'chart'});
      }
      const cumulative=button(sub,ktUIText('Bis zum Tag'),'link',()=>showRows(true));
      const open=button(sub,ktUIText('Buchungen ansehen'),'link',()=>showRows(false));
      options.setAttribute('role','group');options.setAttribute('aria-label',ktUIText('Ausgabenmonat'));
      const ns='http://www.w3.org/2000/svg';
      const shape=(parent,tag,attrs)=>{
        const el=document.createElementNS(ns,tag);
        for(const [k,v] of Object.entries(attrs))el.setAttribute(k,String(v));
        parent.append(el);
        return el;
      };
      let selected=data.length-1,dayIndex=-1;
      const names=new Intl.DateTimeFormat((globalThis.KonturLocale||'de-DE'),{month:'short',timeZone:'UTC'});
      const tabs=data.map((p,i)=>{
        const m=names.format(new Date(p.from)).replace('.','');
        const b=button(options,m,'',()=>{selected=i;paint()});
        b.setAttribute('aria-label',m+' '+p.from.slice(0,4)+' · '+(Number.isSafeInteger(p.net)?money(p.net,iso):ktUIText('Keine Auswertung')));
        return b;
      });
      const short=d=>globalThis.KonturLocale==='en-GB'?d.slice(-2)+'/'+d.slice(5,7):d.slice(-2)+'.'+d.slice(5,7)+'.';
      function paint(){
        const p=data[selected],points=p.points||[];
        const has=Number.isSafeInteger(p.net);
        for(const [i,b] of tabs.entries())b.setAttribute('aria-pressed',String(i===selected));
        open.disabled=!p.booked||!has;
        const canvas=document.createElement('div');
        // A fresh element drops all listeners when switching month.
        graph.replaceChildren(canvas);canvas.className='po-canvas';
        const details=()=>{
          dayIndex=-1;
          metric.textContent=has?money(p.net,iso):ktUIText('Keine Auswertung');
          detail.textContent=short(p.from)+' – '+displayTime(p.through)+' · '+p.booked+ktUIText(' ausgewertet');
          hint.textContent=insights.stale?ktUIText('Älterer Datenstand'):p.excluded?p.excluded+ktUIText(' ungeklärt oder vorgemerkt'):partial?ktUIText('Daten teilweise offen'):ktUIText('Käufe abzüglich Erstattungen');
          open.textContent=ktUIText('Buchungen ansehen');cumulative.hidden=true;hint.hidden=false;
        };
        details();
        if(!has||!points.length){
          canvas.classList.add('po-empty');
          add(canvas,'small','',p.overflow?ktUIText('Die Summe liegt außerhalb des sicheren Bereichs.'):has?
            ktUIText('Für diesen Monat liegen nur Summen vor.'):ktUIText('Keine auswertbaren Käufe oder Erstattungen in diesem Zeitraum.'));
          return;
        }
        const nsWidth=560,h=148,pad=10;
        const svg=shape(canvas,'svg',{viewBox:'0 0 '+nsWidth+' '+h,preserveAspectRatio:'none','aria-hidden':true});
        const defs=shape(svg,'defs',{}),gradient=shape(defs,'linearGradient',{id:'po-wash',x1:0,y1:0,x2:0,y2:1});
        for(const [offset,alpha] of [[0,.25],[.78,.04],[1,0]])shape(gradient,'stop',{offset,'stop-color':'#83b8ff','stop-opacity':alpha});
        const stroke=shape(defs,'linearGradient',{id:'po-ink',x1:0,x2:1,y1:0,y2:0});
        for(const [offset,color] of [[0,'#8888ff'],[.48,'#b9bcff'],[1,'#70ddff']])shape(stroke,'stop',{offset,'stop-color':color});
        const hi=Math.max(0,...points.map(o=>o.accumulated)),lo=Math.min(0,...points.map(o=>o.accumulated));
        const y=v=>hi===lo?h/2:pad+(hi-v)*(h-pad*2)/(hi-lo);
        const count=Number(p.through.slice(-2)),x=day=>count===1?nsWidth/2:pad+(nsWidth-pad*2)*(day-1)/(count-1);
        const coords=points.map(o=>({x:x(Number(o.date.slice(-2))),y:y(o.accumulated)}));
        for(const value of hi===lo?[0]:[hi,(hi+lo)/2,lo]){
          shape(svg,'line',{x1:pad,x2:nsWidth-pad,y1:y(value),y2:y(value),stroke:'#ffffff24','stroke-dasharray':'3 6'});
        }
        if(lo<0&&hi>0)shape(svg,'line',{x1:pad,x2:nsWidth-pad,y1:y(0),y2:y(0),stroke:'#ffffff4d'});
        const first=coords[0],last=coords.at(-1);
        if(coords.length>1){
          const d='M'+first.x+' '+first.y+coords.slice(1).map(c=>' H'+c.x+' V'+c.y).join('');
          shape(svg,'path',{d:d+' V'+y(0)+' H'+first.x+' Z',fill:'url(#po-wash)'});
          shape(svg,'path',{d,fill:'none',stroke:hi===lo||coords.every(c=>c.y===first.y)?'#9ccffe':'url(#po-ink)',
            'stroke-width':2,'stroke-linejoin':'round','stroke-linecap':'round','vector-effect':'non-scaling-stroke'});
        }
        const marker=shape(svg,'line',{y1:pad,y2:h-pad,'stroke-width':1.2,stroke:'#dae4fd77','stroke-dasharray':'4 3',visibility:'hidden'});
        const point=shape(svg,'circle',{cx:last.x,cy:last.y,r:1,fill:'#a5ebff',stroke:'#a5ebff',
          'vector-effect':'non-scaling-stroke','stroke-width':7});
        const axis=add(canvas,'div','po-axis');axis.setAttribute('aria-hidden','true');
        for(const day of [...new Set(count<5?[1,count]:[1,Math.ceil(count/2),count])])add(axis,'span','',day+'.');
        function label(i){
          const c=coords[i],v=points[i];
          const day=displayTime(v.date);
          dayIndex=i;
          point.setAttribute('cx',c.x);point.setAttribute('cy',c.y);
          marker.setAttribute('x1',c.x);marker.setAttribute('x2',c.x);marker.setAttribute('visibility','visible');
          const total=money(v.accumulated,iso);
          metric.textContent=total;
          detail.textContent=ktUIText('Bis ')+day+ktUIText(' · am Tag ')+money(v.net,iso);
          hint.hidden=points.length>1;cumulative.hidden=!hint.hidden;
          hint.textContent=ktUIText('Ein erfasster Tag');
          open.textContent=ktUIText('Tag ansehen');
          canvas.setAttribute('aria-valuenow',String(i+1));
          canvas.setAttribute('aria-valuetext',detail.textContent+ktUIText(' · kumuliert ')+total);
        }
        canvas.tabIndex=0;canvas.setAttribute('role','slider');
        canvas.setAttribute('aria-label',ktUIText('Kumulierte Nettoausgaben an Buchungstagen'));
        canvas.setAttribute('aria-valuemin','1');canvas.setAttribute('aria-valuemax',String(points.length));
        canvas.setAttribute('aria-valuenow',String(points.length));canvas.setAttribute('aria-valuetext',metric.textContent+ktUIText(' im Zeitraum'));
        canvas.onkeydown=e=>{
          const index=dayIndex<0?points.length-1:dayIndex;
          const target={Home:0,End:points.length-1,ArrowRight:index+1,ArrowUp:index+1,ArrowLeft:index-1,ArrowDown:index-1}[e.key];
          if(e.key==='Escape'){e.preventDefault();paint();graph.firstChild.focus({preventScroll:true});return}
          if(Number.isFinite(target)){e.preventDefault();label(Math.min(points.length-1,Math.max(0,target)))}
        };
        const move=e=>{
          const r=svg.getBoundingClientRect(),pos=(e.clientX-r.left)*nsWidth/r.width;
          label(coords.reduce((a,b,i)=>Math.abs(b.x-pos)<Math.abs(coords[a].x-pos)?i:a,0));
        };
        canvas.onpointerdown=e=>{if(e.button!==0)return;canvas.setPointerCapture?.(e.pointerId);move(e)};
        canvas.onpointermove=e=>{if(canvas.hasPointerCapture?.(e.pointerId))move(e)};
        canvas.onpointercancel=()=>paint();
      }
      paint();
    };
    select.onchange=draw;draw();
    const stats=add(grid,'div','po-stats');
    add(stats,'h3','',ktUIText('Gesamtes Hauptbuch'));
    const q=quality?.totals;
    if(q){
      for(const [label,value,status] of [[ktUIText('Gebucht'),q.booked,'booked'],[ktUIText('Vorgemerkt'),q.pending,'pending'],[ktUIText('Zu prüfen'),q.review,'review']]){
        const b=button(stats,'','po-stat',()=>drill({status}));
        add(b,'span','',label);add(b,'strong','',String(value));
        if(window.pfIcon)b.append(window.pfIcon('chevron'));
      }
      const issues=q.errors+q.warnings;
      const caption=[q.errors?q.errors+ktUIText(' Fehler'):'',q.warnings?q.warnings+(q.warnings===1?ktUIText(' Prüffall'):ktUIText(' Prüffälle')):''].filter(Boolean).join(' · ');
      const action=button(stats,issues?caption:ktUIText('Quellen prüfen'),'link po-check',()=>checkSources());
      if(window.pfIcon)action.append(window.pfIcon('chevron'));
      add(stats,'small','',ktUIText('Alle Monate und Währungen.'));
    }else add(stats,'p','',ktUIText('Die Datenprüfung steht noch aus.'));
  }
  if(prefs?.assets?.length){
    const box=add(group,'div','po-assets');
    add(box,'h3','',ktUIText('Eigene Vermögenswerte'));
    add(box,'small','',ktUIText('Manuelle Bewertungen · separat von Kontoständen und Liquidität'));
    for(const x of prefs.assets){
      const row=add(box,'div','po-asset');
      window.pfBadge?.(row,x);
      const text=add(row,'div');
      add(text,'strong','',x.name);
      add(text,'small','',displayTime(x.as_of));
      add(row,'strong','',money(x.amount,x.currency));
    }
  }
};

/* Per-account statements, dates and evidence are accessible without losing
   the selected period. No aggregated value is inferred from these lines. */
window.pfPositions=function({panel,overview,ui,drill,checkSources,openDesk}){
  const {button,add,details,displayTime:date,money,accountLabel,kinds,title,accounts,appearance,balanceNote,
    nextRead,cloudMail,statements}=ui;
  const {bank,app_evidence,quality,status,offline_positions:offline}=overview;
  const office=!!status?.automation?.office;
  const stamp=new Intl.DateTimeFormat('sv-SE',{timeZone:'Europe/Berlin'}).format(new Date());
  const entries=app_evidence?.entries||[];
  const q=new Map((quality?.accounts||[]).map(row=>[row.account,row]));
  const small=(p,text)=>add(p,'small','',text);
  const icon=()=>window.pfIcon('chevron');
  const section=panel.querySelector('h2');
  const type={CACC:ktUIText('Zahlungskonto'),SVGS:ktUIText('Sparkonto'),CARD:ktUIText('Kreditkarte'),LOAN:ktUIText('Kredit'),CASH:ktUIText('Geldkonto'),CRDT:ktUIText('Kredit')};
  const types={display:ktUIText('App-Anzeige'),available:ktUIText('Verfügbar'),wallet:'Wallet',debt:ktUIText('Restschuld'),pending:ktUIText('Vorgemerkt'),
    scheduled:ktUIText('Angekündigt'),card:ktUIText('Kartensaldo'),fund:ktUIText('Fondsvermögen'),pay_later:ktUIText('Ratenkredit')};
  const badges={app:'App',statement:ktUIText('Auszug'),mail:ktUIText('Abrechnung'),cash:ktUIText('Gezählt')};
  const issues={newer_bookings:ktUIText('Neuere Buchungen vorhanden'),unconfirmed:ktUIText('Stand unbestätigt'),unknown:ktUIText('Nachweis fehlt'),
    stale:ktUIText('Stand veraltet'),future:ktUIText('Stichtag prüfen')};
  if(office||entries.length){
    const b=button(panel,ktUIText('App-Nachweise & Karten'),'pf-open-evidence',()=>openDesk('accounts',{evidence:true}));
    if(entries.length)add(b,'span','',String(entries.length));
    b.append(icon());
    section.before(b);
  }
  if(accounts.length&&quality?.totals){
    const coverage=button(panel,'','po-coverage',()=>checkSources());
    const all=quality.totals.bank_accounts;
    for(const [n,k] of [[status.transactions_fresh,ktUIText('Abrufe')],[status.api_book_balances,ktUIText('Buchsalden')],[quality.totals.windows,ktUIText('Zeiträume')]]){
      const item=add(coverage,'span');
      add(item,'strong','',n+ktUIText(' von ')+all);
      small(item,k);
    }
    coverage.append(icon());
    const note=small(panel,ktUIText('„Zeiträume“ zählt Abrufe mit vollständig geladenen Seiten bis mindestens gestern. Ob Buchungen fehlen, zeigt der Abgleich mit dem Auszug.'));
    note.className='po-caption';
  }
  let number=0,opened=null;
  function disclosure(a,name,label,value,linked,detailsText,secondary){
    const key=a.account,cc=a.currency,info=q.get(key);
    const line=button(panel,'','figure po-position',()=>{
      const expand=body.hidden;
      if(opened)opened();
      if(!expand)return;
      body.hidden=false;
      line.setAttribute('aria-expanded','true');
      opened=()=>{body.hidden=true;line.setAttribute('aria-expanded','false');opened=null};
      const rect=line.getBoundingClientRect();
      if(rect.top<0||rect.top>innerHeight*.52)line.scrollIntoView({block:'start'});
      line.focus({preventScroll:true});
    });
    const badge=appearance(key);
    const typeKey=linked?overview.mac?.accounts?.find(x=>x.account===key)?.kind:a.kind;
    if(!window.pfBankBadge?.(line,linked?a:null,key,typeKey,badge)){
      if(badge&&window.pfBadge)window.pfBadge(line,badge);
      else{
        const brand=add(line,'span','po-initial');
        brand.textContent=key.split(/[_-]/)[0].slice(0,2).toUpperCase();
        brand.setAttribute('aria-hidden','true');
      }
    }
    const head=add(line,'span','po-position-name');
    add(head,'strong','',name+' · '+cc);
    small(head,label);
    const amount=add(line,'span','po-position-value');
    add(amount,'strong','value',value);
    if(secondary)small(amount,secondary);
    line.append(icon());
    const body=add(panel,'div','po-position-more');
    body.id='position-'+(++number);body.hidden=true;
    line.setAttribute('aria-controls',body.id);
    line.setAttribute('aria-expanded','false');
    for(const text of detailsText.filter(Boolean))small(body,text);
    if(linked){
      if(a.issue==='Mögliche Dublette')small(body,ktUIText('Mögliche Dublette. Bitte die Kontoverbindung prüfen.'));
      if(a.shared_identity_across_currencies)small(body,ktUIText('Mehrere Währungen derselben Kontokennung. Getrennt abgleichen.'));
      if(a.direction_rows_excluded||a.currency_rows_excluded)
        add(body,'small','po-alert',a.direction_rows_excluded?ktUIText('Unklare Buchungsrichtung. Betroffene Zeilen sind ausgenommen.'):ktUIText('Zeilen mit abweichender Währung sind ausgenommen.'));
      if(quality?.issues?.some(i=>i.account===key&&i.code==='bank_row_missing'))
        add(body,'small','po-alert',ktUIText('Die Bank hat eine frühere Buchung nicht erneut bestätigt. Bitte den Auszug vergleichen.'));
      const w=info?.window;
      if(w&&w.complete&&a.transactions_fresh)small(body,ktUIText('Abgerufen · ')+date(w.from)+' – '+date(w.through)+' · '+w.pages+ktUIText(' Seite')+(w.pages===1?'':'n'));
      else small(body,ktUIText('Kein vollständig bestätigter Abrufzeitraum.'));
      if(a.last)small(body,ktUIText('Letzter Abruf · ')+date(a.last,true)+ktUIText(' Uhr'));
      const next=nextRead?.(a.schedule);
      if(next)small(body,next);
    }
    const related=entries.filter(x=>x.account===key&&x.currency===cc&&x.reason==='confirmed')
      .sort((a,b)=>b.end.localeCompare(a.end));
    if(related.length){
      const evidence=add(body,'div','po-evidence');
      add(evidence,'strong','',ktUIText('Zum Abgleich'));
      for(const x of related.slice(0,5)){
        const pair=add(evidence,'div');
        const left=add(pair,'span');
        add(left,'span','',types[x.kind]||ktUIText('Nachweis'));
        const at=x.effective?date(x.effective):date(x.start,true)+(date(x.start,true)===date(x.end,true)?'':' – '+date(x.end,true).slice(-5))+ktUIText(' Uhr');
        small(left,at);
        add(pair,'strong','',money(x.amount,cc));
      }
      small(evidence,ktUIText('Datiert und separat. Keine zusätzliche Buchung.'));
    }
    const actions=add(body,'div','po-position-actions');
    button(actions,ktUIText('Umsätze'),'',()=>drill({account:key,currency:cc}));
    if(info?.review)button(actions,info.review+ktUIText(' zu prüfen'),'',()=>drill({account:key,status:'review',currency:cc}));
    if(info?.pending)button(actions,ktUIText('Vorgemerkt'),'',()=>drill({account:key,status:'pending',currency:cc}));
    if(office&&!linked)button(actions,ktUIText('Saldo erfassen'),'',()=>openDesk('accounts',{position:key}));
    if(linked)button(actions,ktUIText('Daten prüfen'),'',()=>checkSources(key));
    if(linked&&a.active&&!a.balance_fresh&&a.issue!=='Mögliche Dublette'){
      button(actions,ktUIText('Ausgangssaldo'),'',()=>ui.baseline(key));
    }
    if(office)button(actions,ktUIText('Auszug abgleichen'),'',()=>openDesk('journal',{statementAccount:key,currency:cc,linked}));
    if(related.length)button(actions,ktUIText('Nachweise'),'',()=>openDesk('accounts',{evidence:true,forAccount:key}));
  }
  for(const a of accounts){
    const name=title(a)+(accounts.filter(o=>title(o)===title(a)&&a.currency===o.currency).length>1?' · '+a.account:'');
    const primary=a.balance_fresh&&Number.isSafeInteger(a.balance);
    const observed=a.observations||[],old=!observed.length&&!!a.historical_observations?.length;
    const b=observed.find(o=>o.type==='ITAV')||observed.find(o=>o.type==='CLAV')||observed[0]||a.historical_observations?.[0];
    const ref=a.baseline;
    const same=!primary&&!old&&b?.kind==='available_may_include_credit'&&ref?.kind==='available'&&
      b.amount===ref.amount&&(!b.reference_date||b.reference_date===ref.as_of);
    const derived=!primary&&ref?.kind==='booked'&&!ref.reason&&Number.isSafeInteger(ref.derived);
    const value=primary?a.balance:derived?ref.derived:b?.amount;
    const currentDate=primary?a.as_of:derived?ref.through:same?ref.observed_at:b?.reference_date;
    const label=primary?ktUIText('Buchsaldo'):derived?ktUIText('Abgeleitet'):same?ktUIText('Bestätigt verfügbar'):
      b?.kind==='available_may_include_credit'?old?ktUIText('Früher verfügbar'):ktUIText('Verfügbar'):
      b?ktUIText('Buchsaldo ungeprüft'):balanceNote(a);
    const facts=[(type[a.account_type]||ktUIText('Konto'))+' · '+a.account,
      primary?ktUIText('Buchsaldo der Bank')+(a.balance_info?.selected?' · '+a.balance_info.selected:'')+' · '+date(a.as_of):'',
      !primary&&b?.kind==='available_may_include_credit'?
        ktUIText('Verfügbarer Betrag (')+b.type+') · '+money(b.amount,a.currency)+' · '+(b.reference_date?date(b.reference_date):ktUIText('ohne Stichtag'))+ktUIText('. Ein Kreditrahmen kann enthalten sein.'):'',
      !primary&&b&&b.kind!=='available_may_include_credit'?ktUIText('Für diesen Wert fehlt ein verifizierter Stichtag.'):'',
      derived?ktUIText('Ausgangssaldo fortgeschrieben bis ')+date(ref.through)+ktUIText('. Nur vollständig erfasste gebuchte Umsätze.'):'',
      ref?(ref.kind==='available'?ktUIText('Verfügbar bestätigt · ')+date(ref.observed_at,true):ktUIText('Bestätigter Ausgangssaldo · ')+date(ref.as_of))+' · '+money(ref.amount,a.currency):'',
      ref?.review_by&&ref.review_by<=stamp?ktUIText('Abgleich mit einem aktuellen Beleg fällig.'):''];
    const secondary=a.direction_rows_excluded?ktUIText('Richtung offen'):a.currency_rows_excluded?ktUIText('Währung offen'):a.issue==='Historie prüfen'?ktUIText('Verlauf prüfen'):
      (currentDate?date(currentDate,same):b?ktUIText('Ohne Stichtag'):'');
    disclosure(a,name,label,money(value,a.currency),true,facts,secondary);
    if(ref&&!same&&!derived&&!primary){
      const row=add(panel,'div','figure po-reference');
      const note=add(row,'div');
      add(note,'strong','',ref.kind==='available'?ktUIText('Bestätigt verfügbar'):ktUIText('Ausgangssaldo'));
      small(note,ref.kind==='available'?date(ref.observed_at,true):date(ref.as_of)+ktUIText(' · Fortschreibung offen'));
      add(row,'strong','value',money(ref.amount,a.currency));
    }
  }
  if(office&&offline?.length){
    const ranks=new Map((ui.prefs?.accounts||[]).map((a,i)=>[a.alias,i]));
    add(panel,'h2','po-offline',ktUIText('Ohne Bankabruf'));
    add(panel,'small','po-caption',ktUIText('Karten und Kredite zum angegebenen Stichtag. Kreditrahmen zählen nicht als Guthaben.'));
    for(const a of [...offline].sort((a,b)=>(ranks.get(a.account)??Infinity)-(ranks.get(b.account)??Infinity))){
      const dated=a.state==='dated'&&Number.isSafeInteger(a.amount);
      const label=dated?a.kind==='card'?(a.amount>0?ktUIText('Kartenguthaben'):a.amount<0?ktUIText('Kartenschuld'):ktUIText('Ausgeglichen')):
        a.kind==='loan'?ktUIText('Restschuld'):kinds[a.kind]||ktUIText('Saldo'):issues[a.state]||ktUIText('Nachweis fehlt');
      const offlineValue=dated?money(a.amount,a.currency):ktUIText('Offen');
      const facts=[(kinds[a.kind]||ktUIText('Konto'))+' · '+a.account,dated?(badges[a.source]||ktUIText('Nachweis'))+' · '+date(a.date):
        ktUIText('Es liegt kein verwendbarer aktueller Stand vor.')];
      disclosure(a,accountLabel(a.account),label,offlineValue,false,facts,a.date?date(a.date):'');
    }
  }
  if(statements?.local?.statement_as_of) {
    const card=details(panel,ktUIText('Advanzia · Auszug vom ')+date(statements.local.statement_as_of));
    add(card,'p','',ktUIText('Der Auszug ist im Hauptbuch enthalten. Der Abrechnungssaldo gilt zum Auszugsdatum.'));
    small(card,cloudMail?ktUIText('Cloud-Mailabruf eingeschaltet.'):statements.local.permission_required?
      ktUIText('Unter „Belege“ kannst du ein PDF hochladen oder den iCloud-Abruf einrichten.'):
      statements.local.apple_mail_recent?ktUIText('Apple Mail zuletzt geprüft am ')+date(statements.local.apple_mail_last,true):ktUIText('PDF-Import unter „Belege“.'));
  }
};
