// Produce a strictly validated, inert statement from an upstream read. The
// adapter never uses a URL or writes a file. Avoid piping private rows to a TTY.
import '../contract/exchange.js'
import { pathToFileURL } from 'node:url'
export const {decode,encode,adapt,journal,version}=globalThis.KonturExchange
if(process.argv[1] && import.meta.url===pathToFileURL(process.argv[1]).href) {
  try {
    if(process.stdin.isTTY||process.stdout.isTTY||process.argv.length!==2)throw Error()
    let length=0
    const data=[]
    for await (const part of process.stdin) {
      length+=part.length
      if(length>4*1024*1024)throw Error()
      data.push(part)
    }
    const raw=new TextDecoder('utf-8',{fatal:true}).decode(Buffer.concat(data))
    const o=JSON.parse(raw)
    const count=(v)=>v&&typeof v==='object'?(Array.isArray(v)?0:Object.keys(v).length)+Object.values(v).reduce((n,x)=>n+count(x),0):0
    const keys=Array.from(raw.matchAll(/"(?:[^"\\]|\\.)*"(\s*:)?/gu),m=>!!m[1]).filter(Boolean).length
    if(keys!==count(o)||Object.keys(o).sort().join(',')!=='map,rows')throw Error()
    process.stdout.write(encode(adapt(o.rows,o.map))+'\n')
  } catch {
    process.stderr.write('Invalid connector document or unprotected output. Check mapping, currency, amount, date and status.\n')
    process.exitCode=65
  }
}
