// Check the public offline sample against a fresh synthetic MCP session.
// No user profile, signed-in connection, service key or network is needed.
import assert from "node:assert/strict";
import {spawnSync} from "node:child_process";
import {mkdtempSync, readFileSync, realpathSync, rmSync} from "node:fs";
import {tmpdir} from "node:os";
import {join} from "node:path";
import "../Web/board-data.js";
import "../Web/boards.js";

const {parse, series, prompt} = globalThis.CumulusBoards;
const {summary} = globalThis.CumulusSample;
const binary = realpathSync(process.argv[2] ?? ".build/debug/Kontur");
const asset = path => readFileSync(new URL("../../api/" + path, import.meta.url), "utf8");
const init = asset("boards.ndjson").trim().split("\n").slice(0, 2);
const call = (id,name,args) => JSON.stringify({jsonrpc:"2.0",id,method:"tools/call",params:{name,arguments:args}});
function compare(draft) {
  const lines = [...init,call(2,"cashflow_summary",{}),call(3,"publish_dashboard",draft),
    call(4,"dashboard_progress",{id:draft.id})];
  const home = mkdtempSync(join(tmpdir(),"cumulus-offline-"));
  try {
    const run = spawnSync(binary,["--agent-demo"],{
      cwd:home,env:{HOME:home,CFFIXED_USER_HOME:home,TMPDIR:home,PATH:"/usr/bin:/bin"},
      encoding:"utf8",input:lines.join("\n")+"\n",timeout:30000,maxBuffer:2*1024*1024
    });
    assert.equal(run.status,0,"The demo process could not finish");
    const [,cash,save,read] = run.stdout.trim().split("\n").map(line=>JSON.parse(line).result);
    assert.deepEqual(cash.structuredContent,summary);
    assert.equal(save.structuredContent.status,"saved_for_this_session");
    const board = read.structuredContent.dashboard;
    assert.deepEqual(board.edit,{...draft,if_revision:save.structuredContent.revision});
    assert.equal(board.blocks.length,draft.blocks.length);
    for (const [index,block] of draft.blocks.entries()) {
      const row = board.blocks[index];
      assert.equal(row.kind,block.kind);
      if (row.observations) assert.deepEqual(series(block),row.observations);
      else if (row.kind==="breakdown") {
        assert.equal(row.month,summary.months.at(-1).month);
        assert.deepEqual(row.spending_minor,summary.months.at(-1).spending_by_category_minor);
      } else {
        assert(["note","action"].includes(row.kind));
        assert.equal(row.text,block.text);
      }
    }
  } finally { rmSync(home,{recursive:true,force:true}); }
}

for (const language of ["en","de"]) {
  const draft = parse(asset(language==="en" ? "dashboard.json" : "dashboard-de.json"));
  assert.deepEqual(draft,globalThis.CumulusSample[language]);
  compare(draft);
  for (const income of [false,true]) {
    const context = prompt(language,income);
    const facts = JSON.parse(context.split("\n\nSample\n").at(-1));
    const example = parse(context.split("\n\nExample\n").at(-1).split("\n\nSample\n")[0]);
    assert.equal(facts.months.length,6);
    for (const row of facts.months) {
      assert.equal(Object.hasOwn(row,"income_minor"),income);
      assert.equal(Object.hasOwn(row,"margin_minor"),income);
    }
    assert.equal(example.blocks.some(b=>b.kind==="savings" || b.measure==="margin"),income);
    if (!income) assert.doesNotMatch(context,/"(?:income|margin)_minor"/);
  }
}
const valid = globalThis.CumulusSample.en;
const limit = valid.blocks.find(b=>b.kind==="budget");
const savings = valid.blocks.find(b=>b.kind==="savings");
const extra = {...valid,id:"month-by-month",blocks:[
  {kind:"metric",measure:"income"},
  {kind:"trend",measure:"margin"},
  {kind:"budget",start_month:"2026-03",amount_minor:260000},
  {...limit,amount_minor:0},
  {...limit,category:"travelled",amount_minor:1},
  {...savings,start_month:"2026-07",amount_minor:1000}
]};
assert.throws(()=>parse(JSON.stringify(extra)));
extra.blocks[4].category = "other";
compare(parse(JSON.stringify(extra)));
for (const change of [
  {id:""}, {id:"a".repeat(41)}, {id:"../index"}, {id:"-board"}, {id:"two-"},
  {if_revision:"replace"}, {currency:"USD"}, {title:"a\nb"}, {title:"€".repeat(41)},
  {title:"\u202e"}, {actual_minor:0}, {blocks:[]}, {blocks:Array(13).fill({kind:"breakdown"})},
  {blocks:[limit,limit]}, {blocks:[savings,savings]}
]) assert.throws(()=>parse(JSON.stringify({...valid,...change})));
for (const block of [
  null, {kind:"code"}, {kind:"action",text:"A".repeat(421)},
  {kind:"note",text:"A\n".repeat(10)}, {kind:"note",text:"\u0000"},
  {kind:"trend",measure:"margin",category:"coffee"}, {kind:"breakdown",text:"a"},
  {...limit,start_month:"2026-13"}, {...limit,amount_minor:0.5}, {...limit,amount_minor:true},
  {...limit,amount_minor:-1}, {...limit,amount_minor:100000000001},
  {...limit,category:"sport"}, {...limit,category:null}, {...limit,actual_minor:0},
  {...savings,category:"coffee"}, {...savings,amount_minor:0}
]) assert.throws(()=>parse(JSON.stringify({...valid,blocks:[block]})));
assert.throws(()=>parse(" ".repeat(20480)+JSON.stringify(valid)));
assert.throws(()=>parse("{}"));
assert.throws(()=>parse("not json"));
console.log("PASS offline EN + DE, 3 native MCP sessions, every block, sharing scopes and invalid drafts");
