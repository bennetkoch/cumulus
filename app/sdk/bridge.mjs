// Optional local stdio adapter with declarative tools. No listener, browser,
// general shell arguments, process environment secrets, write API or telemetry.
import { Server } from '@modelcontextprotocol/sdk/server/index.js'
import { StdioServerTransport } from '@modelcontextprotocol/sdk/server/stdio.js'
import { Client } from '@modelcontextprotocol/sdk/client/index.js'
import { StdioClientTransport } from '@modelcontextprotocol/sdk/client/stdio.js'
import { ListToolsRequestSchema, CallToolRequestSchema } from '@modelcontextprotocol/sdk/types.js'
import { statSync, readFileSync } from 'node:fs'
import { homedir } from 'node:os'
import { join } from 'node:path'
import { pathToFileURL } from 'node:url'
import { withViews } from './views.mjs'

const version='0.4.0'
function need(b) {if(!b)throw Error('input')}
function json(file,max=180000) {
  const s=statSync(file)
  need(s.isFile() && s.size<=max)
  return JSON.parse(readFileSync(file,'utf8'))
}
function sample(name){return json(new URL('../examples/'+name+'.json',import.meta.url))}
export function endpoint(read,views=[]) {
  const list=withViews(read,views)
  const server=new Server({name:'kontur-views',version},{capabilities:{tools:{}}})
  server.setRequestHandler(ListToolsRequestSchema, async()=>{
    try{return await list('tools/list')}catch{throw Error('Profile unavailable')}
  })
  server.setRequestHandler(CallToolRequestSchema,async request=>{
    try{
      const {name,arguments:args={}}=request.params
      need(JSON.stringify(args).length<=3900)
      const r=await list(name,args)
      need(r.scope==='selected_accounts_only' && r.labels==='untrusted_data' && r.unit==='minor')
      const text=JSON.stringify(r)
      need(text.length<=170000)
      return {content:[{type:'text',text}],structuredContent:r,isError:false}
    }catch{
      return {content:[{type:'text',text:'Unavailable. Check the grant, arguments and data version.'}],isError:true}
    }
  })
  return server
}
async function main() {
  const args=process.argv.slice(2)
  const demo=args[0]==='--example'
  let read,client,views
  if(demo){
    need(args.length===1)
    const {exampleReader,exampleLedger}=await import('./example.mjs')
    const controls=sample('controls')
    read=exampleReader(exampleLedger(sample('workspace').report,controls),controls.profiles[0])
    views=sample('views')
  }else{
    need(args[0]==='--profile' && /^[0-9a-f]{32}$/.test(args[1]) &&
      (args.length===2 || args.length===4 && args[2]==='--views') && process.platform==='darwin')
    views=args.length===4?json(args[3],20000):[]
    const program=join(homedir(),'Applications','Kontur.app','Contents','MacOS','Kontur')
    client=new Client({name:'kontur-view-client',version})
    const transport=new StdioClientTransport({command:program,args:['--agent',args[1]],stderr:'ignore'})
    await client.connect(transport)
    read=async(name,params)=>{
      if(name==='tools/list')return client.listTools()
      const r=await client.callTool({name,arguments:params})
      need(!r.isError && r.structuredContent)
      return r.structuredContent
    }
  }
  const server=endpoint(read,views)
  server.onclose=()=>{client?.close().catch(()=>{})}
  process.stdin.once('end',()=>{server.close().catch(()=>{})})
  await server.connect(new StdioServerTransport())
}
if(process.argv[1] && import.meta.url===pathToFileURL(process.argv[1]).href) {
  main().catch(()=>{
    process.stderr.write('Start with --example or --profile <public-id> [--views views.json].\n')
    process.exit(64)
  })
}
