// The same synthetic examples drive the Mac preview, browser and MCP lab.
import { listTools } from '../contract/agent_spec.mjs'
import { queryLedger } from '../contract/agent_kit.ts'
export function exampleLedger(report,control) {
  const today=report.version.day
  const accounts=report.accounts.map(a=>{
    const info=control.sources.find(s=>s.account===a.account)
    const b=info?.basis
    const flags=[...(info?.flags||[])]
    if(!info)flags.push('absent')
    return {account:a.account,currency:a.currency,kind:a.kind,linked:a.linked,amount:a.balance,
      basis:b??null,as_of:a.asOf,checked:a.checked,flags,references:[],
      window:a.linked?{from:today.slice(0,7)+'-01',through:today,complete:!a.review}:null}
  })
  const events=report.plan.recurring.map(s=>({...s,date:s.next,status:'planned',direct_cash_flow:true}))
  return {today,accounts,rows:report.entries,valuations:report.assets,
    series:report.plan.recurring,events,subscriptions:[],receipts:[]}
}
export function exampleReader(ledger,profile) {
  return async (name,args={})=>{
    if(name==='tools/list')return {tools:listTools(profile).map(t=>({...t,description:'Synthetic example only. '+t.description}))}
    return {...await queryLedger(ledger,profile,name,args),demo:true}
  }
}
