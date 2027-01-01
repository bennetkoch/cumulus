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
      page.setDefaultTimeout(14000);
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
      assert.match(await loc('h1').textContent(),/901\.21/);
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
      await snap('-en');
      await loc('[data-kt-lang=de]').click();
      assert.equal(await loc('html').getAttribute('lang'),'de');
      assert.match(await loc('h1').textContent(),/^901,21/);
      await snap('');
      await layout('German');
      await nav('month');
      await layout('month');
      await a('date-4');
      assert.match(await loc('h1').textContent(),/Oktober/);
      await a('date-5');
      assert.match(await loc('.number').textContent(),/2\.348,79/);
      await snap('-month');
      await nav('plans');
      await layout('boards');
      await snap('-board');
      assert.equal(await page.locator('.bd-block').count(),7);
      await a('layout-1');
      await layout('progress');
      assert.equal(await page.locator('.bd-block').count(),2);
      assert.match(await loc('main').textContent(),/63,40/);
      assert.match(await loc('main').textContent(),/Vorläufig/);
      await snap('-progress');
      const [download]=await Promise.all([page.waitForEvent('download'),a('download')]);
      assert.equal(download.suggestedFilename(),'Cumulus-weekly-review.json');
      assert.deepEqual(JSON.parse(require('node:fs').readFileSync(await download.path(),'utf8')),
                       await page.evaluate(()=>CumulusSample.de));
      await nav('agent');
      await layout('agent');
      await snap('-agent');
      await a('review');
      assert.doesNotMatch(await loc('#brief').inputValue(),/income_minor|margin_minor/);
      await layout('prompt');
      await page.keyboard.press('Escape');
      await loc('#include-income').check();
      await a('review');
      assert.match(await loc('#brief').inputValue(),/income_minor/);
      await loc('#close').click();
      await a('sample');
      await layout('preview');
      await a('cancel');
      assert.equal(await page.locator('dialog[open]').count(),0);
      await loc('#reply').fill('{"id":"test"}');
      await a('preview');
      assert.match(await loc('#error').textContent(),/EUR/);
      const draft=await page.evaluate(()=>CumulusSample.de);
      draft.title='A local test <b>title</b>';
      draft.blocks[0].text='Use <i>plain</i> text';
      await loc('#reply').fill(JSON.stringify(draft));
      await a('preview');
      assert.equal(await page.locator('dialog h3 b, dialog .bd-text i').count(),0);
      assert.equal(await loc('dialog h3').textContent(),draft.title);
      await a('save');
      assert.equal(await loc('h1').textContent(),draft.title);
      assert.equal(await page.locator('#choose-board option').count(),2);
      await layout('new');
      await loc('#choose-board').selectOption('0');
      await loc('#choose-board').selectOption('1');
      await a('remove');
      await a('cancel');
      await a('remove');
      await a('confirm');
      assert.equal(await page.locator('#choose-board').count(),0);
      await layout('restored');
      await loc('[data-kt-lang=en]').click();
      await nav('agent');await a('review');
      assert.match(await loc('#brief').inputValue(),/fictional Cumulus household/);
      await loc('#close').click();
      await layout('language');
      if (width===1360) {
        // WebKit blocks new file navigations once the context is offline.
        // The HTTP route guard stays in place during the local navigation.
        await ctx.setOffline(false);
        const direct=await ctx.newPage();
        direct.on('request',r=>{if (/^https?:/i.test(r.url())) problems.push('unexpected '+r.resourceType())});
        await direct.goto(url+'?lang=de');
        await ctx.setOffline(true);
        assert.equal(await direct.locator('html').getAttribute('lang'),'de');
        await direct.locator('[data-kt-lang=en]').click();
        assert.equal(await direct.locator('html').getAttribute('lang'),'en');
        assert.deepEqual(problems,[]);
      }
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

