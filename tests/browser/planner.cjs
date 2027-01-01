// Exercise the real standalone file. Never contact an external service.
const { chromium, webkit } = require("playwright");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const { execFileSync } = require("node:child_process");
const { pathToFileURL } = require("node:url");
const [engine, file] = process.argv.slice(2);
assert(["chromium","webkit"].includes(engine) && file?.endsWith(".html"));
execFileSync(process.execPath,[path.resolve(__dirname,"../../operator/planner/build.mjs"),"--check",file]);
const report = { engine, requests:0, layouts:0, comparisons:0, axe:0, errors:[] };
(async()=>{
  const { estimate, firstFit, sample } = await import("../../scripts/hosting-model.mjs");
  const browser = await (engine==="chromium"?chromium:webkit).launch({
    executablePath:process.env.CUMULUS_BROWSER_BINARY || undefined, headless:true,
  });
  try {
    const page = await browser.newPage({viewport:{width:1366,height:1040}});
    page.setDefaultTimeout(7500);
    page.on("pageerror",err=>report.errors.push(err.message));
    page.on("console",s=>{if(s.type()==="error") report.errors.push(s.text().slice(0,120));});
    await page.route(/https?:.*/,r=>{report.requests++;return r.abort();});
    await page.goto(pathToFileURL(path.resolve(file)).href);
    const $ = sel=>page.locator(sel);
    const capture=async(tag)=>{
      const folder=process.env.CUMULUS_TEST_CAPTURES;
      // Playwright injects inline screenshot CSS on WebKit. Keep the
      // document policy enforced and use Chromium for optional captures.
      if (!folder || engine === "webkit") return;
      const dst=path.join(folder,engine+"-"+tag+".png");
      assert(!fs.existsSync(dst));
      // Do not inject a hide-caret stylesheet into a hash-only CSP.
      await page.screenshot({path:dst,caret:"initial"});
    };
    const checkAxe=async()=>{
      if(process.env.CUMULUS_AXE!=="1" || engine!=="chromium")return;
      if (!await page.evaluate(()=>!!window.axe))
        await page.evaluate(fs.readFileSync(require.resolve("axe-core/axe.min.js"),"utf8"));
      const problems=await page.evaluate(async()=>{
        const x=await window.axe.run(document,{runOnly:{type:"tag",values:["wcag2a","wcag2aa","wcag21a","wcag21aa","wcag22aa"]}});
        return x.violations.map(v=>[v.id,v.nodes.slice(0,3).map(n=>n.target)]);
      });
      if(problems.length)report.errors.push(problems);
      report.axe++;
    };
    assert.deepEqual(report.errors,[]);
    const checkLayout=async width=>{
      await page.setViewportSize({width,height:width>=1000?1040:880});
      const ok=await page.evaluate(async()=>{
        await document.fonts.ready;
        return document.documentElement.scrollWidth<=innerWidth &&
          [...document.querySelectorAll("button,main,dd,td,label,header,summary,form")].every(e=>
            !e.offsetWidth || e.scrollWidth<=e.clientWidth+1);
      });
      assert(ok,"layout at "+width);
      report.layouts++;
    };
    const checkValue=async(channel,plan,c={})=>{
      const v=estimate(channel,plan,c),fit=firstFit(channel,plan,c);
      const text=async k=>(await $("#"+k).textContent()).replace(/[^0-9.,-]/g,"").replace(",",".");
      if(v.flags.length) {
        assert.equal(await $("#balance").getAttribute("data-positive"),null);
        assert.equal(await text("balance"),"");
      } else {
        assert(Math.abs(Number(await text("balance"))-v.balance)<0.0051);
        assert.equal(await $("#balance").getAttribute("data-positive"),String(v.withinBudget));
        if(v.floor!==null)assert.equal(Number(await text("floor")),v.floor);
      }
      if(fit)assert.equal(Number(await text("target")),fit);
      assert.equal(await $("tr[aria-current=true]").count(),1);
      report.comparisons++;
    };
    assert.equal(await $("#parameters input").count(),Object.keys(sample).length);
    assert.equal(await $("html").getAttribute("lang"),"en");
    assert.equal(await $("#target").textContent(),"53");
    await checkValue("apple","pro");
    await checkLayout(1366); await capture("default");await checkAxe();
    await $("#price").fill("4.49");await checkValue("apple","pro",{price:4.49});
    await $("#price").fill("5.01");assert(await $("#alert").isVisible());assert(await $("#output").isHidden());
    await $("#price").fill("3.00");await $("#users").fill("0");assert(await $("#output").isHidden());
    await $("#reset").click();
    await $("[data-lang=de]").click();assert.equal(await $("#price").inputValue(),"2,99");
    for(const ch of ["apple","reduced","web"]) {
      await $("#channel").selectOption(ch);
      for(const plan of ["free","pro"]) {
        await $("#plan").selectOption(plan);
        await checkValue(ch,plan);
      }
    }
    await $("#reset").click();
    await $("#extra summary").nth(1).focus();await page.keyboard.press("Enter");
    await $("#links").fill("1,5");await checkValue("apple","pro",{links:1.5});
    assert.match(await $("#verdict").textContent(),/Bankangebot/);
    await $("#minimum").fill("20");await checkValue("apple","pro",{links:1.5,minimum:20});
    await $("#included").fill("40");await $("#perLink").fill("0,40");
    await checkValue("apple","pro",{links:1.5,minimum:20,included:40,perLink:0.4});
    await $("[data-lang=en]").click();assert.equal(await $("#perLink").inputValue(),"0.40");
    await $("#reset").click();
    for(let i=0;i<4;i++)if(!(await $("#extra details").nth(i).evaluate(d=>d.open)))await $("#extra summary").nth(i).click();
    await $("#pulls").fill("6");assert(await $("#alert").isVisible());
    await $("#pulls").fill("1");await $("#otherPeak").fill("65");assert(await $("#alert").isVisible());
    await $("#otherMail").fill("100");await $("#copies").fill("0");
    await checkValue("apple","pro",{copies:0,otherMail:100,otherPeak:65});
    await $("#reset").click();
    await $("#bytes").fill("6000000");await $("#plan").selectOption("free");await $("#retained").fill("6");
    await checkValue("apple","free",{bytes:6000000,retained:6});
    await $("#reset").click();
    for(const lang of ["en","de"]){
      await $("[data-lang="+lang+"]").click();
      for(const w of [1440,1024,881,880,690,680,440,396,395,390,360,320])await checkLayout(w);
      await checkAxe();
      await checkLayout(390);await page.evaluate(()=>window.scrollTo(0,0));await capture(lang+"-mobile");
    }
    await $("#price").fill("6");await checkAxe();
    await page.goto(pathToFileURL(path.resolve(file)).href+"#de");
    await page.reload();
    assert.equal(await $("html").getAttribute("lang"),"de");
    await checkValue("apple","pro");
    assert.equal(report.requests,0);assert.deepEqual(report.errors,[]);
    console.log(JSON.stringify(report));
  } finally {await browser.close();}
})().catch(err=>{console.error(JSON.stringify(report));console.error(err);process.exitCode=1;});
