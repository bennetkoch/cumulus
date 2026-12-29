// Interop probe used by the Apple tests. The sole input is a freshly made
// synthetic CM1 envelope. There is no database, network, user key or Auth token.
import assert from "node:assert/strict";
import { randomBytes } from "node:crypto";
import { capture, recover } from "../../operator/snapshot.mjs";

const input = [];
for await (const chunk of process.stdin) input.push(chunk);
const row = JSON.parse(Buffer.concat(input).toString("utf8"));
for (const id of ["owner_id", "workspace_id", "edit_id"]) {
  row[id] = row[id].toLowerCase();
}
row.revision = String(row.revision);
const db = {
  async query(text, args) {
    if (text.startsWith("select coalesce")) {
      return { rows: [{ size: row.sealed.length + 512 }] };
    }
    if (text.startsWith("select owner_id")) return { rows: [row] };
    if (text.startsWith("select 1")) {
      assert.deepEqual(args, [row.owner_id, row.workspace_id, row.revision]);
      return { rowCount: 1 };
    }
    assert.match(text, /^(begin|set local|commit|rollback)/);
    return {};
  },
};
const origin = "https://sync.example.invalid", key = randomBytes(32);
const snapshot = await capture(db, origin, key);
process.stdout.write(await recover(db, snapshot, origin, row.owner_id, key));
