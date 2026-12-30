// Companion to BackupProbe.swift. Read only the one ephemeral fixture
// from the parent test pipe. No path, URL, terminal or debug output.
import { openPersonalBackup } from "../../recovery/open.mjs";
import { readFileSync, writeFileSync } from "node:fs";

if (
  process.argv.length !== 3 || process.argv[2] !== "--synthetic-interoperability" ||
  process.stdin.isTTY || process.stdout.isTTY
) process.exit(2);

const packet = readFileSync(0);
let opened;
try {
  if (packet.length < 85 || packet.length > 32768) throw Error();
  opened = await openPersonalBackup(packet.subarray(48), packet.subarray(0, 48).toString("ascii"));
  if (opened.counts.accounts !== 1 || opened.counts.entries !== 2) throw Error();
  writeFileSync(1, opened.bytes);
} catch {
  process.exitCode = 1;
} finally {
  opened?.bytes.fill(0);
  packet.fill(0);
}
