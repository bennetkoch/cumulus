// All durable configuration lives inside the existing encrypted engine envelope.
// A scope is frozen against account identity changes. No grants are implicit.
import { type State, cadence, digest, feed } from "./engine.ts";
import { type Desk, requireCurrent } from "./office.ts";
import { fields, validLabel, day, days, requireOK as ok } from "./planning.ts";
import { initialPreferences, pluginTools } from "./preferences.ts";
import { listTools, catalog, toolNames } from "./agent_spec.mjs";
import { type Ledger, type LedgerAccount, type Scope, queryLedger } from "./agent_kit.ts";
import { validAgentKey } from "./agent_auth.ts";
export type Profile = Scope & {
  id:string; name:string; key:string; until:string; active:boolean;
  // A remote bearer has a non-extendable lifetime. Only its verifier is stored.
  remoteUntil?:string;
  bindings:string[]; assetBindings?:string[]; fingerprint:string; changed:string;
};
export type Control = { profiles:Profile[]; hosted:boolean; cadence:Record<string,number> };
const empty=():Control=>({profiles:[],hosted:false,cadence:{}});
const stamp=(s:State,a:Desk["accounts"][number])=>JSON.stringify([
  a.account,a.currency,a.kind,a.manual===true,a.linked===true,
  s.connections[a.account]?.account.identity??null,s.identities[a.account]??null
]);
function bindings(s:State,d:Desk,accounts:string[]){
  return accounts.map(name=>{
    const a=d.accounts.find(x=>x.account===name);
    ok(a,"desk_account");
    return stamp(s,a);
  });
}
function assetStamp(s:State,id:string){
  const value=s.preferences?.assets.find(a=>a.id===id);
  return value ? JSON.stringify([value.id,value.currency,value.kind,value.name]):"";
}
export function status(s:State,d:Desk,p:Profile){
  if(!p.active)return "paused";
  if(p.key.startsWith("mcp1:")&&(!day(p.remoteUntil)||p.remoteUntil<d.today||p.until>p.remoteUntil))return "expired";
  if(p.id==="site"&&(!s.control?.hosted||s.preferences?.plugin===false))return "disabled";
  if(!day(p.until)||p.until<d.today)return "expired";
  if(!p.accounts.length||p.accounts.length!==p.bindings.length||p.accounts.some((name,i)=>{
    const a=d.accounts.find(x=>x.account===name);
    return !a||stamp(s,a)!==p.bindings[i];
  }))return "changed";
  if((p.assets??[]).some((id,i)=>!assetStamp(s,id)||assetStamp(s,id)!==p.assetBindings?.[i]))return "changed";
  return "active";
}
export async function agentView(s:State,d:Desk,g:Profile,name:string,args:Record<string,unknown>){
  ok(status(s,d,g)==="active","desk_agent_blocked");
  if(name==="tools/list"){
    fields(args,"");
    return {tools:listTools(g)};
  }
  return await queryLedger(dataFor(s,d),g,name,args);
}
export function dataFor(s:State,d:Desk):Ledger{
  const f=feed(s,d.version.seq);
  const accounts:LedgerAccount[]=d.accounts.map(a=>{
    const account=a.account,b=f.accounts.find(x=>x.account===account);
    const stale=d.summary.currencies[a.currency]?.unusable_balances.find(x=>x.account===account);
    const flags:string[]=[],refs:LedgerAccount["references"]=[];
    const flag=(v:unknown,key:string)=>{if(v&&!flags.includes(key))flags.push(key)};
    flag(stale,stale?.reason==="newer_bookings"?"newer_bookings":stale?.reason==="stale"?"balance_stale":"unconfirmed");
    flag(d.rows.some(t=>t.account===account&&t.status!=="ignored"&&t.reasons.some(r=>
      ["overlap","possible_duplicate","id_conflict","provider_status_changed"].includes(r))),"duplicate");
    if(b){
      flag(!s.connections[account],"reconnect");
      flag(!cadence(s,account),"paused");
      flag(!b.last||Date.parse(b.last)<Date.parse(d.generated)-86400000,"stale");
      flag(!(Date.parse(b.expires)>Date.parse(d.generated)),"expired");
      flag(b.failure,"provider_error");
      flag(b.ambiguousDirection,"direction");
      flag(b.excluded,"currency");
      flag(b.missingBooked||b.issue==="Historie prüfen","gap");
      flag(b.closingMismatch||b.balanceRegressed,"discrepancy");
      flag(b.history&&!b.history.complete,"incomplete");
      flag(f.inventory.items.some(i=>i.alias===account&&i.duplicate),"duplicate");
      if(b.balanceMeta?.status&&b.balanceMeta.status!=="booked")flag(true,b.balanceMeta.status);
      if(!b.excluded&&!b.failure)for(const v of b.observations??[]){
        if(v.type==="CLAV"||v.type==="ITAV")refs.push({basis:v.type,as_of:v.reference_date??b.balanceCheckedAt??null,
          amount:v.amount,status:"available_may_include_credit"});
      }
      if(b.baseline){
        const v=b.baseline;
        refs.push({basis:v.kind,as_of:v.observed_at??v.as_of,amount:v.amount,status:"dated_reference"});
        if(v.derived!=null&&v.through&&!v.reason)refs.push({basis:"derived",as_of:v.through,amount:v.derived,status:"derived_not_booked"});
      }
    }
    let loan:LedgerAccount["loan"];
    const seen=new Set<string>();
    const proven=d.evidence.filter(e=>e.account===account&&e.currency===a.currency&&e.reason==="confirmed")
      .sort((x,y)=>y.end.localeCompare(x.end));
    for(const e of proven){
      if(seen.has(e.kind)||e.amount==null||["pending","scheduled","unavailable","pay_later"].includes(e.kind))continue;
      seen.add(e.kind);
      refs.push({basis:e.kind,amount:e.amount,as_of:e.end,status:"owner_observation"});
      if(e.kind==="debt"&&e.loan)loan={as_of:e.end,phase:e.loan.phase,outstanding:Math.max(0,-e.amount),
        rate_bps:e.loan.rate_bps,payouts:e.loan.payouts,unknown_from:e.loan.unknown_from};
    }
    return {account,kind:a.kind,currency:a.currency,linked:!!a.linked,amount:a.balance,as_of:a.as_of,
      basis:a.balance===null?null:b?b.balanceMeta?.selected??null:
        ["statement","cash","app"].includes(a.source??"")?a.source!:"dated_reference",flags,checked:b?.last??null,
      references:refs,loan,window:b?.history??null};
  });
  const links=new Map<string,Desk["allocations"]>();
  for(const l of d.allocations){if(!links.has(l.document))links.set(l.document,[]);links.get(l.document)!.push(l)}
  return {today:d.today,accounts,valuations:s.preferences?.assets??[],rows:d.rows,series:d.plan.recurring,subscriptions:d.summary.subscriptions,
    events:Object.values(d.summary.currencies).flatMap(c=>c.upcoming),
    receipts:d.documents.map(doc=>({...doc,links:links.get(doc.id)??[]}))};
}
function scope(input:unknown,d:Desk,s:State):Scope {
  fields(input,"accounts tools names debts receipts","assets");
  const {accounts,tools,names,debts,receipts,assets=[]}=input;
  ok(Array.isArray(accounts)&&accounts.length>=1&&accounts.length<=50&&new Set(accounts).size===accounts.length&&
    accounts.every(x=>typeof x==="string"&&d.accounts.some(a=>a.account===x&&(a.kind!=="loan"||debts===true)))&&
    Array.isArray(tools)&&tools.length>0&&tools.length<=catalog.length&&new Set(tools).size===tools.length&&
    tools.every(n=>typeof n==="string"&&toolNames.includes(n))&&typeof names==="boolean"&&
    typeof debts==="boolean"&&typeof receipts==="boolean"&&(receipts||!tools.includes("get_receipts"))&&
    (debts||!tools.includes("get_debts")),"desk_scope");
  ok(Array.isArray(assets)&&assets.length<=64&&new Set(assets).size===assets.length&&
    (!assets.length||tools.includes("get_net_worth"))&&assets.every(id=>{
      const a=s.preferences?.assets.find(a=>a.id===id);
      return a&&d.accounts.some(x=>accounts.includes(x.account)&&x.currency===a.currency);
    }),"desk_scope");
  return {accounts:[...accounts],tools:[...tools],names,receipts,debts,assets:[...assets]};
}
export function profileId(id:unknown):id is string {
  return typeof id==="string"&&(id==="site"||/^[0-9a-f]{32}$/.test(id));
}
export async function modifyControl(s:State,d:Desk,command:unknown){
  const c=s.control??=empty(),cmd=command as Record<string,unknown>;
  ok(cmd?.op==="control");
  if(cmd.task==="cadence"){
    fields(cmd,"op task account hours");
    const {account,hours}=cmd;
    ok(typeof account==="string"&&(["$mail","$paypal"].includes(account)||Object.hasOwn(s.connections,account))&&
      typeof hours==="number"&&(account==="$mail"?[0,24,48,72]:[0,6,12,24]).includes(hours),"desk_cadence");
    c.cadence[account]=hours;
  }else if(cmd.task==="master"){
    fields(cmd,"op task enabled");
    ok(typeof cmd.enabled==="boolean");
    const p=s.preferences??initialPreferences();
    ok(!cmd.enabled||!!(p.tools??pluginTools).length);
    s.preferences={...p,plugin:cmd.enabled,revision:p.revision+1};
  }else{
    const {id}=cmd;
    ok(profileId(id),"desk_scope");
    const current=c.profiles.find(p=>p.id===id);
    if(cmd.task==="grant"){
      fields(cmd,"op task id name until scope","key");
      const {name,until}=cmd;
      ok(validLabel(name,40)&&day(until)&&until>=d.today&&days(d.today,until)<366,"desk_scope");
      const grant=scope(cmd.scope,d,s);
      const key=current?.key??cmd.key;
      const remote=typeof key==="string"&&id!=="site"&&/^mcp1:[0-9a-f]{64}$/.test(key);
      if(remote){
        ok(days(d.today,until)<30&&(!current||(day(current.remoteUntil)&&until<=current.remoteUntil)),"desk_scope");
      }
      ok(typeof key==="string"&&(remote||await validAgentKey(id,key))&&
        (current?cmd.key===undefined:!!cmd.key)&&
        !c.profiles.some(g=>g.id!==id&&(g.key===key||g.name.toLowerCase()===name.toLowerCase())),"desk_key");
      ok(current||c.profiles.length<24,"desk_limit");
      const next:Profile={id,name,key,until,...grant,active:true,bindings:bindings(s,d,grant.accounts),
        assetBindings:grant.assets?.map(id=>assetStamp(s,id)),fingerprint:await digest(key),changed:d.generated};
      if(remote){
        next.remoteUntil=current?.remoteUntil??until;
        // Scope edits must never restore a paused bearer.
        next.active=current?.active??true;
      }
      if(current)c.profiles[c.profiles.indexOf(current)]=next;
      else c.profiles.push(next);
      if(id==="site")c.hosted=true;
    }else{
      fields(cmd,"op task id");
      ok(current,"desk_conflict");
      if(cmd.task==="revoke")c.profiles=c.profiles.filter(p=>p.id!==id);
      else{
        ok(cmd.task==="pause"||cmd.task==="resume");
        current.active=cmd.task==="resume";current.changed=d.generated;
        if(current.active)ok(status(s,d,current)==="active","desk_agent_blocked");
      }
    }
  }
  return {file:{}};
}
export function forgetBinding(s:State,alias:string){
  // Removing and recreating a manual account with the same name must not grant access.
  for(const g of s.control?.profiles??[]){
    const i=g.accounts.indexOf(alias);
    if(i!==-1){g.bindings[i]="removed";g.active=false}
  }
}
export function controlView(s:State,d:Desk){
  const c=s.control??empty(),data=dataFor(s,d),p=s.preferences??initialPreferences();
  const sources=data.accounts.map(a=>{
    const link=s.connections[a.account],b=s.sources[a.account];
    const rows=d.rows.filter(t=>t.account===a.account&&t.status!=="ignored");
    return {account:a.account,currency:a.currency,kind:a.kind,linked:!!link,
      name:p.accounts.find(x=>x.alias===a.account)?.name??null,
      checked:a.checked,expires:b?.expires??null,flags:a.flags,window:a.window?{
        from:a.window.from,through:a.window.through,complete:a.window.complete}:null,
      frequency:link?cadence(s,a.account):null,
      basis:a.basis,rows:rows.length,pending:rows.filter(t=>t.status==="pending").length,
      review:rows.filter(t=>t.status==="review").length};
  });
  return {schema:1,version:d.version,generated:d.generated,profiles:c.profiles.map(g=>({
      id:g.id,name:g.name,until:g.until,active:g.active,status:status(s,d,g),changed:g.changed,
      ...(g.remoteUntil?{remoteUntil:g.remoteUntil}:{}),
      fingerprint:g.fingerprint,accounts:g.accounts,assets:g.assets??[],tools:g.tools,names:g.names,receipts:g.receipts,debts:g.debts})),
    assets:p.assets.map(({id,name,currency,kind})=>({id,name,currency,kind})),
    sources,catalog:catalog.map(({name,title})=>({name,title})),hosted:c.hosted,master:p.plugin,
    legacyTools:[],auxiliary:[
      {id:"$mail",enabled:s.mail,checked:s.mailLast,issue:!!s.mailIssue,frequency:cadence(s,"$mail")},
      {id:"$paypal",enabled:!!s.paypal,checked:s.paypalLast??null,issue:!!s.paypalIssue,frequency:cadence(s,"$paypal")}],
    processing:{paused:d.paused,rules:d.plan.rules,recurring:d.plan.recurring.length,conflicts:d.conflicts,
      receipts:d.receipts.invalid},activity:[]};
}
export async function previewControl(s:State,d:Desk,request:Record<string,unknown>){
  fields(request,"version name args","id scope");
  requireCurrent(d,request.version);
  const {name,args}=request;
  ok(typeof name==="string"&&args&&typeof args==="object"&&!Array.isArray(args),"desk_scope");
  try{
    if(request.id!==undefined){
      ok(!request.scope);
      const g=s.control?.profiles.find(p=>p.id===request.id);
      ok(g,"desk_conflict");
      return {result:await agentView(s,d,g,name,args as Record<string,unknown>)};
    }
    const draft=scope(request.scope,d,s);
    return {result:await queryLedger(dataFor(s,d),draft,name,args as Record<string,unknown>)};
  }catch(err){
    if(err instanceof Error&&err.message.startsWith("desk_"))throw err;
    throw Error("desk_scope");
  }
}
