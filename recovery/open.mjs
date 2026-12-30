// Read an authenticated personal export made by RecoveryKey.archive().
// No access to files, databases, remote endpoints, storage or UI here.
// Return the exact authenticated JSON. Never reserialize financial values.
export const maxBackupBytes = 6_000_036;
const maxClearBytes = maxBackupBytes - 36;
const header = new TextEncoder().encode("CUMULUS1");
const rescue = new TextEncoder().encode("CMRESC01");
const begins = (bytes, prefix) => prefix.every((v, i) => bytes[i] === v);

export class BackupError extends Error {
  constructor(reason) {
    super(reason);
    this.name = "BackupError";
  }
}

export function inspectBackup(bytes) {
  if (!(bytes instanceof Uint8Array)) throw new BackupError("file");
  if (begins(bytes, rescue)) throw new BackupError("rescue");
  if (bytes.length <= 36 || bytes.length > maxBackupBytes || !begins(bytes, header)) {
    throw new BackupError("file");
  }
}

function takeKey(code) {
  if (typeof code !== "string" || code.length > 128) throw new BackupError("key");
  const input = code.trim();
  if (!/^CMK1-[A-Za-z0-9_-]{43}$/.test(input)) throw new BackupError("key");
  const encoded = input.slice(5).replaceAll("-", "+").replaceAll("_", "/") + "=";
  const raw = atob(encoded);
  if (raw.length !== 32 || btoa(raw) !== encoded) throw new BackupError("key");
  return Uint8Array.from(raw, (c) => c.charCodeAt(0));
}

const object = (o) => o !== null && typeof o === "object" && !Array.isArray(o);
const string = (s) => typeof s === "string" && s.length > 0;
const uuid = (value) => string(value) &&
  /^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i.test(value);
const movements = new Set(["purchase", "refund", "income", "transfer", "pending", "review"]);
const sources = new Set(["csv", "enable", "camt", "workspace"]);
function expect(v) {
  if (!v) throw new BackupError("document");
}

// Only check structural compatibility and the counts shown in the preview.
// CumulusDocument.validated() is authoritative before any native import.
function summary(bytes) {
  expect(bytes.byteLength > 0 && bytes.byteLength <= maxClearBytes);
  const doc = JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(bytes));
  expect(object(doc) && doc.format === 1 && string(doc.updated) &&
    Number.isFinite(Date.parse(doc.updated)) && typeof doc.note === "string" &&
    new TextEncoder().encode(doc.note).length <= 4096);
  const book = doc.notebook;
  expect(object(book) && object(book.portfolio) && object(book.goals) &&
    object(book.scenarios) && Array.isArray(book.commitments));
  const list = book.portfolio.accounts;
  expect(Array.isArray(list) && list.length > 0 && list.length <= 24);
  const ids = new Set();
  let entries = 0;
  let currencyFound = false;
  for (const account of list) {
    expect(object(account) && uuid(account.id) && typeof account.label === "string");
    const id = account.id.toUpperCase();
    expect(!ids.has(id));
    ids.add(id);
    const ledger = account.book;
    expect(object(ledger) && sources.has(ledger.origin) &&
      string(ledger.currency) && /^[A-Z]{3}$/.test(ledger.currency) &&
      Array.isArray(ledger.rows) && entries + ledger.rows.length <= 12000);
    if (ledger.currency === book.currency) currencyFound = true;
    const seen = new Set();
    for (const row of ledger.rows) {
      expect(object(row) && string(row.id) && !seen.has(row.id) &&
        Number.isSafeInteger(row.amount) && Math.abs(row.amount) <= 100_000_000_000 &&
        typeof row.merchant === "string" && movements.has(row.kind) &&
        string(row.date) && /^\d{4}-\d{2}-\d{2}$/.test(row.date) &&
        string(row.category) && typeof row.resolvable === "boolean");
      seen.add(row.id);
    }
    entries += ledger.rows.length;
  }
  expect(currencyFound);
  return Object.freeze({ accounts: list.length, entries });
}

export async function openPersonalBackup(input, code) {
  inspectBackup(input);
  const bytes = takeKey(code);
  let plaintext;
  try {
    try {
      const key = await crypto.subtle.importKey("raw", bytes, "AES-GCM", false, ["decrypt"]);
      bytes.fill(0);
      plaintext = new Uint8Array(await crypto.subtle.decrypt({
        name: "AES-GCM", iv: input.subarray(8, 20),
        additionalData: header, tagLength: 128,
      }, key, input.subarray(20)));
    } catch {
      throw new BackupError("pair");
    }
    try {
      const counts = summary(plaintext);
      return { bytes: plaintext, counts };
    } catch {
      plaintext.fill(0);
      throw new BackupError("document");
    }
  } finally {
    bytes.fill(0);
  }
}
