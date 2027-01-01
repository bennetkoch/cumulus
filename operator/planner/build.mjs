// Standalone cost worksheet. Compile the same pure functions used by npm run hosting.
import { readFileSync, writeFileSync } from "node:fs";
import { createHash } from "node:crypto";
import { sample, ranges } from "../../scripts/hosting-model.mjs";

const [mode, file] = process.argv.slice(2);
if (process.argv.length !== 4 || !["--write", "--check"].includes(mode) || !file.endsWith(".html")) {
  throw Error("Use --write or --check followed by a local HTML output path");
}
const read = path => readFileSync(new URL(path, import.meta.url), "utf8");
const digest = (s, kind = "base64") => createHash("sha256").update(s).digest(kind);
const data = (file, mime) => "data:" + mime + ";base64," +
  readFileSync(new URL("../../assets/" + file, import.meta.url)).toString("base64");
const compile = (tmpl, parts) => tmpl.replace(/\{\{([A-Z]+)\}\}/g, (_, key) => {
  if (!Object.hasOwn(parts, key)) throw Error("Unknown placeholder");
  return parts[key];
});
const text = s => s.replaceAll("&", "&amp;").replaceAll("<", "&lt;").replaceAll(">", "&gt;");
const functions = ["cost-model", "hosting-model"].map(name =>
  read("../../scripts/" + name + ".mjs")
    .replace(/^import \{ channels, defaults, model \} from "\.\/cost-model\.mjs";$/m, "")
    .replace(/^export (?=(?:function|const) )/gm, "")
).join("\n");
if (/^(?:import|export) /m.test(functions) || Object.keys(sample).length !== Object.keys(ranges).length)
  throw Error("Review worksheet dependencies");
const js = '"use strict";\n(() => {\n' + functions + read("screen.js") + "\n})();";
const css = compile(read("screen.css"), {
  FONT: data("inter.woff2","font/woff2"), SKY: data("horizon.webp","image/webp")
});
const mark = read("../../assets/mark.svg").match(/xlink:href="(data:image\/png;base64,[A-Za-z0-9+/=]+)"/);
if (!mark || /<\/script/i.test(js) || /<\/style/i.test(css)) throw Error("Unsafe asset boundary");
const html = compile(read("index.tmpl"), {
  JS: js, CSS: css, MARK: mark[1], HASH: digest(js), STYLE: digest(css),
  LICENSE: text(read("../../assets/inter-OFL.txt")),
});
if (mode === "--write") writeFileSync(file, html, { flag: "wx", mode: 0o600 });
else if (readFileSync(file, "utf8") !== html) throw Error("File does not match these sources");
console.log("Cumulus Cloud", Buffer.byteLength(html), digest(html, "hex"));
