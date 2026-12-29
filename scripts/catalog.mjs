// Compare installed PostgreSQL code with the reviewed, versioned functions.
// No project, credentials or database connection needed to update this manifest.
import { readFile, writeFile } from "node:fs/promises";
import { createHash } from "node:crypto";
const sql = await readFile(
  new URL(
    "../supabase/migrations/20261229144602_cumulus_encrypted_workspaces.sql",
    import.meta.url,
  ),
  "utf8",
);
const file = new URL("../operator/verify.sql", import.meta.url);
const current = await readFile(file, "utf8");
const entries = [
  ...sql.matchAll(
    /^create function (\w+)\.(\w+)\(([\s\S]*?)\) returns (\w+)\s+language (\w+).*? as \$\$([\s\S]*?)\$\$;/gm,
  ),
];
if (entries.length !== 10) {
  throw new Error(
    "Unexpected API. Update the verifier before changing the schema.",
  );
}
const digest = (s) => createHash("sha256").update(s).digest("hex");
const code = entries.map(([, schema, name, args, result, lang, body]) => {
  const types = args.trim()
    ? args.split(",").map((part) => part.trim().split(/\s+/)[1]).join(",")
    : "";
  return "  ('" + name + "','" + schema + "." + name + "(" + types + ")','" +
    result + "','" + lang + "','" + digest(body) + "')";
}).join(",\n");
const proposed = current.replace(
  /-- BEGIN REVIEWED ROUTINES[\s\S]*?-- END REVIEWED ROUTINES/,
  "-- BEGIN REVIEWED ROUTINES\n" + code + "\n  -- END REVIEWED ROUTINES",
);
if (!proposed.includes(code)) throw new Error("Missing routine manifest");
if (process.argv.includes("--write")) await writeFile(file, proposed);
else if (current !== proposed) {
  throw new Error(
    "SQL source drifted from the audited routine list. Review before running npm run catalog -- --write.",
  );
}
