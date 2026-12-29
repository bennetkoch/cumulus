// Optional Playwright check. Run against the locally generated HTML only.
const {webkit,chromium}=require('playwright')
const {pathToFileURL}=require('node:url')
const {resolve}=require('node:path')
const {strict:assert}=require('node:assert')
async function check(engine,executablePath){
 const browser=await engine.launch({headless:true,executablePath})
 try{
  const page=await browser.newPage({viewport:{width:390,height:844},isMobile:true,hasTouch:true})
  page.setDefaultTimeout(7000)
  const warnings=[],network=[]
  page.on('dialog',async d=>await d.accept())
  await page.addInitScript(()=>{window.failedPolicies=[];document.addEventListener('securitypolicyviolation',e=>window.failedPolicies.push([e.violatedDirective,e.blockedURI,e.lineNumber,e.columnNumber,e.sourceFile?.split('/').pop()]))})
  page.on('pageerror',e=>warnings.push(e.message.slice(0,100)))
  page.on('console',e=>{if(e.type()==='error')warnings.push(e.text().replace(/data:.*/,'asset').slice(0,220))})
  page.on('request',r=>{if(!/^(?:file|data|blob):/.test(r.url()))network.push(r.method())})
  const button=name=>page.getByRole('button',{name,exact:true}).first()
  const click=name=>button(name).click()
  async function screenshot(name){
    await page.evaluate(()=>document.fonts.ready)
    const policies=await page.evaluate(()=>window.failedPolicies)
    if(warnings.length||policies.length)console.error('Browser diagnostic',name,JSON.stringify(policies).slice(0,180),warnings[0]?.slice(0,162))
    assert.deepEqual(warnings,[]);assert.deepEqual(policies,[])
    assert.deepEqual(network,[])
    assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1),name+' overflow')
    // Playwright for WebKit injects a temporary inline <style> on every capture.
    // Keep strict CSP checks on both engines, and save previews only in Chromium.
    if(engine===chromium&&process.env.KONTUR_PREVIEW_DIR)await page.screenshot({caret:'initial',path:process.env.KONTUR_PREVIEW_DIR+'/'+engine.name()+'-'+name+'.png'})
  }
  await page.goto(pathToFileURL(resolve(process.argv[2])).href)
  await screenshot('offline')
  await click('Ansicht testen')
  await page.getByLabel('Werkzeug',{exact:true}).selectOption('get_transactions')
  await click('Vorschau laden')
  const data=JSON.parse(await page.locator('.ka-response pre').textContent())
  assert.ok(data.demo&&data.total>5&&data.items.length===5&&data.items.every(t=>!('merchant' in t)))
  await click('Nächste Seite')
  assert.equal(JSON.parse(await page.locator('.ka-response pre').textContent()).snapshot,data.snapshot)
  await click('Zurück')
  await click('Pausieren')
  assert.equal(await button('Ansicht testen').count(),0)
  await click('Fortsetzen')
  await click('Bearbeiten')
  await click('Ausgaben')
  await page.getByLabel('Werkzeug',{exact:true}).selectOption('get_cashflow')
  await click('Vorschau laden')
  assert.ok(JSON.parse(await page.locator('.ka-response pre').textContent()).currencies.length)
  await click('Änderungen freigeben')
  for(const name of ['Quellen','Regeln','Prüfung','Protokoll','Werkzeuge','Zugriff']){
    await click(name)
    await screenshot('offline-'+name)
  }
  await click('Darstellung')
  assert.equal(await page.locator('dialog[open] .kt-settings').count(),1)
  await click('Schließen')
  await click('Widerrufen')
  assert.equal(await button('Ansicht testen').count(),0)
  await click('Zurücksetzen')
  assert.equal(await button('Ansicht testen').count(),1)
  for(const width of [320,768,1280]){
    await page.setViewportSize({width,height:830})
    await screenshot('offline-'+width)
  }
  console.log('PASS',engine.name(),'offline, restricted projections, pages, edits, reset and four widths')
 }finally{await browser.close()}
}
;(async()=>{await check(webkit,process.env.WEBKIT_PATH);await check(chromium,process.env.CHROMIUM_PATH)})().catch(e=>{
 console.error('FAIL',String(e.stack).slice(0,540));process.exitCode=1
})
