import { openEmpty, type InstallData } from "./first_run.ts";
import postgres from "npm:postgres@3.4.8";
import * as eb from "./enable.ts";
import * as engine from "./engine.ts";
import { assert, CALLBACK, crypt, digest, ORIGIN, token } from "./engine.ts";
import { collect, parsePDF, probeICloud } from "./mail.ts";
import { collectPaypal } from "./reporting.ts";
import { editPreferences, initialPreferences } from "./preferences.ts";
import { freshOffice, type Seed,type FileChange, ARCHIVE_LIMIT, documentFiles, requireCurrent, type Desk } from "./office.ts";
import { authorized,startDesk,compose,inspectDesk,applyEdit,difference } from "./compose.ts";
import { fields } from "./planning.ts";
import { readProof, freshProof } from "./agent_auth.ts";
import { agentView, controlView, previewControl, type Profile } from "./control.ts";
import { toolNames } from "./agent_spec.mjs";
import { notice } from "./notices.ts";
import { remoteMcp } from "./remote_mcp.ts";
import { issueView } from "./phone_view.mjs";

import { checkTime, type DeviceProof, validateProof } from "./workspace_auth.ts";
import { operation,workspaceEdit,workspaceView } from "./workspace.ts";
import { localDate } from "./office.ts";

const hex = /^[a-f0-9]{64}$/;
const roles = ["portal"] as const;
const actions = new Set([
  "pair",
  "control",
  "desk",
  "device",
  "preview",
  "attachment",
  "adjust",
  "logout",
  "status",
  "baseline",
  "remove_baseline",
  "banks",
  "connect",
  "restore",
  "disconnect",
  "map",
  "discard",
  "alias",
  "mail",
  "paypal",
  "preferences",
  "upload",
  "register",
]);
function requireToken(value: unknown): asserts value is string {
  assert(typeof value === "string" && hex.test(value), "access");
}
function db() {
  return postgres(Deno.env.get("SUPABASE_DB_URL")!, {
    max: 1,
    prepare: false,
    idle_timeout: 2,
    connect_timeout: 8,
    ssl: "require",
    onnotice: () => {},
    connection: { application_name: "pf_edge" },
  });
}
type SQL = ReturnType<typeof db>;
async function secrets(sql: SQL, names: string[]) {
  const result =
    await sql`select name,decrypted_secret from vault.decrypted_secrets where name in ${
      sql(names)
    }`;
  return Object.fromEntries(result.map((r) => [r.name, r.decrypted_secret]));
}
async function read(sql: SQL, master: string): Promise<engine.State> {
  const [r] =
    await sql`select envelope from pf_internal.engine where singleton`;
  assert(r?.envelope, "setup");
  return await crypt(master, "engine", r.envelope, true);
}
async function loadSeed(sql:SQL,s:engine.State,strict=false):Promise<Seed|undefined> {
  try{
    const [row]=await sql`select revision,rules from public.pf_snapshot where slot='owner'`;
    if(row?.rules) {
      const key=await digest("pf-rule-v1/"+s.keys.anchor+"/"+s.keys.portal);
      const policy:Seed=await crypt(key,"rules/"+row.revision,row.rules,true);
      assert(policy.revision===Number(row.revision),"desk_source");
      if(policy.mobile?.accounts) engine.includeInventory(s,policy.mobile.accounts);
      return policy;
    }
  }catch{ /* The background collector can still harvest new bank rows. */ }
  if(strict)throw Error("desk_source");
}
type Edit={seed:Seed;file:FileChange;focus?:string;day:string}&(
  {device:DeviceProof}|{owner:string;grant:string;proof:string});
async function reserve(sql:SQL,p:DeviceProof) {
  checkTime(p);
  const r=p.preview?await sql`update pf_internal.kontur_device
   set preview_opened=${p.opened},preview_key=${p.ticket},preview_request=${p.number},seen_at=now()
   where singleton and public_key=${p.client} and revoked_at is null and
    (preview_opened<${p.opened} or (preview_opened=${p.opened} and preview_key=${p.ticket} and preview_request<${p.number}))
    returning singleton` : await sql`update pf_internal.kontur_device
   set opened=${p.opened}, session_key=${p.ticket}, last_request=${p.number}, seen_at=now()
   where singleton and public_key=${p.client} and revoked_at is null and
    (opened < ${p.opened} or (opened=${p.opened} and session_key=${p.ticket} and last_request<${p.number}))
    returning singleton`;
  assert(r.length===1,"access");
}
async function activeDevice(sql:SQL,p:DeviceProof) {
  const r=p.preview?await sql`select singleton from pf_internal.kontur_device
    where singleton and public_key=${p.client} and revoked_at is null and preview_opened=${p.opened}
       and preview_key=${p.ticket} and preview_request=${p.number} for share`
       : await sql`select singleton from pf_internal.kontur_device
   where singleton and public_key=${p.client} and revoked_at is null and opened=${p.opened}
     and session_key=${p.ticket} and last_request=${p.number} for share`;
  assert(r.length===1,"access");
  checkTime(p);
}
const profileRef=(g:Profile)=>digest("kontur-profile/1/"+g.id+"/"+g.fingerprint);
async function inspectControls(sql:SQL,s:engine.State,d:Parameters<typeof controlView>[1],preview:unknown) {
  if(preview!==undefined)return await previewControl(s,d,preview as Record<string,unknown>);
  const view=controlView(s,d);
  const subjects=new Map(await Promise.all((s.control?.profiles??[]).map(async g=>[await profileRef(g),g.id] as const)));
  const events=await sql`select profile_ref,called_at,operation,allowed from pf_internal.kontur_read_audit
    where called_at>=now()-interval '30 days' order by called_at desc limit 80`;
  return {...view,activity:events.map(e=>({id:subjects.get(e.profile_ref)??null,operation:e.operation,
    allowed:e.allowed===true,at:new Date(e.called_at).toISOString()}))};
}
async function reader(sql:SQL,master:string,p:Awaited<ReturnType<typeof readProof>>){
  const [row]=await sql`select seq,envelope from pf_internal.engine where singleton`;
  const s:engine.State=await crypt(master,"engine",row.envelope,true);
  const g=s.control?.profiles.find(x=>x.id===p.id&&x.key===p.key);
  assert(g,"access");
  const remote=p.key.startsWith("mcp1:");
  const subject=await profileRef(g),proof=await digest("kontur-use/1/"+subject+"/"+p.nonce);
  const operation=p.name==="tools/list"||toolNames.includes(p.name)?p.name:"invalid";
  // Reserve even denied requests. No inputs, outputs, account names or IPs enter the log.
  // Serialise only this small quota check, never the encryption or the provider calls.
  await sql.begin(async t=>{
    const tx=t as unknown as SQL;
    await tx`select pg_advisory_xact_lock(20261229,401)`;
    freshProof(p.sent);
    const [meter]=await tx`select count(*) as daily,
      count(*) filter (where profile_ref=${subject}) as per_profile,
      count(*) filter (where profile_ref=${subject} and called_at>now()-interval '1 minute') as recent
      from pf_internal.kontur_read_audit where called_at>now()-interval '24 hours'`;
    assert(Number(meter.daily)<1200&&Number(meter.per_profile)<400&&Number(meter.recent)<40,remote?"quota":"access");
    const added=await tx`insert into pf_internal.kontur_read_audit(proof_hash,profile_ref,operation)
      values(${proof},${subject},${operation}) on conflict do nothing returning allowed`;
    assert(added.length===1,"access");
    await tx`delete from pf_internal.kontur_read_audit where called_at<now()-interval '30 days'`;
  });
  let result:unknown;
  try{
    const seed=await loadSeed(sql,s,true);
    const d=await inspectDesk(s,Number(row.seq),seed);
    result=await agentView(s,d,g,p.name,p.args);
    assert(JSON.stringify(result).length<=160000,"access");
    // A simultaneous edit, revoked grant, day change or new source invalidates this response.
    await sql.begin(async t=>{
      const tx=t as unknown as SQL;
      const [base]=await tx`select revision from public.pf_snapshot where slot='owner' for share`;
      const [latest]=await tx`select seq from pf_internal.engine where singleton for share`;
      freshProof(p.sent);
      assert((p.opened===undefined||Date.now()<p.opened+900000)&&
        localDate(new Date().toISOString())===d.today&&Number(base?.revision)===seed?.revision&&
        Number(latest?.seq)===Number(row.seq),"access");
      const rows=await tx`update pf_internal.kontur_read_audit set allowed=true
        where proof_hash=${proof} and not allowed returning allowed`;
      assert(rows.length===1,"access");
    });
    return {result};
  }catch(err){
    if(err instanceof Error&&err.message==="agent_changed")throw Error("agent_changed");
    if(remote&&err instanceof Error&&err.message==="agent_input")throw Error("agent_input");
    throw Error("access");
  }
}
async function save(
  sql: SQL,
  s: engine.State,
  master: string,
  lease: string,
  seq: number,
  scheduled: boolean,
  edit?: Edit,
) {
  const p=edit?.seed??await loadSeed(sql,s);
  const {payload,desk}=await compose(s,seq,p,!!edit);
  const file=edit?.file.insert;
  const sealed=file?await crypt(master,"receipt/"+file.id,{type:file.type,content:file.content}):null;
  const body = await crypt(master, "engine", s);
  const packets = await Promise.all(
    roles.map((r) => crypt(s.keys[r], r, payload)),
  );
  await sql.begin(async (transaction) => {
    // postgres.js TransactionSql omits the tagged-template signature in Deno.
    const tx = transaction as unknown as SQL;
    if(edit){
      if("device" in edit)await activeDevice(tx,edit.device);
      else {
        await authorized(s.keys.portal,edit.owner,edit);
        const session=await tx`select expires from pf_internal.sessions where token_check=${edit.owner} and expires>now() for share`;
        assert(session.length===1,"access");
      }
      const [base]=await tx`select revision from public.pf_snapshot where slot='owner' for share`;
      assert(base&&Number(base.revision)===edit.seed.revision&&desk&&desk.today===edit.day,"desk_conflict");
    }
    const rows =
      await tx`update pf_internal.engine set seq=${seq},bootstrap_check=null,lease=null,busy_until=null,
   envelope=${body},run_at=case when ${scheduled} then now() else run_at end,
   result=case when ${scheduled} then 'completed' else coalesce(result,'ready') end
   where singleton and lease=${lease} and seq=${seq - 1} returning seq`;
    assert(rows.length === 1, "busy");
    if(file&&sealed){
      const [storage]=await tx`select coalesce(sum(octet_length(sealed)),0) as used,pg_database_size(current_database()) as total from pf_internal.receipt_files`;
      assert(Number(storage.used)+sealed.length<=ARCHIVE_LIMIT&&Number(storage.total)+sealed.length<400000000,"desk_storage");
      await tx`insert into pf_internal.receipt_files(file_id,sealed) values(${file.id},${sealed})`;
    }
    if(edit?.file.remove){
      const gone=await tx`delete from pf_internal.receipt_files where file_id=${edit.file.remove} returning file_id`;
      assert(gone.length===1,"desk_conflict");
    }
    for (const [i, r] of roles.entries()) {
      await tx`insert into public.pf_live(slot,revision,payload) values(${r},${seq},${
        packets[i]
      })
  on conflict(slot) do update set revision=excluded.revision,payload=excluded.payload`;
    }
  });
  if(edit)return {desk,focus:edit.focus};
}
async function pairing(sql: SQL, value: unknown) {
  requireToken(value);
  const check = await digest(value);
  const session = token();
  const hash = await digest(session);
  return await sql.begin(async (transaction) => {
    // postgres.js TransactionSql omits the tagged-template signature in Deno.
    const tx = transaction as unknown as SQL;
    const valid =
      await tx`select id from vault.decrypted_secrets where name='pf_phone_pair' and encode(sha256(convert_to(decrypted_secret,'UTF8')),'hex')=${check}`;
    assert(valid.length === 1, "access");
    await tx`select singleton from pf_internal.engine where singleton for update`;
    const rotated =
      await tx`select vault.update_secret(id,encode(extensions.gen_random_bytes(32),'hex')) from vault.decrypted_secrets
    where name='pf_phone_pair' and encode(sha256(convert_to(decrypted_secret,'UTF8')),'hex')=${check}`;
    assert(rotated.length === 1, "access");
    await tx`delete from pf_internal.sessions`;
    const [row] =
      await tx`insert into pf_internal.sessions values(${hash},now()+interval '30 days') returning expires`;
    return { token: session, expires: new Date(row.expires).toISOString() };
  });
}
async function receiptData(sql:SQL,s:engine.State,d:Desk,master:string,body:Record<string,unknown>){
  assert(typeof body.document==="string"&&typeof body.id==="string","desk_file");
  const ref=documentFiles(d,s.office??freshOffice(),body.document).find(a=>a.id===body.id);
  assert(ref,"desk_file");
  const [file]=await sql`select sealed from pf_internal.receipt_files where file_id=${ref.id}`;
  assert(file?.sealed,"desk_file");
  const value=await crypt(master,"receipt/"+ref.id,file.sealed,true);
  assert(value?.type===ref.type&&typeof value.content==="string"&&await digest(value.content)===ref.hash,"desk_file");
  return {content:value.content,type:value.type};
}
async function jsonBody(req: Request) {
  assert(
    req.headers.get("content-type")?.split(";")[0].trim() ===
      "application/json",
  );
  const size = Number(req.headers.get("content-length"));
  assert(Number.isSafeInteger(size) && size > 0 && size <= 2900000);
  const data = await req.json();
  assert(data && typeof data.action === "string");
  return data;
}
// Cloud readers never receive a device key or a browser session. The only
// persisted credential is a digest of a high-entropy, origin-bound reader key.
// Delegate to the same authorizer, projection, audit and revocation transaction.
async function cloudRead(credential:string,name:string,args:Record<string,unknown>){
  const match=/^ktr1_([0-9a-f]{32})_[0-9a-f]{64}$/.exec(credential);
  assert(match,"access");
  if(Deno.env.get("SB_REGION")!==engine.REGION)throw Error("unavailable");
  const key="mcp1:"+await digest("kontur-mcp/1/"+CALLBACK+"/mcp/"+credential);
  let sql: SQL|undefined;
  try{
    sql=db();
    const master=(await secrets(sql,["pf_cloud_key"])).pf_cloud_key;
    requireToken(master);
    const response=await reader(sql,master,{id:match[1],key,name,args,opened:undefined,
      sent:Date.now(),nonce:token().slice(0,32)});
    return response.result;
  }catch(error){
    const reason=error instanceof Error?error.message:"";
    if(reason==="agent_changed")throw Error("snapshot_changed");
    if(reason==="agent_input"||reason==="quota")throw Error(reason);
    throw Error("access");
  }finally{
    if(sql)await sql.end({timeout:1}).catch(()=>{});
  }
}
export async function handler(req: Request) {
  // Route this before the bank callback, notice and owner handlers. No CORS.
  if(/^\/(?:functions\/v1\/)?finance\/mcp\/?$/.test(new URL(req.url).pathname)){
    return await remoteMcp(req,cloudRead);
  }
  const info = notice(req);
  if (info) return info;
  const url = new URL(req.url);
  const headers = new Headers({
    "Cache-Control": "private, no-store",
    "Referrer-Policy": "no-referrer",
    "X-Content-Type-Options": "nosniff",
    "Vary": "Origin",
  });
  const fromSite = req.headers.get("origin") === ORIGIN;
  if (fromSite) {
    headers.set("Access-Control-Allow-Origin", ORIGIN);
    headers.set(
      "Access-Control-Allow-Headers",
      "authorization,content-type,x-region",
    );
    headers.set("Access-Control-Allow-Methods", "POST,OPTIONS");
  }
  const json = (body: unknown, status = 200) =>
    Response.json(body, { headers, status });
  const relay = req.method === "POST" &&
    /^\/(?:functions\/v1\/)?finance\/return$/.test(url.pathname);
  const back = (ok: boolean) => {
    if (relay) return json({ ok }, ok ? 200 : 401);
    headers.set("Location", ORIGIN + "/?result=" + (ok ? "ok" : "error"));
    headers.set("X-PF-Return", "processed");
    return new Response(null, { headers, status: 303 });
  };
  if (req.method === "OPTIONS") {
    return new Response(null, { headers, status: fromSite ? 204 : 403 });
  }
  const browserReturn = req.method === "GET" && url.searchParams.has("state");
  const callback = browserReturn || relay;
  if (!callback && req.method !== "POST") {
    return json({ error: "Zugriff verweigert." }, 405);
  }
  let sql: SQL | undefined;
  let lease: string | undefined;
  try {
    if (Deno.env.get("SB_REGION") !== engine.REGION) {
      if (browserReturn) {
        const reply = back(await engine.relayReturn(url.searchParams));
        reply.headers.set("X-PF-Return", "relayed");
        return reply;
      }
      return json({ error: "Region nicht verfügbar." }, 503);
    }
    if (relay) {
      assert(!url.search && Number(req.headers.get("content-length")) <= 32768);
      const payload = await req.json();
      requireToken(payload.state);
      assert(
        payload.code === null ||
          (typeof payload.code === "string" && payload.code.length <= 4096),
      );
      // Local URL object only. The network request carries no codes in its path.
      url.searchParams.set("state", payload.state);
      if (payload.code) url.searchParams.set("code", payload.code);
    }
    const body = callback ? { action: "callback" } : await jsonBody(req);
    const action = body.action;
    const agentRoute=/^\/(?:functions\/v1\/)?finance\/agent$/.test(url.pathname);
    assert(agentRoute===(action==="agent"),"access");
    if(agentRoute){
      assert(!url.search&&!req.headers.has("origin")&&!req.headers.has("authorization")&&!req.headers.has("cookie")&&
        Number(req.headers.get("content-length"))<=16384,"access");
      const p=await readProof(body,CALLBACK+"/agent");
      sql=db();
      const key=(await secrets(sql,["pf_cloud_key"])).pf_cloud_key;
      requireToken(key);
      return json(await reader(sql,key,p));
    }
    const macRoute=/^\/(?:functions\/v1\/)?finance\/workspace$/.test(url.pathname);
    assert((action==="workspace")===macRoute,"access");
    let native:Awaited<ReturnType<typeof validateProof>>|undefined;
    let ownerHash = "";
    let sessionEnd = 0;
    if (callback) {
      requireToken(url.searchParams.get("state"));
      assert(
        url.searchParams.getAll("state").length === 1 &&
          url.searchParams.getAll("code").length <= 1,
        "access",
      );
    } else if (action==="workspace"){
      const {blob,...packet}=body;
      assert(!url.search&&!req.headers.has("origin")&&!req.headers.has("authorization")&&!req.headers.has("cookie")&&
        (blob===undefined?Number(req.headers.get("content-length"))<=32768:
          typeof blob==="string" && blob.length>0 && blob.length<=2796204),"access");
      native=await validateProof(packet,CALLBACK+"/workspace");
      operation(native.request);
      if(blob!==undefined){
        const c=native.request.change as Record<string,unknown>;
        assert(native.request.op==="commit"&&c.op==="receipt"&&c.attachment!==undefined,"access");
      }
    } else if (action === "scheduled") {
      requireToken(body.ticket);
    } else if (action === "bootstrap") {
      requireToken(req.headers.get("x-pf-setup"));
    } else {
      assert(fromSite && actions.has(action), "access");
      if (action === "pair") requireToken(body.code);
      else {
        const bearer = req.headers.get("authorization")?.match(
          /^Bearer ([a-f0-9]{64})$/,
        )?.[1];
        requireToken(bearer);
        ownerHash = await digest(bearer);
      }
    }
    sql = db();
    if (action === "pair") return json(await pairing(sql, body.code));
    if (native) {
      await reserve(sql,native.proof);
    } else if (action === "scheduled") {
      const check = await digest(body.ticket);
      const tickets =
        await sql`delete from pf_internal.tickets where token_check=${check} and expires>now() returning expires`;
      assert(tickets.length === 1, "access");
    } else if (action === "bootstrap") {
      const check = await digest(req.headers.get("x-pf-setup")!);
      const allowed =
        await sql`select singleton from pf_internal.engine where bootstrap_check=${check} and envelope is null and setup_until>now()`;
      assert(allowed.length === 1, "access");
    } else if (!callback) {
      const rows =
        await sql`select expires from pf_internal.sessions where token_check=${ownerHash} and expires>now()`;
      assert(rows.length === 1, "access");
      sessionEnd = new Date(rows[0].expires).getTime();
      if (action === "logout") {
        await sql`delete from pf_internal.sessions where token_check=${ownerHash}`;
        return json({ ok: true });
      }
    }
    if(action==="status"&&body.purpose==="revision"){
      fields(body,"action purpose");
      const [v]=await sql`select seq,(select revision from public.pf_snapshot where slot='owner') as base
                        from pf_internal.engine where singleton`;
      return json({seq:Number(v.seq),base:Number(v.base),day:localDate(new Date().toISOString())});
    }
    const master = (await secrets(sql, ["pf_cloud_key"])).pf_cloud_key;
    requireToken(master);
    const checkState = async (s: engine.State) => {
      engine.clean(s);
      assert(
        s.oauth &&
          s.oauth.check === await digest(url.searchParams.get("state")!),
        "access",
      );
    };
    if (callback) await checkState(await read(sql, master));
    if(action==="device"){
      const s=await read(sql,master);
      await authorized(s.keys.portal,ownerHash,body);
      if(body.mode==="revoke"){
        fields(body,"action grant proof mode fingerprint confirmed");
        assert(body.confirmed===true,"access");
        requireToken(body.fingerprint);
        const gone=await sql`update pf_internal.kontur_device set revoked_at=now()
         where singleton and revoked_at is null and encode(sha256(convert_to(public_key,'UTF8')),'hex')=${body.fingerprint}
         and exists(select 1 from pf_internal.sessions where token_check=${ownerHash} and expires>now()) returning singleton`;
        assert(gone.length===1,"desk_conflict");
        return json({active:false});
      }
      fields(body,"action grant proof mode");
      assert(body.mode==="info","access");
      const [row]=await sql`select encode(sha256(convert_to(public_key,'UTF8')),'hex') as fingerprint,added_at,seen_at
       from pf_internal.kontur_device where singleton and revoked_at is null`;
      return json(row?{active:true,fingerprint:row.fingerprint,added:row.added_at,seen:row.seen_at}:{active:false});
    }
    if(action==="control"||native?.request.op==="control"){
      const [r]=await sql`select seq,envelope from pf_internal.engine where singleton`;
      const s:engine.State=await crypt(master,"engine",r.envelope,true);
      if(!native){
        await authorized(s.keys.portal,ownerHash,body);
        fields(body,"action grant proof","preview");
      }
      const d=await inspectDesk(s,Number(r.seq),await loadSeed(sql,s,true));
      const result=await inspectControls(sql,s,d,native?native.request.preview:body.preview);
      if(native)await activeDevice(sql,native.proof);
      return json(result);
    }
    if(native?.request.op==="documents"||native?.request.op==="download"){
      const [row]=await sql`select seq,envelope from pf_internal.engine where singleton`;
      const s:engine.State=await crypt(master,"engine",row.envelope,true);
      const d=await inspectDesk(s,Number(row.seq),await loadSeed(sql,s,true));
      requireCurrent(d,native.request.version);
      const result=native.request.op==="download"?await receiptData(sql,s,d,master,native.request):
        {documents:d.documents,allocations:d.allocations,totals:d.receipts};
      await activeDevice(sql,native.proof);
      return json({version:d.version,...result});
    }
    if(native?.request.op==="sync"){
      const [row]=await sql`select seq,envelope,(select revision from public.pf_snapshot where slot='owner') as base
                           from pf_internal.engine where singleton`;
      const seq=Number(row.seq),base=Number(row.base);
      const v=native.request.since as Record<string,unknown>|undefined;
      if(v && v.seq===seq&&v.base===base&&v.day===localDate(new Date().toISOString())){
        await activeDevice(sql,native.proof);
        return json({unchanged:true});
      }
      const s:engine.State=await crypt(master,"engine",row.envelope,true);
      const p=await loadSeed(sql,s,true);
      assert(p?.revision===base,"desk_conflict");
      const d=await inspectDesk(s,seq,p);
      await activeDevice(sql,native.proof);
      return json({report:workspaceView(s,d)});
    }
    if (action==="desk"||action==="attachment"||action==="preview"){
      const [row]=await sql`select seq,envelope from pf_internal.engine where singleton`;
      const s:engine.State=await crypt(master,"engine",row.envelope,true);
      await authorized(s.keys.portal,ownerHash,body);
      const seq=Number(row.seq),p=await loadSeed(sql,s,true);
      const d=await inspectDesk(s,seq,p);
      if(action==="attachment"){
        fields(body,"action grant proof document id");
        return json(await receiptData(sql,s,d,master,body));
      }
      if(action==="preview"){
        await applyEdit(s,d,body,true);
        return json(difference(d,await inspectDesk(s,seq,p)));
      }
      fields(body,"action grant proof");
      const [space]=await sql`select coalesce(sum(octet_length(sealed)),0) as used from pf_internal.receipt_files`;
      return json({desk:d,prefs:s.preferences??initialPreferences(),storage:{used:Number(space.used),limit:ARCHIVE_LIMIT}});
    }
    if (action === "status" || action === "banks") {
      const [row]=await sql`select seq,envelope,(select revision from public.pf_snapshot where slot='owner') as base from pf_internal.engine where singleton`;
      assert(row?.envelope,"setup");
      const s:engine.State=await crypt(master,"engine",row.envelope,true);
      if (action === "status") {
        if(body.purpose==="office")return json(await startDesk(s.keys.portal,ownerHash,sessionEnd));
        if(body.purpose==="view")await loadSeed(sql,s);
        const info={...engine.status(s),syncVersion:{seq:Number(row.seq),base:Number(row.base),day:localDate(new Date().toISOString())}};
        if (body.purpose==="view") return json({...info,prefs:s.preferences??initialPreferences(),viewGrant:await issueView(s.keys.portal,sessionEnd)});
        return json(info);
      }
      assert(s.app.kid);
      return json({ names: await eb.banks(s.app, body.country) });
    }
    if(action==="adjust"){
      const s=await read(sql,master);await authorized(s.keys.portal,ownerHash,body);
    }
    const id = crypto.randomUUID();
    // A consumed, one-use scheduler ticket cannot simply be resubmitted.
    // Wait briefly for an in-flight owner edit or import to commit, then
    // read the new state under the same lease. Never replay a write or pull.
    const dbForLease = sql;
    const acquire = async () => (await dbForLease`update pf_internal.engine set lease=${id},busy_until=now()+interval '130 seconds'
    where singleton and (busy_until is null or busy_until<now()) returning seq,envelope`)[0];
    let row = await acquire();
    if (!row && action === "scheduled") {
      const delays = body.reviewOnly === true
        ? [200, 400, 800, 1600, 3000, 5000, 8000, 10000, 10000]
        : [200, 400, 800, 1600, 3000];
      for (const wait of delays) {
        await new Promise<void>((resolve) => setTimeout(resolve, wait));
        row = await acquire();
        if (row) break;
      }
    }
    assert(row, "busy");
    lease = id;
    let state: engine.State;
    let response: Record<string, unknown> = { ok: true };
    let edit:Edit|undefined;
    let trigger = false;
    let ok = false;
    if (action === "bootstrap") {
      assert(!row.envelope, "access");
      fields(body,"action");
      const config=(await secrets(sql,["pf_web_config"])).pf_web_config;
      const start=await openEmpty(JSON.parse(config) as InstallData);
      await sql.begin(async t=>{
        const tx=t as unknown as SQL;
        const check=await tx`select singleton from pf_internal.engine where singleton and envelope is null and lease=${id} for update`;
        assert(check.length===1,"access");
        await tx`update public.pf_snapshot set rules=${start.rules},revision=1 where slot='owner'`;
        await tx`update public.pf_snapshot set brief=${start.brief},revision=1 where slot='portal'`;
      });
      state=start.state;
    } else {
      state = await crypt(master, "engine", row.envelope, true);
      const s = state;
      engine.clean(s);
      if(["preferences","restore","alias","map"].includes(action))await loadSeed(sql,s);
      switch (action) {
        case "workspace": {
          assert(native&&native.request.op==="commit","access");
          const seed=await loadSeed(sql,s,true);
          assert(seed?.mobile,"desk_source");
          const d=await inspectDesk(s,Number(row.seq),seed);
          const result=await workspaceEdit(s,d,native.request,body.blob);
          edit={...result,device:native.proof,seed,day:d.today};
          break;
        }
        case "adjust": {
          await authorized(s.keys.portal,ownerHash,body);
          const seed=await loadSeed(sql,s,true);
          assert(seed?.mobile,"desk_source");
          const d=await inspectDesk(s,Number(row.seq),seed);
          const result=await applyEdit(s,d,body);
          edit={...result,owner:ownerHash,grant:body.grant,proof:body.proof,seed,day:d.today};
          break;
        }
        case "scheduled":
          // Bound retention even after the last integration has been disconnected.
          // A log housekeeping failure must never abort a bank refresh.
          await sql`delete from pf_internal.kontur_read_audit where called_at<now()-interval '30 days'`.catch(()=>{});
          if (body.reviewOnly===true) {
            if(body.probe===true) response.imap_tls=await probeICloud();
            break;
          }
          const boundary = engine.boundaryDelay(s);
          if (boundary) await new Promise<void>((resolve) => setTimeout(resolve, boundary));
          await engine.sync(s, async () => {
            const auth = await secrets(sql!, [
              "pf_mail_user",
              "pf_mail_password",
            ]);
            assert(auth.pf_mail_user && auth.pf_mail_password, "mail");
            return await collect(auth.pf_mail_user, auth.pf_mail_password);
          });
          await engine.syncReporting(s,async anchors=>{
            const auth=await secrets(sql!,["pf_paypal_client","pf_paypal_secret"]);
            assert(auth.pf_paypal_client && auth.pf_paypal_secret);
            return await collectPaypal(auth.pf_paypal_client,auth.pf_paypal_secret,anchors);
          });
          break;
        case "preferences": {
          const today=new Intl.DateTimeFormat("sv-SE",{timeZone:"Europe/Berlin"}).format(new Date());
          try {
            s.preferences=editPreferences(s.preferences??initialPreferences(),body.prefs,s.aliases,today);
          } catch(e) {
            if(e instanceof Error && e.message==="conflict") throw Error("preferences_conflict");
            throw Error("preferences_input");
          }
          response={...engine.status(s),syncVersion:{seq:Number(row.seq)+1,base:Number((await sql`select revision from public.pf_snapshot where slot='owner'`)[0]?.revision),day:localDate(new Date().toISOString())}};
          break;
        }
        case "paypal": {
          assert(typeof body.enabled==="boolean");
          if(body.enabled) {
            const auth=await secrets(sql,["pf_paypal_client","pf_paypal_secret"]);
            assert(auth.pf_paypal_client && auth.pf_paypal_secret,"paypal");
            assert(s.connections.paypal?.name==="PayPal" && s.sources.paypal?.currency==="EUR","wallet");
            trigger=true;
          } else {
            s.paypalProof=[];
            s.paypalIssue=null;
            s.paypalAttempt=0;
            s.paypalLast=null;
          }
          s.paypal=body.enabled;
          break;
        }
        case "baseline":
        case "remove_baseline":
          await engine.setBaseline(s,body,action==="remove_baseline");
          break;
        case "register": {
          assert(!s.app.kid && typeof body.kid === "string");
          const app = { ...s.app, kid: body.kid };
          await eb.validate(app, CALLBACK);
          s.app = app;
          break;
        }
        case "restore": {
          const result = await engine.restore(s, body.alias);
          response = { ok: true, ...result };
          break;
        }
        case "connect": {
          assert(
            typeof body.name === "string" && typeof body.country === "string",
          );
          const same = (x: { name: string; country?: string }) =>
            x.name === body.name && (!x.country || x.country === body.country);
          if (!body.renew && s.pending.some(same)) {
            response = { pending: true };
            break;
          }
          if (
            s.oauth && same(s.oauth) && s.oauth.redirect &&
            body.restart !== true
          ) {
            response = { url: s.oauth.redirect };
            break;
          }
          if (s.oauth && body.restart !== true) throw new Error("waiting");
          assert(
            s.app.kid && s.pending.length < 16 && typeof body.name === "string",
          );
          const nonce = token();
          const redirect = await eb.authorize(
            s.app,
            body.country,
            body.name,
            CALLBACK,
            nonce,
          );
          s.lastFailure = null;
          s.oauth = {
            redirect,
            check: await digest(nonce),
            name: body.name,
            country: body.country,
            deadline: Date.now() + 15 * 60000,
          };
          response = { url: redirect };
          break;
        }
        case "callback": {
          await checkState(s);
          const { country, name } = s.oauth!;
          s.oauth = null;
          try {
            const code = url.searchParams.get("code");
            assert(code && !url.searchParams.has("error"));
            const result = await eb.exchange(s.app, code, country, name);
            engine.stash(s, name, country, result);
            ok = true;
          } catch (err) {
            s.lastFailure = url.searchParams.has("error")
              ? "cancelled"
              : err instanceof Error && err.message === "enable_no_accounts"
              ? "empty"
              : "exchange";
            ok = false;
          }
          break;
        }
        case "alias":
          engine.newAlias(s, body.id, body.index, body.alias, body.kind);
          break;
        case "map":
          await engine.confirmMapping(s, body.id, body.assignments);
          trigger = true;
          break;
        case "discard":
          assert(s.pending.some((p) => p.id === body.id));
          s.pending = s.pending.filter((p) => p.id !== body.id);
          break;
        case "disconnect":
          assert(
            typeof body.alias === "string" &&
              Object.hasOwn(s.connections, body.alias),
          );
          if (body.alias==="paypal") {
            s.paypal=false;
            s.paypalProof=[];
            s.paypalIssue=null;
            s.paypalLast=null;
          }
          delete s.connections[body.alias];
          if(s.control)delete s.control.cadence[body.alias];
          s.sources[body.alias].issue = "Abruf beendet";
          break;
        case "mail": {
          assert(typeof body.enabled === "boolean");
          if (body.enabled) {
            const auth = await secrets(sql, [
              "pf_mail_user",
              "pf_mail_password",
            ]);
            assert(auth.pf_mail_user && auth.pf_mail_password, "mail");
            trigger = true;
          }
          s.mail = body.enabled;
          if (!s.mail) {s.mailIssue = null; s.mailAttempt=0;}
          break;
        }
        case "upload": {
          assert(typeof body.pdf === "string" && body.pdf.length <= 2796204);
          const bytes = engine.binary(body.pdf);
          assert(bytes.length <= 2097152);
          engine.addStatement(s, await parsePDF(bytes));
          break;
        }
        default:
          throw new Error("access");
      }
    }
    const changed=await save(
      sql,
      state,
      master,
      lease,
      Number(row.seq) + 1,
      action === "scheduled" && body.reviewOnly!==true,
      edit,
    );
    lease = undefined;
    if(native) {
      assert(changed?.desk,"desk_source");
      return json({report:workspaceView(state,changed.desk)});
    }
    if(changed)response=action==="adjust"&&body.command?.op==="control"?
      {version:changed.desk?.version}:changed;
    if (trigger) await sql`select pf_internal.dispatch()`.catch(() => {});
    return callback ? back(ok) : json(response);
  } catch (e) {
    if (callback) return back(false);
    const reason = e instanceof Error ? e.message : "";
    if (reason === "access") return json({ error: "Zugriff verweigert." }, 401);
    if(reason==="agent_changed")return json({error:"snapshot_changed"},409);
    if(reason.startsWith("desk_")){
      const messages:Record<string,string>={
        desk_scope:"Bitte Konten, Rechte, Zeitraum und Werkzeug prüfen. Kreditdetails und Belege brauchen eigene Freigaben.",
        desk_agent_blocked:"Das Profil ist gesperrt, abgelaufen oder seine Kontozuordnung hat sich geändert.",
        desk_key:"Bitte einen eindeutigen Namen und den öffentlichen Verbindungsschlüssel des Clients verwenden.",
        desk_cadence:"Dieser Abrufabstand ist für die Quelle nicht verfügbar.",
        desk_source:"Die Datengrundlage konnte nicht geprüft werden. Es wurde nichts übernommen.",
        desk_conflict:"Zwischenzeitlich hat sich der Stand geändert. Bitte neu laden und deine Eingabe prüfen.",
        desk_pending:"Diese Buchung ist noch nicht eindeutig bestätigt. Sie bleibt außerhalb der Rechnung.",
        desk_in_use:"Bitte erst die bestehende Zuordnung oder zugehörige Gutschrift lösen.",
        desk_amount:"Bitte Betrag, Vorzeichen und Buchungsart prüfen.",
        desk_account:"Bitte Kontonamen, Art und Währung prüfen. Bankkonten werden unter Salden abgeglichen.",
        desk_link:"Nur gebuchte Käufe oder Erstattungen mit passender Währung und Richtung sind zulässig.",
        desk_over:"Der Teilbetrag übersteigt den offenen Betrag der Buchung oder des Belegs.",
        desk_credit:"Bitte Originalbeleg, Währung, Datum und offenen Gutschriftbetrag prüfen.",
        desk_duplicate:"Dieser Eintrag ist bereits vorhanden. Bei zwei gleich hohen Belegen verschiedene Kurzkennzeichen verwenden.",
        desk_limit:"Für diesen Bereich ist die sichere Obergrenze erreicht.",
        desk_storage:"Das Limit für den kostenlosen Belegspeicher ist erreicht. Bitte zuerst Dateien sichern und Platz schaffen.",
        desk_file:"Bitte ein gültiges PDF, JPEG oder PNG mit höchstens 2 MiB auswählen.",
        desk_match:"Termin und Buchung müssen nach Konto, Datum, Art, Betrag und Händler zusammenpassen.",
        desk_import:"Nur geprüfte Einträge eines manuellen Kontos mit passender Währung, korrektem Datum und kurzer Bezeichnung übernehmen.",
        desk_group:"Wähle zwei bis 25 eindeutige Buchungen aus derselben Gruppe aus.",
        desk_evidence:"Bitte Angaben, Zeitpunkt und Bestätigung am Original prüfen.",
        desk_ambiguous:"Mehrere Buchungen sehen gleich aus. Bitte vor der Verknüpfung die Originale und mögliche Dubletten prüfen.",
        desk_carry:"Überträge brauchen einen abgeschlossenen Vormonat und deine Bestätigung. Die Summe darf nicht negativ sein.",
        desk_balance:"Bitte Betrag, Beleg und aktuellen Stichtag prüfen. Kreditstände sind negativ.",
        desk_schedule:"Bitte Konto, Datum, Art, Laufzeit und Betrag der Zahlung prüfen.",
      };
      return json({error:messages[reason]||"Bitte Eingaben prüfen. Kurze Bezeichnungen ohne Kontonummern, Links oder Zugangsdaten verwenden."},
        reason==="desk_conflict"?409:reason==="desk_source"?503:400);
    }
    if (reason === "baseline") return json({error:"Bitte Konto, Währung, Stichtag und Bestätigung prüfen. Buchsalden brauchen ein abgeschlossenes Tagesende innerhalb der letzten 29 Tage."},400);
    if (reason === "reference_changed") return json({error:"Der gespeicherte Stand wurde inzwischen geändert. Bitte die Finanzübersicht erneut öffnen."},409);
    if (reason === "enable_url") {
      return json({error: "Die Freigabeadresse von Enable Banking ist unbekannt. Der Link wurde aus Sicherheitsgründen nicht geöffnet."}, 502);
    }
    if (reason === "enable_bank") {
      return json({error: "Die Bank ist im aktuellen Verzeichnis nicht eindeutig. Bitte das Land prüfen und die Liste neu laden."}, 409);
    }
    if (reason === "enable_http_429") {
      return json({error: "Enable Banking begrenzt die Anfragen. Bitte später erneut versuchen."}, 429);
    }
    if (/^enable_(?:http_5\d\d|transport|timeout)$/.test(reason)) {
      return json({error: "Enable Banking ist gerade nicht erreichbar. Bitte später erneut versuchen."}, 503);
    }
    if (/^enable_http_4\d\d$/.test(reason) || reason === "enable_application") {
      return json({error: "Enable Banking hat die Anfrage abgelehnt. Bitte Bank, Land und die App-Verknüpfung im Control Panel prüfen."}, 422);
    }
    if (reason === "busy") {
      return json({
        error: "Ein Abruf läuft. Bitte in zwei Minuten erneut versuchen.",
      }, 409);
    }
    if(reason==="preferences_conflict")return json({error:"Einstellungen wurden zwischenzeitlich geändert. Bitte die Verwaltung neu öffnen."},409);
    if(reason==="preferences_input")return json({error:"Bitte Namen, Währung, Stichtag und Werte prüfen."},400);
    if(reason==="paypal")return json({error:"In Vault fehlen die Zugangsdaten für die reine PayPal-Berichtsschnittstelle."},400);
    if(reason==="wallet")return json({error:"Bitte zuerst die PayPal-Wallet in EUR verbinden."},400);
    if (reason === "mail") {
      return json({
        error: "Bitte zuerst beide Mail-Einträge in Vault hinterlegen.",
      }, 400);
    }
    if (reason === "waiting") {
      return json({
        error:
          "Eine Bankfreigabe ist noch offen. Bitte zuerst zur Übersicht zurückkehren und den Status aktualisieren.",
      }, 409);
    }
    if (reason === "expired" || reason === "enable_consent") {
      return json({
        error:
          "Die Bank bestätigt diese Freigabe nicht mehr. Bitte den Status der Freigabe bei der Bank prüfen.",
      }, 409);
    }
    if (reason === "enable_identity") {
      return json({
        error:
          "Die Bank konnte die gespeicherte Kontozuordnung nicht bestätigen. Die bisherige Verbindung bleibt erhalten.",
      }, 409);
    }
    if (reason === "identity") {
      return json({
        error: "Die Zuordnung widerspricht einer bestehenden Verbindung.",
      }, 409);
    }
    if (reason === "conflict") {
      return json({
        error: "Für diesen Stichtag liegt eine andere Abrechnung vor.",
      }, 409);
    }
    return json({
      error: "Vorgang nicht bestätigt. Bitte Eingaben und Status prüfen.",
    }, 400);
  } finally {
    if (sql) {
      if (lease) {
        await sql`update pf_internal.engine set lease=null,busy_until=null where lease=${lease}`
          .catch(() => {});
      }
      await sql.end({ timeout: 1 }).catch(() => {});
    }
  }
}
Deno.serve(handler);
