// Build a local, network-free illustration of profile controls using the real
// browser components and the same pure projector used by the service and SDK.
import {readFileSync,writeFileSync} from 'node:fs'
import {createHash} from 'node:crypto'
import {stripTypeScriptTypes} from 'node:module'
import {fileURLToPath,pathToFileURL} from 'node:url'
import {resolve} from 'node:path'
const source=p=>readFileSync(new URL('../'+p,import.meta.url),'utf8')
const example=name=>JSON.parse(source('../examples/'+name+'.json'))
const hash=text=>"'sha256-"+createHash('sha256').update(text).digest('base64')+"'"
const script=code=>code.replace(/^import .+\n/gm,'').replace(/^export /gm,'')
export function buildDemo(){
 const settings=example('controls'),report=example('workspace').report,library=example('documents')
 const iconSource=source('phone/design.js').split('  function artwork(')[0]+'\n})();'
 const look=source('phone/look.js').replaceAll('localStorage','temporaryTheme')
 const sample=JSON.stringify({report,settings,library}).replaceAll('<','\\u003c')
 const ui=source('phone/agents.js')
   .replace(/  \/\/ A fixed, text-only projection[\s\S]+?(?=  function profiles\(p,s\)\{)/,'')
   .replace(/      if\(!g&&remote\)\{[\s\S]+?(?=      if\(!g&&hosted\)command.key=)/,'')
   .replace('Hier genügt der öffentliche Kopplungscode.','Der vorbereitete Code ist ein inaktives Beispiel.')
   .replace('Öffentlicher Kopplungscode','Beispielcode · inaktiv')
   .replace('Der Zugriff ist auf deine Auswahl beschränkt.','Lokales Beispiel ohne externen Zugriff.')
   .replace('Der Client kann die freigegebenen Daten an seinen Anbieter senden.','Lokales Beispiel ohne externen Zugriff.')
   .replace('Abrufe einrichten','Belege ansehen').replace('Konto oder Saldo erfassen','Konten und Salden')
   .replaceAll('Regeln bearbeiten','Regeln ansehen').replace('Serien verwalten','Serien ansehen')
   .replace('Beleg zuordnen','Belege ansehen').replace('Wert und Stichtag erfassen','Bewertung ansehen')
   .replaceAll('Datei abgleichen','Beispielbuchungen').replaceAll('Buchungen prüfen und importieren','Buchungen prüfen')
   .replaceAll('Auszug abgleichen','Beispielauszug').replaceAll('Auszug vergleichen','Auszug ansehen')
   .replace('Manuelles Konto','Konten ansehen')
 const js=[
 '"use strict";const temporaryTheme={getItem(){return null},setItem(){},removeItem(){}};',
 look,iconSource,source('phone/exchange.js'),ui,
 'const {catalog,listTools}=(()=>{'+script(source('edge/agent_spec.mjs'))+'\nreturn {catalog,listTools}})()',
 'const queryLedger=(()=>{'+script(stripTypeScriptTypes(source('edge/agent_kit.ts'),{mode:'transform'}))+'\nreturn queryLedger})()',
 'const exampleLedger=(()=>{'+script(source('../sdk/example.mjs'))+'\nreturn exampleLedger})()',
 source('tests/demo-ui.js'),
 'const fixture='+sample,
 'fixture.settings.catalog=catalog;const example=exampleLedger(fixture.report,fixture.settings)',
 'example.valuations=[{id:"reserve",currency:"EUR",name:"Fonds",kind:"securities",amount:127500,as_of:example.today}]',
 'example.subscriptions=[{name:"Filmstudio",account:"alltag",frequency:"monthly",status:"candidate",last_seen:example.today,last_charge:1390,change:200,observations:3}]',
 'showExample({...fixture,ledger:example,read:queryLedger});'
 ].join('\n;\n')
 if(/<\/script|(?:fetch|eval|WebSocket|XMLHttpRequest|sendBeacon|EventSource|import)\s*\(|localStorage|sessionStorage/i.test(js))throw Error('Unexpected demo capability')
 let css=['style','desk','manage','portfolio','look','theme','agents'].map(n=>source('phone/'+n+'.css')).join('\n')
 const licenses=[]
 for(const name of ['inter','sora']){
   const font=readFileSync(new URL('../phone/fonts/'+name+'.woff2',import.meta.url)).toString('base64')
   css=css.replace('./fonts/'+name+'.woff2','data:font/woff2;base64,'+font)
   licenses.push(source('phone/fonts/'+name+'-OFL.txt').replaceAll('--','–'))
 }
 css+='\n'+source('tests/demo.css')
 const policy="default-src 'none'; base-uri 'none'; form-action 'none'; connect-src 'none'; font-src data:; img-src data:; worker-src 'none'; script-src "+hash(js)+"; style-src "+hash(css)
 const img=Buffer.from(source('phone/mark.svg')).toString('base64')
 return ['<!doctype html><html lang="de"><head><meta charset="utf-8">',
 '<meta http-equiv="Content-Security-Policy" content="'+policy+'">',
 '<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover"><meta name="theme-color" content="#060708">',
 '<title>Kontur · Beispielzugänge</title><link rel="icon" href="data:image/svg+xml;base64,'+img+'"><style>'+css+'</style></head>',
 '<body><div class="shell"><header id="lab-top"><strong><img width="29" height="29" src="data:image/svg+xml;base64,'+img+'" alt="">Kontur</strong>',
 '<span>Offline · Beispieldaten</span><button type="button" id="lab-reset">Zurücksetzen</button>',
 '<button type="button" id="lab-skin" aria-label="Darstellung"></button></header>',
 '<p hidden id="lab-notice" role="status"></p><main id="workspace" class="ka-root"></main>',
 '<footer>Fiktiver Haushalt · Alle Änderungen verfallen beim Neuladen. Kein Bankzugang.</footer></div>',
 '<dialog id="lab-dialog"><header><h2 id="lab-title"></h2><button id="lab-close" type="button">Schließen</button></header><div id="lab-panel"></div></dialog>',
 '<script>'+js+'</script></body></html>','<!--\n'+licenses.join('\n')+'\n-->'].join('\n')
}
if(pathToFileURL(resolve(process.argv[1])).href===import.meta.url){
 const file=process.argv[2]||fileURLToPath(new URL('../Kontur-Agenten.html',import.meta.url))
 writeFileSync(file,buildDemo(),{flag:'wx',mode:0o600})
 console.log('Offline agent example prepared.')
}
