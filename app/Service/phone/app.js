'use strict';
var ktUIText=globalThis.KonturText || String;

(() => {
  const API = 'https://__PROJECT_REF__.supabase.co/functions/v1/finance';
  const VAULT = 'https://supabase.com/dashboard/project/__PROJECT_REF__/integrations/vault/secrets';
  const PANEL = 'https://enablebanking.com/cp/applications';
  const SESSION = 'pf-owner-session';
  const $ = id => document.getElementById(id);
  const workspace = $('workspace');
  const login = $('login');
  const logout = $('logout');
  const kinds = {cash: ktUIText('Girokonto'), wallet: 'Wallet', card: ktUIText('Kreditkarte'), loan: ktUIText('Kredit'), investment: ktUIText('Anlage')};
  const brands = {dkb:'DKB',paypal:'PayPal',revolut:'Revolut',advanzia:'Advanzia',tr:'Trade Republic',easybank:'easybank',kfw:'KfW',hanseatic:'Hanseatic awa7'};
  const currencies = new Set(('EUR USD GBP CHF AUD CAD NZD SEK NOK DKK PLN CZK HUF RON BGN TRY ' +
    'INR HKD SGD BRL CNY MXN ZAR THB AED ILS SAR MYR PHP TWD').split(' '));
  const reserved = new Set(['prototype', ...Object.getOwnPropertyNames(Object.prototype).map(k => k.toLowerCase())]);
  const vaultPath = ktUIText('Alternativer Weg über Supabase → dein Projekt → Integrations → Vault');
  let state, expiryTimer, activeRequest, currentView = 'home', selectedAlias = '';
  let navigating = false, busy = false;
  const result = new URLSearchParams(location.search).get('result');
  let shortcut=location.hash.slice(1);
  history.replaceState(null, '', location.pathname);

  function el(tag, cls, text) {
    const node = document.createElement(tag);
    if (cls) node.className = cls;
    if (text != null) node.textContent = String(text);
    return node;
  }
  function add(parent, tag, cls, text) {
    const node = el(tag, cls, text);
    parent.append(node);
    return node;
  }
  function link(parent, text, href) {
    const a = add(parent, 'a', 'external', text);
    a.href = href;
    a.rel = 'noopener noreferrer';
    a.target = '_blank';
    return a;
  }
  function button(parent, text, cls, action) {
    const b = add(parent, 'button', cls, text);
    b.type = 'button';
    b.addEventListener('click', () => run(action, b));
    return b;
  }
  function input(parent, text, type, id) {
    const label = add(parent, 'label', '', text);
    label.htmlFor = id;
    const field = add(parent, 'input');
    field.type = type;
    field.id = id;
    field.autocomplete = 'off';
    field.spellcheck = false;
    field.setAttribute('autocorrect', 'off');
    field.setAttribute('autocapitalize', 'none');
    return field;
  }
  function note(message = '', kind = '') {
    const node = $('notice');
    node.textContent = message;
    node.className = kind;
    node.hidden = !message;
    if (message) {
      node.focus({preventScroll: true});
      window.scrollTo(0, 0);
    }
  }
  function displayTime(value, time = false) {
    const date = new Date(value);
    if (!value || isNaN(date.getTime())) return ktUIText('unbekannt');
    return new Intl.DateTimeFormat((globalThis.KonturLocale||'de-DE'), {timeZone:'Europe/Berlin', day:'2-digit', month:'2-digit',
      year:'numeric', ...(time ? {hour:'2-digit', minute:'2-digit'} : {})}).format(date);
  }
  function nextRead(schedule) {
    if(!schedule||schedule.state==='expired')return '';
    if(schedule.state==='paused')return ktUIText('Automatischer Abruf pausiert.');
    const next=ms(schedule.next_run);
    if(!Number.isFinite(next))return ktUIText('Vor dem nächsten geplanten Abruf endet die Freigabe.');
    if(next<=Date.now())return ktUIText('Geplante Zeit erreicht. Bitte den Status aktualisieren.');
    const eligible=ms(schedule.eligible_at);
    const label=eligible>Date.now()?(schedule.state==='daily'?ktUIText('24-Stunden-Limit'):ktUIText('Wartezeit'))+
      ktUIText(' bis ca. ')+displayTime(schedule.eligible_at,true)+' · ':'';
    return label+ktUIText('Nächster Versuch geplant für ')+displayTime(schedule.next_run,true)+ktUIText(' Uhr.');
  }
  function cloudRead(enabled,last,issue,matches) {
    if(!enabled)return ktUIText('Aus');
    const stamp=last?ktUIText(' · Letzter bestätigter Abruf am ')+displayTime(last,true):ktUIText(' · Noch kein bestätigter Abruf');
    const count=last&&!issue&&Number.isSafeInteger(matches)&&matches>=0?
      ' · '+matches+ktUIText(' Treffer'):'';
    return (issue?ktUIText('Abruf prüfen'):ktUIText('Aktiviert'))+stamp+count;
  }
  function ms(value) {
    return typeof value === 'number' ? value * (value < 1e12 ? 1000 : 1) : Date.parse(value);
  }
  function label(alias) {
    const key = alias.toLowerCase().split(/[_-]/)[0];
    if(/^trade[-_]?republic$/i.test(alias))return 'Trade Republic';
    return Object.hasOwn(brands, key) ? brands[key] : alias;
  }
  // Keep amounts and short-lived view grants out of the persistent home state.
  // Names never replace the aliases sent in queries or consent requests.
  function updateStatus(data) {
    const {prefs,...status}=data;
    delete status.viewGrant;
    guard(Array.isArray(status.aliases) && Array.isArray(status.accounts) && Array.isArray(status.pending));
    const entries=prefs?.accounts ?? status.appearance;
    status.appearance=Array.isArray(entries)?entries.map(({alias,name,icon,color})=>({alias,name,icon,color})):[];
    const order=new Map(status.appearance.map((entry,i)=>[entry.alias,i]));
    const sort=(a,b)=>(order.get(a.alias)??order.size)-(order.get(b.alias)??order.size);
    status.aliases=[...status.aliases].sort(sort);
    status.accounts=[...status.accounts].sort(sort);
    state=status;
    rememberVersion(status.syncVersion);
  }
  function appearance(alias) {
    return state?.appearance?.find(a=>a.alias===alias);
  }
  function accountLabel(alias) {
    const name=appearance(alias)?.name;
    if (!name) {
      if(/^revolut(?:[-_](?:[0-9]{1,3}|[A-Za-z]{3}))?$/i.test(alias)){
        const tail=alias.split(/[-_]/)[1];
        if(!tail||/^\d+$/.test(tail)||currencies.has(tail.toUpperCase()))return tail?'Revolut '+tail.toUpperCase():'Revolut';
      }
      return alias==='hanseatic_awa7'||/^trade[-_]?republic$/i.test(alias)||
        ['advanzia','easybank','kfw','paypal','dkb','tr'].includes(alias)?label(alias):alias;
    }
    return state.aliases.some(a=>a.alias!==alias && (appearance(a.alias)?.name||a.alias)===name)
      ? name+' · '+alias : name;
  }
  function leaveEditor() {
    if(currentView==='desk' && workspace.querySelector('[data-pf-dirty]'))return confirm(ktUIText('Ungespeicherte Änderungen verwerfen?'));
    return currentView!=='manage' || !workspace.querySelector('.pm-editor,.pm-actions:not([hidden])') ||
      confirm(ktUIText('Ungespeicherte Änderungen verwerfen?'));
  }
  // Probe only a revision, never a ledger or an approval. The separate request
  // cannot cancel a foreground save, extend the session or reset the privacy timer.
  let currentVersion,deskArea='journal',lastWatch=0,probeController=null;
  let lastActivity=Date.now();
  const stamp=v=>v&&Number.isSafeInteger(v.seq)&&Number.isSafeInteger(v.base)&&/^\d{4}-\d\d-\d\d$/.test(v.day)
    ?v.seq+'/'+v.base+'/'+v.day:'';
  function clearChange(){
    const box=$('shared-change');
    if(box){box.hidden=true;box.replaceChildren()}
  }
  function forgetVersion(){
    probeController?.abort();
    currentVersion='';lastWatch=0;
    clearChange();
  }
  function rememberVersion(v){
    currentVersion=stamp(v);
    clearChange();
  }
  function offerRefresh(){
    const box=$('shared-change');
    if(!box||!box.hidden)return;
    box.hidden=false;
    add(box,'span','',ktUIText('Neuer Stand verfügbar'));
    button(box,ktUIText('Aktualisieren'),'secondary',async()=>{
      if(!checkExpiry()||!state||!leaveEditor())return;
      if((currentView==='finances'||currentView==='home')&&workspace.querySelector('input:not([type=hidden]),textarea,select')&&
        !confirm(ktUIText('Aktualisieren und offene Eingaben verwerfen?')))return;
      if(currentView==='desk')return openDesk(deskArea);
      if(currentView==='manage')return openManage();
      if(currentView==='finances')return openFinances();
      if(currentView==='home')return reload();
    });
  }
  async function watchRevision(){
    const now=Date.now();
    if(busy||navigating||activeRequest||probeController||!state||document.hidden||!currentVersion||
       now-lastWatch<2500||now-lastActivity>600000||(!privateView()&&currentView!=='home'))return;
    if(!checkExpiry())return;
    const token=getSession()?.token;
    if(!token)return;
    const controller=new AbortController(),epoch=generation,version=currentVersion;
    const relevant=()=>epoch===generation&&currentVersion===version&&!busy&&!navigating&&
      !document.hidden&&getSession()?.token===token&&!!state&&!controller.signal.aborted;
    lastWatch=now;
    probeController=controller;
    const timer=setTimeout(()=>controller.abort(),10000);
    try{
      const res=await fetch(API,{method:'POST',headers:{'x-region':'eu-central-1','Content-Type':'application/json',
        Accept:'application/json',Authorization:'Bearer '+token},body:JSON.stringify({action:'status',purpose:'revision'}),
        credentials:'omit',cache:'no-store',mode:'cors',redirect:'error',referrerPolicy:'no-referrer',signal:controller.signal});
      if(!relevant())return;
      if(res.status===401||res.status===403){lock();return}
      if(!res.ok)return;
      const next=stamp(await res.json());
      if(!relevant()||!next||next===version)return;
      const idleHome=()=>currentView==='home'&&!state.pending.length&&!state.waiting&&!chooser&&
        !workspace.querySelector('details[open],input:focus,textarea:focus,select:focus,form,[data-pf-dirty]');
      // A page with an editor, file picker or an ongoing consent stays intact.
      if(idleHome()&&!workspace.querySelector('button:focus,input,textarea,select')){
        const snapshot=await fetch(API,{method:'POST',headers:{'x-region':'eu-central-1','Content-Type':'application/json',
          Accept:'application/json',Authorization:'Bearer '+token},body:JSON.stringify({action:'status'}),
          credentials:'omit',cache:'no-store',mode:'cors',redirect:'error',referrerPolicy:'no-referrer',signal:controller.signal});
        if(!relevant())return;
        if(snapshot.status===401||snapshot.status===403){lock();return}
        if(snapshot.ok){
          const value=await snapshot.json();
          if(!relevant())return;
          if(idleHome()&&!workspace.querySelector('button:focus,input,textarea,select')&&stamp(value.syncVersion)){
            const y=window.scrollY;
            updateStatus(value);show('home');window.scrollTo(0,y);return;
          }
        }
      }
      offerRefresh();
    }catch{/* Offline. Keep the editor and let the next visible check retry. */}
    finally{clearTimeout(timer);if(probeController===controller)probeController=null}
  }
  for(const event of ['keydown','pointerdown','input','touchstart'])document.addEventListener(event,()=>{
    const idle=Date.now()-lastActivity>600000;
    lastActivity=Date.now();
    if(idle)void watchRevision();
  },{passive:true});
  window.addEventListener('focus',()=>{lastActivity=Date.now();void watchRevision()});
  document.addEventListener('visibilitychange',()=>{
    if(document.hidden)probeController?.abort();
    else{lastActivity=Date.now();queueMicrotask(watchRevision)}
  });
  setInterval(watchRevision,45000);

  function deviceBlock(root,epoch){
    const panel=add(root,'details','kt-device');
    add(panel,'summary','',ktUIText('Cumulus auf dem Mac'));
    const content=add(panel,'div','kt-device-body');
    const alive=()=>epoch===generation&&currentView==='manage'&&!document.hidden&&!!getSession()&&panel.isConnected;
    async function request(mode,extra={}){
      guard(alive());
      const grant=await api('status',{purpose:'office'});
      guard(alive()&&typeof grant.viewGrant==='string'&&typeof grant.challenge==='string');
      viewGrant=grant.viewGrant;
      const ticket=await readView('office',{challenge:grant.challenge},epoch);
      guard(alive()&&typeof ticket.proof==='string');
      const result=await api('device',{mode,...extra,grant:grant.viewGrant,proof:ticket.proof});
      if(!alive())throw new ConcealedRead();
      guard(typeof result.active==='boolean');
      return result;
    }
    function render(status){
      content.replaceChildren();
      if(status?.active){
        guard(/^[a-f0-9]{64}$/.test(status.fingerprint));
        add(content,'strong','',ktUIText('Verbunden · ')+status.fingerprint.slice(0,12));
        add(content,'p','',ktUIText('Hinzugefügt am ')+displayTime(status.added)+'. '+(status.seen?
          ktUIText('Letzter Zugriff am ')+displayTime(status.seen,true)+'.':ktUIText('Dieser Mac wurde noch nicht entsperrt.')));
        add(content,'p','',ktUIText('Der Mac kann Buchungen einordnen, Budgets und Ziele bearbeiten sowie Konten umbenennen und sortieren.'));
        button(content,ktUIText('Mac-Zugriff widerrufen'),'link danger',async()=>{
          if(!confirm(ktUIText('Diesem Mac den Zugriff entziehen? Neue Abrufe und Änderungen werden gesperrt. Bereits geladene Daten können bis zur Sperre sichtbar bleiben. Bankfreigaben, Webapp und Plugin bleiben erhalten.')))return;
          const result=await request('revoke',{fingerprint:status.fingerprint,confirmed:true});
          guard(!result.active);
          render(result);
          note(ktUIText('Mac-Zugriff widerrufen. Deine Bankverbindungen bleiben erhalten.'));
        });
      }else if(status)add(content,'p','',ktUIText('Kein Mac freigeschaltet.'));
      else add(content,'p','',ktUIText('Für die Mac-App und diese Website gilt derselbe Datenstand.'));
      button(content,ktUIText('Gerätestatus prüfen'),'secondary',async()=>render(await request('info')));
    }
    render();
    for(const event of ['input','pointerdown','keydown'])panel.addEventListener(event,hideLater);
  }
  function design(view) {
    if(['login','banks','setup','files','unavailable'].includes(view))clearChange();
    const go=destination=>run(async()=>{
      if(!checkExpiry() || !state || !leaveEditor()) return;
      if(destination==='home')return show('home');
      if(destination==='files')return navigate('files');
      if(destination==='manage')return openManage();
      if(destination==='agents')return openDesk('agents');
      if(['journal','documents','planning'].includes(destination))return openDesk(destination);
      if(destination==='banks'){
        if(!state.registered)return navigate('setup');
        if(state.waiting){
          show('home');
          return note(ktUIText('Schließe zuerst die laufende Freigabe ab.'),'warn');
        }
        selectedAlias='';
        navigate('banks');
        await loadBanks();
      }
    });
    $('pf-hide').hidden=!state||workspace.hidden||view==='login'||!privateView();
    window.pfDesign?.({view,workspace,go,open:()=>run(async()=>{
      if(state && leaveEditor())await openFinances();
    }),logged:!!state && !workspace.hidden});
  }
  function details(parent, title) {
    const d = add(parent, 'details');
    add(d, 'summary', '', title);
    return d;
  }
  function hero(title, kicker, hint) {
    const top = add(workspace, 'div', 'hero');
    add(top, 'div', 'kicker', kicker);
    add(top, 'h1', '', title).tabIndex = -1;
    if (hint) add(top, 'p', '', hint);
    return top;
  }
  function box(title, num) {
    const card = add(workspace, 'section', 'box');
    const h = add(card, 'h2', '', title);
    if (num) h.prepend(el('span', 'number', num));
    return card;
  }

  class UserError extends Error {}
  class ConcealedRead extends Error {}
  function guard(condition, message) {
    if (!condition) throw new UserError(message || ktUIText('Die Antwort ist unvollständig. Bitte erneut versuchen.'));
  }
  function lock() {
    clearPicker();
    viewGrant='';
    clearTimeout(hideTimer); generation++;
    clearTimeout(expiryTimer);
    forgetVersion();
    state = null;
    selectedAlias = '';
    currentView = 'home';
    activeRequest?.abort();
    $('pair').reset();
    $('code').value = '';
    workspace.replaceChildren();
    workspace.hidden = logout.hidden = true;
    login.hidden = false;
    design('login');
    history.replaceState(null, '', location.pathname);
    try { sessionStorage.removeItem(SESSION); } catch { /* private storage unavailable */ }
  }
  function getSession() {
    try {
      const s = JSON.parse(sessionStorage.getItem(SESSION));
      return s && typeof s.token === 'string' && s.token.length && Number.isFinite(s.expires) &&
             s.expires > Date.now() ? s : null;
    } catch { return null; }
  }
  function checkExpiry() {
    const s = getSession();
    clearTimeout(expiryTimer);
    if (!s) {
      lock();
      note(ktUIText('Die Sitzung ist abgelaufen. Bitte mit dem aktuellen Einmalcode anmelden.'), 'warn');
      return false;
    }
    expiryTimer = setTimeout(checkExpiry, Math.min(86400000, s.expires - Date.now() + 100));
    return true;
  }
  async function api(action, args = {}) {
    const headers = {'x-region':'eu-central-1', 'Content-Type':'application/json', Accept:'application/json'};
    if (action !== 'pair') {
      guard(checkExpiry(), ktUIText('Bitte neu anmelden.'));
      headers.Authorization = 'Bearer ' + getSession().token;
    }
    const controller = new AbortController();
    activeRequest = controller;
    const timer = setTimeout(() => controller.abort(), 45000);
    try {
      const res = await fetch(API, {
        method: 'POST', headers, body: JSON.stringify({action, ...args}), credentials:'omit',
        cache:'no-store', mode:'cors', redirect:'error', referrerPolicy:'no-referrer', signal:controller.signal
      });
      if (action !== 'pair' && (res.status === 401 || res.status === 403)) {
        lock();
        throw new UserError(ktUIText('Die Sitzung ist ungültig. Bitte neu anmelden.'));
      }
      if(['adjust','preview'].includes(action)&&res.status===409&&args.version?.day){
        const day=new Intl.DateTimeFormat('sv-SE',{timeZone:'Europe/Berlin'}).format(new Date());
        if(args.version.day!==day)throw new UserError(ktUIText('In Berlin hat ein neuer Tag begonnen. Deine Eingabe wurde nicht übernommen. Wähle „Neu laden“ und prüfe den Stichtag.'));
      }
      if (action==='preferences' && res.status===409)
        throw new UserError(ktUIText('Die Einstellungen wurden inzwischen geändert. Öffne „Verwalten“ erneut und prüfe den aktuellen Stand.'));
      const json = await res.json();
      if (!res.ok || json.error) {
        if(action==='preferences')throw new UserError(ktUIText('Die Änderungen wurden nicht bestätigt. Prüfe die Eingaben und den gespeicherten Stand.'));
        throw new UserError(typeof json.error === 'string' ? json.error.slice(0, 240) :
                            ktUIText('Der Vorgang wurde abgelehnt. Bitte Eingaben und Verbindung prüfen.'));
      }
      return json;
    } finally { clearTimeout(timer); if (activeRequest===controller) activeRequest = null; }
  }
  async function run(task, target) {
    if (busy || navigating) return;
    busy = true;
    note();
    if(target)target.disabled=true;
    const pending=target&&setTimeout(()=>target.setAttribute('aria-busy','true'),280);
    $('main').setAttribute('aria-busy', 'true');
    try { await task(); }
    catch (error) {
      if(error instanceof ConcealedRead)return;
      note(error instanceof UserError ? error.message :
        ktUIText('Keine Bestätigung vom Server. Bitte die Verbindung prüfen und den Status neu laden.'), 'error');
    } finally {
      busy = false;
      if(target){clearTimeout(pending);target.disabled=false;target.removeAttribute('aria-busy')}
      $('main').removeAttribute('aria-busy');
    }
  }
  async function reload(message) {
    const data = await api('status');
    if (!checkExpiry())return;
    updateStatus(data);
    show('home');
    if (message) note(message);
  }
  async function change(action, args, message) {
    const response = await api(action, args);
    guard(response.ok === true);
    try { await reload(message); }
    catch (err) {
      if (!getSession()) throw err;
      unavailable();
      note(ktUIText('Der Vorgang wurde bestätigt. Bitte den aktuellen Status neu laden.'), 'warn');
    }
  }
  function unavailable() {
    login.hidden = true;
    workspace.hidden = logout.hidden = false;
    state = null;
    workspace.replaceChildren();
    hero(ktUIText('Status ausstehend'), ktUIText('Bankverbindungen'));
    button(workspace, ktUIText('Status neu laden'), 'primary', () => reload());
    design('unavailable');
  }
  async function openSession() {
    if (!checkExpiry()) return;
    unavailable();
    await reload();
    if(!result&&shortcut&&!document.hidden&&!state.waiting&&!state.pending.length){
      const dest=shortcut;shortcut='';
      if(dest==='chatgpt')return openDesk('agents',{section:'chatgpt'});
      if(['agents','remote','compare','sources','audit','health','extensions'].includes(dest))return openDesk('agents',{section:dest});
      if(['journal','accounts','documents','planning'].includes(dest))return openDesk(dest);
      if(dest==='rules')return openDesk('planning',{group:'rules'});
      if(dest==='settings')return openManage();
      if(dest==='files')return navigate('files');
    }
    if (result === 'ok' && state.pending.length) note(ktUIText('Die Bank hat geantwortet. Bitte die Konten zuordnen.'));
    if (result === 'error') note(ktUIText('Die Freigabe wurde nicht abgeschlossen. Den Status prüfen und bei Bedarf neu starten.'), 'warn');
  }
  $('pair').addEventListener('submit', event => {
    event.preventDefault();
    run(async () => {
      const code = $('code').value.trim();
      $('code').value = '';
      guard(/^[0-9a-f]{64}$/i.test(code), ktUIText('Bitte den vollständigen 64-stelligen Einmalcode aus dem Vault einfügen.'));
      try { sessionStorage.setItem(SESSION, ''); sessionStorage.removeItem(SESSION); }
      catch { throw new UserError(ktUIText('Safari muss die Sitzung in diesem Tab speichern dürfen. Bitte die Website-Einstellungen prüfen.')); }
      const response = await api('pair', {code});
      const expires = ms(response.expires);
      guard(typeof response.token === 'string' && response.token.length && expires > Date.now());
      sessionStorage.setItem(SESSION, JSON.stringify({token:response.token, expires}));
      await openSession();
    }, event.submitter || $('pair').querySelector('button'));
  });
  logout.addEventListener('click', () => run(async () => {
    if (privateView())conceal();
    let ok = false;
    try { ok = (await api('logout')).ok === true; }
    catch { ok = false; }
    finally {
      lock();
      note(ok ? ktUIText('Abgemeldet. Der nächste Einmalcode liegt im Vault.') :
        ktUIText('Lokal abgemeldet. Der Server konnte die Abmeldung nicht bestätigen.'), ok ? '' : 'warn');
    }
  }, logout));

  function show(view) {
    viewGrant='';
    clearTimeout(hideTimer);
    generation++;
    currentView = view;
    workspace.replaceChildren();
    login.hidden = true;
    workspace.hidden = logout.hidden = false;
    if (view !== 'home') button(workspace, ktUIText('‹ Übersicht'), 'link back', () => show('home'));
    if (view === 'setup') setup();
    else if (view === 'banks') banks();
    else if (view === 'files') statements();
    else home();
    design(view);
    workspace.querySelector('h1')?.focus({preventScroll:true});
    window.scrollTo(0, 0);
  }
  function navigate(view) {
    if (currentView === 'home') history.pushState({screen:'step'}, '', location.pathname);
    show(view);
  }
  const bankMatches = (entry, country, name) => entry.name === name && (!entry.country || entry.country === country);
  async function discover(alias) {
    const checked = await api('restore', {alias});
    guard(checked.ok === true);
    await reload(checked.added ? ktUIText('Weitere Konten aus der bestehenden Freigabe gefunden. Bitte unten zuordnen.') :
      ktUIText('Diese Freigabe enthält keine weiteren verfügbaren Konten. Prüfe die offenen Zuordnungen.'));
  }
  async function startConsent(country, name, {renew = false, restart = false} = {}) {
    const response = await api('connect', {country, name, renew, restart});
    if (response.pending) return reload(ktUIText('Für diese Bank liegen bereits Konten zur Zuordnung vor.'));
    guard(typeof response.url === 'string' && !/[\u0000-\u0020\\]/.test(response.url), ktUIText('Ungültige Freigabeadresse.'));
    const target = new URL(response.url);
    const ids = target.searchParams.getAll('sessionid');
    guard(/^https:\/\/(?:auth|tilisy)\.enablebanking\.com\/ais\/start\?/.test(response.url) &&
          !response.url.includes('#') && ids.length === 1 &&
          /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(ids[0]) &&
          ![...target.searchParams.keys()].some(k=>/^(?:redirect(?:_?ur[li])?|return_?ur[li]|next|url|payment_id)$/i.test(k)),
          ktUIText('Die Freigabeadresse von Enable Banking ist unbekannt. Der Link wurde aus Sicherheitsgründen nicht geöffnet.'));
    navigating = true;
    try { location.assign(target.href); } catch (error) { navigating = false; throw error; }
  }
  // Use the existing private, identity-checked read tools. No extra credentials
  // or financial responses are written to browser storage or history.
  let hideTimer, generation = 0, viewGrant = '';
  const privateView=()=>currentView==='finances'||currentView==='manage'||currentView==='desk';
  function hideLater() {
    if(!privateView() || document.hidden)return;
    clearTimeout(hideTimer);
    hideTimer=setTimeout(conceal,120000);
  }
  // Concealing a private screen must never wait for the current read.
  $('pf-hide').addEventListener('click',conceal);
  function conceal() {
    viewGrant='';
    generation++;
    clearTimeout(hideTimer);
    if (privateView()) {
      activeRequest?.abort();
      if (state && getSession()) show('home');
      else lock();
    }
  }
  function beginPrivate(view) {
    guard(!document.hidden && checkExpiry() && state);
    if(currentView==='home')history.pushState({screen:'step'},'',location.pathname);
    currentView=view;
    viewGrant='';
    const epoch=++generation;
    workspace.replaceChildren();
    const head=hero(view==='manage'?ktUIText('Verwalten'):view==='desk'?ktUIText('Finanzen bearbeiten'):ktUIText('Finanzübersicht'),ktUIText('Privat'),ktUIText('Daten werden geladen …'));
    design(view==='manage'?'manage':'private');
    window.scrollTo(0,0);
    hideLater();
    return {epoch,head};
  }
  // Native iOS pickers can background Safari. Keep only the picker alive
  // while concealing the private editor. A selection needs a new owner check.
  let chooser;
  function clearPicker(){
    if(!chooser)return;
    const x=chooser;chooser=null;clearTimeout(x.timer);
    x.el.removeEventListener('cancel',clearPicker);
    x.el.removeEventListener('change',pickedFile);
    if(x.suspended){x.el.value='';x.el.remove()}
    x.file=null;
  }
  function watchFile(el,id,version){
    clearPicker();
    if(document.hidden||currentView!=='desk'||busy)return;
    chooser={el,id,version,started:Date.now(),epoch:generation,timer:setTimeout(clearPicker,120000)};
    el.addEventListener('cancel',clearPicker);
    el.addEventListener('change',pickedFile);
  }
  function pickedFile(event){
    if(!chooser||chooser.el!==event.currentTarget)return;
    if(!chooser.suspended||!chooser.el.files?.length){clearPicker();return}
    chooser.file=chooser.el.files[0];
    resumePicker();
  }
  function resumePicker(){
    const x=chooser;
    if(!x?.suspended||!x.file||document.hidden)return;
    if(x.returnTo!==generation||currentView!=='home'||!getSession()||busy||Date.now()-x.started>=120000){
      clearPicker();return;
    }
    const selection={id:x.id,version:x.version,file:x.file};
    clearPicker();
    run(()=>openDesk(selection.id.startsWith('export/')?'journal':'documents',selection));
  }
  async function openDesk(area='journal',target) {
    const {epoch,head}=beginPrivate('desk');
    const alive=()=>epoch===generation && currentView==='desk' && !document.hidden && !!getSession();
    deskArea=area;
    let proof='',until=0;
    async function send(action,args={}){
      guard(alive());
      if(!proof||until<Date.now()+25000){
        const grant=await api('status',{purpose:'office'});
        guard(alive()&&typeof grant.viewGrant==='string'&&typeof grant.challenge==='string');
        viewGrant=grant.viewGrant;
        const ticket=await readView('office',{challenge:grant.challenge},epoch);
        guard(alive()&&typeof ticket.proof==='string');
        proof=ticket.proof;until=Date.now()+120000;
      }
      guard(alive());
      const value=await api(action,{grant:viewGrant,proof,...args});
      if(!alive())throw new UserError(ktUIText('Ansicht geschlossen. Bitte vor einer erneuten Eingabe den Stand prüfen.'));
      hideLater();
      return value;
    }
    try{
      if(area==='agents'){
        const current=await send('control');
        guard(current.schema===1 && current.version && Array.isArray(current.catalog) && typeof window.pfAgents==='function');
        head.remove();rememberVersion(current.version);design('agents');
        const root=add(workspace,'div','ka-root');
        for(const event of ['input','keydown','pointerdown','focusin','touchstart'])root.addEventListener(event,hideLater,{passive:true});
        const binding=async()=>{
          guard(alive());
          if(until<Date.now()+25000)await send('control');
          return (await readView('binding',{},epoch)).client;
        };
        const save=async(command,section,onSaved)=>{
          guard(alive()&&root.isConnected);
          const answer=await send('adjust',{command:{op:'control',...command},version:current.version,confirmed:true});
          guard(answer.version?.seq===current.version.seq+1,ktUIText('Stand erneut laden und Änderung prüfen.'));
          delete root.dataset.pfDirty;
          if(onSaved){
            guard(alive()&&root.isConnected);
            rememberVersion(answer.version);
            return onSaved();
          }
          const status=await api('status');
          if(!alive())return;
          updateStatus(status);
          await openDesk('agents',{section});note(ktUIText('Änderung gespeichert.'));
        };
        window.pfAgents({root,current,initial:target?.section,alive,binding,save,remoteUrl:API+'/mcp',
          preview:async v=>(await send('control',{preview:{...v,version:current.version}})).result,
          reload:section=>openDesk('agents',{section}),manage:openManage,desk:openDesk,files:()=>navigate('files'),
          balance:a=>a.linked?openFinances({sender:'agent',alias:a.account}):openDesk('accounts',{position:a.account}),
          ui:{el,add,button,input,guard,displayTime,accountLabel,money,kinds,note,leaveEditor,
            bankBadge:(parent,a)=>window.pfBankBadge?.(parent,state.accounts.find(x=>x.alias===a.account),a.account,a.kind,appearance(a.account))}
        });
        hideLater();return;
      }
      const data=await send('desk');
      guard(data.desk?.version && Array.isArray(data.desk.rows) && Array.isArray(data.desk.documents) &&
            Array.isArray(data.desk.accounts)&&data.desk.plan&&typeof window.pfDesk==='function');
      let version=data.desk.version;
      if(Array.isArray(data.prefs?.accounts))updateStatus({...state,prefs:data.prefs,syncVersion:version});
      rememberVersion(version);
      const save=async command=>{
        const result=await send('adjust',{confirmed:true,command,version});
        guard(result.desk?.version?.edition===version.edition+1,ktUIText('Bitte die Ansicht erneut öffnen und den gespeicherten Stand prüfen.'));
        version=result.desk.version;
        rememberVersion(version);
        if(command.op==='remove_account'){
          state.aliases=state.aliases.filter(a=>a.alias!==command.account);
          state.appearance=state.appearance.filter(a=>a.alias!==command.account);
        }
        for(const a of result.desk.accounts){
          if(a.manual&&!state.aliases.some(e=>e.alias===a.account))state.aliases.push({alias:a.account,kind:a.kind,currency:a.currency});
        }
        return result;
      };
      head.remove();
      if(target?.file){
        const doc=data.desk.documents.find(d=>d.id===target.id);
        const statement=area==='journal'&&target.id.startsWith('export/')&&data.desk.accounts.some(a=>'export/'+a.account===target.id);
        const capture=area==='documents'&&target.id.startsWith('tx/')&&target.version.day===version.day&&
          target.version.seq===version.seq&&data.desk.rows.some(t=>'tx/'+t.id===target.id&&t.status==='booked'&&!t.conflict);
        guard((statement&&target.version.day===version.day&&target.version.seq===version.seq||capture||
          target.id==='new'||doc&&!doc.archived)&&target.version.base===version.base&&target.version.edition===version.edition,
          ktUIText('Der Datenstand hat sich geändert. Bitte erneut öffnen und die Datei auswählen.'));
      }
      const root=add(workspace,'div','of-root');
      for(const event of ['input','pointerdown','keydown','focusin','touchstart'])root.addEventListener(event,hideLater,{passive:true});
      await window.pfDesk({root,data,area,target,save,alive,watchFile,preview:command=>send('preview',{command,version}),
        attachment:(document,id)=>send('attachment',{document,id}),reload:tab=>openDesk(tab),
        reports:openFinances,statements:()=>navigate('files'),manage:openManage,
        tab:section=>{deskArea=section;design(section==='documents'?'documents':'desk')},
        ui:{el,add,button,details,input,guard,run,note,displayTime,accountLabel,money,kinds,currencies:[...currencies],
          institution:key=>window.pfInstitution?.(state.accounts.find(a=>a.alias===key)),
          reviewClosing:draft=>{guard(alive());return openFinances({from:cashDraft,draft})}}});
      hideLater();
    }catch(error){
      if(epoch!==generation)return;
      conceal();throw error;
    }
  }
  async function openManage() {
    const {epoch}=beginPrivate('manage');
    try {
      const fresh=await api('status',{purpose:'view'});
      if(epoch!==generation || document.hidden || !checkExpiry())return;
      updateStatus(fresh);
      const prefs=fresh.prefs;
      guard(typeof window.pfManage==='function' && Number.isSafeInteger(prefs?.revision) &&
        typeof prefs.plugin==='boolean' && Array.isArray(prefs.accounts) && Array.isArray(prefs.assets) &&
        prefs.accounts.every(p=>state.aliases.some(a=>a.alias===p.alias)),
        ktUIText('Die Verwaltung ist gerade nicht verfügbar. Bitte die Seite erneut laden.'));
      const save=async payload=>{
        guard(epoch===generation && currentView==='manage' && !document.hidden);
        const answer=await api('preferences',{prefs:payload});
        if(epoch!==generation || document.hidden || !checkExpiry())return;
        const status=answer.status??answer;
        if(Array.isArray(status.aliases))updateStatus(status);
        else {
          guard(answer.ok===true);
          await reload(ktUIText('Änderungen gespeichert.'));
          return;
        }
        show('home');
        note(ktUIText('Änderungen gespeichert.'));
      };
      const checkPlugin=async()=>{
        guard(epoch===generation && currentView==='manage' && !document.hidden);
        const status=await api('status',{purpose:'view'});
        guard(epoch===generation && currentView==='manage' && !document.hidden && status.viewGrant);
        viewGrant=status.viewGrant;
        return readView('plugin',{},epoch);
      };
      window.pfManage({workspace,accounts:state.accounts,aliases:state.aliases,prefs,save,
        back:()=>{if(epoch===generation)conceal()},ui:{add,button,displayTime,money,checkPlugin,
          restricted:state.hostedRestricted,agents:()=>{if(leaveEditor())return openDesk('agents')}}});
      const editor=workspace.querySelector('.pm-manage');
      guard(editor);
      deviceBlock(workspace,epoch);
      add(workspace,'p','foot',ktUIText('Beim App-Wechsel und nach zwei Minuten ohne Eingabe schließt die Verwaltung. Speichere Änderungen vorher.'));
      for(const event of ['input','pointerdown','keydown'])editor.addEventListener(event,hideLater);
      hideLater();
      design('manage');
      workspace.querySelector('h1')?.focus({preventScroll:true});
    } catch(error) {
      if(epoch!==generation)return;
      conceal();
      throw error;
    }
  }
  async function readView(name,args,epoch) {
    guard(checkExpiry() && epoch===generation && !document.hidden);
    const c=new AbortController();
    activeRequest=c;
    const timer=setTimeout(()=>c.abort(),18000);
    try {
      const res=await fetch('/api/finance-view',{method:'POST',credentials:'same-origin',mode:'cors',cache:'no-store',
        redirect:'error',referrerPolicy:'origin',signal:c.signal,headers:{'Content-Type':'application/json','Accept':'application/json','X-PF-View':'1'},
        body:JSON.stringify({view:name==='binding'?'binding':name==='office'?'office':name==='plugin'?'plugin':name==='finance_overview'?'overview':name==='finance_cash_flow'?'cash_flow':'transactions',filters:args,grant:viewGrant})});
      if (res.status===401 || res.status===403) {
        if(epoch===generation){
          conceal();
          note(res.status===401?ktUIText('Bitte die private Seite neu laden und die ChatGPT-Anmeldung prüfen.'):
            ktUIText('Die Lesefreigabe ist abgelaufen oder ungültig. Bitte die Finanzübersicht erneut öffnen.'),'warn');
        }
        throw new UserError(ktUIText('Bitte die Finanzübersicht erneut öffnen.'));
      }
      guard(res.status!==409,ktUIText('Der Datenstand hat sich geändert. Bitte die Übersicht erneut öffnen.'));
      guard(res.ok,ktUIText('Abruf der Finanzansicht fehlgeschlagen (HTTP ')+res.status+ktUIText('). Die Bankfreigaben bleiben erhalten.'));
      guard(res.headers.get('content-type')?.includes('application/json'),ktUIText('Bitte die private Seite in Safari neu laden.'));
      const data=await res.json();
      guard(checkExpiry() && epoch===generation && !document.hidden &&
        (name==='office'||name==='binding'?['desk','manage'].includes(currentView):currentView===(name==='plugin'?'manage':'finances')));
      return data;
    } catch(error){
      if(c.signal.aborted&&epoch!==generation)throw new ConcealedRead();
      throw error;
    } finally {
      clearTimeout(timer);
      if(activeRequest===c)activeRequest=null;
    }
  }
  const money = (value,iso) => Number.isSafeInteger(value) && /^[A-Z]{3}$/.test(iso) ?
    new Intl.NumberFormat((globalThis.KonturLocale||'de-DE'),{style:'currency',currency:iso,minimumFractionDigits:2,maximumFractionDigits:2}).format(value/100) : ktUIText('Offen');
  function figure(parent,title,subtitle,value){
    const row=add(parent,'div','figure');
    const who=add(row,'div');
    add(who,'strong','',title);
    add(who,'small','',subtitle);
    add(row,'strong','value',value);
  }
  function balanceNote(a){
    const m=a.balance_info;
    if(m?.status==='forbidden')return ktUIText('Kein Zugriff auf Salden');
    if(m?.status==='empty')return ktUIText('Die Bank hat keinen Saldo geliefert');
    if(m?.status==='other_currency')return ktUIText('Kein Saldo in dieser Währung');
    if(m?.types?.includes('XPCD'))return ktUIText('Nur erwarteter Saldo (XPCD)');
    if(m?.types?.includes('OTHR'))return ktUIText('Unbestimmte Saldoart (OTHR)');
    if(m?.status==='future')return ktUIText('Stichtag liegt in der Zukunft');
    return ktUIText('Kein bestätigter Buchsaldo');
  }
  const cashDraft=Symbol('cash statement draft');
  function editBalances(accounts,epoch,initial,proposal){
    guard(epoch===generation && !document.hidden && currentView==='finances');
    guard(typeof window.pfBalanceForm==='function',ktUIText('Bitte die Seite vollständig neu laden.'));
    viewGrant='';
    workspace.replaceChildren();
    button(workspace,ktUIText('‹ Finanzübersicht'),'link back',openFinances);
    const rows=accounts.filter(a=>a.active && a.issue!=='Mögliche Dublette').map(a=>({...a,
      name:appearance(a.account)?.name||window.pfInstitutionName?.(a,a.account)||state.accounts.find(s=>s.alias===a.account)?.name,alias:a.account,
      observations:[...(a.observations||[]),...(a.historical_observations||[])]}));
    const submit=async(action,payload)=>{
      guard(!busy && !document.hidden && epoch===generation && currentView==='finances');
      const row=rows.find(a=>a.alias===payload.alias && a.currency===payload.currency);
      guard(!!row);
      busy=true;
      try{
        const answer=await api(action,{...payload,expected:row.baseline?.confirmed_at??null});
        guard(answer.ok===true);
        if(epoch!==generation||document.hidden||currentView!=='finances')return;
        await openFinances();
        if(!document.hidden && currentView==='finances')note(action==='baseline'?ktUIText('Kontostand gespeichert.'):ktUIText('Gespeicherter Stand entfernt.'));
      }finally{busy=false}
    };
    const panel=window.pfBalanceForm(workspace,{accounts:rows,initial,proposal,save:data=>submit('baseline',data),
      remove:data=>submit('remove_baseline',data),onError:e=>note(e instanceof UserError?e.message:ktUIText('Bitte die Übersicht erneut öffnen und den gespeicherten Stand prüfen.'),'error')});
    for(const name of ['input','pointerdown','keydown'])panel.addEventListener(name,hideLater);
    design('balances');
    hideLater();
    window.scrollTo(0,0);
    panel.querySelector('h1').focus({preventScroll:true});
  }
  async function openFinances(request) {
    // Revalidate the paired owner session before requesting the masked view.
    const {epoch,head}=beginPrivate('finances');
    try {
      const fresh=await api('status',{purpose:'view'});
      if(epoch!==generation || document.hidden || !checkExpiry())return;
      updateStatus(fresh);
      const setupPending=fresh.waiting||fresh.pending.length;
      if(setupPending&&!fresh.accounts.length){
        show('home');
        return note(ktUIText('Bitte schließe zuerst die offene Freigabe oder Zuordnung ab.'),'warn');
      }
      guard(typeof fresh.viewGrant==='string' && fresh.viewGrant,ktUIText('Bitte die Kontoseite neu laden.'));
      viewGrant=fresh.viewGrant;
      const overview=await readView('finance_overview',{},epoch);
      if(fresh.syncVersion)guard(overview.status?.cloud_snapshot===fresh.syncVersion.seq&&overview.status?.snapshot===fresh.syncVersion.base,
        ktUIText('Inzwischen sind neue Daten eingetroffen. Bitte die Übersicht erneut öffnen.'));
      overview.prefs=fresh.prefs;
      const {bank,mac,statements}=overview;
      const automation=overview.status?.automation;
      const cloud=automation?.active===true||automation?.office===true;
      const cloudMail=automation?.mail===true||overview.status?.cloud_mail_enabled===true||statements?.enabled===true;
      // Only allow a dated, authenticated, internally consistent cloud ledger.
      // An invalid clock, missing proof or rollback remains an error.
      const historical=bank.stale===true&&automation?.office===true&&mac.stale===true&&
        Number.isSafeInteger(bank.revision)&&mac.cloud_revision===bank.revision&&
        overview.status.cloud_snapshot===bank.revision&&bank.generated===mac.generated&&
        ms(bank.generated)>0&&Date.now()-ms(bank.generated)>86400000&&
        bank.accounts?.every(a=>!a.balance_fresh&&!a.transactions_fresh&&a.balance===null&&
          !a.observations?.length&&a.baseline?.derived==null);
      guard((bank.stale===false||historical)&&Array.isArray(bank.accounts),ktUIText('Kein verlässlicher aktueller Bankstand. Bitte später erneut laden.'));
      if(setupPending||historical){
        const alert=add(workspace,'div','pf-notices');
        head.after(alert);
        if(historical){
          add(alert,'p','',ktUIText('Letzter gesicherter Stand vom ')+displayTime(bank.generated,true)+
            ktUIText(' Uhr. Der Cloud-Abruf ist überfällig. Aktuelle Salden und Prognosewerte fehlen.'));
          button(alert,ktUIText('Stand erneut prüfen'),'link',openFinances);
        }
        if(setupPending){
          add(alert,'p','',fresh.pending.length?ktUIText('Neue Konten warten auf Zuordnung. Die Übersicht zeigt die bisherigen Konten.'):
            ktUIText('Eine Bankfreigabe steht noch aus. Die Übersicht zeigt die bisherigen Konten.'));
          button(alert,fresh.pending.length?ktUIText('Zur Kontozuordnung'):ktUIText('Zur offenen Freigabe'),'link',conceal);
        }
      }
      const confirmed=bank.accounts.filter(a=>a.transactions_fresh&&a.last&&Number.isFinite(ms(a.last))).map(a=>ms(a.last));
      head.classList.add('pf-report-head');
      head.querySelector('.kicker').remove();
      const info=details(head,ktUIText('Datenstand & Schutz'));
      info.className='pf-source-info';
      const description=head.querySelector('p');
      info.append(description);
      description.textContent=(confirmed.length?ktUIText('Ältester bestätigter Bankabruf · ')+displayTime(Math.min(...confirmed),true)+ktUIText(' Uhr. '):ktUIText('Kein bestätigter Bankabruf. '))+
        (cloud?ktUIText('Cloud-Abgleich · ')+displayTime(automation.as_of,true)+'. ':'')+
        ktUIText('Beträge verschwinden nach zwei Minuten und beim App-Wechsel.');
      const names=new Map(state.accounts.map(a=>[a.alias,appearance(a.alias)?.name||window.pfInstitutionName?.(a,a.alias)||a.name]));
      const title=a=>names.get(a.account)||label(a.account);
      const order=new Map(state.accounts.map((a,i)=>[a.alias,i]));
      const accounts=bank.accounts.filter(a=>names.has(a.account)).sort((a,b)=>order.get(a.account)-order.get(b.account));
      if(request?.sender==='agent'&&accounts.some(a=>a.account===request.alias))return editBalances(accounts,epoch,request.alias);
      if(request?.from===cashDraft){
        const proposal=request.draft;
        const today=window.pfObservedTime.berlin(Date.now()).slice(0,10);
        guard(window.pfTradeStatement.current(proposal,overview,today)&&accounts.some(a=>a.account===proposal.alias)&&
          window.pfInstitution(state.accounts.find(a=>a.alias===proposal.alias))==='trade',
          ktUIText('Der Vorschlag passt nicht mehr eindeutig zum aktuellen Konto oder es gibt schon eine Referenz. Bitte den Stand unter Finanzen prüfen.'));
        return editBalances(accounts,epoch,proposal.alias,proposal);
      }
      button(head,ktUIText('Ausgangssalden erfassen'),'link pf-open-base',()=>editBalances(accounts,epoch));
      const balances=box(ktUIText('Kontostände'));
      guard(typeof window.pfPositions==='function',ktUIText('Bitte lade die Seite einmal neu, damit alle Konten angezeigt werden.'));
      const journal=box(ktUIText('Umsätze'));
      const basis=add(journal,'section','pf-basis');
      basis.hidden=true;
      let report=null;
      const revisions=overview.status;
      const fixed=Number.isSafeInteger(revisions?.snapshot)&&Number.isSafeInteger(revisions?.cloud_snapshot)?
        {snapshot:revisions.snapshot,cloud_snapshot:revisions.cloud_snapshot}:{};
      const refresh=ktUIText('Der Datenstand hat sich geändert. Bitte die Finanzübersicht erneut öffnen.');
      const controls=add(journal,'div','pf-search');
      const activeFilters=add(controls,'small','pf-search-status');
      const more=details(controls,'Filter');
      const filterBody=add(more,'div','filters');
      add(more,'small','',ktUIText('Das Hauptbuch enthält die geprüften Zuordnungen. Bank und Hauptbuch überschneiden sich.'));
      function filter(caption,items) {
        const field=add(add(filterBody,'label','',caption),'select');
        field.setAttribute('aria-label',caption);
        for (const [k,v] of items)field.add(new Option(v,k));
        return field;
      }
      const source=filter(ktUIText('Quelle'),[['bank','Bank'],['ledger',ktUIText('Hauptbuch')],['statements',ktUIText('Abrechnungen')]]);
      const defaultSource=cloud?'ledger':'bank';
      source.value=defaultSource;
      const account=filter(ktUIText('Konto'),[['',ktUIText('Alle')],...[...new Set([...accounts,...mac.accounts].map(a=>a.account))].map(n=>[n,accountLabel(n)])]);
      const itemStatus=filter('Status',[['',ktUIText('Alle')],['booked',ktUIText('Gebucht')],['pending',ktUIText('Vorgemerkt')],['review',ktUIText('Prüfen')]]);
      const month=add(add(filterBody,'label','',ktUIText('Monat')),'input');
      month.type='month';
      month.placeholder='JJJJ-MM';
      function searchInput(caption,type='text',cls=''){
        const f=add(add(type==='search'?controls:filterBody,'label',cls,caption),'input');
        f.type=type;f.autocomplete='off';f.spellcheck=false;
        return f;
      }
      const query=searchInput(ktUIText('Händler oder Kategorie'),'search','both');
      query.maxLength=72;
      query.placeholder=ktUIText('Händler oder Kategorie');
      query.setAttribute('aria-label',ktUIText('Händler oder Kategorie'));
      query.parentNode.firstChild.remove();
      query.enterKeyHint='search';
      controls.prepend(query.parentNode);
      const from=searchInput(ktUIText('Von'),'date'),to=searchInput(ktUIText('Bis'),'date');
      const iso=filter(ktUIText('Währung'),[['',ktUIText('Alle')],...[...new Set([...accounts,...mac.accounts].map(a=>a.currency))].sort().map(c=>[c,c])]);
      const direction=filter(ktUIText('Richtung'),[['',ktUIText('Beide')],['in',ktUIText('Eingang')],['out',ktUIText('Ausgang')]]);
      const min=searchInput(ktUIText('Betrag ab')),max=searchInput(ktUIText('Betrag bis'));
      for(const f of [min,max]){f.inputMode='decimal';f.placeholder='0,00'}
      const kind=filter(ktUIText('Art im Hauptbuch'),[['',ktUIText('Alle')],['purchase',ktUIText('Kauf')],['refund',ktUIText('Erstattung')],['income',ktUIText('Einkommen')],['transfer',ktUIText('Umbuchung')],['repayment',ktUIText('Tilgung')],['other',ktUIText('Sonstiges')]]);
      const reasonNames={id_conflict:ktUIText('Kennung widersprüchlich'),provider_status_changed:ktUIText('Status geändert'),
        possible_duplicate:ktUIText('Mögliche Dublette'),overlap:ktUIText('Quellen überlappen'),date_or_amount:ktUIText('Datum oder Betrag'),
        no_stable_id:ktUIText('Kennung fehlt'),source_review:ktUIText('Quelle prüfen'),check_flow:ktUIText('Buchungsart klären'),other:ktUIText('Weitere Fälle')};
      const reason=filter(ktUIText('Prüfgrund'),[['',ktUIText('Alle')],...Object.entries(reasonNames)]);
      const fields={account,month,status:itemStatus,query,currency:iso,direction,from_date:from,to_date:to,kind,review_reason:reason};
      const updateSource=()=>{
        kind.parentNode.hidden=reason.parentNode.hidden=source.value!=='ledger';
        if(kind.parentNode.hidden)kind.value=reason.value='';
        if(source.value==='statements'){account.value='';itemStatus.value='review'}
        account.disabled=itemStatus.disabled=source.value==='statements';
      };
      source.addEventListener('change',updateSource);updateSource();
      reason.addEventListener('change',()=>{if(reason.value)itemStatus.value='review'});
      itemStatus.addEventListener('change',()=>{if(itemStatus.value!=='review')reason.value=''});
      month.addEventListener('input',()=>{if(month.value)from.value=to.value=''});
      for(const f of [from,to])f.addEventListener('input',()=>{if(f.value)month.value=''});
      const page=add(journal,'div','pf-ledger');
      let serial=0,pin={};
      function summaryForReport(data){
        basis.replaceChildren();
        controls.hidden=!!report;
        basis.hidden=!report;
        if(!report)return;
        const spend=report.basis==='spending',group=report.group;
        const name=group?group.group_name:spend?ktUIText('Nettoausgaben'):ktUIText('Einnahmen abzüglich Ausgaben');
        const range=displayTime(from.value)+(from.value===to.value?'':' – '+displayTime(to.value));
        const info=[range,account.value?accountLabel(account.value):null,iso.value].filter(Boolean).join(' · ');
        const bar=add(basis,'div','pf-basis-bar');
        button(bar,report.back==='chart'?ktUIText('‹ Verlauf'):ktUIText('‹ Berichte'),'link',report.returnTo);
        button(bar,ktUIText('Filter ändern'),'link',()=>{
          report=null;summaryForReport();
          serial++;page.replaceChildren();
          describe();more.open=true;more.querySelector('summary').focus();
        });
        add(basis,'small','',info);
        if(!data)return;
        add(basis,'h3','',name);
        add(basis,'strong','value',money(data.net,iso.value));
        const rows=data.booked===1?ktUIText('1 Buchung'):data.booked+ktUIText(' Buchungen');
        add(basis,'small','',rows+' · '+(spend?ktUIText('Käufe abzüglich Erstattungen'):ktUIText('Einnahmen und Erstattungen abzüglich Käufe')));
      }
      function describe(){
        const parts=[source.selectedOptions[0].textContent];
        for(const item of [account,itemStatus,iso,direction,kind,reason])
          if(item.value)parts.push(item.selectedOptions[0].textContent);
        if(month.value)parts.push(month.value.split('-').reverse().join('.'));
        if(from.value&&from.value===to.value)parts.push(displayTime(from.value));
        else{
          if(from.value)parts.push(ktUIText('ab ')+displayTime(from.value));
          if(to.value)parts.push(ktUIText('bis ')+displayTime(to.value));
        }
        if(min.value)parts.push(ktUIText('ab ')+min.value);
        if(max.value)parts.push(ktUIText('bis ')+max.value);
        activeFilters.textContent=parts.join(' · ');
        more.querySelector('summary').textContent='Filter'+(parts.length>1?' ('+(parts.length-1)+')':'');
      }
      describe();
      async function load(offset) {
        const runId=++serial;
        const args={source:source.value,limit:12,offset,...(offset?pin:fixed)};
        if(report)Object.assign(args,{report:report.basis,...report.group});
        for (const [key,field] of Object.entries(fields))if(field.value.trim())args[key]=field.value.trim();
        guard(!args.from_date||!args.to_date||args.from_date<=args.to_date,ktUIText('Bitte Anfangs- und Enddatum prüfen.'));
        for(const [key,f] of [['min_amount',min],['max_amount',max]])if(f.value.trim()){
          const m=/^(\d{1,13})(?:[.,](\d{1,2}))?$/.exec(f.value.trim());
          guard(m,ktUIText('Bitte positive Beträge ohne Tausendertrennzeichen eingeben.'));
          args[key]=Number(m[1])*100+Number((m[2]||'').padEnd(2,'0'));
        }
        guard(!(args.min_amount>args.max_amount),ktUIText('Bitte Betragsgrenzen prüfen.'));
        describe();
        page.replaceChildren(el('small','',ktUIText('Lade Umsätze …')));
        let data;
        try{data=await readView('finance_transactions',args,epoch)}
        catch(e){if(runId===serial)page.replaceChildren();throw e}
        if(runId!==serial)return;
        if(report){
          const r=data.report;
          page.replaceChildren();
          guard(r&&r.currency===iso.value&&r.basis===report.basis&&r.booked===data.total&&
            Number.isSafeInteger(r.net)&&r.net===report.net&&(report.count===undefined||report.count===r.booked)&&
            fixed.snapshot===data.snapshot&&fixed.cloud_snapshot===data.cloud_snapshot,refresh);
          summaryForReport(r);
        }
        more.open=false;
        pin={snapshot:data.snapshot,cloud_snapshot:data.cloud_snapshot};
        guard(Array.isArray(data.rows));
        page.replaceChildren();
        if (data.stale || data.warnings?.some(w=>w.endsWith(':bank_rows_withheld')||w.endsWith(':bank_coverage_incomplete'))) {
          add(page,'p','foot',ktUIText('Es fehlen aktuelle Daten. Die Liste kann unvollständig sein.'));
        }
        if (!data.rows.length) add(page,'p','',ktUIText('Keine passenden Einträge.'));
        let shownDay;
        for (const row of data.rows) {
          if(shownDay!==row.date){
            shownDay=row.date;
            add(page,'h3','pf-tx-day',displayTime(row.date));
          }
          const status={booked:ktUIText('Gebucht'),review:ktUIText('Prüfen'),pending:ktUIText('Vorgemerkt')}[row.status]||ktUIText('Prüfen');
          const editable=automation?.office&&source.value==='ledger'&&row.status!=='pending';
          const line=editable?button(page,'','figure pf-tx-entry',()=>openDesk('journal',row)):add(page,'div','figure pf-tx-entry');
          const who=add(line,'span','pf-entry-text'),name=row.merchant||ktUIText('Ohne Händlerangabe');
          add(who,'strong','',name);
          const text=[accountLabel(row.account),row.category,row.status==='booked'?null:status,reasonNames[row.review_reason]].filter(Boolean).join(' · ');
          add(who,'small','',text);
          const total=(row.amount>0?'+':'')+money(row.amount,row.currency);
          add(line,'strong','value',total);
          line.dataset.status=row.status;
          if(row.amount>0&&row.status==='booked')line.classList.add('pf-in');
          if(editable){
            line.setAttribute('aria-label',ktUIText('Buchung zuordnen · ')+name+' · '+displayTime(row.date)+' · '+text+' · '+total);
            line.append(window.pfIcon('chevron'));
          }
        }
        if(data.rows.length)add(page,'small','',(offset+1)+'–'+(offset+data.rows.length)+ktUIText(' von ')+data.total);
        const nav=add(page,'div','filters');
        if(offset)button(nav,ktUIText('Zurück'),'',()=>load(Math.max(0,offset-12)));
        if(offset+data.rows.length<data.total)button(nav,ktUIText('Weiter'),'',()=>load(offset+12));
      }
      function clearSearch(){
        serial++;pin={};source.value=defaultSource;
        report=null;summaryForReport();
        for(const f of [...Object.values(fields),min,max])f.value='';
        updateSource();page.replaceChildren();describe();
      }
      const drill=async args=>{
        clearSearch();source.value='ledger';updateSource();
        for(const [k,f] of Object.entries(fields))if(args[k]!=null){
          f.value=args[k];
          guard(f.value===String(args[k]),ktUIText('Der Filter passt nicht zum aktuellen Hauptbuch. Bitte die Übersicht neu laden.'));
        }
        if(args.min_amount!=null)min.value=(args.min_amount/100).toFixed(2);
        if(args.max_amount!=null)max.value=(args.max_amount/100).toFixed(2);
        if(args.report){
          guard(fixed.snapshot!=null&&fixed.cloud_snapshot!=null&&Number.isSafeInteger(args.net)&&
            typeof args.returnTo==='function',refresh);
          report={basis:args.report,group:args.group,net:args.net,count:args.count,returnTo:args.returnTo,back:args.back};
          summaryForReport();
        }
        await load(0);
      };
      const searchGo=button(controls,ktUIText('Anzeigen'),'primary',()=>load(0));
      button(controls,ktUIText('Zurücksetzen'),'link',()=>{clearSearch();return load(0)});
      query.addEventListener('keydown',e=>{if(e.key==='Enter'){e.preventDefault();query.blur();searchGo.click()}});
      for(const evt of ['input','change'])controls.addEventListener(evt,()=>{serial++;page.replaceChildren();describe()});
      const onOpenJournal=()=>page.children.length?undefined:load(0);
      const plan=box(ktUIText('Monatsbilanz & Planung'));
      add(plan,'small','',(automation?.office?ktUIText('Planungsstand · '):ktUIText('Letzte Übernahme · '))+displayTime(mac.generated,true)+ktUIText(' Uhr'));
      button(plan,ktUIText('Finanzplanung bearbeiten'),'primary',()=>openDesk('planning'));
      if(mac.stale||mac.cloud_revision<bank.revision)add(plan,'p','foot',ktUIText('Neue Bankdaten können in Budgets und Prognosen noch fehlen. Prüfe den letzten Abruf im Bereich „Prüfen“.'));
      for (const [iso,c] of Object.entries(mac.currencies)) {
        const months=Object.entries(c.months||{}).sort(([a],[b])=>b.localeCompare(a));
        if(!months.length && !c.budgets?.length && !c.goals?.length && !c.upcoming?.length && !c.review && !c.pending && !Number.isSafeInteger(c.total_debt))continue;
        const d=details(plan,iso+ktUIText(' · Auswertung'));
        d.open=iso==='EUR';
        add(d,'small','',[c.review+ktUIText(' zu prüfen'),c.pending+ktUIText(' vorgemerkt'),c.duplicates+ktUIText(' mögliche Dubletten')].join(' · '));
        for (const [month,m] of months) {
          figure(d,month,ktUIText('Ausgaben nach Erstattungen'),money(m.spending,iso));
          figure(d,ktUIText('Einnahmen'),ktUIText('Gebuchte Zuflüsse'),money(m.income,iso));
          const categories=details(d,ktUIText('Kategorien'));
          for(const [k,v] of Object.entries(m.categories||{}).sort((a,b)=>b[1]-a[1]))figure(categories,k,'',money(v,iso));
        }
        for(const b of c.budgets||[])figure(d,b.category,b.month+' · Budget '+money(b.limit,iso)+
          (b.carry_in!=null?ktUIText(' · inkl. Übertrag ')+money(b.carry_in,iso):''),money(Math.abs(b.remaining),iso)+(b.over?ktUIText(' über Limit'):ktUIText(' übrig')));
        if(!c.budgets?.length)add(d,'small','',ktUIText('Kein Monatsbudget hinterlegt.'));
        figure(d,ktUIText('Schulden'),ktUIText('Erfasste Konten und Karten'),money(c.total_debt,iso));
        const horizons=Object.entries(c.forecast||{});
        if(!horizons.some(([,v])=>Number.isSafeInteger(v.closing)))add(d,'p','',ktUIText('Für eine Liquiditätsprognose fehlen bestätigte Salden oder Planungsdaten.'));
        else if(!horizons.some(([,v])=>v.events>0))add(d,'p','',ktUIText('Für die nächsten 90 Tage sind keine Zahlungen geplant.'));
        else for(const [days,v] of horizons)figure(d,days+ktUIText(' Tage'),ktUIText('Geplanter Stand am ')+displayTime(v.through),money(v.closing,iso));
      }
      const recurring=details(plan,ktUIText('Abos & wiederkehrende Zahlungen'));
      for (const a of mac.subscriptions||[])figure(recurring,a.name,a.status==='confirmed'?ktUIText('Bestätigt'):ktUIText('Vorschlag'),money(a.planned??a.last_charge,a.currency));
      for (const a of mac.invoice_subscriptions||[])figure(recurring,a.name,ktUIText('Aus Belegen · prüfen'),money(a.last_charge,a.currency));
      if (!mac.subscriptions?.length && !mac.invoice_subscriptions?.length) add(recurring,'p','',ktUIText('Keine Vorschläge im letzten Planungsstand.'));
      button(plan,ktUIText('Belege abgleichen'),'',()=>openDesk('documents'));
      if(overview.status&&typeof window.pfReports==='function')window.pfReports({
        panels:{head,balances,plan,journal},overview,onOpenJournal,ui:{add,button,details,figure,money,displayTime,reasonNames,cloudRead,nextRead,accountLabel,prefs:fresh.prefs,
          accounts,appearance,title,balanceNote,kinds,cloudMail,statements,baseline:key=>editBalances(accounts,epoch,key)},
        loadQuestions:args=>readView('finance_transactions',{...args,...fixed},epoch),
        loadFlow:async args=>{
          const result=await readView('finance_cash_flow',args,epoch);
          guard(fixed.snapshot===result.snapshot&&fixed.cloud_snapshot===result.cloud_snapshot,refresh);
          return result;
        },drill,openDesk});
      design('private');
      head.querySelector('h1').focus({preventScroll:true});
    } catch(error) {
      if(epoch!==generation)return;
      conceal();
      throw error;
    }
  }

  function home() {
    const connected = state.accounts.filter(a => ms(a.expires) > Date.now() && a.failure!=='enable_consent').length;
    const recent = state.accounts.filter(a=>ms(a.expires)>Date.now() && a.last && !a.failure &&
      ms(a.last)<=Date.now()+300000&&Date.now()-ms(a.last)<=86400000&&a.issue!=='Abruf nicht bestätigt').length;
    const open = state.pending.reduce((n,p) => n + p.accounts.length, 0);
    const title = !state.registered ? ktUIText('Banken einrichten') : open ? ktUIText('Konten zuordnen') :
      state.waiting ? ktUIText('Freigabe läuft') : connected ? (connected === 1 ? ktUIText('Ein Konto verbunden') : connected + ktUIText(' Konten verbunden')) :
      state.accounts.length ? ktUIText('Verbindungen prüfen') : ktUIText('Lesezugriff freigeben');
    const top = hero(title, state.registered ? ktUIText('Enable Banking · Anwendung aktiv') : ktUIText('Kontozugriff'),
      !state.registered ? ktUIText('Anwendungs-ID einmalig hinterlegen. Wenn du deine Konten im Control Panel bereits hinzugefügt hast, verwende dieselbe Anwendung.') :
      open ? (open === 1 ? ktUIText('Ein Konto ist') : open + ktUIText(' Konten sind')) + ktUIText(' bereit. Du kannst direkt zuordnen.') :
      state.waiting ? ktUIText('Die Bank hat noch keine Bestätigung an Cumulus gesendet.') :
      state.accounts.length ? (state.accounts.length===1?(recent?ktUIText('Innerhalb der letzten 24 Stunden abgerufen.'):ktUIText('Kein bestätigter Abruf in den letzten 24 Stunden.')):
        ktUIText('In den letzten 24 Stunden abgerufen · ')+recent+ktUIText(' von ')+state.accounts.length+ktUIText(' Konten.'))+
        (connected?ktUIText(' Der Abruf läuft automatisch.'):ktUIText(' Bitte prüfe deine Freigaben.')) :
        ktUIText('Die Verknüpfung im Control Panel aktiviert die Anwendung. Die Bank gibt die Konten separat für Cumulus frei. Wähle dabei möglichst alle gewünschten Konten dieser Bank zusammen aus.'));
    if(connected && !open && !state.waiting && state.registered){
      top.classList.add('pf-ready');
      const providers=new Set(state.accounts.filter(a=>ms(a.expires)>Date.now()&&a.failure!=='enable_consent').map(a=>a.name));
      const date=new Intl.DateTimeFormat((globalThis.KonturLocale||'de-DE'),{timeZone:'Europe/Berlin',weekday:'long',day:'numeric',month:'long'}).format(new Date());
      top.querySelector('.kicker').textContent=date;
      top.querySelector('h1').textContent=connected===1?ktUIText('Ein Konto'):connected+ktUIText(' Konten');
      const description=top.querySelector('p');
      description.textContent=providers.size+ktUIText(' Anbieter');
      add(description,'span','pf-fresh',recent===state.accounts.length?
        ktUIText('Alle in den letzten 24 Std. abgerufen'):recent+ktUIText(' von ')+state.accounts.length+ktUIText(' in den letzten 24 Std. abgerufen'));
      const pending=state.accounts.filter(a=>ms(a.schedule?.next_run)>Date.now()&&a.failure!=='enable_consent').map(a=>ms(a.schedule.next_run));
      if(pending.length){
        const next=Math.min(...pending),same=pending.every(n=>Math.abs(n-next)<60000);
        add(top,'small','pf-next',(same?ktUIText('Nächster Versuch'):ktUIText('Frühester Versuch'))+ktUIText(' am ')+displayTime(next,true)+ktUIText(' Uhr'));
      }
    }
    if (!state.registered) button(top, ktUIText('Einrichtung starten'), 'primary', () => navigate('setup'));
    if (state.accounts.length && !open && !state.waiting) {
      button(top,ktUIText('Finanzübersicht öffnen'),'primary',openFinances);
      button(top,ktUIText('Status aktualisieren'),'hero-refresh',()=>reload(ktUIText('Status aktualisiert.')));
    }else if(state.accounts.length){
      button(top,ktUIText('Bestehende Konten ansehen'),'link',openFinances);
    }
    if (state.waiting) {
      const w = state.waiting;
      const next = box(w.name);
      add(next,'span','pill warn',ktUIText('Bestätigung ausstehend'));
      add(next,'p','',ktUIText('Schließe die Freigabe im offenen Bank-Tab ab und wechsle danach zurück zu Safari. Gültig bis ') + displayTime(w.deadline,true) + '.');
      button(next,ktUIText('Rückmeldung prüfen'),'primary',()=>reload());
      if (w.resumable) button(next,ktUIText('Freigabe fortsetzen'),'',()=>startConsent(w.country,w.name));
      button(next,ktUIText('Freigabe neu starten'),'link',async()=>{
        if (confirm(ktUIText('Nur wenn der ursprüngliche Tab nicht mehr funktioniert. Der alte Rücksprung wird ungültig. Fortfahren?'))) {
          await startConsent(w.country,w.name,{restart:true,renew:true});
        }
      });
    }
    if (state.lastFailure) {
      const warning = box(ktUIText('Rückmeldung der Bank'));
      add(warning,'p','',state.lastFailure === 'empty' ?
        ktUIText('Die Bank hat keine passenden Privatkonten übermittelt. Prüfe im Control Panel, ob genau diese Konten für deine Anwendung hinterlegt sind.') :
        state.lastFailure === 'cancelled' ? ktUIText('Die Freigabe wurde nicht bestätigt. Bestehende Verbindungen bleiben erhalten.') :
        ktUIText('Die Bankantwort ließ sich nicht zuordnen. Prüfe deine Konten, bevor du eine neue Freigabe startest.'));
    }
    for (const pending of state.pending) mapping(pending);
    const banksSeen = new Set();
    const manage = state.accounts.length ? details(workspace,ktUIText('Weitere Konten aus Freigaben suchen')) : workspace;
    if (manage !== workspace) manage.className='box compact-panel';
    for (const a of state.accounts) {
      if (!(ms(a.expires) > Date.now())) continue;
      const key = a.name+'/'+(a.country || '');
      if (banksSeen.has(key)) continue;
      banksSeen.add(key);
      const group = add(manage,'div','provider');
      add(group,'h3','',a.name);
      const linked = state.accounts.filter(b=>bankMatches(b,a.country,a.name));
      add(group,'small','',linked.map(b=>accountLabel(b.alias)+' · '+b.currency).join(' / '));
      const eligible = linked.filter(b=>b.lookup!==false && ms(b.expires)>Date.now());
      for (const entry of eligible) {
        button(group,eligible.length===1?ktUIText('Weitere Konten suchen'):ktUIText('Freigabe prüfen · ')+accountLabel(entry.alias),'',()=>discover(entry.alias));
      }
    }
    if (state.registered && !state.waiting) {
      const choose = async () => { selectedAlias = ''; navigate('banks'); await loadBanks(); };
      const area = open || state.accounts.length ? workspace : top;
      button(area, open || state.accounts.length ? ktUIText('Weitere Bank freigeben') : ktUIText('Bank auswählen'), 'primary', choose);
    }
    if(state.registered && !state.waiting && !open && !state.accounts.length) {
      const help=box(ktUIText('Schon bei Enable Banking verknüpft?'));
      add(help,'p','',ktUIText('Deine hinterlegten Konten bleiben dort erhalten. Das Control Panel übergibt Cumulus keine Kontoliste. Nach der Freigabe hier erscheinen die Konten automatisch zur Auswahl.'));
      link(help,ktUIText('Erklärung von Enable Banking'),'https://enablebanking.com/docs/api/linked-accounts/');
    }
    const missing = state.aliases.filter(e=>!state.accounts.some(a=>a.alias===e.alias));
    const accounts = box(state.accounts.length ? ktUIText('Verbundene Konten') : ktUIText('Vorbereitete Kontonamen'));
    accounts.classList.add('pf-bank-list');
    if (!state.accounts.length) add(accounts,'small','',ktUIText('Diese Namen sind für die Zuordnung vorbereitet. Sie stammen aus deiner Finanzübersicht.'));
    if (!state.aliases.length) add(accounts, 'p', '', ktUIText('Noch keine Konten zur Zuordnung hinterlegt.'));
    for (const alias of state.aliases) {
      const a = state.accounts.find(item => item.alias === alias.alias);
      if (state.accounts.length && !a) continue;
      const expiry = a && ms(a.expires);
      const days = expiry ? Math.ceil((expiry - Date.now()) / 86400000) : 0;
      const row = add(accounts, 'div', 'item');
      const profile=appearance(alias.alias);
      const institution=window.pfInstitutionName?.(a,alias.alias);
      const brand=profile?.name||institution||label(alias.alias);
      if(!window.pfBankBadge?.(row,a,alias.alias,alias.kind,profile)){
        if(profile&&window.pfBadge)window.pfBadge(row,profile);
        else add(row,'span','account-badge',brand.slice(0,2).toUpperCase()).setAttribute('aria-hidden','true');
      }
      const info = add(row, 'div', 'info');
      add(info, 'h3', '', brand);
      const type=({SVGS:ktUIText('Sparen'),CACC:ktUIText('Zahlungskonto'),CARD:ktUIText('Karte'),LOAN:ktUIText('Darlehen')})[a?.accountType]||kinds[alias.kind]||alias.kind;
      add(info, 'small', 'pf-bank-type', type + ' · ' + alias.currency);
      const short=alias.alias.toLowerCase().replace(/[-_]/g,' ');
      const clean=brand.toLowerCase();
      if(clean!==short&&clean+' '+alias.currency.toLowerCase()!==short){
        const aliasLabel=profile&&alias.alias===alias.alias.split(/[_-]/)[0]?label(alias.alias):alias.alias;
        if(aliasLabel!==brand)add(info,'small','pf-bank-alias',aliasLabel+' · '+alias.currency+(a?.accountType==='SVGS'?ktUIText(' · Sparen'):''));
      }
      if (a) {
        const tag = !expiry ? ktUIText('Frist offen') : days <= 0 ? ktUIText('Abgelaufen') : days <= 14 ? ktUIText('Bald fällig') :
          a.issue==='Abruf nicht bestätigt' ? ktUIText('Abruf prüfen') : !a.last ? ktUIText('Erster Abruf ausstehend') :
          Date.now()-ms(a.last)>86400000 ? ktUIText('Abruf veraltet') : a.ambiguousDirection ? ktUIText('Umsätze prüfen') :
          a.issue==='Saldo prüfen' ? (a.balanceTypes?.some(t=>['ITAV','CLAV'].includes(t))?ktUIText('Verfügbarer Betrag'):ktUIText('Umsätze ohne Buchsaldo')) :
          (a.issue && ktUIText(a.issue)) || ktUIText('Aktiv');
        if(tag===ktUIText('Aktiv'))row.dataset.level='ok';
        add(info, 'span', 'pill ' + ([ktUIText('Aktiv'),ktUIText('Verfügbarer Betrag'),ktUIText('Umsätze ohne Buchsaldo')].includes(tag) ? 'good' : 'warn'), tag);
      } else add(info, 'span', 'pill', ktUIText('Vorbereitet'));
      if (state.registered && !state.waiting && (a ? days <= 14 || a.failure==='enable_consent' : !open)) {
        const b = button(row, a ? ktUIText('Erneuern') : ktUIText('Verbinden'), 'compact', async () => {
          selectedAlias = alias.alias;
          navigate('banks');
          await loadBanks();
        });
        b.setAttribute('aria-label', alias.alias + (a ? ktUIText(' erneuern') : ktUIText(' verbinden')));
      }
      if (a) {
        const detail = details(row, (a.schedule?ktUIText('Abrufplan · '):'')+ktUIText('Freigabe bis ') + displayTime(a.expires));
        const summary=detail.querySelector('summary');
        summary.setAttribute('aria-label',brand+' · '+summary.textContent);
        const labelText=summary.textContent;summary.replaceChildren();
        add(summary,'span','',labelText);
        add(detail, 'p', '', a.name + ' · ' + (a.last ? ktUIText('Letzter Abruf am ') + displayTime(a.last, true) : ktUIText('Erster Abruf ausstehend')));
        const planned=nextRead(a.schedule);
        if(planned)add(detail,'p','',planned);
        if (a.ambiguousDirection) add(detail,'p','',ktUIText('Zeilen mit unklarer Buchungsrichtung sind ausgenommen. Bitte mit dem Auszug vergleichen.'));
        if (a.excluded) add(detail,'p','',ktUIText('Andere oder unklare Währungen sind ausgenommen.'));
        if (a.issue==='Saldo prüfen') add(detail,'p','',ktUIText('Kein datierter Buchsaldo. Die Verbindung bleibt aktiv. Eine neue Freigabe ist dafür nicht erforderlich.'));
        else if (a.issue==='Abruf nicht bestätigt') add(detail,'p','',a.failure==='enable_consent' ?
          ktUIText('Bitte die Freigabe bei der Bank prüfen.') : ktUIText('Der letzte Abruf ist fehlgeschlagen. Bitte den nächsten zulässigen Versuch prüfen.'));
        else if (a.issue && !a.ambiguousDirection) add(detail,'p','',ktUIText(a.issue));
        add(detail, 'p', '', ktUIText('Trennen beendet den Abruf für diesen Alias. Gespeicherte Daten bleiben erhalten. Die Freigabe zusätzlich bei der Bank oder bei Enable Banking widerrufen.'));
        button(detail, ktUIText('Verbindung trennen'), 'link danger', async () => {
          if (confirm(ktUIText('Abruf für ') + alias.alias + ktUIText(' beenden? Bereits gespeicherte Daten bleiben erhalten.'))) {
            await change('disconnect', {alias:alias.alias}, ktUIText('Abruf beendet. Die Freigabe bitte auch bei der Bank widerrufen.'));
          }
        });
      }
    }
    if (state.accounts.length && missing.length) {
      const other = details(accounts,ktUIText('Weitere vorbereitete Kontonamen'));
      add(other,'p','',missing.map(a=>accountLabel(a.alias)+' · '+a.currency).join(' / '));
    }
    if(state.accounts.some(a=>a.schedule))add(accounts,'small','pf-bank-note',ktUIText('Berliner Zeit. „Status aktualisieren“ lädt den gespeicherten Stand.'));
    const files = box(ktUIText('Abrechnungen & Zusatzdaten'));
    files.classList.add('pf-home-files');
    add(files, 'p', '', 'Advanzia · EVENTIM Mastercard Gold');
    add(files, 'small', '', ktUIText('iCloud-Abruf ') + (state.mail ? ktUIText('aktiv') : ktUIText('aus')) + ' · ' + state.statements+ktUIText(' im Eingang'));
    if (state.mail&&state.mailIssue) add(files, 'span', 'pill warn', ktUIText('Mailabruf prüfen'));
    if(typeof state.paypal==='boolean'){
      add(files,'small','',ktUIText('PayPal-Zusatzdaten · ')+cloudRead(state.paypal,state.paypalLast,state.paypalIssue,state.paypalMatches));
    }
    button(files, ktUIText('Abrechnung oder Mailabruf'), '', () => navigate('files'));
    const actions = add(workspace, 'div', 'links');
    if(!state.accounts.length || open || state.waiting) button(actions, ktUIText('Status aktualisieren'), 'link', () => reload(ktUIText('Status aktualisiert.')));
    if (state.registered) button(actions, ktUIText('Einrichtung'), 'link', () => navigate('setup'));
    add(workspace, 'p', 'foot', ktUIText('Stand ') + displayTime(state.now, true) + ktUIText(' · Nur Kontoinformationen. Keine Zahlungen.'));
  }

  function extraAlias(card, pending, account) {
    const entry = details(card, ktUIText('Weiteres Konto hinzufügen · ') + account.currency);
    add(entry, 'p', '', ktUIText('Für ein zusätzliches Konto oder eine weitere Währung einen eindeutigen Alias anlegen. Für bereits erfasste Konten denselben Alias und Kontotyp verwenden.'));
    const caption = add(entry, 'label', '', ktUIText('Neuer Alias'));
    const name = add(caption, 'input');
    name.type = 'text';
    name.autocomplete = 'off';
    name.spellcheck = false;
    name.setAttribute('autocorrect', 'off');
    name.setAttribute('autocapitalize', 'none');
    name.placeholder = ktUIText('z. B. reisekonto_') + account.currency.toLowerCase();
    add(entry, 'small', '', ktUIText('2 bis 48 Zeichen, beginnend mit einem Kleinbuchstaben. Erlaubt sind a–z, 0–9, Bindestrich und Unterstrich. Keine Namen, Kontonummern oder Zugangsdaten verwenden.'));
    const kindField = add(add(entry, 'label', '', ktUIText('Kontotyp')), 'select');
    kindField.add(new Option(ktUIText('Bitte auswählen'), ''));
    for (const [code, title] of Object.entries(kinds)) kindField.add(new Option(title, code));
    add(entry, 'small', '', ktUIText('Nach dem Anlegen die Konten oben einzeln zuordnen. Bisherige Auswahlen werden zurückgesetzt.'));
    button(entry, ktUIText('Alias anlegen'), '', async () => {
      const alias = name.value;
      const kind = kindField.value;
      guard(/^[a-z][a-z0-9_-]{1,47}$/.test(alias) && !/\d{5}/.test(alias) && !reserved.has(alias),
            ktUIText('Bitte einen gültigen Alias mit höchstens vier Ziffern in Folge wählen.'));
      guard(!state.aliases.some(a => a.alias === alias), ktUIText('Dieser Alias existiert bereits. Bitte oben auswählen oder einen anderen Alias verwenden.'));
      guard(Object.hasOwn(kinds, kind) && currencies.has(account.currency), ktUIText('Bitte den passenden Kontotyp wählen.'));
      await change('alias', {id:pending.id, index:account.index, alias, kind},
                   ktUIText('Alias angelegt. Bitte die Konten jetzt zuordnen und die Auswahl speichern.'));
    });
  }

  function mapping(pending) {
    const card = box(ktUIText('Konten zuordnen'));
    card.id = 'pending-'+pending.id;
    add(card,'span','pill good',pending.name+ktUIText(' · Freigabe erhalten'));
    add(card,'p','',ktUIText('Ordne alle gewünschten Konten gemeinsam zu. Übersprungene Konten bleiben bis zum Ablauf der Freigabe oder bis zum Verwerfen verfügbar. Nur eindeutige Zuordnungen bestätigen.'));
    if(pending.expires)add(card,'small','',ktUIText('Freigabe bis ')+displayTime(pending.expires,true));
    const selectors = [];
    for (const account of pending.accounts) {
      const wallet = pending.name==='PayPal' && account.currency==='XXX';
      const hint = account.hint || ktUIText('Konto ') + (account.index + 1);
      const label = add(card, 'label', '', wallet ? ktUIText('PayPal · Währung je Betrag') :
        hint.includes(account.currency) ? hint : hint + ' · ' + account.currency);
      const select = add(label, 'select');
      const allowed = currencies.has(account.currency);
      const aliases = wallet ? state.aliases.filter(a=>a.alias==='paypal' && a.kind==='wallet' && a.currency==='EUR') :
        allowed ? state.aliases.filter(a => a.currency === account.currency) : [];
      select.add(new Option(aliases.length ? ktUIText('Überspringen') : ktUIText('Kein passender Alias'), ''));
      for (const a of aliases) select.add(new Option(wallet ? 'PayPal · Wallet · EUR' : accountLabel(a.alias) + ' · ' + (kinds[a.kind] || a.kind), a.alias));
      if(wallet && pending.accounts.length===1 && aliases.length===1) select.value='paypal';
      if (!aliases.length) select.disabled = true;
      selectors.push({index:account.index, select});
      if (wallet) add(card,'small','',aliases.length ?
        ktUIText('Nur Beträge mit der Währung EUR werden der PayPal-Wallet zugeordnet. Andere und unklare Währungen werden ausgelassen. Es wird nichts umgerechnet.') :
        ktUIText('Die vorbereitete PayPal-Wallet in EUR fehlt. Lass diese Freigabe bestehen.'));
      else if (!allowed) add(card, 'small', '', ktUIText('Diese Währung wird für den Abruf noch nicht unterstützt.'));
      else if (state.aliases.length < 50) extraAlias(card, pending, account);
    }
    const save = button(card, ktUIText('Zuordnung speichern'), 'primary', async () => {
      const assignments = selectors.filter(x => x.select.value).map(x => ({index:x.index, alias:x.select.value}));
      guard(assignments.length > 0, ktUIText('Bitte mindestens ein Konto zuordnen.'));
      guard(new Set(assignments.map(a => a.alias)).size === assignments.length, ktUIText('Jeden Alias nur einmal verwenden.'));
      await change('map', {id:pending.id, assignments}, ktUIText('Konten zugeordnet. Den ersten Abruf bitte mit der Bank vergleichen.'));
    });
    if (selectors.every(x=>x.select.disabled)) save.disabled = true;
    button(card, ktUIText('Zuordnung verwerfen'), 'link danger', async () => {
      if (confirm(ktUIText('Diese ausstehende Zuordnung verwerfen? Die Freigabe bei der Bank bleibt davon unabhängig.'))) {
        await change('discard', {id:pending.id}, ktUIText('Zuordnung verworfen.'));
      }
    });
  }

  function setup() {
    hero('Enable Banking', state.registered ? ktUIText('Registriert') : ktUIText('Einmalige Einrichtung'),
      ktUIText('Nur für deine eigenen Privatkonten. Bei einem Preis, Geschäftsvertrag oder Zahlungsrechten bitte abbrechen.'));
    const cert = box(ktUIText('Öffentliches Zertifikat'), 1);
    add(cert, 'p', '', ktUIText('Kopiere den vollständigen Text in Feld 5 „Public certificate in PEM format“ bei Enable Banking. Die erste und letzte Zeile gehören dazu.'));
    function certificate() {
      guard(typeof state.cert === 'string' && /^-----BEGIN CERTIFICATE-----\r?\n[A-Za-z0-9+\/=\r\n]+\r?\n-----END CERTIFICATE-----\s*$/.test(state.cert),
        ktUIText('Kein gültiges öffentliches Zertifikat vorhanden.'));
      return state.cert;
    }
    const hint = el('small');
    hint.setAttribute('role', 'status');
    const manual = el('textarea', 'pem');
    manual.setAttribute('aria-label', ktUIText('Öffentliches Zertifikat im PEM-Format'));
    manual.readOnly = true;
    manual.spellcheck = false;
    manual.rows = 6;
    manual.hidden = true;
    button(cert, ktUIText('PEM kopieren'), 'primary', async () => {
      const pem = certificate();
      try {
        await navigator.clipboard.writeText(pem);
        manual.hidden = true;
        manual.value = '';
        hint.textContent = ktUIText('Zertifikat kopiert. Jetzt in Feld 5 einfügen.');
      } catch {
        manual.value = pem;
        manual.hidden = false;
        hint.textContent = ktUIText('Text lange berühren, „Alles auswählen“ und „Kopieren“ wählen.');
        manual.focus();
        manual.select();
        manual.setSelectionRange(0, manual.value.length);
      }
    });
    cert.append(hint, manual);
    button(cert, ktUIText('Zertifikat laden (.crt)'), 'link', () => {
      const url = URL.createObjectURL(new Blob([certificate()], {type:'application/octet-stream'}));
      const a = el('a');
      a.href = url;
      a.download = 'kontur.crt';
      cert.append(a);
      a.click();
      a.remove();
      setTimeout(() => URL.revokeObjectURL(url), 60000);
    });
    const app = box(ktUIText('Anwendung registrieren'), 2);
    add(app, 'p', '', ktUIText('Hinterlege im Control Panel diese Rückleitungsadresse als „Redirect URL“.'));
    add(app, 'code', 'callback', state.callback);
    const copied = el('small');
    copied.setAttribute('role', 'status');
    button(app, ktUIText('Adresse kopieren'), 'link', async () => {
      try { await navigator.clipboard.writeText(state.callback); copied.textContent = ktUIText('Rückleitungsadresse kopiert.'); }
      catch { throw new UserError(ktUIText('Zum manuellen Kopieren die Rückleitungsadresse lange berühren.')); }
    });
    app.append(copied);
    add(app, 'p', '', ktUIText('Für „Production“ sind auch eine Beschreibung, deine erreichbare E-Mail-Adresse für Datenschutzfragen und beide folgenden URLs erforderlich. Prüfe die Texte vor der Registrierung.'));
    for (const [label, route, title] of [['Privacy URL', '/privacy', ktUIText('Datenschutzhinweise lesen')], ['Terms URL', '/terms', ktUIText('Nutzungsbedingungen lesen')]]) {
      const url = API + route;
      const entry = add(app, 'div');
      link(entry, title, url);
      add(entry, 'code', 'callback', url);
      const feedback = el('small');
      feedback.setAttribute('role', 'status');
      button(entry, label + ktUIText(' kopieren'), 'link', async () => {
        try { await navigator.clipboard.writeText(url); feedback.textContent = label + ktUIText(' kopiert.'); }
        catch { feedback.textContent = ktUIText('Zum Kopieren die URL lange berühren.'); }
      });
      entry.append(feedback);
    }
    const steps = add(app, 'ol');
    for (const line of [
      ktUIText('Im Control Panel anmelden und unter „Applications“ eine Anwendung für „Production“ anlegen.'),
      ktUIText('Nur Kontoinformationen (AIS) für eigene Privatkonten wählen. Zuerst die Rückleitungsadresse einfügen. Danach oben „PEM kopieren“ wählen und den Text in Feld 5 einfügen.'),
      ktUIText('Mit „Activate by linking accounts“ nur deine eigenen Konten für die eingeschränkte Anwendung zulassen. Die Application ID kopieren und hierher zurückkehren.')
    ]) add(steps, 'li', '', line);
    link(app, ktUIText('Control Panel öffnen'), PANEL);
    const finish = box(ktUIText('Anwendung verknüpfen'), 3);
    if (state.registered) {
      add(finish, 'p', '', ktUIText('Die Application ID ist hinterlegt. Für die Freigabe der einzelnen Banken zur Übersicht wechseln.'));
      button(finish, ktUIText('Zur Übersicht'), 'primary', () => show('home'));
      return;
    }
    const uuid = input(finish, 'Application ID (UUID)', 'text', 'kid');
    uuid.maxLength = 40;
    add(finish, 'small', '', ktUIText('Die ID steht bei deiner Anwendung. Keine Schlüssel oder Bankdaten eingeben.'));
    button(finish, ktUIText('Anwendung verknüpfen'), 'primary', async () => {
      const kid = uuid.value.trim().toLowerCase();
      guard(/^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/.test(kid), ktUIText('Bitte die vollständige Application ID aus dem Control Panel einfügen.'));
      await change('register', {kid}, ktUIText('Anwendung verknüpft. Jetzt die gewünschte Bank verbinden.'));
    });
  }

  function banks() {
    hero(ktUIText('Bank auswählen'), selectedAlias || ktUIText('Neue Verbindung'),
      ktUIText('Wähle den exakten Eintrag der Bank. Die persönliche Freigabe öffnet sich im selben Safari-Tab.'));
    const region = box(ktUIText('Bankverzeichnis'));
    const row = add(region, 'div', 'country');
    const field = add(row, 'label', '', ktUIText('Land'));
    const country = add(field, 'input');
    country.id = 'country';
    country.value = 'DE';
    country.maxLength = 2;
    country.autocomplete = 'off';
    country.setAttribute('autocapitalize', 'characters');
    button(row, ktUIText('Liste laden'), '', loadBanks);
    add(region, 'small', '', ktUIText('Zweistelliger Ländercode der Bank, zum Beispiel DE oder LU.'));
    const results = add(region, 'div');
    results.id = 'results';
    country.addEventListener('input', () => results.replaceChildren());
    add(workspace, 'p', 'foot', ktUIText('Keine passende Bank? Erst die hinterlegten Konten im Control Panel prüfen. Für Advanzia ist auch der Abrechnungsimport verfügbar.'));
  }
  async function loadBanks() {
    const country = $('country').value.toUpperCase().trim();
    guard(/^[A-Z]{2}$/.test(country), ktUIText('Bitte einen zweistelligen Ländercode eingeben.'));
    const results = $('results');
    results.replaceChildren(el('p', '', ktUIText('Bankverzeichnis wird geladen …')));
    let data;
    try { data = await api('banks', {country}); }
    finally { results.replaceChildren(); }
    if (!results.isConnected || $('country').value.toUpperCase().trim() !== country) return;
    guard(Array.isArray(data.names));
    const names = Array.from(new Set(data.names.filter(name => typeof name === 'string' && name.trim())));
    if (!names.length) { add(results, 'p', '', ktUIText('Für dieses Land sind keine Banken verfügbar.')); return; }
    const search = input(results, ktUIText('Bank suchen'), 'search', 'filter');
    search.placeholder = ktUIText('Name der Bank');
    if (selectedAlias) {
      const preferred = label(selectedAlias);
      if (names.some(name => name.toLowerCase().includes(preferred.toLowerCase()))) search.value = preferred;
    }
    const list = add(results, 'div');
    list.id = 'catalogue';
    function draw() {
      list.replaceChildren();
      const matches = names.filter(name => name.toLowerCase().includes(search.value.toLowerCase().trim()));
      if (!matches.length) add(list, 'p', '', ktUIText('Kein Treffer. Prüfe die Schreibweise oder das Land.'));
      for (const name of matches.slice(0, 25)) {
        const choice = button(list, '', '', () => {
          list.replaceChildren();
          add(list, 'h3', '', name);
          const pending = state.pending.find(p=>bankMatches(p,country,name));
          const existing = state.accounts.filter(a=>bankMatches(a,country,name) && ms(a.expires)>Date.now());
          if (pending) {
            add(list, 'p', '', ktUIText('Es gibt eine offene Zuordnung für diese Bank.'));
            button(list,ktUIText('Zur Zuordnung'),'primary',()=>{
              show('home');
              $('pending-'+pending.id)?.scrollIntoView({block:'start'});
            });
          }
          if (existing.length) {
            for (const a of existing) button(list,ktUIText('Weitere Konten prüfen · ')+a.alias,'',()=>discover(a.alias));
          }
          const renew = !!pending || existing.length>0;
          add(list, 'p', '', renew ?
            ktUIText('Nur für eine andere Anmeldung, eine abgelaufene Freigabe oder bisher nicht freigegebene Konten erneut zur Bank wechseln.') :
            ktUIText('Wähle bei der Bank möglichst alle gewünschten Konten zusammen aus. Danach kehrst du zur Zuordnung zurück.'));
          button(list, renew ? ktUIText('Neue Freigabe starten') : ktUIText('Zur Bankfreigabe'), renew ? 'link' : 'primary', async () => {
            if(renew&&!confirm(ktUIText('Eine neue persönliche Bankfreigabe starten? Bereits freigegebene Konten kannst du oben prüfen.')))return;
            await startConsent(country,name,{renew});
          });
          button(list, ktUIText('Andere Bank wählen'), 'link', draw);
          list.scrollIntoView({block:'nearest'});
        });
        choice.setAttribute('aria-label', name);
        add(choice, 'span', '', name);
      }
      if (matches.length > 25) add(list, 'small', '', ktUIText('Die ersten 25 Treffer. Für weitere Banken den Suchbegriff verfeinern.'));
    }
    search.addEventListener('input', draw);
    draw();
  }
  async function pdfData(file) {
    guard(file && /\.pdf$/i.test(file.name) && file.size > 4 && file.size <= 2 * 1024 ** 2,
          ktUIText('Bitte eine PDF-Datei bis 2 MiB auswählen.'));
    const header = await file.slice(0, 5).text();
    guard(header === '%PDF-', ktUIText('Die Datei ist kein unterstütztes PDF.'));
    return new Promise((resolve, reject) => {
      const r = new FileReader();
      r.onload = () => resolve(String(r.result).split(',')[1]);
      r.onabort = r.onerror = () => reject(new UserError(ktUIText('Die Datei konnte nicht gelesen werden.')));
      r.readAsDataURL(file);
    });
  }
  function statements() {
    hero(ktUIText('Belege & Abrechnungen'), ktUIText('Privat'), ktUIText('Belege zuordnen und die Abrufe für Karten und PayPal verwalten.'));
    const files=box(ktUIText('Meine Belege'));
    add(files,'p','',ktUIText('Rechnungen, Gutschriften und Fotos mit gebuchten Umsätzen abgleichen.'));
    button(files,ktUIText('Belege verwalten'),'primary',()=>openDesk('documents'));
    const manual = box(ktUIText('Advanzia · PDF einreichen'));
    add(manual, 'p', '', ktUIText('Die originale Kartenabrechnung aus „Dateien“ auswählen. Höchstens 2 MiB pro Datei.'));
    const file = input(manual, ktUIText('Kartenabrechnung'), 'file', 'pdf');
    file.accept = '.pdf,application/pdf';
    button(manual, ktUIText('PDF hochladen'), 'primary', async () => {
      const pdf = await pdfData(file.files?.[0]);
      file.value = '';
      await change('upload', {pdf}, ktUIText('Abrechnung eingereicht. Der Eingang bestätigt noch keine Buchung.'));
    });
    const mail = box(ktUIText('Advanzia · iCloud-Abruf'));
    add(mail, 'small', state.mail&&state.mailIssue?'review-note':'', cloudRead(state.mail,state.mailLast,state.mailIssue));
    add(mail, 'p', '', ktUIText('Supabase sucht ohne Mac im iCloud-Eingang der letzten 45 Tage nach Abrechnungen der EVENTIM Mastercard Gold. Das App-Passwort erlaubt technisch einen breiteren IMAP-Zugriff auf dein Postfach.'));
    if (state.mail) {
      add(mail, 'p', '', ktUIText('Nach dem Abschalten auch das App-Passwort bei Apple widerrufen und beide Einträge im Vault entfernen.'));
      button(mail, ktUIText('Mailabruf deaktivieren'), 'link danger', async () => {
        if (confirm(ktUIText('Den automatischen Abruf der Abrechnungen ausschalten?'))) {
          await change('mail', {enabled:false}, ktUIText('Abruf deaktiviert. Das App-Passwort bitte auch bei Apple widerrufen.'));
        }
      });
    } else {
      const steps = add(mail, 'ol');
      add(steps, 'li', '', ktUIText('Im Apple Account unter „Anmeldung und Sicherheit“ ein eigenes anwendungsspezifisches Passwort erstellen.'));
      const line = add(steps, 'li', '', ktUIText('Im Supabase Vault zwei Geheimnisse anlegen. '));
      add(line, 'code', '', 'pf_mail_user');
      line.append(ktUIText(' enthält deinen iCloud-Mail-Login, '));
      add(line, 'code', '', 'pf_mail_password');
      line.append(ktUIText(' ausschließlich das eigens erstellte anwendungsspezifische Passwort. Das normale Apple-Passwort bleibt bei Apple.'));
      link(mail, ktUIText('Vault öffnen'), VAULT);
      add(mail, 'small', '', vaultPath);
      const agree = add(mail, 'label', 'consent');
      const checkbox = add(agree, 'input');
      checkbox.type = 'checkbox';
      agree.append(ktUIText('Ich habe beide Werte im Vault hinterlegt und möchte den Abruf aktivieren.'));
      button(mail, ktUIText('Mailabruf aktivieren'), '', async () => {
        guard(checkbox.checked, ktUIText('Bitte zuerst die beiden Einträge im Vault anlegen und den Abruf bestätigen.'));
        await change('mail', {enabled:true}, ktUIText('Abruf aktiviert. Den ersten erfolgreichen Eingang bitte prüfen.'));
      });
    }
    if(typeof state.paypal!=='boolean')return;
    const paypal=box(ktUIText('PayPal-Zusatzdaten'));
    add(paypal,'small',state.paypal&&state.paypalIssue?'review-note':'',
      cloudRead(state.paypal,state.paypalLast,state.paypalIssue,state.paypalMatches));
    add(paypal,'p','',ktUIText('Der Umsatzabruf über Enable Banking läuft unabhängig davon. PayPal kann zu passenden Buchungen zusätzliche Angaben zur Zahlungsart liefern.'));
    if(state.paypal){
      add(paypal,'p','',ktUIText('Nach dem Abschalten kannst du den Zugriff bei PayPal widerrufen und die beiden Zusatzschlüssel im Vault löschen.'));
      button(paypal,ktUIText('PayPal-Zusatzdaten deaktivieren'),'link danger',async()=>{
        if(confirm(ktUIText('Nur den PayPal-Zusatzabruf ausschalten? Die Bankverbindung bleibt bestehen.'))){
          await change('paypal',{enabled:false},ktUIText('PayPal-Zusatzabruf deaktiviert. Die Bankverbindung bleibt bestehen.'));
        }
      });
    }else{
      const steps=add(paypal,'ol');
      add(steps,'li','',ktUIText('Nur für ein bestehendes PayPal-Geschäftskonto mit kostenfreiem Zugriff auf „Transaction Search“. Falls keine App mit reinen Leserechten verfügbar ist, lass den Zusatzabruf aus.'));
      const line=add(steps,'li','',ktUIText('Im Supabase Vault zwei Geheimnisse anlegen. '));
      add(line,'code','','pf_paypal_client');
      line.append(ktUIText(' enthält die Live-Client-ID, '));
      add(line,'code','','pf_paypal_secret');
      line.append(ktUIText(' das zugehörige Client-Secret. Keine Zahlungs- oder Schreibrechte freigeben.'));
      link(paypal,ktUIText('Vault für PayPal öffnen'),VAULT);
      add(paypal,'small','',vaultPath);
      const agree=add(paypal,'label','consent');
      const checkbox=add(agree,'input');
      checkbox.type='checkbox';
      agree.append(ktUIText('Die Schlüssel liegen im Vault und erlauben ausschließlich lesenden Zugriff auf „Transaction Search“.'));
      button(paypal,ktUIText('PayPal-Zusatzdaten aktivieren'),'',async()=>{
        guard(checkbox.checked,ktUIText('Bitte zuerst die Vault-Einträge und die reinen Leserechte bestätigen.'));
        await change('paypal',{enabled:true},ktUIText('PayPal-Zusatzabruf aktiviert. Bitte den ersten erfolgreichen Abruf prüfen.'));
      });
    }
  }

  window.addEventListener('popstate', () => {
    if(privateView()){note();conceal();return}
    if (state && checkExpiry() && !busy) { note(); show('home'); }
  });
  window.addEventListener('pagehide', () => {
    clearPicker();viewGrant='';
    forgetVersion();
    clearTimeout(hideTimer); generation++;
    activeRequest?.abort();
    $('pair').reset();
    state = null;
    workspace.replaceChildren();
    workspace.hidden=logout.hidden=true;
    design('login');
    note();
  });
  window.addEventListener('pageshow', event => {
    if (!event.persisted) return;
    navigating = false;
    if (getSession()) run(openSession);
    else lock();
  });
  document.addEventListener('visibilitychange', () => {
    if(document.hidden && privateView()) {
      const x=chooser;
      if(x&&x.epoch===generation&&currentView==='desk'&&x.el.isConnected&&!busy&&Date.now()-x.started<6000){
        x.suspended=true;x.el.hidden=true;document.body.append(x.el);
        note();conceal();x.returnTo=generation;
      }else{clearPicker();conceal()}
      return;
    }
    if(!document.hidden&&chooser?.suspended&&chooser?.file){resumePicker();return}
    if (!document.hidden && state && checkExpiry() && !busy && !navigating &&
        currentView === 'home' && !state.pending.length && state.waiting) run(()=>reload());
  });
  globalThis.KonturInterface?.connect(()=>{
    if(busy||navigating||activeRequest||document.hidden||workspace.querySelector('[data-kt-handover]')){
      note(ktUIText('Bitte zuerst den laufenden Vorgang abschließen.'),'warn');return false;
    }
    if(login.hidden===false&&$('code').value.length)return confirm(ktUIText('Beim Sprachwechsel wird diese Ansicht neu geladen. Offene Eingaben gehen verloren. Fortfahren?'));
    if(!leaveEditor())return false;
    if(currentView!=='home' && !workspace.hidden && workspace.querySelector('form,input,textarea') &&
       !workspace.querySelector('[data-pf-dirty],.pm-editor,.pm-actions:not([hidden])') &&
       !confirm(ktUIText('Beim Sprachwechsel wird diese Ansicht neu geladen. Offene Eingaben gehen verloren. Fortfahren?')))return false;
    return true;
  });

  $('pair').querySelector('a').after(el('small', '', vaultPath));
  if (self !== top || location.protocol !== 'https:') {
    note(ktUIText('Für die Anmeldung die geschützte Seite direkt in einem eigenen Safari-Tab öffnen.'), 'warn');
    return;
  }
  if (getSession()) run(openSession);
  else lock();
})();
