// Builds an empty deployment directory. No network, login, secrets or database action.
import {readFileSync,writeFileSync,mkdirSync,lstatSync,mkdtempSync,realpathSync} from 'node:fs'
import {pathToFileURL,fileURLToPath} from 'node:url'
import {resolve,dirname,join} from 'node:path'
import {gzipSync} from 'node:zlib'
import {createHash} from 'node:crypto'
const base=dirname(fileURLToPath(import.meta.url))
const hash=b=>createHash('sha256').update(b).digest('hex')
const need=v=>{if(!v)throw Error('invalid_service_input')}
function source(path){
  const file=join(base,path)
  need(realpathSync(file)===file && lstatSync(file).isFile())
  return readFileSync(file)
}
const pinned=JSON.parse(source('source-map.json'))
const allowedCurrency=new Set(('EUR USD GBP CHF AUD CAD NZD SEK NOK DKK PLN CZK HUF RON BGN TRY '+
  'INR HKD SGD BRL CNY MXN ZAR THB AED ILS SAR MYR PHP TWD').split(' '))
export function checkSettings(values){
  need(Array.isArray(values)&&values.length===5&&values.every(x=>typeof x==='string'&&x.length<250&&x.trim()===x))
  const [project,origin,alias,kind,currency]=values
  need(/^[a-z0-9]{20}$/.test(project))
  // The supplied worker expects a private Sites runtime with authenticated
  // identity headers. An arbitrary origin cannot substitute for that platform.
  need(/^https:\/\/(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.){1,4}chatgpt\.site$/.test(origin)&&new URL(origin).origin===origin)
  need(/^[a-z][a-z0-9_-]{1,47}$/.test(alias)&&!/\d{5}/.test(alias)&&!Object.hasOwn(Object.prototype,alias)&&alias!=='prototype')
  need(allowedCurrency.has(currency)&&['cash','card','wallet','loan','investment'].includes(kind))
  if(alias==='paypal')need(currency==='EUR'&&kind==='wallet')
  if(alias==='advanzia')need(currency==='EUR'&&kind==='card')
  return {project,origin,alias,kind,currency}
}
export function makeBundle(settings){
  process.umask(0o077)
  const example=settings===undefined
  const {project,origin,alias,kind,currency}=example?
    {project:'x'.repeat(20),origin:'https://kontur.example.invalid',alias:'daily',kind:'cash',currency:'EUR'}:checkSettings(settings)
  const files={}
  for(const [p,h] of Object.entries(pinned)){
    need(/^(?:phone|server|setup|edge|tests)\/[a-z0-9_./-]+$|^package(?:-lock)?\.json$/i.test(p)&&!p.includes('..'))
    const data=source(p)
    need(hash(data)===h)
    files[p]=data
  }
  const render=p=>(files[p]??source(p)).toString('utf8')
    .replaceAll('__PROJECT_REF__',project).replaceAll('https://kontur.example.invalid',origin)
    .replaceAll('__FIRST_ALIAS__',alias).replaceAll('__FIRST_CURRENCY__',currency).replaceAll('__FIRST_KIND__',kind)
  const build=join(base,'.build')
  mkdirSync(build,{recursive:true,mode:0o700})
  need(realpathSync(build)===build)
  const output=mkdtempSync(join(build,example?'synthetic-':'install-'))
  const put=(p,b)=>{
    const path=join(output,p)
    need(path.startsWith(output+'/'))
    mkdirSync(dirname(path),{recursive:true,mode:0o700})
    writeFileSync(path,b,{mode:0o600,flag:'wx'})
  }
  const layers=['foundation','runner','internal','finance_private_documents','kontur_owner_device','kontur_read_audit','clock','commission']
  const schema=layers.map(n=>render('setup/'+n+'.sql')).join('\n')
  const prerequisites='create extension if not exists pg_cron;\ncreate extension if not exists pg_net with schema extensions;\n'
  const sql=schema.replace('begin;\n','begin;\n'+prerequisites)
  need(sql!==schema&&!sql.includes('__PROJECT_REF__'))
  need(!/grant .*update|grant .*insert|grant .*delete|security\s+definer/i.test(sql))
  put('supabase/install.sql',sql)
  put('supabase/config.toml','[functions.finance]\nverify_jwt = false\n')
  const edge='supabase/functions/finance/'
  for(const p of [...Object.keys(files),'edge/first_run.ts']){
    if(p.startsWith('edge/'))put(edge+p.slice(5),render(p))
  }
  const resources={}
  for(const p of Object.keys(files).filter(p=>p.startsWith('phone/'))){
    const name=p.slice(6),ext=name.split('.').pop(),type={js:'text/javascript',css:'text/css',html:'text/html',txt:'text/plain',woff2:'font/woff2',svg:'image/svg+xml',webp:'image/webp'}[ext]
    need(type)
    resources[name==='index.html'?'/':'/'+name]=ext==='webp'?
      [type,gzipSync(files[p]).toString('base64'),'gzip']:[type,ext==='woff2'?files[p].toString('base64'):render(p)]
  }
  const pkg='node_modules/pdfjs-dist/'
  need(JSON.parse(source(pkg+'package.json')).version==='6.5.438')
  for(const [file,h] of Object.entries({'pdf.min.mjs':'522ad2c83bc8a0010e7f0cc60d0892b77c8d2bf2c9702dc12288311d94270f42',
    'pdf.worker.min.mjs':'b4c8353ded0d88d2e2009574a29eb4e0c3ff7e942ecdf51ef5f71566a9667f31'})){
    const bytes=source(pkg+'legacy/build/'+file)
    need(hash(bytes)===h)
    resources['/'+file]=['text/javascript',gzipSync(bytes,{level:9}).toString('base64'),'gzip']
  }
  resources['/pdf-LICENSE.txt']=['text/plain',source(pkg+'LICENSE').toString('utf8')]
  const worker='dist/server/'
  put(worker+'assets.mjs','export const assets='+JSON.stringify(resources)+';\n')
  for(const p of Object.keys(files).filter(p=>p.startsWith('server/')||p==='edge/agent_spec.mjs'||p==='edge/phone_view.mjs')){
    const leaf=p.split('/').pop()
    put(worker+(leaf==='chat_worker.mjs'?'index.js':leaf),render(p))
  }
  // No static source tree is served. Only the allowlisted resources above
  // are addressable in the worker. Never put setup or tests inside dist.
  if(example)put('SYNTHETIC_ONLY','In-memory lab only. Never deploy this directory.\n')
  return {output,edge:join(output,edge),worker:join(output,worker),schema,example}
}
if(process.argv[1]&&pathToFileURL(resolve(process.argv[1])).href===import.meta.url){
  try {
    const args=process.argv.slice(2)
    const {output,example}=makeBundle(args.length===1&&args[0]==='--example'?undefined:args)
    process.stdout.write((example?'Synthetic build':'Prepared files')+' in .build/'+output.split('/').pop()+'\n')
  }catch{
    process.stderr.write('Check Node 24, npm ci, file integrity and parameters. Use --example or PROJECT HTTPS_SITE ALIAS KIND CURRENCY.\n')
    process.exitCode=65
  }
}
