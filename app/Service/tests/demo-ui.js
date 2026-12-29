// Offline-only owner simulation. Every object is fictional and exists only in this document.
function showExample({report,settings,library,ledger,read}){
  const by=id=>document.getElementById(id)
  const root=by('workspace'),dialog=by('lab-dialog'),detail=by('lab-panel')
  const name=id=>settings.sources.find(a=>a.account===id)?.name||id
  const money=(n,unit)=>Number.isSafeInteger(n)?new Intl.NumberFormat('de-DE',{style:'currency',currency:unit}).format(n/100):'Offen'
  function date(s,clock=false){
    return s?new Intl.DateTimeFormat('de-DE',{timeZone:'Europe/Berlin',dateStyle:'medium',...(clock?{timeStyle:'short'}:{})}).format(new Date(s)):'Offen'
  }
  function add(p,tag,c,t){
    const el=document.createElement(tag)
    if(c)el.className=c
    if(t!=null)el.textContent=t
    p.append(el)
    return el
  }
  const note=message=>{by('lab-notice').textContent=message;by('lab-notice').hidden=!message}
  function guard(test,text){if(!test)throw Error(text||'Eingabe prüfen.')}
  function button(p,title,cls,action){
    const b=add(p,'button',cls,title);b.type='button'
    b.onclick=async()=>{
      note('')
      try{await action()}
      catch(e){note(e.message==='agent_input'?'Die Abfrage passt nicht zu den freigegebenen Daten.':e.message==='agent_changed'?'Stand geändert. Neu laden.':'Eingabe oder Freigabe prüfen.')}
    }
    return b
  }
  function input(p,title,type,id){
    const label=add(p,'label','',title);label.htmlFor=id
    const field=add(p,'input');field.type=type;field.id=id;field.autocomplete='off'
    if(id==='ka-pair'){
      const bytes=crypto.getRandomValues(new Uint8Array(16))
      const handle=Array.from(bytes,b=>b.toString(16).padStart(2,'0')).join('')
      field.value='kontur1.'+handle+'.04'+'0'.repeat(128)
      field.readOnly=true;field.setAttribute('aria-description','Inaktiver Beispielcode')
    }
    return field
  }
  const leaveEditor=()=>!root.dataset.pfDirty||confirm('Ungespeicherte Auswahl verwerfen?')
  const kinds={cash:'Zahlungskonto',wallet:'Wallet',card:'Karte',investment:'Depot',loan:'Kredit'}
  function panel(title,settings=false){
    by('lab-title').textContent=title;detail.replaceChildren()
    detail.className=settings?'':'ka-root'
    dialog.showModal()
  }
  function detailLine(left,right,sub){
    const line=add(detail,'div','ka-tr')
    const l=add(line,'span','ka-copy');add(l,'strong','',left)
    if(sub)add(l,'small','',sub)
    add(line,'strong','',right)
  }
  function list(kind,filter={}){
    const title={journal:'Beispielbuchungen',planning:'Beispielplanung',accounts:'Beispielkonten',documents:'Beispielbelege'}
    panel(title[kind]||'Überblick')
    if(kind==='journal'){
      const account=filter.reviewAccount||filter.statementAccount
      for(const t of [...report.entries].reverse()){
        if(account&&t.account!==account||filter.reviewAccount&&t.status!=='review')continue
        detailLine(t.merchant,money(t.amount,t.currency),name(t.account)+' · '+date(t.date)+' · '+({review:'Prüfen',pending:'Vorgemerkt',booked:'Gebucht'})[t.status])
      }
    }else if(kind==='documents'){
      for(const t of library.documents)detailLine(t.seller,money(t.amount,t.currency),date(t.date))
    }else if(kind==='planning'){
      for(const s of ledger.series)detailLine(s.name,money(s.amount,report.accounts.find(a=>a.account===s.account).currency),'Ab '+date(s.next))
      for(const b of report.plan.budgets)detailLine(b.category,money(b.limit,b.currency),'Monatsbudget')
      for(const r of settings.processing.rules)detailLine(r.contains||r.exact,r.category,'Regel')
    }else{
      for(const a of report.accounts)detailLine(name(a.account),money(a.balance,a.currency),kinds[a.kind]+' · '+a.currency)
      for(const a of ledger.valuations)detailLine(a.name,money(a.amount,a.currency),'Separate Bewertung')
    }
    if(!detail.children.length)add(detail,'p','ka-note','Keine passenden Einträge.')
  }
  window.pfDownload=(text,file,mime)=>{
    const a=document.createElement('a'),url=URL.createObjectURL(new Blob([text],{type:mime}))
    a.href=url;a.download=file;a.click()
    setTimeout(()=>URL.revokeObjectURL(url),500)
  }
  let current,generation=0
  const render=(section='agents')=>{
    const n=++generation
    const save=(c,page)=>{
      const profile=current.profiles.find(g=>g.id===c.id)
      if(c.task==='revoke')current.profiles=current.profiles.filter(g=>g!==profile)
      if(c.task==='master')current.master=c.enabled
      if(c.task==='pause'||c.task==='resume')profile.active=c.task==='resume'
      if(c.task==='grant'){
        guard(!current.profiles.some(g=>g!==profile&&g.name.toLowerCase()===c.name.toLowerCase()))
        const next={...c.scope,id:c.id,name:c.name,until:c.until,fingerprint:c.id.padEnd(64,'e'),active:true}
        if(profile)Object.assign(profile,next);else current.profiles.push(next)
      }
      if(c.task==='cadence'){
        const a=[...current.sources,...current.auxiliary].find(a=>a.account===c.account||a.id===c.account)
        guard(a);a.frequency=c.hours
      }
      if(c.task==='automation')current.processing.paused=c.paused
      for(const g of current.profiles)g.status=!g.active?'paused':g.id==='site'&&!current.master?'disabled':'active'
      render(page)
    }
    const preview=async params=>{
      const g=params.scope??current.profiles.find(g=>g.id===params.id&&g.status==='active')
      guard(g)
      return {...await read(ledger,g,params.name,params.args??{}),demo:true}
    }
    window.pfAgents({root,current,initial:section,alive:()=>n===generation,preview,
      binding:()=>'',save,reload:render,manage:()=>list('accounts'),desk:list,files:()=>list('documents'),balance:()=>list('accounts'),
      ui:{add,button,input,guard,displayTime:date,accountLabel:name,money,kinds,bankBadge:()=>null,leaveEditor}})
  }
  const reset=()=>{current=structuredClone(settings);current.assets=ledger.valuations;note('');render()}
  by('lab-reset').onclick=reset
  by('lab-skin').onclick=()=>{panel('Darstellung',true);window.KonturDesign.mount(detail)}
  by('lab-close').onclick=()=>dialog.close()
  by('lab-skin').prepend(window.pfIcon('settings'))
  reset()
}
