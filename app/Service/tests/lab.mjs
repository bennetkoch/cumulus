// One synthetic installation per process, never a connector to a real project.
// The only database is in memory. Outbound HTTP/S requests are rejected.
import {PGlite} from '@electric-sql/pglite'
import {readFileSync} from 'node:fs'
import {registerHooks} from 'node:module'
import {pathToFileURL} from 'node:url'
import {join} from 'node:path'
import {makeBundle} from '../prepare.mjs'

export function need(v,source='check'){ if(!v)throw Error(source) }
const file=(base,path)=>pathToFileURL(join(base,path)).href
function store(db){
  function query(chunks,...args){
    if(!chunks.raw)return {items:chunks}
    const params=[]
    const push=v=>{params.push(v); return '$'+params.length}
    let text=chunks[0]
    for(const [i,v] of args.entries()){
      text+=(v?.items?'('+v.items.map(push).join(',')+')':push(v))+chunks[i+1]
    }
    return db.query(text,params).then(r=>r.rows)
  }
  query.begin=fn=>db.transaction(tx=>fn(store(tx)))
  query.end=async()=>{}
  return query
}
export async function lab(){
  const bundle=makeBundle()
  need(bundle.example && !globalThis.Deno,'Test environment only')
  const db=new PGlite()
  await db.waitReady
  await db.exec(readFileSync(new URL('./lab.sql',import.meta.url),'utf8'))
  await db.exec(bundle.schema)
  globalThis.testStore=store(db)
  globalThis.Deno={serve(){},env:{get:key=>key==='SB_REGION'?'eu-central-1':undefined}}
  const hooks=registerHooks({
    resolve(specifier,context,next){
      if(specifier.startsWith('npm:')){
        if(specifier==='npm:postgres@3.4.8')return {shortCircuit:true,url:'data:text/javascript,export default function(){return globalThis.testStore}'}
        need(/^npm:(unpdf|postal-mime)@/.test(specifier),'Unexpected network import')
        return {shortCircuit:true,url:'data:text/javascript,export default function noop(){throw Error("disabled for demo")};export const getDocumentProxy=noop,addressParser=noop;'}
      }
      return next(specifier,context)
    }
  })
  const {handler}=await import(file(bundle.edge,'index.ts'))
  const {ORIGIN,CALLBACK}=await import(file(bundle.edge,'engine.ts'))
  const {default:worker}=await import(file(bundle.worker,'index.js'))
  const mock=await import('./workspace_mock.mjs')
  hooks.deregister()
  need(ORIGIN==='https://kontur.example.invalid'&&CALLBACK==='https://'+'x'.repeat(20)+'.supabase.co/functions/v1/finance')
  const project=new URL(CALLBACK).origin
  const {rows:[set]}=await db.query("select decrypted_secret from vault.decrypted_secrets where name='pf_web_config'")
  const env={PF_OWNER:'demo@example.invalid',PF_OWNER_ID:'fake-user',PF_READER:set.decrypted_secret,PF_PUBLISHABLE:'sb_publishable_fixture'}
  const queryAs=async (role,token,text)=>db.transaction(async t=>{
    need(['anon','authenticated','service_role'].includes(role))
    await t.query('set local role '+role)
    await t.query("select set_config('request.headers',$1,true)",[JSON.stringify({'x-pf-token':token})])
    return (await t.query(text)).rows
  })
  const post=(data,headers={},path='')=>{
    const body=JSON.stringify(data)
    return handler(new Request(CALLBACK+path,{method:'POST',headers:{'content-type':'application/json',
      'content-length':String(Buffer.byteLength(body)),...headers},body}))
  }
  const site=(path,input,author={},settings=env)=>worker.fetch(new Request(ORIGIN+path,
   {method:input?'POST':'GET',headers:{origin:ORIGIN,'oai-authenticated-user-id':env.PF_OWNER_ID,
    'oai-authenticated-user-email':env.PF_OWNER,'x-pf-view':'1','content-type':'application/json',...author},
    ...(input?{body:JSON.stringify(input)}:{})}),settings)
  const originalFetch=globalThis.fetch
  const net={attempts:0}
  globalThis.fetch=async(url,opts)=>{
    if(url===CALLBACK+'/agent'&&opts.method==='POST')return post(JSON.parse(opts.body),opts.headers,'/agent')
    if(typeof url==='string'&&url.startsWith(project+'/rest/v1/')&&opts.method==='GET'){
      const path=new URL(url).pathname
      need([ '/rest/v1/pf_snapshot','/rest/v1/pf_live' ].includes(path),'Unknown data path')
      need(opts.credentials==='omit'&&opts.redirect==='error'&&opts.headers.apikey===env.PF_PUBLISHABLE)
      return Response.json(await queryAs('anon',opts.headers['x-pf-token'],path.endsWith('pf_snapshot')?
        'select slot,revision,brief from public.pf_snapshot':'select slot,revision,payload from public.pf_live'))
    }
    net.attempts++
    throw Error('External request blocked')
  }
  const queue=async()=>{
    const {rows:[r]}=await db.query('delete from net.queue where id=(select min(id) from net.queue) returning url,body,headers')
    need(r&&r.url===CALLBACK&&r.headers['x-region']==='eu-central-1','Dispatch destination')
    return ()=>post(r.body,r.headers)
  }
  const startup=await queue()
  need((await startup()).status===200,'First use')
  need((await startup()).status===401,'Setup reused')
  const {rows:[otp]}=await db.query("select decrypted_secret as code from vault.decrypted_secrets where name='pf_phone_pair'")
  const pair=()=>post({action:'pair',code:otp.code},{origin:ORIGIN})
  const auth=await pair()
  need(auth.status===200&& (await pair()).status===401,'Pairing code reused')
  const session=await auth.json()
  const send=body=>post(body,{origin:ORIGIN,authorization:'Bearer '+session.token})
  const proof=async()=>{
    const {viewGrant,challenge}=await (await send({action:'status',purpose:'office'})).json()
    const token=await site('/api/finance-view',{view:'office',filters:{challenge},grant:viewGrant})
    need(token.status===200,'Owner challenge')
    return {grant:viewGrant,proof:(await token.json()).proof}
  }
  const request=async data=>send({...data,...await proof()})
  const json=async r=>{const reply=await r;need(reply.status===200,'Unexpected status '+reply.status);return reply.json()}
  const controls=()=>json(request({action:'control'}))
  const mac=packet=>post(packet,{},'/workspace')
  const rpc=(name,args={},extra={})=>json(site('/mcp',{jsonrpc:'2.0',method:'tools/call',id:1,params:{name,arguments:args}},extra)).then(r=>r.result)
  const close=async()=>{globalThis.fetch=originalFetch;await db.close();need(net.attempts===0,'Unexpected outbound call')}
  return {db,queryAs,session,env,site,send,proof,request,post,json,controls,mac,rpc,mock,ORIGIN,CALLBACK,queue,close,bundle}
}
