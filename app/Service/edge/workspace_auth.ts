// A short-lived signing key is delegated by the owner's hardware key.
// The request binds the exact operation bytes to one HTTPS audience.
// Database reservation is mandatory after proof verification, even on reads.
const bytes = new TextEncoder();
const point = /^04[a-f0-9]{128}$/;
const signature = /^[a-f0-9]{128}$/;
export const SESSION_MS = 900000;
const DELAY_MS = 90000;
const decode = (s: string) => Uint8Array.from(s.match(/../g)!, p => parseInt(p,16));
function allow(ok:unknown): asserts ok { if(!ok) throw Error("access"); }
async function valid(key:string, payload:string, sig:string) {
  try {
    const publicKey=await crypto.subtle.importKey("raw",decode(key),{name:"ECDSA",namedCurve:"P-256"},false,["verify"]);
    return await crypto.subtle.verify({name:"ECDSA",hash:"SHA-256"}, publicKey,decode(sig),bytes.encode(payload));
  } catch {return false}
}
export type DeviceProof = { client:string; ticket:string; opened:number; number:number; sent:number; preview?:boolean };
export function checkTime(v:DeviceProof,now=Date.now()) {
  allow(Number.isSafeInteger(v.opened)&&Number.isSafeInteger(v.sent)&&Number.isSafeInteger(v.number));
  allow(v.opened>0 && v.opened<=v.sent && v.sent<=now+15000 && v.opened<=now+15000 &&
    now<v.opened+SESSION_MS && v.sent<v.opened+SESSION_MS && v.sent>=now-DELAY_MS && v.number>0 && v.number<=4096);
}
export async function validateProof(input:unknown,audience:string,now=Date.now()) {
  const x=input as DeviceProof & {action:string;consent:string;signature:string;body:string};
  allow(x && (x.preview===undefined || x.preview===true) && 
    Object.keys(x).filter(k=>k!=="preview").sort().join(",")==="action,body,client,consent,number,opened,sent,signature,ticket" &&
    x.action==="workspace" && [x.ticket,x.client].every(k=>typeof k==="string" && k.length===130&&point.test(k)) &&
    x.ticket!==x.client && [x.consent,x.signature].every(k=>typeof k==="string"&&k.length===128&&signature.test(k)) &&
    typeof x.body==="string" && bytes.encode(x.body).byteLength<=8192);
  checkTime(x,now);
  const prefix=[x.preview?"kontur-preview/1":"kontur-workspace/1", audience,x.client,x.opened,x.ticket].join("\n");
  allow(await valid(x.client,"open\n"+prefix,x.consent));
  allow(await valid(x.ticket,["request",prefix,x.number,x.sent,x.body].join("\n"),x.signature));
  let inner;
  try { inner=JSON.parse(x.body) }catch { throw Error("access") }
  allow(inner && !Array.isArray(inner) && Object.getPrototypeOf(inner)===Object.prototype);
  allow(!x.preview || inner.op==="sync");
  return {proof:{preview:x.preview===true,client:x.client,ticket:x.ticket,opened:x.opened,number:x.number,sent:x.sent}, request:inner as Record<string,unknown>};
}
