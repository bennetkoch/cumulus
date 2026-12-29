// Fresh single-owner installation. This path accepts no aliases, credentials
// or historical ledger from the network. The configured starter alias is an
// empty slot. A fresh project has no hosted or local delegate.
import { token, initial, digest, crypt, b64, assert } from "./engine.ts";
import { createKeys, supportedCurrency } from "./enable.ts";
import { freshOffice, type Seed } from "./office.ts";
import { emptyPlan } from "./planning.ts";
import { compose } from "./compose.ts";
export type InstallData={token:string;live:string;brief:string;floor:number;liveFloor:number};

async function emptyBrief(secret:string,value:unknown){
  const bytes=Uint8Array.from(secret.match(/../g)!,d=>Number.parseInt(d,16));
  const key=await crypto.subtle.importKey("raw",bytes,"AES-GCM",false,["encrypt"]);
  const iv=crypto.getRandomValues(new Uint8Array(12));
  const encode=(s:string)=>new TextEncoder().encode(s);
  const text=await crypto.subtle.encrypt({name:"AES-GCM",iv,additionalData:encode("PFC/portal")},key,encode(JSON.stringify(value)));
  const out=new Uint8Array(15+text.byteLength);
  out.set(encode("PFC"));out.set(iv,3);out.set(new Uint8Array(text),15);
  return b64(out);
}
export async function openEmpty(config:InstallData){
  const keys=[config.token,config.brief,config.live];
  assert(keys.every(k=>typeof k==="string" && /^[0-9a-f]{64}$/.test(k)) &&
    new Set(keys).size===3&&config.floor===1&&config.liveFloor===1,"setup");
  // Replaced by prepare.mjs after strict offline validation.
  const alias="__FIRST_ALIAS__",kind="__FIRST_KIND__",currency="__FIRST_CURRENCY__";
  assert(supportedCurrency(currency),"setup");
  const app=await createKeys();
  const state=initial({...app,kid:""},{portal:config.live,anchor:token()},[{alias,currency,kind}]);
  state.office=freshOffice();
  state.control={profiles:[],hosted:true,cadence:{}};
  const accounts=[{account:alias,kind,currency,balance:null,as_of:null}];
  // No prefilled rules, amounts, account IDs or assumed history.
  const policy:Seed={v:1,enabled:true,revision:1,confirmed_flows:{},rows:[],batches:[],card:null,
    mobile:{rows:[],accounts,documents:[],plan:emptyPlan(),allocations:[],proposals:[],invoices:[]}};
  const anchor=await digest("pf-rule-v1/"+state.keys.anchor+"/"+state.keys.portal);
  const rules=await crypt(anchor,"rules/1",policy);
  const projection=await compose(state,1,policy,true);
  assert(projection.desk&&projection.desk.accounts.length===1&&projection.desk.rows.length===0,"setup");
  const brief=await emptyBrief(config.brief,{revision:1,cloud_revision:1,empty_seed:true,
    generated:projection.desk.generated,ignored:[],accounts,transactions:[],overview:projection.desk.summary,receipts:{candidates:[]}});
  return {state,rules,brief};
}
