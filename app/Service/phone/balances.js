'use strict';
var ktUIText=globalThis.KonturText || String;

(() => {
  const zone = 'Europe/Berlin';
  const parts = new Intl.DateTimeFormat('en-GB', {
    timeZone:zone, year:'numeric', month:'2-digit', day:'2-digit',
    hour:'2-digit', minute:'2-digit', hourCycle:'h23'
  });
  function berlin(t) {
    const x = Object.fromEntries(parts.formatToParts(t).map(p => [p.type, p.value]));
    return x.year+'-'+x.month+'-'+x.day+'T'+x.hour+':'+x.minute;
  }
  const day = () => berlin(Date.now()).slice(0,10);
  const daysAgo = n => new Date(Date.parse(day()+'T00:00Z')-n*86400000).toISOString().slice(0,10);
  const date = value => /^\d{4}-\d{2}-\d{2}$/.test(value) ? value.split('-').reverse().join('.') : ktUIText('ohne Stichtag');
  function stamp(value) {
    if (!value || !Number.isFinite(Date.parse(value))) return ktUIText('Zeit offen');
    const t=berlin(Date.parse(value));
    return date(t.slice(0,10))+ktUIText(' um ')+t.slice(11)+ktUIText(' Uhr');
  }
  function instants(local) {
    // During autumn's repeated hour either offset may be valid. Never guess.
    return ['+01:00','+02:00'].map(s => local+':00'+s).filter(s =>
      Number.isFinite(Date.parse(s)) && berlin(Date.parse(s))===local);
  }
  window.pfObservedTime=Object.freeze({berlin,instants});
  function minor(text) {
    const hit=/^(\d{1,13})(?:[,.](\d{1,2}))?$/.exec(text.trim());
    if (!hit) return null;
    const n=Number(hit[1])*100+Number((hit[2]||'').padEnd(2,'0'));
    return Number.isSafeInteger(n) && n<1e15 ? n : null;
  }
  const money=(n,c)=>new Intl.NumberFormat((globalThis.KonturLocale||'de-DE'),{
    style:'currency',currency:c,minimumFractionDigits:2,maximumFractionDigits:2
  }).format(n/100);
  const reasons = {
    available_only:ktUIText('Ein verfügbarer Betrag wird separat angezeigt. Daraus lässt sich kein Buchsaldo ableiten.'),
    awaiting_closed_day:ktUIText('Der nächste vollständige Buchungstag steht noch aus.'),
    unverified_history:ktUIText('Die Bankhistorie ist noch nicht vollständig geprüft.'),
    incomplete_history:ktUIText('In den Buchungen fehlt ein Zeitraum. Bitte mit dem Auszug abgleichen.'),
    missing_id:ktUIText('Mindestens eine Buchung hat keine eindeutige Kennung.'),
    conflicting_id:ktUIText('Widersprüchliche Buchungen. Bitte mit dem Auszug abgleichen.'),
    direction:ktUIText('Bei mindestens einer Buchung ist die Richtung unklar.'),
    currency:ktUIText('Die Währung einzelner Beträge ist unklar.'),
    late_posting:ktUIText('Die Bank hat frühere Buchungen geändert. Bitte erneut abgleichen.'),
    stale:ktUIText('Der letzte Abruf ist veraltet.'),
    expired:ktUIText('Die Bankfreigabe ist abgelaufen.'),
    reconcile:ktUIText('Bitte einen neueren Auszug mit dem gespeicherten Stand abgleichen.'),
    balance_mismatch:ktUIText('Der Buchsaldo der Bank weicht ab. Bitte den Auszug prüfen.'),
    recheck:ktUIText('Bitte den Kontostand erneut abgleichen.')
  };
  function add(parent,tag,text,cls) {
    const node=document.createElement(tag);
    if (text!==undefined) node.textContent=text;
    if (cls) node.className=cls;
    parent.append(node);
    return node;
  }
  function field(parent,caption,type,values) {
    const label=add(parent,'label',caption);
    const input=add(label,type==='select'?'select':'input');
    if (type!=='select') input.type=type;
    input.autocomplete='off';
    input.required=true;
    if (values) for(const [code,name] of values) input.add(new Option(name,code));
    return input;
  }
  function action(parent,text,cls) {
    const button=add(parent,'button',text,cls);
    button.type='button';
    return button;
  }
  function validBook(a) {
    const age=Date.parse(day())-Date.parse(a.as_of);
    const elapsed=Date.now()-Date.parse(a.last);
    return a.balance_fresh!==false && Number.isSafeInteger(a.balance) && age>=0 && age<=172800000 && !a.issue &&
      elapsed>=-60000 && elapsed<=86400000 && Date.parse(a.expires)>Date.now();
  }
  function derived(base,c) {
    return base?.currency===c && base.kind==='booked' && !base.reason &&
      Number.isSafeInteger(base.derived) && base.through===daysAgo(1) && base.review_by>day();
  }
  function label(a) {
    return a.alias+' · '+a.currency;
  }

  window.pfBalanceForm=function(parent,{accounts,save,remove,onError,initial,proposal}) {
    const panel=add(parent,'section',undefined,'pf-base');
    const intro=add(panel,'div',undefined,'hero');
    add(intro,'div',ktUIText('Ausgangssalden'),'kicker');
    add(intro,'h1',ktUIText('Kontostand bestätigen')).tabIndex=-1;
    const guide=add(intro,'p',ktUIText('Wähle ein Konto und übernimm den Betrag aus deiner Bank-App oder deinem Auszug. Jede Währung wird einzeln geführt.'));
    const card=add(panel,'div',undefined,'box');
    const picker=field(card,ktUIText('Konto und Währung'),'select',[['',ktUIText('Konto auswählen')]]);
    const providers=new Map();
    for(const [i,a] of accounts.entries()) {
      if(!a || !/^[A-Z]{3}$/.test(a.currency) || a.currency==='XXX' || !a.alias)continue;
      const name=a.name||ktUIText('Konten');
      if(!providers.has(name)) {
        const group=add(picker,'optgroup');
        group.label=name;
        providers.set(name,group);
      }
      const state=validBook(a)?ktUIText('Buchsaldo'):derived(a.baseline,a.currency)?ktUIText('Abgeleitet'):
        a.baseline?.kind==='available'?ktUIText('Verfügbar'):a.baseline?ktUIText('Prüfen'):ktUIText('Offen');
      providers.get(name).append(new Option(label(a)+' · '+state,String(i)));
    }
    const help=add(card,'p',ktUIText('Nur ein belegter Buchsaldo zum Tagesende kann als Ausgangspunkt dienen. Verfügbare Beträge können Kredit enthalten.'));
    const main=add(card,'div');
    const notice=add(card,'p','','pf-base-note');
    notice.setAttribute('role','status');
    notice.tabIndex=-1;
    notice.hidden=true;
    function show(text,problem=false) {
      notice.hidden=!text;
      notice.className='pf-base-note'+(problem?' warn':'');
      notice.textContent=text;
      if(text) notice.focus();
    }
    function draw() {
      show('');
      guide.hidden=false;
      main.replaceChildren();
      help.hidden=picker.value!=='';
      if(!picker.value)return;
      const a=accounts[Number(picker.value)], c=a.currency, base=a.baseline;
      const summary=add(main,'div',undefined,'pf-base-summary');
      const identity=add(summary,'div',undefined,'pf-base-bank');
      // Never resolve a logo from the user's editable account nickname.
      if(a.provider)window.pfBankBadge?.(identity,{provider:a.provider},a.alias,a.account_type);
      const title=add(identity,'div');
      add(title,'h3',a.name||a.alias);
      add(title,'small',label(a));
      const draft=proposal?.alias===a.alias&&proposal?.currency===c&&c==='EUR'&&a.provider==='trade republic'&&
        a.account_type==='CACC'&&a.active===true&&!base&&a.balance===null&&Number.isSafeInteger(proposal.amount)&&
        proposal.as_of>=daysAgo(29)&&proposal.as_of<=daysAgo(1)?proposal:null;
      proposal=null;
      if(Number.isSafeInteger(a.balance) && a.as_of) {
        add(summary,'small',(validBook(a)?ktUIText('Buchsaldo der Bank'):ktUIText('Früherer Bankwert · prüfen'))+' · '+date(a.as_of));
        add(summary,'strong',money(a.balance,c));
      } else add(summary,'small',ktUIText('Kein bestätigter Buchsaldo der Bank.'));
      for(const o of (a.observations||[])) {
        if(!Number.isSafeInteger(o.amount)||!['ITAV','CLAV','ITBD','CLBD'].includes(o.type))continue;
        const old=Date.parse(day())-Date.parse(o.reference_date)>172800000;
        const title=['ITAV','CLAV'].includes(o.type)?ktUIText('Verfügbar, ggf. mit Kredit'):ktUIText('Buchsaldo zur Prüfung');
        add(summary,'small',(old?ktUIText('Historisch · '):'')+title+' · '+date(o.reference_date));
        add(summary,'strong',money(o.amount,c));
      }
      if(a.last)add(summary,'small',ktUIText('Letzter Abruf am ')+stamp(a.last));
      if(a.issue)add(summary,'small',a.issue);
      if(base && base.currency===c) {
        const booked=base.kind==='booked';
        const origin=base.source==='api'?ktUIText('Bank-API'):base.source==='statement'?ktUIText('Auszug'):ktUIText('Bank-App');
        add(summary,'small',(booked?ktUIText('Ausgangssaldo'):ktUIText('Bestätigt verfügbar'))+' · '+
          origin+' · '+(booked?date(base.as_of):stamp(base.observed_at)+' (Berlin)'));
        if(Number.isSafeInteger(base.amount))add(summary,'strong',money(base.amount,c));
        if(derived(base,c)) {
          add(summary,'small',ktUIText('Aus Buchungen abgeleitet · bis ')+date(base.through));
          add(summary,'strong',money(base.derived,c));
        }
        if(base.reason)add(summary,'p',reasons[base.reason]||ktUIText('Bitte erneut mit der Bank abgleichen.'));
        if(base.review_by)add(summary,'small',(base.review_by<=day()?ktUIText('Abgleich fällig seit '):ktUIText('Erneut prüfen bis '))+date(base.review_by));
      }
      const form=add(main,'form');
      form.autocomplete='off';
      form.noValidate=true;
      const kind=field(form,ktUIText('Welche Angabe siehst du?'),'select',[
        ['',ktUIText('Art auswählen')],['booked',ktUIText('Buchsaldo zum Tagesende')],['available',ktUIText('Verfügbarer Betrag')]
      ]);
      const tip=add(form,'small',ktUIText('Wenn die Bank nur „verfügbar“ anzeigt, wähle den verfügbaren Betrag.'));
      const source=field(form,ktUIText('Quelle'),'select',[['',ktUIText('Quelle auswählen')],['statement',ktUIText('Kontoauszug')],['bank_app',ktUIText('Bank-App')]]);
      const amounts=add(form,'div',undefined,'pf-base-line');
      const sign=field(amounts,ktUIText('Vorzeichen'),'select',[['+',ktUIText('+ Plus')],['-',ktUIText('− Minus')]]);
      const amount=field(amounts,ktUIText('Betrag in ')+c,'text');
      amount.inputMode='decimal';
      amount.spellcheck=false;
      amount.placeholder='0,00';
      add(form,'small',ktUIText('Ohne Tausendertrennzeichen. Schulden mit Minus eingeben. Keinen Kreditrahmen eintragen.'));
      const dates=add(form,'div',undefined,'pf-base-line dates');
      const asOf=field(dates,ktUIText('Stichtag'),'date');
      const time=field(dates,ktUIText('Uhrzeit'),'time');
      const offset=field(form,ktUIText('Zeitumstellung · Berliner Zeit'),'select',[['',ktUIText('Zeit wählen')],['+02:00',ktUIText('Sommerzeit · UTC+2')],['+01:00',ktUIText('Winterzeit · UTC+1')]]);
      const when=add(form,'small','');
      function setTiming() {
        const exact=kind.value==='available';
        time.parentNode.hidden=!exact;
        time.required=exact;
        asOf.min=exact?'2000-01-01':daysAgo(29);
        asOf.max=exact?day():daysAgo(1);
        offset.parentNode.hidden=!exact || instants(asOf.value+'T'+time.value).length!==2;
        offset.required=!offset.parentNode.hidden;
        when.textContent=exact?ktUIText('Datum und Uhrzeit der Ablesung in Berliner Zeit.'):
          ktUIText('Tagesende in Berlin vom ')+date(asOf.min)+ktUIText(' bis ')+date(asOf.max)+ktUIText('. Nach 30 Tagen ist ein neuer Abgleich fällig.');
        tip.textContent=!kind.value?ktUIText('Wenn die Bank nur „verfügbar“ anzeigt, wähle den verfügbaren Betrag.'):exact?
          reasons.available_only+(base?.kind==='booked'?ktUIText(' Achtung, der bisherige Ausgangssaldo wird dadurch ersetzt und die Fortschreibung endet.'):''):
          ktUIText('Nur vollständig gebuchte Beträge zum Tagesende. Vormerkungen bleiben außen vor.');
      }
      let draftMessage=null;
      if(draft){
        kind.value='booked';source.value='statement';
        sign.value=draft.amount<0?'-':'+';
        amount.value=(Math.abs(draft.amount)/100).toFixed(2).replace('.',',');
        asOf.value=draft.as_of;
        guide.hidden=true;
        draftMessage=add(summary,'div',undefined,'pf-base-draft');
        add(draftMessage,'small',ktUIText('Endsaldo laut PDF · ')+date(draft.as_of));
        add(draftMessage,'strong',money(draft.amount,c));
        add(draftMessage,'p',ktUIText('Entwurf für das Cashkonto. Vergleiche Konto und Endsaldo mit dem Original. Offene Buchungen bleiben offen.'));
      }
      setTiming();
      const consent=add(form,'label',undefined,'consent');
      const checked=add(consent,'input');
      checked.type='checkbox';
      checked.autocomplete='off';
      consent.append(base?ktUIText('Ich habe Betrag, Währung und Stichtag geprüft und möchte den gespeicherten Stand ersetzen.'):
        ktUIText('Ich habe Konto, Betrag, Währung und Stichtag mit dem Original abgeglichen.'));
      const send=add(form,'button',base?ktUIText('Abgleich speichern'):ktUIText('Kontostand speichern'),'primary');
      send.type='submit';
      for (const input of [kind,source,amount,sign,asOf,time,offset]) {
        const changed=()=>{
          if(draftMessage){draftMessage.replaceChildren();draftMessage.hidden=true}
          checked.checked=false;
          show('');
          if(input!==offset)offset.value='';
          setTiming();
        };
        input.addEventListener('input',changed);
        input.addEventListener('change',changed);
      }
      let busy=false;
      async function commit(operation,payload,message) {
        if(busy || !main.isConnected || document.hidden)return;
        busy=true;
        picker.disabled=true;
        const controls=[...form.elements];
        controls.forEach(x=>x.disabled=true);
        try {
          const result=await operation(payload);
          if(result===false||result?.ok===false)throw Error();
          if(!panel.isConnected)return;
          main.replaceChildren();
          picker.value='';
          help.hidden=false;
          show(message);
        } catch(error) {
          if(!panel.isConnected)return;
          show(ktUIText('Die Änderung ist nicht bestätigt. Bitte den aktuellen Stand neu laden.'),true);
          if(onError)onError(error);
        } finally {
          busy=false;
          picker.disabled=false;
          controls.forEach(x=>x.disabled=false);
        }
      }
      form.addEventListener('submit',event=>{
        event.preventDefault();
        if(busy)return;
        const n=minor(amount.value);
        if(!kind.value||!source.value)return show(ktUIText('Bitte Art und Quelle auswählen.'),true);
        if(n===null)return show(ktUIText('Bitte den Betrag mit höchstens zwei Nachkommastellen eingeben.'),true);
        setTiming();
        if(!asOf.value || asOf.value<asOf.min || asOf.value>asOf.max)return show(ktUIText('Bitte einen passenden Stichtag wählen.'),true);
        const payload={alias:a.alias,currency:c,kind:kind.value,source:source.value,
          amount:n && sign.value==='-'?-n:n,as_of:asOf.value,confirmed:true};
        if(kind.value==='available') {
          const options=instants(asOf.value+'T'+time.value);
          const wanted=options.length===1?options[0]:options.find(x=>offset.value&&x.endsWith(offset.value));
          if(!wanted || Date.parse(wanted)>Date.now())return show(ktUIText('Bitte eine gültige Berliner Uhrzeit für die Ablesung wählen.'),true);
          payload.observed_at=wanted;
        }
        if(!checked.checked)return show(ktUIText('Bitte den Abgleich mit der Bank bestätigen.'),true);
        commit(save,payload,ktUIText('Kontostand gespeichert. Die Übersicht zeigt den neuen Stand nach dem Aktualisieren.'));
      });
      if(base && remove) {
        const clear=action(form,ktUIText('Gespeicherten Stand entfernen'),'link danger');
        clear.addEventListener('click',()=>{
          if(confirm(ktUIText('Gespeicherten Stand für ')+label(a)+ktUIText(' entfernen? Bankverbindung und Umsätze bleiben erhalten.'))) {
            commit(remove,{alias:a.alias,currency:c,confirmed:true},ktUIText('Gespeicherter Stand entfernt.'));
          }
        });
      }
    }
    picker.addEventListener('change',draw);
    const preselected=initial?accounts.findIndex(a=>a?.alias===initial):-1;
    if(preselected>=0){picker.value=String(preselected);draw()}
    if(picker.options.length===1){picker.disabled=true;help.textContent=ktUIText('Keine geeigneten Konten verfügbar.');}
    return panel;
  };
})();
