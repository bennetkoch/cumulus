// Pure client contract tests. All records below are synthetic.
import assert from "node:assert/strict";
import { queryLedger, type Ledger, type LedgerAccount, type Scope, type Entry, type Receipt, type Schedule } from "./agent_kit.ts";
import { toolNames, listTools } from "./agent_spec.mjs";
const day="2026-03-01", date="2026-02-28";
const complete={from:"2026-02-25",through:day,complete:true};
const checking:LedgerAccount={account:"everyday",kind:"cash",linked:true,basis:"CLBD",amount:50000,as_of:day,
  checked:day+"T08:31:00.000Z",currency:"EUR",window:complete,flags:[],references:[]};
const scope:Scope={accounts:["everyday"],tools:[...toolNames],names:false,debts:false,receipts:false};
function row(n:number,overrides:Partial<Entry>={}):Entry{
  return {id:n.toString(16).padStart(16,"0"),account:"everyday",date,kind:"purchase",currency:"EUR",
    status:"booked",category:"Food",merchant:"General Store",amount:-500,...overrides};
}
const due:Schedule={account:"everyday",name:"Regular",amount:-400,date:"2026-03-07",kind:"subscription",
 frequency:"monthly",status:"planned",direct_cash_flow:true};
const doc:Receipt={date,currency:"EUR",amount:500,seller:"General Store",problem:false,allocated:500,
  links:[{transaction:row(1).id,amount:500,valid:true}]};
const ledger=(patch:Partial<Ledger>={}):Ledger=>({today:day,accounts:[{...checking}],rows:[row(1)],
 series:[],events:[due],subscriptions:[],receipts:[doc],...patch});
const call=async(name:string,d=ledger(),args:Record<string,unknown>={},g:Scope=scope)=>
  await queryLedger(d,g,name,args) as Record<string,any>;
const both={...scope,accounts:["everyday","travel"]};
const usd={...checking,account:"travel",currency:"USD",amount:1000};
Deno.test("catalog redacts unsupported tools and cannot be mutated through a result",async()=>{
 const tools=listTools(scope);
 assert.equal(tools.length,10);
 assert.ok(tools.every(t=>t.annotations.readOnlyHint&&!t.annotations.destructiveHint&&!t.annotations.openWorldHint));
 const tx=tools.find(t=>t.name==="get_transactions")!;
 assert.ok(!Object.hasOwn(tx.inputSchema.properties,"merchant"));
 tx.description="altered";
 assert.ok(listTools({...scope,names:true}).some(t=>Object.hasOwn(t.inputSchema.properties,"merchant")&&t.description!=="altered"));
 for(const n of ["remove","get_receipts","get_debts","prototype","get_scope","get_accounts "])await assert.rejects(call(n));
 await assert.rejects(call("get_accounts",ledger(),{}, {...scope,tools:[]}));
});
Deno.test("account selection is closed under filters, time, type and shape",async()=>{
 for (const args of [{account:"travel"},{merchant:"Store"},{from_date:"2026-02-29"},{offset:-1},{offset:1.2},
   {category:"Lo\nok"},{currency:"usd"},{currency:"USD"},{limit:51},{extra:true},{limit:"2"},{limit:true},
   {from_date:"2023-02-01"},{to_date:"2026-03-02"},{account:""},{status:"ignored"},{kind:"movement"},
   JSON.parse('{"__proto__":true}')])await assert.rejects(call("get_transactions",ledger(),args));
 await assert.rejects(call("get_accounts",ledger(),{},both));
 await assert.rejects(call("get_accounts",ledger({accounts:[checking,checking]})));
 await assert.rejects(call("get_accounts",ledger({accounts:[{...checking,kind:"loan"}]})));
});
Deno.test("new aliases, names and out-of-scope receipts cannot influence a reader response",async()=>{
 const extension=ledger({accounts:[checking,usd],rows:[row(1),row(2,{currency:"USD",account:"travel",merchant:"Hidden"})],
  series:[{...due,account:"travel",next:date}],events:[due,{...due,account:"travel"}],
  subscriptions:[{...due,account:"travel"}],receipts:[doc,{...doc,currency:"USD",links:[{...doc.links[0],transaction:row(2).id}]}]});
 for(const {name} of listTools({...scope,receipts:true,debts:true})){
    const g={...scope,receipts:true,debts:true};
    const all=await call(name,extension,{},g);
    assert.deepEqual(all,await call(name,ledger(),{},g));
    assert.doesNotMatch(JSON.stringify(all),/travel|USD|Hidden|General Store/);
 }
});
Deno.test("separate currencies, dated balances and signs cannot mix",async()=>{
 const d=ledger({accounts:[checking,usd],rows:[row(1),row(2,{currency:"USD",account:"travel",amount:70,kind:"income"})]});
 const net=(await call("get_net_worth",d,{},both)).currencies;
 assert.deepEqual(net.map((x:any)=>x.amount),[50000,1000]);
 const rows=(await call("get_cashflow",d,{},both)).currencies;
 assert.deepEqual(rows.map((x:any)=>x.current.net),[-500,70]);
 await assert.rejects(call("simulate_cashflow",d,{adjustment:-25},both));
 const scenario=(await call("simulate_cashflow",d,{currency:"USD",adjustment:-25},both)).currencies;
 assert.equal(scenario.length,1);
 assert.equal(scenario[0].closing,975);
});
Deno.test("cashflow excludes internal legs, loans, unsettled entries and suspect directions",async()=>{
 const entries=[
   row(1),row(2,{kind:"income",amount:3000}),row(3,{kind:"refund",amount:80}),
   row(4,{kind:"transfer",amount:1000}),row(5,{kind:"repayment",amount:-500}),
   row(6,{kind:"other",amount:500}),row(7,{status:"ignored"}),row(8,{status:"pending"}),
   row(9,{amount:60}),row(10,{conflict:true}),row(11,{bank_status:"PDNG"}),
   row(12,{source:"enable"}),row(13,{date:"2026-03-02"}),row(14,{amount:-50,date:day})
 ];
 const d=ledger({rows:entries});
 const c=(await call("get_cashflow",d,{from_date:date})).currencies[0];
 assert.deepEqual(c.current,{from:date,to:day,income:3000,purchases:550,refunds:80,spending:470,net:2530,
   categories:[{category:"Food",amount:470}],included:4,excluded:3,unresolved:5});
 assert.deepEqual(c.months.map((x:any)=>x.net),[2580,-50]);
 const cmp=(await call("compare_periods",d,{from_date:day})).currencies[0];
 assert.equal(cmp.previous.from,date);assert.equal(cmp.change.net,-2630);
 await assert.rejects(call("compare_periods",d,{from_date:day,previous_to:day}));
 assert.equal((await call("get_transactions",d,{status:"review"})).total,4);
 assert.equal((await call("get_data_quality",d)).accounts[0].review,5);
});
Deno.test("duplicates, mismatched currency, invalid amounts and unsafe sums stop execution",async()=>{
 for(const rows of [[row(1),row(1)],[row(1,{currency:"CHF"})],[row(1,{amount:0.91})],
   [row(1,{amount:-Number.MAX_SAFE_INTEGER}),row(2)],[row(1,{date:"2026-02-30"})]]){
   await assert.rejects(call("get_cashflow",ledger({rows})));
 }
});
Deno.test("paging pins projected data and filters without disclosing hidden transactions",async()=>{
 const d=ledger({rows:[row(1),row(2)]});
 const page=await call("get_transactions",d,{limit:1});
 assert.equal(page.items[0].id,row(1).id);
 const next={offset:page.next_offset,snapshot:page.snapshot};
 assert.equal((await call("get_transactions",d,next)).items[0].id,row(2).id);
 await assert.rejects(call("get_transactions",d,{offset:1}),/agent_changed/);
 await assert.rejects(call("get_transactions",d,{...next,category:"Food"}),/agent_changed/);
 d.rows[0].merchant="Not part of this scope";
 await call("get_transactions",d,next);
 d.rows[0].amount=-510;
 await assert.rejects(call("get_transactions",d,next),/agent_changed/);
});
Deno.test("only authorized buyer labels and fully allocated metadata are exposed",async()=>{
 const g={...scope,receipts:true},a=doc.links[0];
 const receipts=[doc,{...doc,allocated:400},{...doc,archived:true},{...doc,problem:true},
  {...doc,amount:-500},{...doc,links:[{...a,valid:false}]},{...doc,currency:"GBP"},
  {...doc,links:[{...a,amount:400},{...a,amount:100}]},
  {...doc,links:[{...a,amount:400},{...a,amount:100,transaction:row(2).id}]}];
 const d=ledger({receipts,rows:[row(1),row(2,{status:"pending"})]});
 const data=await call("get_receipts",d,{},g);
 assert.deepEqual(data.items,[{date,currency:"EUR",amount:500,transactions:[a.transaction]}]);
 assert.equal((await call("get_receipts",d,{}, {...g,names:true})).items[0].seller,doc.seller);
 assert.equal((await call("get_transactions",d,{merchant:"GENERAL   STORE"},{...g,names:true})).total,2);
});
Deno.test("available, unknown, stale and derived balances cannot become usable booked cash",async()=>{
 const ref={basis:"ITAV",amount:800000,as_of:day,status:"available_may_include_credit"};
 for(const patch of [{basis:"ITAV"},{basis:"available"},{basis:"unknown"},{basis:"CLAV"},{basis:"derived"},
   {as_of:"2026-03-02"},{as_of:"2026-02-24"},{as_of:"2026-02-27"},{flags:["unconfirmed"]},
   {flags:["future_unsupported"]},{flags:["duplicate"]},{flags:["direction"]},{flags:["paused"]},
   {checked:null},{window:{...complete,complete:false}}]){
   const d=ledger({accounts:[{...checking,references:[ref],...patch}]});
   const b=(await call("get_balances",d)).balances[0];
   assert.equal(b.amount,null);
   assert.deepEqual(b.references,[ref]);
   assert.equal((await call("get_net_worth",d)).currencies[0].amount,null);
   assert.equal((await call("simulate_cashflow",d)).currencies[0].opening,null);
 }
 for(const basis of ["CLBD","ITBD"]){
   assert.equal((await call("get_balances",ledger({accounts:[{...checking,basis}]}))).balances[0].amount,50000);
 }
});
Deno.test("no debt metadata through other tools without the explicit switch",async()=>{
 const card={...checking,kind:"card",amount:-100,linked:false,basis:"statement",references:[{basis:"debt",amount:-100,as_of:day,status:"owner_observation"}]};
 const d=ledger({accounts:[card],series:[{...due,kind:"repayment",next:day}]});
 assert.equal((await call("get_balances",d)).balances[0].amount,null);
 assert.deepEqual((await call("get_balances",d)).balances[0].references,[]);
 assert.equal((await call("get_recurring_expenses",d)).items.length,0);
 assert.equal((await call("get_net_worth",d)).currencies[0].amount,null);
 const g={...scope,debts:true};
 assert.equal((await call("get_debts",d,{},g)).debts[0].owed,100);
 card.amount=400;
 assert.equal((await call("get_debts",d,{},g)).debts[0].owed,0);
 assert.equal((await call("simulate_cashflow",d,{},g)).currencies[0].opening,null);
});
Deno.test("forecast blocks partial windows, pending items, ambiguous plans and possible early settlement",async()=>{
 for(const d of [ledger({accounts:[{...checking,window:null}]}),
   ledger({accounts:[{...checking,window:{...complete,through:"2026-02-25"}}]}),
   ledger({rows:[row(2,{status:"review"})]}),ledger({rows:[row(3,{status:"pending"})]}),
   ledger({events:[{...due,date:day}]}),ledger({events:[{...due,amount:40}]}),
   ledger({events:[{...due,status:"review"}]}),ledger({events:[{...due,kind:"repayment"}]}),
   ledger({events:[{...due,date:"2026-03-02",amount:-500}]})]){
    assert.equal((await call("simulate_cashflow",d)).currencies[0].closing,null);
 }
 const d=ledger({events:[due,{...due,status:"matched"},{...due,kind:"income",amount:1000},{...due,date:"2026-05-15"}]});
 const result=(await call("simulate_cashflow",d,{days:60,currency:"EUR",adjustment:-30})).currencies[0];
 assert.deepEqual(result,{currency:"EUR",opening:50000,adjustment:-30,low:49570,low_on:due.date,closing:50570,events:2});
 assert.equal((await call("simulate_cashflow",d,{days:90})).currencies[0].closing,50200);
});

Deno.test("manual valuations require selection and remain separate without names or identifiers",async()=>{
  const selected={id:"privateItem",kind:"securities",name:"Fund",currency:"EUR",as_of:date,amount:2134};
  const d=ledger({valuations:[selected,{...selected,id:"privateOther",name:"Hidden"}]});
  const before=await call("get_net_worth",d);
  assert.deepEqual(before.currencies[0].separate_valuations,[]);
  const g={...scope,assets:[selected.id]};
  const result=await call("get_net_worth",d,{},g);
  assert.equal(result.currencies[0].amount,50000);
  assert.deepEqual(result.currencies[0].separate_valuations,[{kind:"securities",amount:2134,as_of:date}]);
  assert.doesNotMatch(JSON.stringify(result),/privateItem|Hidden|Fund|privateOther/);
  assert.equal((await call("get_net_worth",d,{}, {...g,names:true})).currencies[0].separate_valuations[0].name,"Fund");
  await assert.rejects(call("get_net_worth",d,{}, {...g,assets:["missing"]}));
});
