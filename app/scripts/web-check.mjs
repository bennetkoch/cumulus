import {execFileSync} from 'node:child_process';
import assert from 'node:assert/strict';
import {writeFileSync} from 'node:fs';
import '../Web/model.js';

// The standalone Web exercise has a German reference fixture. Choose that
// language in the debug subprocess, then verify all decisions in English too.
// Neither operation reads or changes the owner's language preference.
const native=language=>JSON.parse(execFileSync('.build/debug/Kontur',['--example-for-web'],{
  env:{...process.env,KONTUR_PREVIEW_LANGUAGE:language}
}));
const {example,tests}=native('de');
const other=native('en');
assert.deepEqual(other.tests,tests);
const numbersOnly=value=>({...value,categories:value.categories.map(({hint,...fields})=>fields)});
assert.deepEqual(numbersOnly(other.example),numbersOnly(example));
assert.ok(other.example.categories.some((row,i)=>row.hint!==example.categories[i].hint));
if (process.argv.includes('--generate')) {
  writeFileSync(new URL('../Web/demo.js',import.meta.url), "// Generated from the fictional Mac example by scripts/web-check.mjs\n"+
    "globalThis.KonturExample="+JSON.stringify(example,null,2)+";\n");
}
await import('../Web/demo.js');
assert.deepEqual(globalThis.KonturExample,example);
assert.equal(tests.length,84);
for(const {target,pace,...expected} of tests) {
  const {planned,replay,steps}=globalThis.KonturModel.plan(example,target,pace);
  const {count,minimum,net}=globalThis.KonturModel.optimize(example,target);
  const {difference}=globalThis.KonturModel.remember(example,{steps,planned},target);
  assert.deepEqual({difference,ids:steps.map(x=>x.key),planned,replay,count,minimum,net},expected);
}
const locked=example.categories.map(c=>c.key);
assert.equal(globalThis.KonturModel.plan(example,15000,2,locked).planned,0);
assert.equal(globalThis.KonturModel.optimize(example,15000,locked).count,0);
console.log('Web and native agree on 84 plans, substitutions and their replays.');
