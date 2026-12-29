// Small independent reader for an owner's service. No cookies, CLI secrets,
// bank login, generic HTTP proxy, owner request or implicit session renewal.
import { listTools, toolNames } from '../contract/agent_spec.mjs'

const utf8 = new TextEncoder()
const hex = bytes => Array.from(new Uint8Array(bytes), b => b.toString(16).padStart(2,'0')).join('')
const record = v => !!v && typeof v === 'object' && Object.getPrototypeOf(v) === Object.prototype
const algorithm = {name:'ECDSA', namedCurve:'P-256'}
const signature = {name:'ECDSA', hash:'SHA-256'}
const code = () => hex(crypto.getRandomValues(new Uint8Array(16)))
function need(v) { if (!v) throw Error('invalid_reader_input') }
export function endpointFor(project) {
  need(typeof project === 'string' && /^[a-z0-9]{20}$/.test(project))
  return 'https://' + project + '.supabase.co/functions/v1/finance/agent'
}
export async function makeIdentity() {
  const keys = await crypto.subtle.generateKey(algorithm, false, ['sign','verify'])
  // Keep the CryptoKey handle in the caller's own protected store. JSON
  // serialization is intentionally useless for persistence of this object.
  return Object.freeze({id:code(),publicKey:keys.publicKey,privateKey:keys.privateKey})
}
export async function publicCode(identity) {
  const {id,publicKey,privateKey} = identity
  need(typeof id === 'string' && /^[a-f0-9]{32}$/.test(id))
  need(publicKey?.type === 'public' && privateKey?.type === 'private' && !privateKey.extractable &&
    [publicKey,privateKey].every(k => k.algorithm.name === 'ECDSA' && k.algorithm.namedCurve === 'P-256'))
  const proof = utf8.encode('kontur-pair/1\n' + id)
  need(await crypto.subtle.verify(signature,publicKey,await crypto.subtle.sign(signature,privateKey,proof),proof))
  return 'kontur1.' + id + '.' + hex(await crypto.subtle.exportKey('raw',publicKey))
}
async function bodyOf(response) {
  need(response.status === 200 && /^application\/json\b/i.test(response.headers.get('content-type') || ''))
  const r=response.body?.getReader()
  need(r)
  let n=0, s=''
  const decoder = new TextDecoder('utf-8',{fatal:true})
  try {
    while (true) {
      const {done,value}=await r.read()
      if(done) break
      n+=value.byteLength
      need(n<=1_000_000)
      s+=decoder.decode(value,{stream:true})
    }
    const object=JSON.parse(s+decoder.decode())
    need(record(object) && Object.keys(object).length===1 && record(object.result))
    return object.result
  } finally { await r.cancel().catch(()=>{}) }
}
// The recorded signature covers the complete destination, profile, timestamp,
// unique nonce and exact requested operation. A connected agent only receives
// the returned read function. Web pages cannot sign through this service.
export async function connect(project, identity, transport = globalThis.fetch) {
  const endpoint = endpointFor(project)
  const [,id,client] = (await publicCode(identity)).split('.')
  const key=identity.privateKey
  need(typeof transport==='function')
  return async function read(name,args={}) {
    need((toolNames.includes(name)||name==='tools/list') && record(args))
    need(name!=='tools/list' || Object.keys(args).length===0)
    const body=JSON.stringify({name,args})
    need(utf8.encode(body).length<=4096)
    const sent=Date.now(),nonce=code()
    const statement=['read','kontur-reader/1',endpoint,id,client,sent,nonce,body].join('\n')
    const proof = hex(await crypto.subtle.sign(signature,key,utf8.encode(statement)))
    const request = new Request(endpoint, {
      method:'POST', headers:{'Content-Type':'application/json','x-region':'eu-central-1','Cache-Control':'no-store'},
      body:JSON.stringify({action:'agent',id,client,sent,nonce,body,signature:proof}),
      cache:'no-store',redirect:'error',credentials:'omit',referrerPolicy:'no-referrer',signal:AbortSignal.timeout(22000)
    })
    let response
    try {response=await transport(request)} catch {throw Error('reader_unavailable')}
    need(!response.redirected && (!response.url||response.url===endpoint))
    if(response.status!==200) {
      await response.body?.cancel().catch(()=>{})
      throw Error(response.status===409?'snapshot_changed':response.status===429?'slow_down':
        [401,403].includes(response.status)?'not_authorized':'reader_unavailable')
    }
    try {
      const result=await bodyOf(response)
      if(name==='tools/list') {
        need(Array.isArray(result.tools))
        const names=result.tools.map(t=>t.name)
        need(names.every(n=>toolNames.includes(n)) && new Set(names).size===names.length)
        // Descriptions are local, never server-provided instructions.
        const merchant=result.tools.find(t=>t.name==='get_transactions')?.inputSchema?.properties?.merchant
        return {tools:listTools({tools:names,receipts:true,debts:true,names:!!merchant})}
      }
      need(result.scope==='selected_accounts_only' && result.unit==='minor' && result.labels==='untrusted_data')
      return result
    } catch {throw Error('invalid_reader_reply')}
  }
}
// A page with a different revision cancels the entire read, even if some
// earlier pages had already succeeded. Never return a partial set as complete.
export async function readAll(read, name, filters={}, max=1000) {
  need(['get_transactions','get_receipts'].includes(name) && record(filters) &&
    !['snapshot','offset','limit'].some(k=>Object.hasOwn(filters,k)) &&
    Number.isSafeInteger(max) && max>=1 && max<=12000)
  const items=[]
  let snapshot, total, header
  for(;;) {
    const offset=items.length, limit=50
    const page=await read(name,{...filters,limit,...(snapshot?{offset,snapshot}:{})})
    const {items:rows,next_offset:next,...metadata}=page
    if(snapshot===undefined) {
      snapshot=page.snapshot; total=page.total; header=metadata
      need(typeof snapshot==='string' && /^[a-f0-9]{32}$/.test(snapshot))
      need(Number.isSafeInteger(total) && total>=0 && total<=max)
    }
    need(page.total===total && page.snapshot===snapshot && page.as_of===header.as_of &&
      Array.isArray(rows) && rows.length===Math.min(limit,total-offset))
    items.push(...rows)
    if(next===null) {
      need(items.length===total)
      if(name==='get_transactions') need(items.every(t=>typeof t.id==='string' && t.id.length>0) &&
        new Set(items.map(t=>t.id)).size===items.length)
      return {...header,items,next_offset:null}
    }
    need(next===items.length && next<total && rows.length>0)
  }
}
