'use strict';
var ktUIText=globalThis.KonturText || String;
window.pfPlanning=function({
  desk,add,btn,small,box,grid,start,tag,row,field,picker,numeric,amount,check,category,clean,dirty,leave,commit,banner,
  paginate,txRow,progress,preview,accounts,accountItems,iso,currencies,label,date,money,signed,fold,hint,route,txKind
}){
  const groups={budgets:'Budgets',recurring:ktUIText('Termine & Abos'),goals:ktUIText('Sparziele'),rules:ktUIText('Kategorieregeln')};
  const singular={budgets:'Budget',recurring:ktUIText('Zahlung'),goals:ktUIText('Sparziel'),rules:ktUIText('Regel')};
  const symbols={budgets:'wallet',recurring:'calendar',goals:'chart',rules:'settings'};
  const frequency={once:ktUIText('Einmalig'),weekly:ktUIText('Wöchentlich'),monthly:ktUIText('Monatlich'),quarterly:ktUIText('Vierteljährlich'),yearly:ktUIText('Jährlich')};
  const types={expense:ktUIText('Ausgabe'),income:ktUIText('Einnahme'),subscription:ktUIText('Abo'),repayment:ktUIText('Kreditrate / Kartenausgleich')};
  const status={due_today:ktUIText('Heute fällig'),matched:ktUIText('Abgeglichen'),planned:ktUIText('Geplant'),review:ktUIText('Prüfen')};
  const inPlan=(group,i)=>desk().plan[group][i];
  let unit=currencies().includes('EUR')?'EUR':currencies()[0],horizon='30';
  const safe=(n,c)=>Number.isSafeInteger(n)?money(n,c):ktUIText('Offen');
  const groupTitle=(g,x)=>g==='budgets'?x.category:g==='rules'?x.category:x.name;
  const currentMonth=()=>desk().today.slice(0,7);
  function list(){
    const p=start('planning');
    if(!currencies().includes(unit))unit=currencies()[0];
    const data=desk().summary.currencies[unit];
    if(!data){
      const none=box(p,ktUIText('Noch kein Konto'),ktUIText('Für eine Planung benötigst du zunächst ein Konto mit Währung.'));
      btn(none,ktUIText('Zu den Konten'),()=>route('accounts'));return;
    }
    const f=data.forecast[horizon];
    const total=f.inflows-f.outflows;
    const hero=banner(p,ktUIText('Geplante Veränderung · ')+horizon+ktUIText(' Tage'),signed(total,unit),
      ktUIText('Zuflüsse ')+money(f.inflows,unit)+ktUIText(' · Abflüsse ')+money(f.outflows,unit));
    const controls=add(hero,'div','of-period');
    if(currencies().length>1){
      const currency=picker(controls,ktUIText('Währung'),currencies(),unit);
      currency.addEventListener('change',()=>{unit=currency.value;list()});
    }
    const periods=add(controls,'div','of-switch');
    for(const n of ['30','60','90']){
      const b=btn(periods,n+ktUIText(' T.'),()=>{horizon=n;list()});b.setAttribute('aria-pressed',String(n===horizon));
    }
    const tiles=add(p,'div','of-tiles');
    for(const [g,name] of Object.entries(groups)){
      const b=btn(tiles,'',()=>group(g),'of-tile',symbols[g]);
      add(b,'strong','',name);small(b,desk().plan[g].length+ktUIText(' hinterlegt'));b.append(window.pfIcon('chevron'));
    }
    const layout=add(p,'div','of-layout');
    const main=add(layout,'div'),side=add(layout,'aside');
    const outlook=box(main,ktUIText('Liquidität'),ktUIText('Bis ')+date(f.through)+' · '+unit);
    row(outlook,ktUIText('Ausgangsbestand'),ktUIText('Bestätigte, aktuelle Salden'),safe(f.opening,unit));
    row(outlook,ktUIText('Tiefster Stand'),f.low_on?date(f.low_on):ktUIText('Noch nicht berechenbar'),safe(f.low,unit));
    row(outlook,ktUIText('Erwarteter Endstand'),f.events+ktUIText(' geplante Bewegungen'),safe(f.closing,unit));
    if(f.closing===null){
      const gap=data.unusable_balances.filter(x=>accounts().some(a=>a.account===x.account&&['cash','wallet'].includes(a.kind)));
      hint(outlook,gap.length?gap.length+ktUIText(' Konten ohne belastbaren Stand. Die geplanten Bewegungen sind separat berechnet.'):ktUIText('Bitte offene Termine oder fehlende Ausgangssalden prüfen.'),true);
      btn(outlook,ktUIText('Salden prüfen'),()=>route('accounts'),'link','wallet');
    }
    const events=box(main,ktUIText('Nächste Termine'));
    const upcoming=data.upcoming.filter(e=>e.date<=f.through);
    paginate(events,upcoming,(p,e)=>row(p,e.name,[date(e.date),label(e.account),status[e.status],!e.direct_cash_flow?ktUIText('Karte'):null].filter(Boolean).join(' · '),
      signed(e.amount,unit),()=>editor('recurring',desk().plan.recurring.findIndex(s=>s.name===e.name&&s.account===e.account)),'calendar'),
      ktUIText('In diesem Zeitraum sind keine Zahlungen eingeplant.'));
    btn(events,ktUIText('Zahlung einplanen'),()=>editor('recurring'),'','plus');
    const budgets=box(side,ktUIText('Monatsbudgets'),date(desk().today)+ktUIText(' · Ausgaben nach Erstattungen'));
    if(!data.budgets.length)small(budgets,ktUIText('Noch kein Budget für diesen Monat.'));
    for(const b of data.budgets){
      const idx=desk().plan.budgets.findIndex(x=>x.currency===unit&&x.category===b.category&&x.month===currentMonth());
      row(budgets,b.category,money(b.spent,unit)+ktUIText(' von ')+money(b.limit,unit),
        money(Math.abs(b.remaining),unit)+(b.over?ktUIText(' darüber'):ktUIText(' übrig')),()=>editor('budgets',idx<0?desk().plan.budgets.findIndex(x=>x.currency===unit&&x.category===b.category&&!x.month):idx));
      progress(budgets,b.spent,b.limit,b.category);
    }
    btn(budgets,ktUIText('Budget anlegen'),()=>editor('budgets'),'','plus');
    const goals=box(side,ktUIText('Sparziele'));
    for(const g of data.goals){
      row(goals,g.name,g.status==='reached'?ktUIText('Erreicht'):g.status==='overdue'?ktUIText('Zieldatum erreicht'):money(g.monthly_needed,unit)+ktUIText(' pro Monat'),
        money(g.remaining,unit)+ktUIText(' offen'),()=>editor('goals',desk().plan.goals.findIndex(x=>x.currency===unit&&x.name===g.name)));
      progress(goals,g.saved,g.target,g.name);
    }
    if(!data.goals.length)small(goals,ktUIText('Ein Sparziel ändert keine Kontostände.'));
    btn(goals,ktUIText('Sparziel anlegen'),()=>editor('goals'),'','plus');
    const debts=box(side,ktUIText('Schulden & Raten'));
    const liabilities=desk().summary.debts.filter(d=>d.currency===unit);
    for(const d of liabilities)row(debts,label(d.account),d.next_repayment_90d?ktUIText('Rate am ')+date(d.next_repayment_90d):ktUIText('Keine geplante Rate in 90 Tagen'),safe(d.owed,unit),()=>editor('recurring',-1,{kind:'repayment',debt:d.account,name:ktUIText('Rate ')+label(d.account),frequency:'monthly'}));
    if(!liabilities.length)small(debts,ktUIText('Keine Verbindlichkeit hinterlegt.'));
    small(debts,ktUIText('Raten mindern die geplante Liquidität. Der belegte Schuldenstand wird separat aktualisiert.'));
    btn(debts,ktUIText('Konten und Stände'),()=>route('accounts'),'link');
    if(data.review)hint(p,ktUIText('Offene Buchungen werden erst nach deiner Prüfung berücksichtigt.'),true);
    small(p,ktUIText('Planung ab morgen. Heute fällige Beträge bleiben separat. Abos auf Kreditkarten wirken erst über den geplanten Kartenausgleich auf das Girokonto.'),'of-footnote');
  }
  function group(key){
    const p=start('planning',groups[key],list);
    const layout=add(p,'div','of-layout'),main=box(layout,groups[key],{
      budgets:ktUIText('Ein konkreter Monat ersetzt die monatliche Vorgabe derselben Kategorie und Währung.'),
      goals:ktUIText('Gesparte Beträge halten den letzten bestätigten Fortschritt fest.'),
      rules:ktUIText('Die erste passende Regel gewinnt. Eine manuelle Kategorie hat Vorrang.'),
      recurring:ktUIText('Geplante Zahlungen lösen grundsätzlich keine Überweisung aus.')
    }[key]);
    btn(main,singular[key]+ktUIText(' anlegen'),()=>editor(key),'primary','plus');
    const entries=desk().plan[key];
    if(!entries.length)small(main,ktUIText('Noch keine Einträge.'));
    for(const [i,x] of entries.entries()){
      const name=groupTitle(key,x);
      let sub,value;
      if(key==='budgets'){sub=(x.month||ktUIText('Jeden Monat'))+(x.carry_confirmed?ktUIText(' · Übertrag ')+money(x.carry_in,x.currency):'');value=money(x.limit+(x.carry_in||0),x.currency)}
      if(key==='goals'){sub=ktUIText('Bis ')+date(x.due)+' · '+money(x.saved,x.currency)+ktUIText(' gespart');value=money(x.target,x.currency)}
      if(key==='rules'){sub=(x.exact?ktUIText('Genau „')+x.exact:ktUIText('Enthält „')+x.contains)+'“'+(x.account?' · '+label(x.account):'')+(x.kind?' · '+txKind[x.kind]:'');value=String(i+1)}
      if(key==='recurring'){sub=[types[x.kind],frequency[x.frequency],label(x.account),x.matched_id?ktUIText('Verknüpft'):null].filter(Boolean).join(' · ');value=signed(x.amount,iso(x.account))}
      row(main,name,sub,value,()=>editor(key,i),symbols[key]);
      if(entries.length>1){
        const order=add(main,'div','of-inline of-order');
        for(const delta of [-1,1]){
          if(i+delta<0||i+delta>=entries.length)continue;
          const b=btn(order,delta<0?ktUIText('↑ Nach oben'):ktUIText('↓ Nach unten'),()=>commit({op:'move',group:key,index:i,to:i+delta},()=>group(key)),'link');
          b.setAttribute('aria-label',(delta<0?ktUIText('Nach oben'):ktUIText('Nach unten'))+' · '+name);
        }
      }
    }
    const side=add(layout,'aside');
    if(key==='recurring'){
      const candidates=box(side,ktUIText('Mögliche Abos'),ktUIText('Vorschläge beeinflussen die Prognose erst, wenn du eine Zahlung anlegst.'));
      const subs=desk().summary.subscriptions.filter(x=>x.status==='candidate');
      for(const s of subs)row(candidates,s.name,frequency[s.frequency]+' · '+label(s.account),money(s.last_charge,s.currency),()=>editor(key,-1,{name:s.name,merchant:s.name,frequency:s.frequency,account:s.account,kind:'subscription',amount:-s.last_charge}));
      for(const b of desk().invoices){
        if(!b.name)continue;
        row(candidates,b.name,ktUIText('Beleg')+(b.printed_renewal?' · '+date(b.printed_renewal):ktUIText(' · Termin prüfen')),safe(b.last_charge,b.currency),()=>editor(key,-1,{name:b.name,kind:'subscription',amount:-Math.abs(b.last_charge),frequency:'monthly',next:b.printed_renewal>=desk().today?b.printed_renewal:''}));
      }
      if(!subs.length&&!desk().invoices.length)small(candidates,ktUIText('Keine weiteren Vorschläge.'));
    } else if(key==='budgets'){
      const by=box(side,ktUIText('Diesen Monat ausgegeben'),unit);
      const cats=Object.entries(desk().summary.currencies[unit].months[currentMonth()].categories).sort((a,b)=>b[1]-a[1]);
      for(const [name,n] of cats)row(by,name,ktUIText('Als Budget verwenden'),money(n,unit),()=>editor(key,-1,{category:name,currency:unit}));
      if(!cats.length)small(by,ktUIText('Keine gebuchten Ausgaben in dieser Währung.'));
    }else if(key==='rules'){
      const rules=box(side,ktUIText('Automatische Zuordnung'),ktUIText('Eine Regel ordnet eine Kategorie zu. Sie bestätigt weder eine offene Buchung noch eine Belegzahlung.'));
      btn(rules,ktUIText('Buchungen überprüfen'),()=>route('journal'),'','transfer');
    }else hint(side,ktUIText('Das Monatsziel verteilt den noch fehlenden Betrag auf die Monate bis zum Zieldatum einschließlich des aktuellen Monats.'));
  }
  function editor(key,index=-1,preset={}){
    const exists=index>=0,x=exists?inPlan(key,index):preset,back=()=>group(key);
    const p=start('planning',singular[key]+(exists?ktUIText(' bearbeiten'):ktUIText(' anlegen')),back);
    const card=box(p,groups[key]);
    if(key==='recurring'&&x.matched_id){
      const match=desk().rows.find(t=>t.id===x.matched_id);
      row(card,x.name,date(x.matched_date),signed(x.amount,iso(x.account)));
      if(match)txRow(card,match);
      hint(card,ktUIText('Vor Änderungen erst die Verknüpfung mit dem gebuchten Umsatz lösen.'));
      btn(card,ktUIText('Terminzuordnung lösen'),()=>commit({op:'unmatch',index},()=>editor(key,index)),'','link');return;
    }
    let read;
    if(key==='budgets'){
      const cat=category(card,ktUIText('Kategorie'),x.category);
      const g=grid(card),currency=picker(g,ktUIText('Währung'),currencies(),x.currency||unit),limit=numeric(g,ktUIText('Monatslimit'),x.limit);
      const repeat=picker(g,ktUIText('Gültigkeit'),[['all',ktUIText('Jeden Monat')],['one',ktUIText('Einzelner Monat')]],x.month?'one':'all');
      const month=field(g,ktUIText('Monat'),x.month||currentMonth(),'month');
      month.placeholder='JJJJ-MM';
      const info=small(card,'');
      const prior=add(card,'div','of-prior');
      const carry=numeric(card,ktUIText('Übertrag (optional)'),x.carry_in);
      const sign=picker(card,ktUIText('Übertrag anwenden'),[['plus',ktUIText('Rest hinzufügen')],['minus',ktUIText('Überziehung abziehen')]],x.carry_in<0?'minus':'plus');
      if(x.carry_in<0)carry.value=String(carry.value).replace('-','');
      const confirmCarry=check(card,ktUIText('Ich habe den Übertrag des Vormonats geprüft.'));
      const draw=()=>{
        const all=repeat.value==='all';
        month.parentNode.hidden=all;
        const ym=month.value,closed=/^20\d\d-(0[1-9]|1[0-2])$/.test(ym)&&ym<=currentMonth();
        for(const f of [carry,sign])f.parentNode.hidden=all||!closed;
        confirmCarry.parentNode.hidden=all||!closed;confirmCarry.checked=false;
        info.hidden=all;
        info.textContent=[exists&&!x.month?ktUIText('Die Vorgabe für die anderen Monate bleibt erhalten.'):'',
          !closed?ktUIText('Ein Übertrag ist erst nach Ende des Vormonats möglich.'):''].filter(Boolean).join(' ');
        prior.replaceChildren();
        if(!all&&closed&&cat.value.trim()){
          const before=new Date(Date.parse(ym+'-01')-86400000).toISOString().slice(0,7);
          const iso=currency.value,key=fold(cat.value);
          const entries=desk().plan.budgets.filter(b=>b.currency===iso&&fold(b.category)===key);
          const b=entries.find(b=>b.month===before)||entries.find(b=>!b.month);
          const actual=desk().summary.currencies[iso]?.months?.[before];
          if(actual&&b){
            const spent=Object.entries(actual.categories).reduce((n,[c,v])=>n+(fold(c)===key?v:0),0);
            const max=b.limit+(b.carry_in||0),diff=max-spent;
            const count=desk().rows.filter(t=>['review','pending'].includes(t.status)&&t.date.slice(0,7)===before&&t.currency===iso).length;
            if(Number.isSafeInteger(diff)){
              row(prior,ktUIText('Vormonat · ')+before,money(spent,iso)+ktUIText(' von ')+money(max,iso)+ktUIText(' erfasst'),
                money(Math.abs(diff),iso)+(diff<0?ktUIText(' darüber'):ktUIText(' übrig')));
              small(prior,(count?count+ktUIText(' ungeklärte Buchung')+(count===1?'':'en')+' in '+iso+'. ':'')+
                ktUIText('Nur erfasste Werte. Prüfe den Monat vor dem Übertrag am Original.'));
            }
          }
        }
      };
      for(const f of [repeat,month,sign,currency,cat,limit])for(const evt of ['input','change'])f.addEventListener(evt,draw);
      carry.addEventListener('input',()=>{confirmCarry.checked=false});draw();
      small(card,ktUIText('Ein Übertrag gilt nur für den ausgewählten Monat. Vorgemerkte Zahlungen zählen nicht zum Verbrauch.'));
      read=()=>{
        const item={category:clean(cat),currency:currency.value,limit:amount(limit,'zero')};
        if(repeat.value==='one'){
          item.month=clean(month);
          if(!carry.parentNode.hidden&&carry.value.trim()){
            if(!confirmCarry.checked){confirmCarry.focus();return}
            item.carry_in=amount(carry,'zero')*(sign.value==='minus'?-1:1);item.carry_confirmed=true;
          }
        }
        return item;
      };
    }else if(key==='goals'){
      const name=field(card,ktUIText('Name des Sparziels'),x.name),currency=picker(card,ktUIText('Währung'),currencies(),x.currency||unit),g=grid(card);
      const target=numeric(g,ktUIText('Zielbetrag'),x.target),saved=numeric(g,ktUIText('Schon gespart'),x.saved??0);
      const asOf=field(g,ktUIText('Stand am'),x.as_of||desk().today,'date'),due=field(g,ktUIText('Zieldatum'),x.due,'date');asOf.max=desk().today;
      small(card,ktUIText('Der Fortschritt ist ein eigener Planwert. Er erhöht weder Vermögen noch Guthaben.'));
      read=()=>({name:clean(name),currency:currency.value,target:amount(target),saved:amount(saved,'zero'),as_of:clean(asOf),due:clean(due)});
    }else if(key==='rules'){
      const g=grid(card);
      const pattern=picker(g,ktUIText('Händlervergleich'),[['exact',ktUIText('Genau gleich')],['contains',ktUIText('Enthält')]],x.contains?'contains':'exact');
      const text=field(g,ktUIText('Händlertext'),x.contains||x.exact);text.maxLength=90;
      const cat=category(card,ktUIText('Zielkategorie'),x.category);
      const restrict=grid(card);
      const account=picker(restrict,ktUIText('Konto'),[['',ktUIText('Alle Konten')],...accountItems()],x.account);
      const kind=picker(restrict,ktUIText('Art'),[['',ktUIText('Alle Arten')],...Object.entries(txKind)],x.kind);
      const range=grid(card),lo=numeric(range,ktUIText('Betrag ab'),Math.abs(x.min_amount)),hi=numeric(range,ktUIText('Betrag bis'),Math.abs(x.max_amount));
      const sl=picker(range,ktUIText('Vorzeichen ab'),[['+',ktUIText('Plus')],['-',ktUIText('Minus')]],x.min_amount<0?'-':'+');
      const sh=picker(range,ktUIText('Vorzeichen bis'),[['+',ktUIText('Plus')],['-',ktUIText('Minus')]],x.max_amount<0?'-':'+');
      const help=small(card,ktUIText('Grenzen gelten als vorzeichenbehaftete Beträge in Kontowährung. Bei Ausgaben ist z. B. −50 kleiner als −10.'));
      const draw=()=>{range.hidden=help.hidden=!account.value};
      account.addEventListener('change',draw);draw();
      read=()=>{
        const item={[pattern.value]:clean(text),category:clean(cat)};
        if(account.value){
          item.account=account.value;
          if(lo.value.trim())item.min_amount=amount(lo,'zero')*(sl.value==='-'?-1:1);
          if(hi.value.trim())item.max_amount=amount(hi,'zero')*(sh.value==='-'?-1:1);
        }
        if(kind.value)item.kind=kind.value;
        return item;
      };
    }else{
      const name=field(card,'Name',x.name);
      const g=grid(card),kind=picker(g,ktUIText('Zahlungsart'),Object.entries(types),x.kind||'expense');
      const account=picker(g,ktUIText('Zahlungskonto'),[]),value=numeric(g,ktUIText('Betrag'),Math.abs(x.amount)),freq=picker(g,ktUIText('Intervall'),Object.entries(frequency),x.frequency||'monthly');
      const next=field(g,ktUIText('Erster Termin'),x.next,'date'),end=field(g,ktUIText('Ende (optional)'),x.end,'date');
      const debt=picker(card,ktUIText('Kredit oder Karte'),[]);
      const merchant=field(card,ktUIText('Exakter Händler für den Abgleich (optional)'),x.merchant);
      merchant.maxLength=90;
      const draw=()=>{
        const keep=account.value||x.account;
        const opts=accountItems(accounts().filter(a=>['cash','wallet'].includes(a.kind)||kind.value==='subscription'&&a.kind==='card'));
        account.replaceChildren(...opts.map(([key,name])=>new Option(name,key)));
        if(opts.some(([k])=>k===keep))account.value=keep;
        else if(opts.some(([k])=>iso(k)===(x.debt?iso(x.debt):unit)))account.value=opts.find(([k])=>iso(k)===(x.debt?iso(x.debt):unit))[0];
        const saved=debt.value||x.debt;
        debt.parentNode.hidden=kind.value!=='repayment';
        debt.replaceChildren(new Option(ktUIText('Ohne Zuordnung'),''));
        for(const [k,label] of accountItems(accounts().filter(a=>['card','loan'].includes(a.kind)&&a.currency===iso(account.value))))debt.add(new Option(label,k));
        if(saved)debt.value=saved;
        end.parentNode.hidden=freq.value==='once';
      };
      for(const f of [kind,account,freq])f.addEventListener('change',draw);draw();
      small(card,ktUIText('Trage den Betrag positiv ein. Die Zahlungsart bestimmt das Vorzeichen. Bei einem Start am 31. wird der letzte verfügbare Tag des Monats verwendet.'));
      read=()=>({name:clean(name),kind:kind.value,account:clean(account),frequency:freq.value,amount:amount(value)*(kind.value==='income'?1:-1),
        next:clean(next),...(freq.value!=='once'&&end.value?{end:end.value}:{}),
        ...(kind.value==='repayment'&&debt.value?{debt:debt.value}:{}),...(merchant.value.trim()?{merchant:merchant.value.trim()}:{})});
    }
    dirty(card);
    const command=()=>{const item=read();return item&&{op:'put',group:key,index,item}};
    if(key==='rules'){
      const results=add(card,'div','of-preview');
      const reset=()=>results.replaceChildren();card.addEventListener('input',reset);card.addEventListener('change',reset);
      const test=btn(card,ktUIText('Vorschau prüfen'),async()=>{
        const cmd=command(),v=await preview(cmd);
        if(JSON.stringify(command())!==JSON.stringify(cmd))return;
        reset();add(results,'h3','',v.count+(v.count===1?ktUIText(' geänderte Kategorie'):ktUIText(' geänderte Kategorien')));
        const lookup=new Map(desk().rows.map(t=>[t.id,t]));
        for(const change of v.changes.slice(0,12)){
          const t=lookup.get(change.id);if(t)row(results,artistName(t),t.category+' → '+change.category,date(t.date));
        }
        if(!v.count)small(results,ktUIText('Aktuell ändert sich keine Kategorie. Die Regel gilt auch für künftige Buchungen.'));
        if(v.count>12)small(results,ktUIText('Die ersten 12 Änderungen werden angezeigt.'));
        btn(results,ktUIText('Regel speichern'),()=>commit(cmd,back),'primary','check');
        results.scrollIntoView({block:'nearest'});
      },'','eye');
      test.after(results);
    }else{
      const missing=add(card,'small','of-warn',ktUIText('Bitte den Übertrag zuerst bestätigen.'));missing.hidden=true;
      btn(card,singular[key]+ktUIText(' speichern'),()=>{
        const cmd=command();missing.hidden=!!cmd;if(cmd)return commit(cmd,back);
      },'primary','check');
    }
    if(exists)btn(card,singular[key]+ktUIText(' entfernen'),async()=>{
      if(confirm(singular[key]+ktUIText(' aus der Planung entfernen? Gebuchte Umsätze bleiben unverändert.')))await commit({op:'remove',group:key,index},back);
    },'link danger');
    if(exists&&key==='recurring')matching(p,x,index);
  }
  const artistName=t=>t.merchant==='Unknown'?ktUIText('Ohne Händlerangabe'):t.merchant;
  function matching(p,x,index){
    const dates=desk().summary.currencies[iso(x.account)].upcoming.filter(e=>e.account===x.account&&e.name===x.name&&e.status!=='matched');
    const kind=['expense','subscription'].includes(x.kind)?'purchase':x.kind;
    const matches=dates.flatMap(e=>desk().rows.filter(t=>t.stable&&t.account===x.account&&t.amount===x.amount&&t.status==='booked'&&
      t.kind===kind&&(!t.bank_status||t.bank_status==='BOOK')&&!t.conflict&&Math.abs(Date.parse(e.date)-Date.parse(t.date))<=172800000&&
      (!x.merchant||fold(x.merchant)===fold(t.merchant))&&!desk().plan.recurring.some(s=>s.matched_id===t.id)).map(t=>({e,t})));
    const card=box(p,ktUIText('Mit Buchung abgleichen'),ktUIText('Nur ein passender Umsatz mit fester Referenz innerhalb von zwei Tagen kommt infrage.'));
    if(!matches.length)small(card,ktUIText('Aktuell kein passender Umsatz.'));
    const distinct=matches.filter(({e,t})=>!matches.some(({e:x,t:y})=>x.date===e.date&&t.id!==y.id&&
      y.date===t.date&&y.currency===t.currency&&fold(y.merchant)===fold(t.merchant)));
    if(distinct.length!==matches.length){
      hint(card,ktUIText('Mehrere Buchungen sehen gleich aus. Prüfe die Originale und mögliche Dubletten, bevor du diesen Termin verknüpfst.'),true);
      btn(card,ktUIText('Buchungen prüfen'),leave(()=>route('journal')),'link');
    }
    for(const {e,t} of distinct)txRow(card,t,leave(()=>{
      if(confirm(ktUIText('Als Zahlung für den ')+date(e.date)+ktUIText(' bestätigen und diesen Termin aus der Prognose nehmen?')))return commit({op:'match',index,id:t.id,date:e.date},()=>group('recurring'));
    }),ktUIText('Termin am ')+date(e.date));
  }
  return {list,group,editor};
};
