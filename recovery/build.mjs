// Local, deterministic build. Never publish this tool as a hosted input form.
import { readFileSync, writeFileSync } from "node:fs";
import { createHash } from "node:crypto";

const file = (name) => new URL(name, import.meta.url);
const bytes = (name) => readFileSync(file(name));
const read = (name) => bytes(name).toString("utf8");
const asset = (name, type) =>
  "data:" + type + ";base64," + bytes("../assets/" + name).toString("base64");
const digest = (s, format = "base64") =>
  createHash("sha256").update(s, "utf8").digest(format);
const swap = (src, values) => src.replace(/\{\{([A-Z_]+)\}\}/g, (_, key) => {
  if (!Object.hasOwn(values, key)) throw Error("Unknown placeholder");
  return values[key];
});
const escape = (s) => s.replaceAll("&", "&amp;").replaceAll("<", "&lt;").replaceAll(">", "&gt;");

const logo = read("../assets/mark.svg");
const embedded = logo.match(/xlink:href="(data:image\/png;base64,[A-Za-z0-9+/=]+)"/);
if (!embedded || /<script/i.test(logo)) throw Error("Check brand image");
const css = swap(read("screen.css"), {
  FONT: asset("inter.woff2", "font/woff2"),
  FIGURES: asset("cumulus-figures.woff2", "font/woff2"),
  SKY: asset("horizon.webp", "image/webp"),
});
const journal = read("journal.mjs").replace(
  /^import \{ parseJournal, CURRENCIES \} from "\.\.\/journal\/journal\.mjs";$/m,
  () => read("../journal/journal.mjs"),
).replace(/^export /gm, "");
if (/^import /m.test(journal) || !journal.includes("function parseJournal(")) {
  throw Error("Check offline journal bundle");
}
const js = '"use strict";\n{\n' + read("open.mjs").replace(/^export /gm, "") +
  "\n" + journal + "\n" + read("screen.js") + "\n}\n";
if (/<\/style/i.test(css) || /<\/script/i.test(js)) throw Error("Check inline source");

const output = swap(read("index.tmpl"), {
  JS: js, CSS: css, CSS_HASH: digest(css), JS_HASH: digest(js),
  MARK: asset("mark.svg", "image/svg+xml"), CLOUD: embedded[1],
  LICENSE: escape(read("../LICENSE") + "\n\nInter\n" + read("../assets/inter-OFL.txt")),
});
if (/\{\{[A-Z_]+\}\}/.test(output)) throw Error("Incomplete local build");

const [flag, dest, ...extra] = process.argv.slice(2);
if (!["--write", "--check"].includes(flag) || !dest?.endsWith(".html") || extra.length) {
  throw Error("Usage: node recovery/build.mjs --write or --check followed by the .html path");
}
if (flag === "--check") {
  if (readFileSync(dest, "utf8") !== output) throw Error("Build differs");
} else {
  writeFileSync(dest, output, { flag: "wx", mode: 0o600 });
}
console.log("Cumulus Backup", Buffer.byteLength(output), digest(output, "hex"));
