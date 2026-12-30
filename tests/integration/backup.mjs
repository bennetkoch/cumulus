// Companion to BackupProbe.swift. Read only one ephemeral fixture
// from the parent test pipe. No path, URL, terminal or debug output.
import { openPortableBackup } from "../../recovery/open.mjs";
import { singleAccountJournal } from "../../recovery/journal.mjs";
import { readFileSync, writeFileSync } from "node:fs";

if (
  process.argv.length !== 3 || !["--synthetic-interoperability", "--synthetic-journal"].includes(process.argv[2]) ||
  process.stdin.isTTY || process.stdout.isTTY
) process.exit(2);

const packet = readFileSync(0);
let opened;
try {
  if (packet.length < 85 || packet.length > 32768) throw Error();
  opened = await openPortableBackup(packet.subarray(48), packet.subarray(0, 48).toString("ascii"));
  if (process.argv[2] === "--synthetic-journal") {
    if (opened.counts.accounts !== 2 || opened.counts.entries < 4) throw Error();
    const rows = singleAccountJournal(opened.bytes, 0, "2026-12-01");
    try { writeFileSync(1, rows); } finally { rows.fill(0); }
  } else {
    if (opened.counts.accounts !== 1 || opened.counts.entries !== 2) throw Error();
    writeFileSync(1, opened.bytes);
  }
} catch {
  process.exitCode = 1;
} finally {
  opened?.bytes.fill(0);
  packet.fill(0);
}
