// Only used on the trusted Sites worker. The existing deployment-specific
// credentials yield a domain-separated signing key. No secret is sent to the
// browser, returned by MCP, added to the URL, or persisted by this module.
const encode=s=>new TextEncoder().encode(s)
const bytes=s=>Uint8Array.from(s.match(/../g),n=>parseInt(n,16))
const hex=b=>Array.from(new Uint8Array(b),n=>n.toString(16).padStart(2,'0')).join('')
const endpoint="https://__PROJECT_REF__.supabase.co/functions/v1/finance/agent"
function check(v){if(!v)throw Error('access')}
async function identity(env){
  const {brief,live,token}=JSON.parse(env.PF_READER)
  check([brief,live,token].every(v=>typeof v==="string"&&/^[a-f0-9]{64}$/.test(v)))
  const input=await crypto.subtle.importKey("raw",bytes(brief+live+token),"HKDF",false,["deriveBits"])
  const seed=await crypto.subtle.deriveBits({name:"HKDF",hash:"SHA-256",salt:encode("kontur-site-ed25519/1"),
    info:encode(endpoint)},input,256)
  const raw=Uint8Array.from([...bytes("302e020100300506032b657004220420"),...new Uint8Array(seed)])
  const key=await crypto.subtle.importKey("pkcs8",raw,{name:"Ed25519"},true,["sign"])
  raw.fill(0)
  const {x}=await crypto.subtle.exportKey("jwk",key)
  check(typeof x==="string"&&x.length===43)
  const client=hex(Uint8Array.from(atob(x.replaceAll("-","+").replaceAll("_","/")+"="),x=>x.charCodeAt(0)))
  check(client.length===64)
  // Only the public point is returned outside this private signing closure.
  return {client,sign:async message=>hex(await crypto.subtle.sign({name:"Ed25519"},key,encode(message)))}
}
export async function hostedKey(env){return (await identity(env)).client}
export async function hostedCall(env,name,args){
  const body=JSON.stringify({name,args})
  check(encode(body).length<=4096)
  const identityKey=await identity(env),client=identityKey.client
  const nonce=hex(crypto.getRandomValues(new Uint8Array(16))),sent=Date.now(),id="site"
  const signature=await identityKey.sign(["read","kontur-reader/1",endpoint,id,client,sent,nonce,body].join("\n"))
  const response=await fetch(endpoint,{method:"POST",redirect:"error",credentials:"omit",signal:AbortSignal.timeout(12000),
    headers:{"content-type":"application/json","x-region":"eu-central-1","cache-control":"no-store"},
    body:JSON.stringify({action:"agent",id,client,sent,nonce,body,signature})})
  if(response.status===409)throw Error("snapshot_changed")
  check(response.status===200)
  const {result}=await response.json()
  check(result&&typeof result==="object"&&!Array.isArray(result))
  return result
}
