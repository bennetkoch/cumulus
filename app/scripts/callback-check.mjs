// Offline DOM harness for the fully static, owner-hosted consent return.
import { readFileSync } from "node:fs"
import { createHash } from "node:crypto"
import { runInNewContext } from "node:vm"
import assert from "node:assert/strict"
const html = readFileSync(new URL("../bank/callback.html", import.meta.url), "utf8")
function block(tag) {
  const [match, source] = html.match(new RegExp("<" + tag + ">([^]*?)</" + tag + ">"))
  assert.equal(html.split("<" + tag).length, 2)
  const digest = createHash("sha256").update(source).digest("base64")
  assert.ok(html.includes(tag + "-src 'sha256-" + digest + "'"))
  return source
}
block("style")
assert.ok(html.includes("default-src 'none'"))
assert.doesNotMatch(html, /<form|<iframe|<img|<link|<a\s|<object|\bsrc\s*=|\bhref\s*=/i)
const script = block("script")
const prefix = "https://test.invalid/kontur/callback"
const good = prefix + "?state=" + "a".repeat(72) + "&code=only%2Ba%2Ftest"
function open(href, extra = {}) {
  let path, click, expires, pagehide
  const notice = {}, writes = [], self = {}, lang = {}, root = {}
  const toggle = {addEventListener(name, f) {assert.equal(name,"click");lang.toggle=f}}
  const button = {
    disabled: true, hidden: true,
    addEventListener(name, handler, opts) {
      assert.equal(name, "click")
      assert.ok(opts.once)
      click = handler
    }
  }
  runInNewContext(script, {
    URL, self, top: self, window: self, isSecureContext: true,
    location: { href, pathname: new URL(href).pathname },
    history: { replaceState(_, __, value) { path = value } },
    document: {documentElement:root,getElementById: id => ({copy:button,notice,language:toggle})[id] ?? {}},
    navigator: {clipboard: {async writeText(value) { writes.push(value) }}},
    setTimeout(handler, delay) { expires = handler; assert.equal(delay,600000) },
    clearTimeout(){}, addEventListener(event, handler) { assert.equal(event,"pagehide"); pagehide = handler },
    ...extra
  }, {timeout:500})
  assert.equal(path, new URL(href).pathname)
  assert.ok(!JSON.stringify(notice).includes("only"))
  assert.equal(writes.length, 0)
  return { button, click, writes, expires, pagehide, lang, root, notice }
}
const result = open(good)
assert.equal(result.button.disabled,false)
assert.equal(result.root.lang,"en")
result.lang.toggle()
assert.equal(result.root.lang,"de")
assert.ok(result.notice.textContent.includes("Rückgabe"))
await result.click()
assert.deepEqual(result.writes,[good])
assert.ok(result.button.hidden)
for (const invalid of [prefix,good+"&code=x",good+"#x",good.slice(0,good.indexOf("only")),good+"&other=y",
  good.replace("https:", "http:"),good.replace("callback", "callback/other"),good.replace("only","%00")]) {
  assert.ok(open(invalid).button.disabled)
}
for (const x of [{isSecureContext:false},{top:{}},{window:{opener:{}}},{navigator:{}}]) assert.ok(open(good,x).button.hidden)
for (const event of ["expires","pagehide"]) {
  const t = open(good)
  t[event]()
  await t.click()
  assert.deepEqual(t.writes,[])
}
console.log("Static callback · CSP, origin, malformed returns, manual copy, one use and expiry passed")
