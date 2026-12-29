import {test} from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {spawnSync} from 'node:child_process'
import {fileURLToPath} from 'node:url'
import {Client} from '@modelcontextprotocol/sdk/client/index.js'
import {StdioClientTransport} from '@modelcontextprotocol/sdk/client/stdio.js'
import {adapt,decode,encode} from '../connector.mjs'
import {exampleReader,exampleLedger} from '../example.mjs'
import {validateViews,withViews} from '../views.mjs'

const sample=name=>JSON.parse(readFileSync(new URL('../../examples/'+name+'.json',import.meta.url)))
const path=name=>fileURLToPath(new URL('../'+name+'.mjs',import.meta.url))
const c=sample('controls'), report=sample('workspace').report
const demo=exampleLedger(report,c)
const recipes=sample('views')
test('adapter converts one export with declared columns and rejects mixed units, invalid dates and unsafe labels',()=>{
  const {map,rows}=sample('connector')
  const bytes=new TextEncoder().encode(encode(adapt(rows,map)))
  const data=decode(bytes)
  assert.equal(data.rows[0].amount_minor,'-580')
  assert.equal(data.rows[1].status,'pending')
  for(const bad of [{cents:'345.56'},{posted:'2025-02-29'},{state:'done'},{ccy:'USD'},{account:'account2'},
    {seller:'=1+1'},{seller:'https://example.org'},{seller:'unchanged\nrow'}])assert.throws(()=>adapt([rows[0],{...rows[1],...bad}],map))
  assert.throws(()=>adapt(rows,{...map,code:'alert(1)'}))
})
test('connector CLI has no implicit file output or echo on error and rejects duplicate keys',()=>{
  const value=JSON.stringify(sample('connector'))
  const run=input=>spawnSync(process.execPath,[path('connector')],{input,encoding:'utf8',timeout:4000})
  const ok=run(value)
  assert.equal(ok.status,0)
  assert.equal(JSON.parse(ok.stdout).schema,'kontur.statement.v1')
  for (const invalid of [value.replace('"rows":','"rows":[],"rows":'),value.replace('"ccy":"EUR"','"ccy":"XXX","ccy":"EUR"'),
      value.replace('"seller":"Market"','"seller":"Hidden","se\\u006cler":"Market"'),'{"bad":"Private"}']){
    const p=run(invalid)
    assert.equal(p.status,65)
    assert.equal(p.stdout,'')
    assert.doesNotMatch(p.stderr,/Market|Private|Hidden/)
  }
})
test('view recipes are bounded, cannot run supplied code and lose access on the same request as their source',async()=>{
  const profile=structuredClone(c.profiles[0])
  const reader=withViews(exampleReader(demo,profile),recipes)
  const s=await reader('view_ninety_days')
  assert.equal(s.demo,true)
  assert.ok(s.currencies[0].included>0)
  assert.equal(s.currencies[0].categories,undefined)
  assert.ok((await reader('view_euro_categories')).currencies[0].categories.length>0)
  await assert.rejects(reader('view_attention',{account:'other'}))
  assert.equal((await reader('tools/list')).tools.length,7)
  profile.tools=['get_accounts']
  assert.equal((await reader('tools/list')).tools.length,1)
  await assert.rejects(reader('view_attention'))
  const x=recipes[0]
  for(const v of [[x,x],[{...x,name:'get_transactions'}],[{...x,args:{command:'any'}}],
    [{...x,mode:'constructor'}],[{...x,source:'delete'}],[{...x,mode:'result',source:'get_transactions'}],
    [{...x,extra:'URL'}],[{...x,source:'get_balances',mode:'result',args:{currency:'EUR '+String.fromCharCode(10)}}]])
    assert.throws(()=>validateViews(v))
})
test('real stdio MCP client discovers only example grants and calls all derived tools',async()=>{
  const client=new Client({name:'kontur-test',version:'0.4.0'})
  const io=new StdioClientTransport({command:process.execPath,args:[path('bridge'),'--example'],stderr:'pipe'})
  try {
    await client.connect(io)
    const {tools}=await client.listTools()
    assert.equal(tools.length,7)
    assert.ok(tools.every(t=>t.annotations?.readOnlyHint))
    for (const t of tools) {
      const result=await client.callTool({name:t.name,arguments:{}})
      assert.equal(result.isError,false)
      assert.equal(result.structuredContent.demo,true)
      assert.equal(result.structuredContent.scope,'selected_accounts_only')
      assert.ok(!JSON.stringify(result).includes('"merchant"'))
    }
    for(const name of ['get_balances','get_receipts','pay','view_attention']) {
      const result=await client.callTool({name,arguments:{currency:'USD'}})
      assert.equal(result.isError,true)
      assert.ok(!result.structuredContent)
    }
  } finally {await client.close()}
})
