'use strict';
var ktUIText=globalThis.KonturText || String;
(() => {
  // All graphics are built locally. Only the active workspace contains account information.
  const strokes = {
    agents:'M8 6a3 3 0 1 1-6 0 3 3 0 1 1 6 0M22 6a3 3 0 1 1-6 0 3 3 0 1 1 6 0M15 18a3 3 0 1 1-6 0 3 3 0 1 1 6 0M8 6h8M6.5 8.6l4 6.8m7-6.8-4 6.8',
    home:'M3 10 12 3l9 7v9a2 2 0 0 1-2 2h-4.2v-7H9.2v7H5a2 2 0 0 1-2-2Z',
    bank:'M2 8 12 3l10 5v1H2Zm3 4v5m4.7-5v5m4.6-5v5m4.7-5v5M3 20h18',
    wallet:'M20 11V8H6a2.5 2.5 0 0 1-.4-5H18v5M3.5 5.5V18a3 3 0 0 0 3 3H20v-5m1 0h-5a2.5 2.5 0 0 1 0-5h5Zm-4.5-2.5h.1',
    chart:'M11 3a9 9 0 1 0 10 10H11Zm4 0v6h6a7.5 7.5 0 0 0-6-6Z',
    transfer:'M3 7.5h17l-4-4m5 13H4l4 4',
    arrow:'M4 12h16m-6-6 6 6-6 6',
    external:'M5 19 19 5M7 5h12v12',
    chevron:'M9 5l7 7-7 7',
    lock:'M7 10V7a5 5 0 1 1 10 0v3M6 10h12a2 2 0 0 1 2 2v7a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2v-7a2 2 0 0 1 2-2Zm6 4.5v2',
    shield:'M12 2 3.8 5.2V11c0 5.3 4.6 9.2 8.2 10.9 3.6-1.7 8.2-5.6 8.2-10.9V5.2Zm-3.7 9.7 2.5 2.5 5.1-5.1',
    check:'M3.5 12.2 9 17.7 20.5 6.2',
    calendar:'M7 2v4m10-4v4M5 4h14a2 2 0 0 1 2 2v13a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2ZM3 10h18M7 14h2m3 0h2m-7 3h2',
    refresh:'M20.5 4v5h-5M3.5 20v-5h5M20 9a8.5 8.5 0 0 0-15-2m-1 8a8.5 8.5 0 0 0 15 2',
    card:'M4 5h16a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V7a2 2 0 0 1 2-2ZM2 10h20M6 15h4',
    eye:'M1.8 12s3.6-7 10.2-7 10.2 7 10.2 7-3.6 7-10.2 7S1.8 12 1.8 12Zm7 0a3.2 3.2 0 1 1 6.4 0 3.2 3.2 0 0 1-6.4 0',
    eyeOff:'M3 3l18 18M6 7a17 17 0 0 0-4.2 5S5.4 19 12 19a11 11 0 0 0 5-1.3M10.4 5.1A13 13 0 0 1 22.2 12a15 15 0 0 1-2.4 3.3M9.6 9.6a3.4 3.4 0 0 0 4.8 4.8',
    settings:'M3 7h4m6 0h8M3 17h8m6 0h4M7 7a3 3 0 1 1 6 0 3 3 0 0 1-6 0Zm4 10a3 3 0 1 1 6 0 3 3 0 0 1-6 0Z',
    file:'M6 2h8l5.5 5.5V20a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2Zm7 0v6h6.5M8 12h8m-8 4h5',
    person:'M7.5 7a4.5 4.5 0 1 1 9 0 4.5 4.5 0 1 1-9 0ZM4 21c0-4 3-6 8-6s8 2 8 6',
    plus:'M12 4v16M4 12h16',
    logout:'M10 3H5a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h5M9 12h12m-5-5 5 5-5 5',
    link:'M9.5 14.5 14.5 9.5M13 6l2-2a4.3 4.3 0 0 1 6 6l-4 4a4.2 4.2 0 0 1-5.7.4M11 18l-2 2a4.3 4.3 0 0 1-6-6l4-4a4.2 4.2 0 0 1 5.7-.4',
    clock:'M3 12a9 9 0 1 1 18 0 9 9 0 1 1-18 0Zm9-5v5l3 2',
    search:'M3 10a7.5 7.5 0 1 1 15 0 7.5 7.5 0 1 1-15 0Zm13 5.5 5.5 5.5',
    upload:'M12 16V3M6 9l6-6 6 6M3 15v4a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2v-4',
    copy:'M7 7V4a2 2 0 0 1 2-2h10a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2h-3M5 7h9a2 2 0 0 1 2 2v11a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V9a2 2 0 0 1 2-2Z'
  };
  function svg(tag, attrs) {
    const shape = document.createElementNS('http://www.w3.org/2000/svg', tag);
    for (const [key,value] of Object.entries(attrs)) shape.setAttribute(key, value);
    return shape;
  }
  const icon = window.pfIcon = key => {
    const result = svg('svg',{class:'pf-icon', viewBox:'0 0 24 24', width:20, height:20,
      fill:'none', stroke:'currentColor', 'stroke-width':1.75, 'stroke-linecap':'round',
      'stroke-linejoin':'round', 'aria-hidden':'true', focusable:'false'});
    result.append(svg('path',{d:Object.hasOwn(strokes,key) ? strokes[key] : strokes.card}));
    return result;
  };
  function artwork(hero, motif='notes') {
    if(hero&&!hero.querySelector('.pf-art'))hero.prepend(window.pfDrawing(motif));
  }
  function node(tag, cls, text) {
    const n = document.createElement(tag);
    n.className=cls;
    if (text) n.textContent=text;
    return n;
  }
  const byId = id=>document.getElementById(id);
  const nav=byId('pf-nav');
  const restriction=document.querySelector('.pf-restriction');
  const controls=[
    ['home',ktUIText('Start'),'home'], ['agents',ktUIText('Agenten'),'agents'], ['private',ktUIText('Finanzen'),'chart'], ['banks',ktUIText('Banken'),'bank'],
    ['files',ktUIText('Belege'),'file'], ['manage',ktUIText('Verwalten'),'settings']
  ];
  function action(label, symbol, fn) {
    const b=node('button','',label);
    b.type='button';
    b.prepend(icon(symbol));
    b.addEventListener('click',()=>{
      if (byId('workspace').hidden || byId('main').getAttribute('aria-busy')==='true') return;
      fn();
    });
    return b;
  }
  function home(workspace,go){
    if(workspace.querySelector('.pf-home-grid'))return;
    const accounts=workspace.querySelector('.pf-bank-list');
    if(!accounts)return;
    const original=[...workspace.children];
    const grid=node('div','pf-home-grid');
    const main=node('div','pf-home-accounts');
    const aside=node('aside','pf-home-tools');
    const shortcuts=node('nav','pf-shortcuts');
    shortcuts.setAttribute('aria-label',ktUIText('Schnellzugriff'));
    for(const [target,label,compact] of [['journal',ktUIText('Buchungen zuordnen'),ktUIText('Zuordnen')],['documents',ktUIText('Belege verwalten'),ktUIText('Belege')],['planning',ktUIText('Finanzplanung'),ktUIText('Planung')]]){
      const b=action(label,'arrow',()=>go(target));
      // The visible label changes at phone widths. Use it as the accessible name.
      b.title=label;
      b.replaceChildren(window.pfDrawing(target),node('span','wide-label',label),node('span','short-label',compact),icon('arrow'));
      shortcuts.append(b);
    }
    const head=node('div','pf-section-title');
    const h=accounts.querySelector('h2');
    h.before(head);head.append(h);
    const controls=node('div','pf-bank-actions');
    const manage=action(ktUIText('Konten verwalten'),'settings',()=>go('manage'));
    manage.title=ktUIText('Konten verwalten');
    manage.setAttribute('aria-label',manage.title);
    manage.replaceChildren(icon('settings'));
    controls.append(manage);
    const connect=original.find(n=>n.matches('button.primary') && n.textContent===ktUIText('Weitere Bank freigeben'));
    if(connect){
      connect.setAttribute('aria-label',connect.textContent);connect.title=connect.textContent;
      connect.replaceChildren(icon('plus'));connect.className='pf-add-bank';
      controls.append(connect);
    }
    head.append(controls);
    accounts.before(shortcuts,grid);
    grid.append(main,aside);main.append(accounts);
    const access=action('','agents',()=>go('agents'));
    access.className='ka-home-access';
    const copy=node('span');
    copy.append(node('strong','',ktUIText('Agenten verwalten')),node('small','',ktUIText('Konten, Werkzeuge und Lesezugriffe')));
    access.append(copy,icon('chevron'));aside.append(access);
    const files=workspace.querySelector('.pf-home-files');
    if(files)aside.append(files);
    const discover=original.find(n=>n.matches('details.compact-panel'));
    if(discover)aside.append(discover);
    const links=original.find(n=>n.matches('.links'));
    if(links)aside.append(links);
    if(!aside.children.length)aside.hidden=true;
  }
  function decorate(workspace) {
    for (const a of workspace.querySelectorAll('a.external')) if (!a.querySelector('svg')) a.append(icon('external'));
    for (const b of workspace.querySelectorAll('button')) {
      if (b.querySelector('svg') || b.closest('.report-nav')) continue;
      const label=b.textContent;
      if (label===ktUIText('Weitere Bank freigeben')) b.prepend(icon('plus'));
      else if (label===ktUIText('Finanzübersicht öffnen') || label===ktUIText('Zur Bankfreigabe') || label===ktUIText('Einrichtung starten')) b.append(icon('arrow'));
      else if(label===ktUIText('Status aktualisieren')&&b.closest('.pf-ready')){
        b.title=label;b.setAttribute('aria-label',label);b.replaceChildren(icon('refresh'));
      }else if(label===ktUIText('Status aktualisieren')||label===ktUIText('Rückmeldung prüfen'))b.prepend(icon('refresh'));
      else if (label===ktUIText('Abrechnung oder Mailabruf')) b.prepend(icon('file'));
      else if (label===ktUIText('Einrichtung')) b.prepend(icon('settings'));
      else if (label===ktUIText('Bank auswählen')) b.prepend(icon('bank'));
      else if (label===ktUIText('Ausgangssalden erfassen')) b.prepend(icon('wallet'));
      else if (label===ktUIText('PDF hochladen')) b.prepend(icon('upload'));
      else if (label.endsWith(ktUIText(' kopieren'))) b.prepend(icon('copy'));
    }
  }
  window.pfDesign=({view,workspace,go,open,logged})=>{
    const active=logged && !workspace.hidden && view!=='login';
    document.body.classList.toggle('pf-session',Boolean(active));
    nav.replaceChildren();
    nav.hidden=restriction.hidden=!active;
    delete workspace.dataset.page;
    if (!active) return;
    const page=view==='finances' ? 'private' : view;
    workspace.dataset.page=page;
    for (const [id,label,symbol] of controls) {
      const b=action(label,symbol,id==='private'?open:()=>go(id));
      if (id===page || (id==='files'&&page==='documents') || (id==='private'&&page==='desk') || (id==='private' && ['balance','balances','base'].includes(page)) ||
          (id==='manage' && page==='setup')) b.setAttribute('aria-current','page');
      nav.append(b);
    }
    const hero=workspace.querySelector(':scope > .hero');
    if(page==='home' && hero?.classList.contains('pf-ready'))artwork(hero,'cards');
    if (page==='home') home(workspace,go);
    decorate(workspace);
  };
  artwork(document.querySelector('.login-hero'));
  restriction.prepend(icon('shield'));
  byId('pf-hide').append(icon('eyeOff'));
  byId('logout').prepend(icon('logout'));
  byId('pair').querySelector('button[type=submit]').append(icon('arrow'));
  byId('pair').querySelector('a').append(icon('external'));
  byId('pair').querySelector('.foot').prepend(icon('shield'));
  document.querySelector('.login-hero .kicker').prepend(icon('lock'));
})();
