// Launch only the compiled test probe under this verification tree. Never
// read an enrolled profile. No RPC leaves the process or its child.
import {spawn} from 'node:child_process'
import {once} from 'node:events'
import {createInterface} from 'node:readline'
import {strict as assert} from 'node:assert'
import {fileURLToPath} from 'node:url'
import {lab} from './lab.mjs'
const binary=fileURLToPath(new URL('../../service-client',import.meta.url))
const h=await lab()
const child=spawn(binary,[],{stdio:['pipe','pipe','ignore'],env:{PATH:'/bin:/usr/bin'},timeout:90000})
const done=once(child,'exit')
let bound=false,ok=false,changed=false,grant=false,n=0
const calls=[]
try{
  for await(const line of createInterface({input:child.stdout})){
    assert.ok(++n<100)
    if(!bound){
      assert.match(line,/^04[a-f0-9]{128}$/)
      await h.db.query('insert into pf_internal.kontur_device(public_key) values ($1)',[line])
      bound=true;continue
    }
    if(line==='PASS'){ok=true;continue}
    const packet=JSON.parse(line)
    assert.ok(['workspace','agent'].includes(packet.action))
    const reply=await h.post(packet,{},'/'+packet.action)
    const body=JSON.parse(packet.body)
    const data=await reply.json()
    if(packet.action==='agent')calls.push(reply.status)
    if(body.change?.op==='manual'){
      const {desk}=await h.json(h.request({action:'desk'}))
      assert.equal(desk.rows.length,1)
      assert.equal(desk.rows[0].amount,-420)
      changed=true
    }
    if(body.change?.task==='grant'){
      const c=await h.controls()
      assert.equal(c.profiles.length,1)
      assert.equal(c.profiles[0].key,undefined)
      assert.deepEqual(c.profiles[0].accounts,['bar'])
      assert.equal((await h.rpc('get_accounts')).isError,true)
      grant=true
    }
    child.stdin.write(reply.status+' '+JSON.stringify(data)+'\n')
  }
  assert.equal((await done)[0],0,'Loopback client exited after message '+n)
  assert.ok(ok&&bound&&changed&&grant)
  assert.deepEqual(calls,[200,200,401,401])
  assert.equal((await h.controls()).profiles.length,0)
  console.log('PASS · native first sync, edit, twelve previews, MCP parity, web isolation and revocation')
}finally{
  if(child.exitCode===null)child.kill()
  await h.close()
}
