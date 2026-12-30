// Offline renderer. No database URL, SDK, credentials or application rows.
// The operator runs one catalog SELECT in a fresh read-only session.
import { readFileSync } from "node:fs";
import { pathToFileURL } from "node:url";

const read = (file) =>
  readFileSync(new URL(file, import.meta.url), "utf8").trim();

function single(name, sql) {
  const clean = sql.replace(/^\s*--[^\n]*$/gm, "").trim();
  if (!/^with\s/i.test(clean) || !clean.endsWith(";") ||
    clean.slice(0, -1).includes(";")) {
    throw Error("Unexpected query layout in " + name);
  }
  return sql.slice(0, -1);
}

export function review(mode) {
  if (mode !== "managed" && mode !== "self_hosted") {
    throw Error("Select managed or self_hosted");
  }
  const expected = mode === "managed" ? "CUMULUS_MANAGED" : "CUMULUS_READY_V1";
  const baseline = single("verify.sql", read("verify.sql"));
  const body = single("review.sql", read("review.sql"));
  if (
    body.split("/* BASELINE */").length !== 2 ||
    body.split("/* EXPECTED */").length !== 2
  ) throw Error("Review template has changed");
  return body.replace("/* EXPECTED */", "'" + expected + "'")
    .replace("/* BASELINE */", () => baseline) + ";\n";
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const [flag, ...extra] = process.argv.slice(2);
  if (!extra.length && (flag === "--managed" || flag === "--self-hosted")) {
    process.stdout.write(review(flag === "--managed" ? "managed" : "self_hosted"));
  } else {
    const help = flag === "--help" && !extra.length;
    const out = help ? process.stdout : process.stderr;
    out.write(
      "Usage: node operator/review.mjs --managed | --self-hosted\n" +
      "Print one offline catalog query. Run in a fresh read-only session " +
      "with search_path=pg_catalog,pg_temp. See docs/operations.md.\n",
    );
    if (!help) process.exitCode = 2;
  }
}
