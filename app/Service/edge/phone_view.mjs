// The phone bearer stays at the paired Edge origin. A signed, short-lived
// permission for the read-only web view is useful only with a signed-in owner.
const enc=new TextEncoder()
const context=enc.encode('privatfinanzen/phone/view-only/v1')
const bytes=hex=>Uint8Array.from(hex.match(/../g),v=>parseInt(v,16))
const hex=data=>Array.from(new Uint8Array(data),x=>x.toString(16).padStart(2,'0')).join('')
async function viewKey(secret) {
  if(!/^[a-f0-9]{64}$/.test(secret))throw Error('configuration')
  const key=await crypto.subtle.importKey('raw',bytes(secret),'HKDF',false,['deriveKey'])
  return crypto.subtle.deriveKey({name:'HKDF',hash:'SHA-256',salt:context,info:enc.encode('private-site')},
    key,{name:'HMAC',hash:'SHA-256',length:256},false,['sign','verify'])
}
export async function issueView(secret,sessionEnd) {
  const until=Math.min(Date.now()+125000,sessionEnd)
  if(!Number.isSafeInteger(until)||until<=Date.now())throw Error('access')
  const body=until+'.'+hex(crypto.getRandomValues(new Uint8Array(16)))
  return body+'.'+hex(await crypto.subtle.sign('HMAC',await viewKey(secret),enc.encode(body)))
}
export async function verifyView(secret,value) {
  if(typeof value!=='string'||!/^\d{13}\.[0-9a-f]{32}\.[0-9a-f]{64}$/.test(value))return false
  const [until,nonce,signature]=value.split('.')
  if(Number(until)<=Date.now()||Number(until)>Date.now()+130000)return false
  return crypto.subtle.verify('HMAC',await viewKey(secret),bytes(signature),enc.encode(until+'.'+nonce))
}

// A site acknowledgement has a different MAC domain and is bound to one
// paired session by the Edge challenge. It is not a standalone credential.
const challengePattern=/^[0-9a-f]{64}$/
const deskBody=(grant,challenge)=>enc.encode('pf/owner-office/1/'+grant+'/'+challenge)
export async function issueOffice(secret,grant,challenge) {
  if(typeof challenge!=='string'||!challengePattern.test(challenge)||!await verifyView(secret,grant))throw Error('access')
  return hex(await crypto.subtle.sign('HMAC',await viewKey(secret),deskBody(grant,challenge)))
}
export async function verifyOffice(secret,grant,challenge,proof) {
  if(typeof proof!=='string'||!challengePattern.test(proof)||typeof challenge!=='string'||!challengePattern.test(challenge)||
     !await verifyView(secret,grant))return false
  return crypto.subtle.verify('HMAC',await viewKey(secret),bytes(proof),deskBody(grant,challenge))
}

