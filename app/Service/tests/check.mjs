import assert from 'node:assert/strict'
import {createHash,randomBytes} from 'node:crypto'
import {readFileSync} from 'node:fs'
import {join} from 'node:path'
import {checkSettings} from '../prepare.mjs'
import {lab,need} from './lab.mjs'
const settings=['k'.repeat(20),'https://test.example.chatgpt.site','daily','cash','EUR']
checkSettings(settings)
for(const [i,v] of [[0,'x'],[0,'x'.repeat(20)+'\n'],[1,'https://money.example.org'],[1,'https://evil.chatgpt.site?q=1'],
 [1,'http://test.chatgpt.site'],[1,'https://user@trusted.chatgpt.site'],[1,'https://abc.chatgpt.site.elsewhere.invalid'],
 [2,'__proto__'],[2,'123'],[2,'./foo'],[2,'iban123456'],[3,'loan;'],[4,'XXX'],[4,'BTC']]){
 const changed=[...settings];changed[i]=v;assert.throws(()=>checkSettings(changed))
}
console.log('PASS · offline build settings')
let h
try{
 h=await lab()
 const {queryAs,db,env,controls,request,json,site,mac,rpc,proof,mock}=h
 const sql=readFileSync(join(h.bundle.output,'supabase','install.sql'),'utf8')
 need(sql.includes('create extension if not exists pg_cron;')&&sql.includes('pg_net with schema extensions;'))
 const token=JSON.parse(env.PF_READER).token
 const rows='select slot,revision,brief from public.pf_snapshot',live='select slot,revision,payload from public.pf_live'
 for(const s of [rows,live]){
   need((await queryAs('anon','',s)).length===0)
   need((await queryAs('anon','0'.repeat(64),s)).length===0)
   const result=await queryAs('anon',token,s)
   need(result.length===1&&result[0].slot==='portal'&&!result[0].rules&&typeof (result[0].brief||result[0].payload)==='string')
   for(const role of ['authenticated','service_role'])await assert.rejects(queryAs(role,token,s))
 }
 for(const q of ['select rules from public.pf_snapshot','select portal_hash from public.pf_snapshot',
   'select * from pf_internal.engine','select * from pf_internal.kontur_read_audit',
   'select * from pf_internal.kontur_device','select * from pf_internal.receipt_files',
   'update public.pf_live set revision=revision','update public.pf_snapshot set revision=revision',
   'select pf_internal.start_once()','select pf_internal.dispatch()'])await assert.rejects(queryAs('anon',token,q))
 await assert.rejects(db.query('select pf_internal.start_once()'))
 const locked=await db.query("select relrowsecurity as safe from pg_class join pg_namespace n on n.oid=relnamespace where n.nspname in ('public','pf_internal') and relkind='r'")
 need(locked.rows.length===8&&locked.rows.every(row=>row.safe))
 const scheduler=(await db.query('select schedule from cron.jobs')).rows
 need(scheduler.length===1&&scheduler[0].schedule==='17 */6 * * *')
 await db.query('select pf_internal.dispatch()')
 const tick=await h.queue()
 need((await tick()).status===200&&(await tick()).status===401,'Schedule ticket')
 console.log('PASS · one-use pairing, fresh install, RLS across eight tables, encrypted projection and schedule')
 const initial=await controls(),day=initial.version.day
 need(initial.catalog.length===12&&initial.hosted&&initial.profiles.length===0&&initial.legacyTools.length===0)
 need(initial.sources.length===1&&initial.sources[0].account==='daily')
 const {grant}=await proof()
 const binding={view:'binding',grant}
 need((await site('/api/finance-view',binding,{'oai-authenticated-user-id':'other'})).status===401)
 need((await site('/api/finance-view',binding,{'oai-authenticated-user-email':'somebody@example.invalid'})).status===401)
 need((await site('/api/finance-view',binding,{origin:'https://other.example.invalid'})).status===403)
 const {client}=await json(site('/api/finance-view',binding))
 const root=await (await site('/')).text()
 need(root.includes('Cumulus')&&!root.includes(token)&&!root.includes(env.PF_OWNER))
 const listing=(await json(site('/mcp',{jsonrpc:'2.0',id:3,method:'tools/list'}))).result
 need(!('ttlMs' in listing)&&!('cacheScope' in listing))
 const meta={'io.modelcontextprotocol/protocolVersion':'2026-07-28','io.modelcontextprotocol/clientCapabilities':{}}
 for(const method of ['server/discover','tools/list','ping']){
  const current=(await json(site('/mcp',{jsonrpc:'2.0',id:4,method,params:{_meta:meta}}))).result
  need(current.resultType==='complete'&&current._meta['io.modelcontextprotocol/serverInfo'].name==='Kontur')
  if(method==='ping')need(!('ttlMs' in current)&&!('cacheScope' in current))
  else need(current.ttlMs===0&&current.cacheScope==='private')
  if(method==='tools/list')assert.deepEqual(current.tools,listing.tools)
 }
 console.log('PASS · current discovery is private and expires immediately')
 need(listing.tools.length===12&&listing.tools.every(t=>t.annotations.readOnlyHint===true))
 need((await rpc('get_accounts')).isError&&(await rpc('finance_overview')).isError)
 const {key,point,signedWindow}=mock
 const k=key(),sign=signedWindow(Date.now(),h.CALLBACK+'/workspace',k)
 need((await mac(sign())).status===401)
 await db.query('insert into pf_internal.kontur_device(public_key)values($1)',[point(k)])
 const read=async()=> (await json(mac(sign()))).report
 const r=await read()
 need(r.accounts.length===1&&r.entries.length===0&&r.accounts[0].balance===null,'Unknown opening balance')
 const cmd=async(change,version)=>json(mac(sign({op:'commit',confirmed:true,version:version??(await read()).version,change})))
 await cmd({op:'account',account:'notes',currency:'EUR',kind:'cash'})
 const posting={op:'manual',account:'notes',date:day,merchant:'Demo Cafe',amount:-420,kind:'purchase'}
 await cmd(posting)
 const desk=(await json(request({action:'desk'}))).desk
 need(desk.rows.length===1&&desk.rows[0].amount===-420&&desk.accounts.length===2)
 await assert.rejects(cmd(posting,r.version))
 const edit=async change=>json(request({action:'adjust',confirmed:true,version:(await controls()).version,command:{op:'control',...change}}))
 const scope={accounts:['notes'],tools:['get_accounts','get_transactions','get_cashflow'],receipts:false,names:false,debts:false}
 await edit({task:'grant',id:'site',name:'Test',key:client,until:day,scope})
 const query=async(name,args={})=>{
   const r=await rpc(name,args);need(!r.isError,name);return r.structuredContent
 }
 need((await query('get_accounts')).accounts.length===1)
 const t=await query('get_transactions')
 need(t.total===1&&t.items[0].amount===-420&&!('merchant' in t.items[0]))
 need(!JSON.stringify(t).includes('Demo Cafe')&&(await rpc('get_receipts')).isError)
 need((await rpc('get_transactions',{account:'daily'})).isError)
 need((await rpc('get_transactions',{merchant:'Demo Cafe'})).isError)
 need((await query('get_cashflow')).currencies[0].current.spending===420)
 const view=await json(site('/api/finance-view',{view:'overview',grant,filters:{}}))
 need(typeof view==='object'&&!JSON.stringify(view).includes(token))
 const before=await controls()
 need(before.activity.length>=4&&!JSON.stringify(before.activity).includes('Demo Cafe'))
 await edit({task:'pause',id:'site'})
 need((await rpc('get_accounts')).isError)
 await edit({task:'resume',id:'site'})
 need((await query('get_accounts')).accounts.length===1)
 await edit({task:'revoke',id:'site'})
 need((await rpc('get_accounts')).isError&&(await rpc('finance_overview')).isError)
 await assert.rejects(edit({task:'legacy',acceptFullScope:true}))
 need((await controls()).profiles.length===0)
 const id=randomBytes(16).toString('hex')
 const bearer='ktr1_'+id+'_'+randomBytes(32).toString('hex')
 const remoteKey='mcp1:'+createHash('sha256').update('kontur-mcp/1/'+h.CALLBACK+'/mcp/'+bearer).digest('hex')
 const remote=async(method,params={},auth=bearer)=>h.post({id:1,jsonrpc:'2.0',method,params},
   {authorization:'Bearer '+auth,accept:'application/json, text/event-stream'},'/mcp?forceFunctionRegion=eu-central-1')
 await edit({task:'grant',id,name:'Personal connector',key:remoteKey,until:day,scope})
 const profile=await controls()
 need(profile.profiles[0]?.remoteUntil===day&&![remoteKey,bearer].some(s=>JSON.stringify(profile).includes(s)))
 need((await remote('tools/list',{},remoteKey)).status===401)
 const list=await json(remote('tools/list'))
 need(list.result.tools.length===scope.tools.length)
 const {result}=await json(remote('tools/call',{name:'get_transactions',arguments:{}}))
 need(result.structuredContent.items.length===1&&result.structuredContent.items[0].amount===-420)
 need(!JSON.stringify(result).includes('Demo Cafe'))
 await edit({task:'revoke',id})
 need((await remote('tools/list')).status===401)
 console.log('PASS · scoped remote MCP, redaction, verifier isolation and revocation')
 console.log('PASS · Mac and Web shared edits, owner isolation, restricted MCP reads, no fallback on revocation')
}catch(e){
 const line=e.stack?.split('\n').find(s=>s.includes('/tests/')&&s.includes('.mjs:'))
 console.error('FAIL',e.name,/^[a-zA-Z0-9 ·,_-]{1,120}$/.test(e.message)?e.message:'service check',line?.split('/tests/').pop())
 process.exitCode=1
}finally{await h?.close()}
