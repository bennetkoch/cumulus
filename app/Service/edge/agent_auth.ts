// MCP accesses are separate from workspace authentication. There is no exchange
// of a reader credential for an owner session. Reject browser credentials.
const enc=new TextEncoder();
const bytes=(s:string)=>Uint8Array.from(s.match(/../g)!,p=>parseInt(p,16));
const pattern=(s:unknown,re:RegExp):s is string=>typeof s==="string"&&re.test(s);
function allow(v:unknown):asserts v {if(!v)throw Error("access")}
const p256={name:"ECDSA",namedCurve:"P-256"};
const ed={name:"Ed25519"};
const point=/^04[0-9a-f]{128}$/;
const stamp=/^[0-9a-f]{128}$/;
const handle=/^[0-9a-f]{32}$/;
const enable=(site:boolean,key:string)=>crypto.subtle.importKey("raw",bytes(key),site?ed:p256,false,["verify"]);
export async function validAgentKey(id:string,key:string){
  if(!(id==="site"?/^[0-9a-f]{64}$/:point).test(key)||/^0+$/.test(key))return false;
  try{await enable(id==="site",key);return true}catch{return false}
}
async function verify(site:boolean,key:string,sig:string,msg:string){
  try{
    return await crypto.subtle.verify(site?ed:{name:"ECDSA",hash:"SHA-256"},await enable(site,key),bytes(sig),enc.encode(msg));
  }catch{return false}
}
export function freshProof(sent:number,now=Date.now()){
  allow(Number.isSafeInteger(sent)&&sent>=now-90000&&sent<=now+15000);
}
type Packet={action:string;id:string;client:string;sent:number;nonce:string;body:string;signature:string;
  ticket?:string;opened?:number;consent?:string};
export async function readProof(input:unknown,audience:string,now=Date.now()){
  const p=input as Packet;
  allow(p&&p.action==="agent"&&(p.id==="site"||pattern(p.id,handle))&&pattern(p.nonce,handle)&&
    pattern(p.signature,stamp)&&typeof p.body==="string"&&enc.encode(p.body).length<=4096);
  const delegated=p.opened!==undefined;
  allow(Object.keys(p).sort().join(",")===(delegated?
    "action,body,client,consent,id,nonce,opened,sent,signature,ticket":"action,body,client,id,nonce,sent,signature"));
  freshProof(p.sent,now);
  const site=p.id==="site";
  allow(pattern(p.client,site?/^[0-9a-f]{64}$/:point));
  let key=p.client;
  const prefix=["kontur-reader/1",audience,p.id,p.client];
  if(delegated){
    allow(!site&&pattern(p.ticket,point)&&pattern(p.consent,stamp)&&p.ticket!==p.client&&
      typeof p.opened==="number"&&Number.isSafeInteger(p.opened)&&p.opened<=p.sent&&
      p.sent<p.opened+900000&&now<p.opened+900000);
    prefix.push(String(p.opened),p.ticket);
    allow(await verify(false,p.client,p.consent,["open",...prefix].join("\n")));
    key=p.ticket;
  }
  allow(await verify(site,key,p.signature,["read",...prefix,p.sent,p.nonce,p.body].join("\n")));
  let data:unknown;
  try{data=JSON.parse(p.body)}catch{throw Error("access")}
  const r=data as Record<string,unknown>;
  allow(r&&Object.keys(r).sort().join(",")==="args,name"&&typeof r.name==="string"&&r.name.length<=64&&
    r.args&&typeof r.args==="object"&&Object.getPrototypeOf(r.args)===Object.prototype);
  return {id:p.id,key:p.client,sent:p.sent,opened:p.opened,nonce:p.nonce,name:r.name,args:r.args as Record<string,unknown>};
}
