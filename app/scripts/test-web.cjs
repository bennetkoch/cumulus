// Requires Playwright and local WebKit/Chromium binaries. Never visits a live site.
const {webkit, chromium} = require('playwright');
const assert = require('node:assert/strict');
const {pathToFileURL}=require('node:url');
const {mkdirSync}=require('node:fs');
const {resolve}=require('node:path');
const url=pathToFileURL(resolve(process.argv[2])).href;
const out='.build/screens';
mkdirSync(out,{recursive:true});
async function suite(type,name,widths){
  const runner=await type.launch({executablePath:process.env[name.toUpperCase()+'_PATH']||undefined,headless:true});
  try{
    for (const width of widths){
      const ctx=await runner.newContext({locale:'de-DE',viewport:{width,height:width>1100?960:844}});
      await ctx.route(/^https?:/i,route=>route.abort());
      const page=await ctx.newPage();
      page.setDefaultTimeout(4300);
      const problems=[];
      page.on('request',r=>{if (!r.url().startsWith('data:')&&r.url()!==url) problems.push('unexpected '+r.resourceType())});
      page.on('pageerror',e=>problems.push(e.name+' '+e.message.slice(0,110)));
      page.on('console',m=>{if (m.type()==='error') problems.push(m.text().slice(0,120))});
      await page.goto(url);
      await ctx.setOffline(true);
      const loc=q=>page.locator(q).first();
      const a=q=>loc('[data-act="'+q+'"]').click();
      const nav=q=>loc('nav [data-act="'+q+'"]').click();
      const snap=async key=>{
        if(name==='webkit'&&[390,1360].includes(width)) {
          await page.screenshot({path:out+'/page-web'+(width===390?'-mobile':'')+key+'.png'});
        }
      };
      const layout=async key=>{
        assert.deepEqual(problems,[],name+' issue at '+key+' '+width+' '+problems.join(', '));
        const sizes=await page.evaluate(()=>{const d=document.documentElement;const sheet=document.querySelector('dialog[open]');return [d.scrollWidth-d.clientWidth,sheet?sheet.scrollWidth-sheet.clientWidth:0]});
        assert.ok(sizes.every(s=>s<2), name+' overflow on '+key+' ('+width+', '+sizes.join('/')+')');
      };
      await page.evaluate(()=>document.fonts.ready);
      await layout('start');
      assert.equal(await loc('html').getAttribute('lang'),'en');
      assert.match(await loc('h1').textContent(),/162/);
      assert.equal(await loc('html').getAttribute('data-kt-horizon'),'yes');
      assert.equal(await page.locator('.k-art image').count(),2);
      assert.equal(await page.locator('.k-art circle').count(),0);
      assert.equal(await page.locator('.k-art path').count(),2);
      const word=loc('.k-art text');
      assert.equal(await word.textContent(),'Cumulus');
      assert.ok(Number(await word.getAttribute('font-size'))<=24);
      assert.ok(Number(await word.getAttribute('x'))<28 && Number(await word.getAttribute('y'))<40);
      const cover=loc('.k-art image[data-brand="cumulus"]');
      assert.equal(await cover.getAttribute('href'),await loc('img.mark[data-cloud="cumulus"]').getAttribute('src'));
      assert.ok(Number(await cover.getAttribute('x'))>100);
      const clouds=await page.locator('img.k-seal').evaluateAll(async items=>Promise.all(items.map(async el=>{
        await el.decode();return [el.src,el.naturalWidth]
      })));
      assert.equal(new Set(clouds.map(a=>a[0])).size,3);
      assert.ok(clouds.every(([src,w])=>src.startsWith('data:image/webp;base64,')&&w>=80));
      const colors=()=>loc('html').evaluate(el=>Array.from({length:6},(_,i)=>getComputedStyle(el).getPropertyValue('--kt-art'+i)));
      const initialColors=await colors();
      assert.equal(initialColors.length,6);
      assert.equal(initialColors[0],'#3439ff');
      await loc('[data-kt-lang=de]').click();
      assert.equal(await loc('html').getAttribute('lang'),'de');
      assert.match(await loc('h1').textContent(),/^162/);
      await snap('');
      await a('pin');await layout('held');
      const held=await loc('main').innerText();
      assert.match(held,/110,10/);
      await nav('start');
      await a('pace-1');
      assert.match(await loc('h1').textContent(),/^105/);
      await a('goal');
      await layout('goal');
      await loc('#target').press('End');
      await a('saveGoal');
      assert.match(await loc('[data-act="goal"]').textContent(),/320/);
      await layout('320');
      await nav('month');
      assert.equal(await loc('main').innerText(),held);
      await a('unpin');
      await a('protect');
      await layout('priorities');
      await loc('input[value=takeaway]').check();
      await a('saveProtection');
      assert.equal(await page.locator('[data-act=category-takeaway]').count(),0);
      await a('reset');
      await nav('spend');
      await layout('spend');
      await a('category-takeaway');await layout('drilldown');
      await a('toggle-takeaway');
      assert.match(await loc('[data-act=category-takeaway]').textContent(),/Geschützt/);
      await nav('plans');
      await layout('plans');
      await nav('start');await a('reset');await a('mix');
      assert.match(await loc('h2').textContent(),/^9/);
      await layout('mix');
      await a('options');
      await layout('options');
      await loc('#max0').press('Home');
      await a('saveOptions');
      assert.equal(await page.locator('[data-act=category-takeaway]').count(),0);
      await nav('agent');
      await layout('agent');
      assert.match(await loc('#brief').inputValue(),/Fiktive Monatsdaten/);
      await loc('#settings').click();await layout('design');
      await loc('.kt-palettes button:nth-child(4)').click();
      assert.equal(await loc('html').getAttribute('data-kt-mode'),'light');
      await loc('.kt-hex').fill('#A2B3C4');await loc('.kt-hex').press('Enter');
      await loc('.kt-depth input').press('Home');
      await loc('.kt-transfer summary').click();
      assert.match(await loc('.kt-transfer code').textContent(),/-A2B3C4-.+-0-0$/);
      await layout('transfer');
      await loc('.kt-transfer input').fill('KT1-dark-9FC6FE-B5A1FF-1D3450-72-0<');
      await loc('.kt-transfer button:last-child').click();
      assert.match(await loc('.kt-note').textContent(),/Ungültiger/);
      await loc('.kt-transfer input').fill('KT1-dark-93DAFF-80EDDB-065BFF-96-0');
      await loc('.kt-transfer button:last-child').click();
      assert.equal(await loc('html').getAttribute('data-kt-mode'),'dark');
      assert.equal(await loc('html').getAttribute('data-kt-horizon'),'no');
      await nav('start');
      const ocean=await colors();
      assert.equal(ocean[0],'#065bff');
      assert.equal(ocean[1],'#93daff');
      assert.equal(ocean[4],'#80eddb');
      await snap('-ocean');
      await loc('#settings').click();
      await loc('.kt-reset').click();
      await nav('start');
      assert.deepEqual(await colors(),initialColors);
      await a('reset');
      await nav('plans');await snap('-plans');
      assert.match(await loc('.pair').textContent(),/190,77/);
      await layout('reset');
      await loc('[data-kt-lang=en]').click();
      assert.match(await loc('.pair').textContent(),/190.77/);
      await nav('agent');assert.match(await loc('#brief').inputValue(),/Fictional monthly/);
      await layout('language');
      await ctx.close();
      console.log(name,width,'offline and interactive checks passed');
    }
  }finally{await runner.close()}
}
(async()=>{
  const widths=[1360,390,320,768,932];
  await suite(webkit,'webkit',widths);
  await suite(chromium,'chromium',widths);
})().catch(e=>{console.error(String(e.stack??e).slice(0,600));process.exitCode=1});

