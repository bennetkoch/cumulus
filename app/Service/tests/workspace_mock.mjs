// Only ephemeral keys, only for tests against office_harness.
import {generateKeyPairSync, sign} from 'node:crypto'
import {CALLBACK} from '../edge/engine.ts'
export const key=()=>generateKeyPairSync('ec',{namedCurve:'prime256v1'})
export const point=k=>k.publicKey.export({type:"spki",format:"der"}).subarray(-65).toString('hex')
const sig=(k,s)=>sign('sha256',Buffer.from(s),{key:k.privateKey,dsaEncoding:'ieee-p1363'}).toString('hex')
export function signedWindow(opened=Date.now(),audience=CALLBACK+'/workspace',root,preview=false){
 const ephemeral=key(), ticket=point(ephemeral)
 const prefix=[preview?'kontur-preview/1':'kontur-workspace/1',audience,point(root),opened,ticket].join('\n')
 const consent=sig(root,'open\n'+prefix)
 let number=0
 return (request={op:'sync'},sent=Date.now())=>{
  const body=JSON.stringify(request)
  number++
  return {action:'workspace',...(preview?{preview:true}:{}),client:point(root),ticket,opened,consent,sent,number,body,
    signature:sig(ephemeral,['request',prefix,number,sent,body].join('\n'))}
 }
}
