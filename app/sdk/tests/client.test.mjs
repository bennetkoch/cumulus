import test from 'node:test'
import assert from 'node:assert/strict'
import {makeIdentity,publicCode,connect,endpointFor,readAll} from '../client.mjs'
import {readProof} from '../../contract/agent_auth.ts'
import {listTools} from '../../contract/agent_spec.mjs'
import {queryLedger} from '../../contract/agent_kit.ts'

const project='z'.repeat(20)
const endpoint=endpointFor(project)
const day='2026-01-15'
const ledger={
  today:day,
  accounts:[{account:'day',kind:'cash',linked:false,currency:'EUR',flags:[],references:[],amount:null,as_of:null,basis:null}],
  rows:Array.from({length:106},(_,i)=>({
    account:'day',date:day,status:'booked',id:String(i+1).padStart(16,'0'),amount:-10-i,currency:'EUR',
    category:'Market',kind:'purchase',merchant:'Synthetic shop'
  })),
  series:[],receipts:[],subscriptions:[],events:[]
}
const grant={accounts:['day'],tools:['get_transactions','get_cashflow'],names:false,debts:false,receipts:false}
async function fixture() {
  const actor=await makeIdentity()
  const publicToken=await publicCode(actor)
  const packets=[]
  let active=true
  const read=await connect(project,actor,async request=>{
    assert.equal(request.url,endpoint)
    assert.equal(request.credentials,'omit')
    assert.equal(request.redirect,'error')
    assert.equal(request.headers.has('authorization'),false)
    assert.equal(request.headers.get('x-region'),'eu-central-1')
    const packet=await request.json()
    const proof=await readProof(packet,endpoint)
    assert.equal('kontur1.'+proof.id+'.'+proof.key,publicToken)
    assert.ok(!packets.some(p=>p.nonce===proof.nonce))
    packets.push(packet)
    if(!active)return new Response('',{status:401})
    try {
      const result=proof.name==='tools/list'?{tools:listTools(grant)}:await queryLedger(ledger,grant,proof.name,proof.args)
      return Response.json({result})
    } catch {return new Response('',{status:403})}
  })
  return {actor,packets,read,deny:()=>active=false,publicToken}
}
test('ordinary non-exportable keys, independent public pairing and fixed project destination',async()=>{
  const {actor,publicToken}=await fixture()
  assert.match(publicToken,/^kontur1\.[0-9a-f]{32}\.04[0-9a-f]{128}$/)
  await assert.rejects(crypto.subtle.exportKey('jwk',actor.privateKey))
  const b=await makeIdentity()
  await assert.rejects(publicCode({...actor,privateKey:b.privateKey}))
  await assert.rejects(publicCode({...actor,id:'site'}))
  for(const s of ['http://127.0.0.1',project+'/',project+'.invalid',project+'\n','',null])assert.throws(()=>endpointFor(s))
})
test('whole profile proof accepted and bound to method, scope and audience by the server implementation',async()=>{
  const {read,packets,deny}=await fixture()
  const {tools}=await read('tools/list')
  assert.equal(tools.length,2)
  assert.equal(tools[0].inputSchema.properties.merchant,undefined)
  await assert.rejects(read('delete_account'))
  assert.equal(packets.length,1)
  const packet=packets[0]
  await assert.rejects(readProof({...packet,body:'{}'},endpoint))
  await assert.rejects(readProof(packet,endpoint+'/other'))
  await assert.rejects(readProof(packet,endpoint,Date.now()+92000))
  await assert.rejects(read('get_transactions',{merchant:'shop'}))
  await assert.rejects(read('get_balances'))
  await assert.rejects(read('get_cashflow',{account:'other'}))
  await read('get_cashflow')
  deny()
  await assert.rejects(read('get_cashflow'),/not_authorized/)
})
test('client discards an oversized, redirected, malformed or out-of-scope response',async()=>{
  const k=await makeIdentity()
  for(const reply of [()=>Response.json({result:{scope:'broader'}}),()=>Response.json({result:{},details:'ignored'}),
     ()=>Response.redirect('https://example.org/'),()=>Response.json({result:{x:'x'.repeat(1000001)}}),
     ()=>Response.json({result:{tools:[{name:'new_tool'}]}}),()=>new Response('secret',{status:409})]){
    const read=await connect(project,k,reply)
    await assert.rejects(read('tools/list'),e=>!e.message.includes('secret'))
  }
})
test('multipage snapshot enforces the complete set, stable source, order and profile bounds',async()=>{
  const {read,packets}=await fixture()
  const a=await readAll(read,'get_transactions')
  assert.equal(packets.length,3)
  assert.equal(a.items.length,106)
  assert.equal(a.next_offset,null)
  assert.equal(a.items[0].merchant,undefined)
  await assert.rejects(readAll(read,'get_transactions',{},100))
  await assert.rejects(readAll(read,'get_transactions',{offset:50}))
  for(const damage of [
    p=>p.snapshot='f'.repeat(32),p=>p.next_offset=null,p=>p.next_offset=50,
    p=>p.items.pop(),p=>p.total++,p=>p.items[1].id=p.items[0].id,p=>p.as_of='2026-01-16'
  ]){
    const modified=async(n,args)=>{const p=await read(n,args);if(args.offset===50)damage(p);return p}
    await assert.rejects(readAll(modified,'get_transactions'))
  }
})
