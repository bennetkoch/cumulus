// Open an authenticated personal export or a single encrypted rescue file.
// No access to files, databases, remote endpoints, storage or UI here.
// Return the exact authenticated JSON. Never reserialize financial values.
export const maxBackupBytes = 6_000_036;
const maxClearBytes = maxBackupBytes - 36;
export const maxPortableBytes = maxClearBytes + 768;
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
  expect(object(doc) && [1, 2].includes(doc.format) && string(doc.updated) &&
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
  if (doc.format === 1) expect(book.boardArchive === undefined);
  else {
    // Verify enough structure to identify this document. Never render notes,
    // accept a dashboard as an instruction or reinterpret the saved JSON.
    const boards = book.boardArchive;
    expect(Array.isArray(boards) && boards.length >= 1 && boards.length <= 12);
    for (const board of boards) {
      expect(Array.isArray(board?.members) && board.members.length > 0 &&
        board.members.every(id => uuid(id) && ids.has(id.toUpperCase())));
      const { current, previous } = board;
      for (const version of previous === undefined ? [current] : [current, previous]) {
        expect(uuid(version?.revision) && string(version.saved) && string(version.draft?.id) &&
          string(version.draft.title) && string(version.draft.currency) &&
          Array.isArray(version.draft.blocks) && version.draft.blocks.length > 0 && version.draft.blocks.length <= 12);
      }
    }
  }
  return Object.freeze({ accounts: list.length, entries });
}

// Read the envelope without presenting unverified metadata. CMRESC01 is
// the single workspace file extracted by operator/snapshot.mjs, never a
// full-host snapshot. Use the original header verbatim as associated data.
function rescueParts(input) {
  const fail = () => { throw new BackupError("file"); };
  if (input.length < 41 || input.length > maxPortableBytes) fail();
  const length = new DataView(input.buffer, input.byteOffset, input.byteLength).getUint32(8);
  const end = 12 + length;
  if (length < 1 || length > 640 || input.length <= end + 28 ||
      input.length > end + 28 + maxClearBytes) fail();
  const aad = input.subarray(12, end);
  if (!aad.every((n) => n === 10 || (n >= 33 && n < 127))) fail();
  const parts = new TextDecoder().decode(aad).split("\n");
  const [, origin, owner, workspace, revision, edit] = parts;
  if (parts.length !== 6 || parts[0] !== "CM1" || origin.length >= 320 ||
      !/^https:\/\/[a-z0-9][a-z0-9.-]*\.[a-z0-9-]+(:[1-9][0-9]{0,4})?$/.test(origin) ||
      ![owner, workspace, edit].every((v) => uuid(v) && v === v.toUpperCase()) ||
      !/^[1-9][0-9]{0,15}$/.test(revision) || !Number.isSafeInteger(Number(revision))) fail();
  let normalized;
  try { normalized = new URL(origin); } catch { fail(); }
  if (normalized.hostname.includes("..") ||
      ![normalized.origin, normalized.origin + ":443"].includes(origin)) fail();
  return { aad, sealed: input.subarray(end) };
}

export function inspectPortableBackup(bytes) {
  if (bytes instanceof Uint8Array && begins(bytes, rescue)) {
    rescueParts(bytes);
    return "rescue";
  }
  inspectBackup(bytes);
  return "personal";
}

export async function openPortableBackup(input, code) {
  if (input instanceof Uint8Array && begins(input, rescue)) {
    const { aad, sealed } = rescueParts(input);
    return unlockVerified(aad, sealed, code);
  }
  return openPersonalBackup(input, code);
}

export async function openPersonalBackup(input, code) {
  inspectBackup(input);
  return unlockVerified(header, input.subarray(8), code);
}

async function unlockVerified(aad, sealed, code) {
  const bytes = takeKey(code);
  let plaintext;
  try {
    try {
      const key = await crypto.subtle.importKey("raw", bytes, "AES-GCM", false, ["decrypt"]);
      bytes.fill(0);
      plaintext = new Uint8Array(await crypto.subtle.decrypt({
        name: "AES-GCM", iv: sealed.subarray(0, 12),
        additionalData: aad, tagLength: 128,
      }, key, sealed.subarray(12)));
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
