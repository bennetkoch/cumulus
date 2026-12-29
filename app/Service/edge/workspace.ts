import { assert, digest, feed, type State } from "./engine.ts";
import { fields, requireOK } from "./planning.ts";
import { forReaders, requireCurrent, type Desk } from "./office.ts";
import { applyCommand } from "./compose.ts";
import { editPreferences,initialPreferences } from "./preferences.ts";

export function workspaceView(s:State,d:Desk) {
  const book=forReaders(d);
  const live=feed(s,d.version.seq);
  const {accounts:names,assets}=s.preferences??initialPreferences();
  const offline:Record<string,[string,string]>={advanzia:["advanzia","card"],easybank:["easybank","card"],hanseatic_awa7:["hanseatic","card"],kfw:["kfw","loan"]};
  const titles:Record<string,string>={dkb:"DKB",paypal:"PayPal",revolut:"Revolut","trade republic":"Trade Republic",advanzia:"Advanzia",easybank:"easybank",hanseatic:"Hanseatic Bank",kfw:"KfW"};
  const accounts=d.accounts.map(a=>{
    const link=live.inventory.items.find(x=>x.alias===a.account);
    const b=live.accounts.find(x=>x.account===a.account);
    const name=names.find(x=>x.alias===a.account);
    const matched=Object.hasOwn(offline,a.account)?offline[a.account]:null;
    const provider=link?.provider??(!a.linked&&matched?.[1]===a.kind?matched[0]:null);
    const display=provider && Object.hasOwn(titles,provider)?titles[provider]:null;
    const sibling=provider==="revolut"?/^revolut[-_](\d{1,3})$/i.exec(a.account)?.[1]:null;
    const balanceType=b?.balanceMeta?.selected;
    const booked=!!b && b.balanceMeta?.status==="booked" && (balanceType==="CLBD"||balanceType==="ITBD");
    return {
      account:a.account,currency:a.currency,kind:a.kind,linked:a.linked===true,
      name:name?.name??(display?display+(sibling?" "+sibling:""):null),custom:!!name,icon:name?.icon??null,color:name?.color??null,
      provider,product:link?.type??null,duplicate:!!link?.duplicate,
      checked:b?.last??null,expires:b?.expires??null,
      balance:a.balance??null,asOf:a.as_of??null,
      basis:a.balance==null ? null : booked ? balanceType : a.linked ? null : "reference",
      review:!!(a.unconfirmed||b?.issue||b?.ambiguousDirection||b?.failure||b?.excluded||link?.duplicate),
    };
  });
  const order=new Map(names.map((x,i)=>[x.alias,i]));
  accounts.sort((a,b)=>(order.get(a.account)??1000)-(order.get(b.account)??1000)||Number(b.linked)-Number(a.linked));
  const entries=d.rows.filter(t=>t.status!=="ignored").map(t=>({
    id:t.id,account:t.account,date:t.date,amount:t.amount,currency:t.currency,merchant:t.merchant,
    category:t.category,kind:t.kind,status:t.status,reasons:t.reasons,
    changed:!!t.changed,
    editable:t.status!=="pending"&&t.date<=d.today&&!t.conflict&&
      (t.source!=="enable"||t.bank_status==="BOOK")&&
      !t.reasons.some(r=>["id_conflict","provider_status_changed"].includes(r))&&
      !d.allocations.some(a=>a.transaction===t.id)&&!d.plan.recurring.some(r=>r.matched_id===t.id),
    evidence:!t.stable||t.reasons.some(r=>["source_review","date_or_amount","no_stable_id","possible_duplicate","overlap"].includes(r))
  }));
  const count=live.inventory;
  return {
    schema:1,version:d.version,generated:d.generated,
    expected:{entries:entries.length,accounts:accounts.length,linked:count.rows,consents:count.consents,duplicates:count.duplicateRows},
    accounts,entries,assets,evidence:book.evidence,
    plan:{goals:d.plan.goals,budgets:d.plan.budgets,recurring:d.plan.recurring.map(({name,account,amount,kind,frequency,next,end})=>({name,account,amount,kind,frequency,next,end}))},
    summary:d.summary,receipts:d.receipts,paused:d.paused,
  };
}
export function operation(body:Record<string,unknown>) {
  if(body.op==="sync"){
    fields(body,"op","since");
    if(body.since!==undefined)fields(body.since,"seq base edition day");
    return "sync";
  }
  if(body.op==="control"){
    fields(body,"op","preview");
    return "control";
  }
  if(body.op==="documents"||body.op==="download"){
    fields(body,body.op==="documents"?"op version":"op version document id");
    fields(body.version,"base seq edition day");
    if(body.op==="download")assert(typeof body.document==="string"&&/^[a-f0-9]{16}$/.test(body.document)&&
      typeof body.id==="string"&&/^[a-f0-9-]{36}$/.test(body.id),"access");
    return "library";
  }
  assert(body.op==="commit" && body.confirmed===true,"access");
  fields(body,"op version change confirmed");
  fields(body.version,"seq base edition day");
  const c=body.change as Record<string,unknown>;
  assert(c && typeof c==="object" && !Array.isArray(c),"access");
  const canLabel=c.op==="mark"&&typeof c.mode==="string"&&["assign","hold","reset"].includes(String(c.mode));
  const canPlan=c.op==="put"&&typeof c.group==="string"&&["goals","budgets"].includes(String(c.group));
  const automation=(c.op==="put"||c.op==="remove"||c.op==="move")&&c.group==="rules";
  const offline=typeof c.op==="string" && ["account","balance","manual","export_rows"].includes(c.op);
  assert(canLabel||canPlan||c.op==="presentation"||c.op==="asset"||c.op==="control"||automation||offline||c.op==="receipt","access");
  return "commit";
}
export async function workspaceEdit(s:State,d:Desk,body:Record<string,unknown>,blob?:string) {
  assert(operation(body)==="commit","access");
  requireCurrent(d,body.version);
  const change=body.change as Record<string,unknown>;
  if(change.op==="receipt"){
    fields(change,"op item","attachment");
    const item=change.item as Record<string,unknown>;
    assert(item && Object.getPrototypeOf(item)===Object.prototype&&typeof item.op==="string"&&
      ["document","archive","link","unlink","file"].includes(item.op)&&
      !["content","type","file"].some(k=>Object.hasOwn(item,k)),"access");
    if(change.attachment!==undefined){
      fields(change.attachment,"hash type");
      const file=change.attachment as Record<string,unknown>;
      assert((item.op==="document"||item.op==="file") && typeof blob==="string"&&
        typeof file.hash==="string" && /^[0-9a-f]{64}$/.test(file.hash),"access");
      const data={content:blob,type:file.type};
      const command=item.op==="file"?{...item,...data}:{...item,file:data};
      // The signature covers the file type and digest of the exact encoded bytes.
      // Validate before even updating the in-memory office. The normal receipt
      // validator then checks canonical base64, format, limits and duplicates.
      assert(await digest(blob)===file.hash,"desk_file");
      return await applyCommand(s,d,body.version,command);
    }
    assert(item.op!=="file"&&blob===undefined,"access");
    return await applyCommand(s,d,body.version,item);
  }
  assert(blob===undefined,"access");
  if(change.op==="asset"){
    fields(change,"op id position","item");
    const old=s.preferences??initialPreferences();
    const {id,position,item}=change;
    const ix=old.assets.findIndex(x=>x.id===id);
    requireOK(typeof id==="string"&&typeof position==="number"&&Number.isSafeInteger(position),"desk_input");
    const assets=old.assets.filter(x=>x.id!==id);
    if(item===undefined){
      requireOK(ix>=0&&position===-1,"desk_conflict");
    }else{
      requireOK(position>=0&&position<=assets.length,"desk_conflict");
      fields(item,"id name kind color icon amount currency as_of");
      requireOK(item.id===id && d.accounts.some(a=>a.currency===item.currency),"desk_account");
      assets.splice(position,0,item as typeof assets[number]);
    }
    try{s.preferences=editPreferences(old,{...old,assets},s.aliases,d.today)}
    catch{throw Error("desk_input")}
    return {file:{}};
  }
  if(change.op==="presentation"){
    fields(change,"op account name position","icon color");
    const {name,account,position}=change;
    const old=s.preferences??initialPreferences();
    const entry=old.accounts.find(a=>a.alias===account);
    requireOK(typeof account==="string" && d.accounts.some(a=>a.account===account)&&
      typeof position==="number" && Number.isSafeInteger(position) && position>=0 && position<d.accounts.length,"desk_account");
    // Only change the selected display name and position. Preserve all other
    // owner settings, including the more restrictive plugin tool selection.
    // Partial web preferences contain only accounts that have been customized.
    // Expand just the missing prefix to honor an absolute position on a new Mac.
    // Keep preferences outside the current list without counting them as a row.
    const visible=workspaceView(s,d).accounts;
    const positions=new Set(visible.map(a=>a.account));
    const rest=old.accounts.filter(a=>!positions.has(a.alias));
    const next=old.accounts.filter(a=>positions.has(a.alias)&&a.alias!==account);
    const standard=(kind:string)=>kind==="card"?"card":kind==="wallet"?"wallet":kind==="loan"?"coins":kind==="investment"?"chart":"bank";
    const suffix=visible.filter(a=>a.account!==account&&!a.custom);
    while(next.length<position){
      const a=suffix.shift();
      requireOK(a,"desk_conflict");
      const alias=a.account;
      let label=a.name??alias;
      if(!/^\p{L}[\p{L}\p{M}0-9 &’'()_+–—-]{0,39}$/u.test(label)||label.replace(/[^0-9]/g,"").length>4||
        /\b(?:iban|bic|swift|pin|tan|passwort|password|token|secret|https?|www)\b/i.test(label))label="Konto "+(next.length+1);
      next.push({alias,name:label,icon:standard(a.kind),color:a.linked?"mint":"slate"});
    }
    const selected=visible.find(a=>a.account===account)!;
    next.splice(position,0,{alias:account,name:String(name),icon:(change.icon===undefined?entry?.icon??standard(selected.kind):change.icon) as typeof next[number]["icon"],
      color:(change.color===undefined?entry?.color??(selected.linked?"mint":"slate"):change.color) as typeof next[number]["color"]});
    next.push(...rest);
    requireOK(typeof name==="string","desk_account");
    try{s.preferences=editPreferences(old,{...old,accounts:next},s.aliases,d.today)}
    catch{throw Error("desk_account")}
    return {file:{}};
  }
  return await applyCommand(s,d,body.version,change);
}
