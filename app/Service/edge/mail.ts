// Never trust an email as proof of settlement. All figures are review proposals.
// deno-lint-ignore no-import-prefix -- standalone Edge bundle, no project import map
import { getDocumentProxy } from "npm:unpdf@3.1.0";
// deno-lint-ignore no-import-prefix -- standalone Edge bundle, no project import map
import PostalMime, { addressParser } from "npm:postal-mime@4.3.0";

export type Statement = {
  key: string;
  balance: number;
  as_of: string;
  // Optional for snapshots saved by earlier versions. This is evidence of
  // consistency only. It neither authenticates the sender nor books a balance.
  verification?: { start: string; opening: number; summary: boolean };
  transactions: { date: string; amount: number; merchant: string; status: "review"; id: null }[];
};

const DAY = 86400000;
const MAX_PDF = 3 * 1024 * 1024;
const MAX_EML = 5 * 1024 * 1024;
const SENDER = "statementsb2b@advanzia.com";
const decoder = new TextDecoder();
const encoder = new TextEncoder();

function check(ok: unknown): asserts ok {
  if (!ok) throw new Error("statement_validation");
}

function iso(s: string): string {
  const m = /^(\d{2})\.(\d{2})\.(20\d{2})$/.exec(s);
  check(m);
  const day = m[3] + "-" + m[2] + "-" + m[1];
  check(new Date(day).toISOString().slice(0, 10) === day);
  return day;
}

// Invert both the balance and transaction signs. An amount due is a liability.
function amount(s: string): number {
  check(/^[+\-−]?(?:\d{1,3}(?:\.\d{3})+|\d+),\d{2}$/.test(s));
  const n = Number(s.replace("−", "-").replace(/[.,]/g, ""));
  check(Number.isSafeInteger(n) && Math.abs(n) <= 1000000000000);
  return n === 0 ? 0 : -n;
}

function reconcile(lines: string[], key: string, subjectDate?: string): Statement {
  const text = lines.join(" ");
  check(/\bAdvanzia\b/i.test(text));
  check(/Rechnung (?:gebührenfrei\w* )?EVENTIM Mastercard Gold\b/i.test(text));
  check(/Datum Beschreibung (?:Ort )?Betrag (?:EUR|€)/i.test(text));
  const periods = [...text.matchAll(/Abrechnung vom ([\d.]+) bis ([\d.]+) Rechnung vom ([\d.]+)/gi)];
  check(periods.length > 0 && periods.every(p => p[0] === periods[0][0]));
  const [begin, end, issued] = periods[0].slice(1).map(iso);
  check(begin <= end && end <= issued && Date.parse(issued) <= Date.now() + DAY);
  if (subjectDate !== undefined) check(subjectDate === end && subjectDate === issued);
  check(Date.parse(end) - Date.parse(begin) <= 62 * DAY);
  let opening: number | undefined, closing: number | undefined;
  const transactions: Statement["transactions"] = [];
  for (const line of lines) {
    const start = /^(?:[\d.]+ )?ALTER SALDO (\S+)(?: EUR)?$/i.exec(line);
    if (start) {
      check(opening === undefined);
      opening = amount(start[1]);
      continue;
    }
    const finish = /^([\d.]+) NEUER SALDO (\S+)(?: EUR)?$/i.exec(line);
    if (finish) {
      check(opening !== undefined && closing === undefined && iso(finish[1]) === end);
      closing = amount(finish[2]);
      continue;
    }
    if (opening === undefined || closing !== undefined) continue;
    if (/^Datum Beschreibung (?:Ort )?Betrag (?:EUR|€)$/i.test(line)) continue;
    const row = /^([\d.]+) (.+) ([+\-−]?[\d.,]+)(?: EUR)?$/.exec(line);
    check(row && transactions.length < 500);
    const date = iso(row[1]);
    check(date <= end && Date.parse(begin) - Date.parse(date) <= 365 * DAY);
    const merchant = row[2].replace(/\p{C}/gu, "").replace(/\b[A-Za-z]{2}\d{2}(?: ?[A-Z0-9]){11,30}\b/g, "[account]")
      .replace(/(?:\d[ -]?){12,19}/g, "[number]").replace(/\S+@\S+/g, "[email]").trim().slice(0, 128);
    check(merchant);
    transactions.push({ date, amount: amount(row[3]), merchant, status: "review", id: null });
  }
  check(opening !== undefined && closing !== undefined);
  check(opening + transactions.reduce((sum, row) => sum + row.amount, 0) === closing);
  return { key, as_of: end, balance: closing, transactions,
    verification: { start: begin, opening, summary: false } };
}

export async function parsePDF(bytes: Uint8Array): Promise<Statement> {
  return await parseDocument(bytes);
}

async function parseDocument(bytes: Uint8Array, subjectDate?: string): Promise<Statement> {
  try {
    check(bytes.length > 0 && bytes.length <= MAX_PDF);
    check(decoder.decode(bytes.subarray(0, 5)) === "%PDF-" && decoder.decode(bytes.subarray(-2048)).includes("%%EOF"));
    const hash = new Uint8Array(await crypto.subtle.digest("SHA-256", new Uint8Array(bytes)));
    const key = Array.from(hash, x => x.toString(16).padStart(2, "0")).join("");
    const pdf = await getDocumentProxy(new Uint8Array(bytes), {
      verbosity: 0, useWasm: false, disableFontFace: true, useSystemFonts: false,
      disableAutoFetch: true, disableStream: true, disableRange: true, stopAtErrors: true,
      maxImageSize: 0, enableXfa: false,
    });
    try {
      check(pdf.numPages > 0 && pdf.numPages <= 10);
      const lines: string[] = [];
      for (let pageNumber = 1; pageNumber <= pdf.numPages; pageNumber++) {
        const page = await pdf.getPage(pageNumber);
        const content = await page.getTextContent();
        check(content.items.length <= 10000);
        // Group columns placed by the issuer as separate PDF text spans.
        const spans: { x: number; y: number; width: number; str: string }[] = [];
        for (const item of content.items) {
          if (!("str" in item) || !item.str.trim()) continue;
          check(item.str.length <= 2048);
          spans.push({ x: item.transform[4], y: item.transform[5], width: item.width, str: item.str });
        }
        spans.sort((a, b) => b.y - a.y);
        for (let i = 0; i < spans.length;) {
          let j = i + 1;
          while (j < spans.length && Math.abs(spans[i].y - spans[j].y) <= 1.5) j++;
          const row = spans.slice(i, j).sort((a, b) => a.x - b.x);
          let line = "";
          for (let k = 0; k < row.length; k++) {
            if (k && row[k].x - (row[k-1].x + row[k-1].width) > 1) line += " ";
            line += row[k].str;
          }
          check(line.length <= 2048 && lines.length < 1500);
          lines.push(line.normalize("NFKC").trim().replace(/\s+/g, " "));
          i = j;
        }
        page.cleanup();
      }
      return reconcile(lines, key, subjectDate);
    } finally {
      await pdf.loadingTask.destroy();
    }
  } catch {
    throw new Error("advanzia_pdf_review_required");
  }
}

function matchesSummary(text: string | undefined, html: string | undefined, closing: number) {
  // Use only the body. Do not render HTML, load resources, infer a sign from
  // a credit limit, or choose between different summaries in MIME alternatives.
  if ((text?.length ?? 0) + (html?.length ?? 0) > 256 * 1024) return false;
  const visible = (html ?? "").replace(/<[^>]{0,2048}>/g, " ")
    .replace(/&(?:nbsp|#0*160|#x0*a0);/gi, " ")
    .replace(/&(?:euro|#0*8364|#x0*20ac);/gi, "€")
    .replace(/&(?:minus|#0*8722|#x0*2212);/gi, "−");
  const body = ((text ?? "") + " " + visible).normalize("NFKC").replace(/\s+/g, " ");
  const entries = body.matchAll(/\bsaldo +([+−-]?[\d.,]{1,30}) *(?:eur\b|€)/gi);
  let found = false;
  for (const entry of entries) {
    try {
      // Both PDF and email use the issuer's liability convention.
      if (amount(entry[1]) !== closing) return false;
    } catch {
      return false;
    }
    found = true;
  }
  return found;
}

async function message(raw: Uint8Array, headerOnly: boolean) {
  const mail = await PostalMime.parse(raw, {
    maxNestingDepth: 10, maxHeadersSize: 65536, maxPartCount: 50,
    forceRfc822Attachments: true, attachmentEncoding: "arraybuffer",
  });
  const fields = (name: string) => mail.headers.filter(h => h.key === name);
  check(fields("from").length === 1 && fields("subject").length === 1);
  const from = addressParser(fields("from")[0].value);
  check(from.length === 1 && from[0].address?.toLowerCase() === SENDER && mail.from?.address?.toLowerCase() === SENDER);
  check(!fields("authentication-results").some(h => /\bdmarc\s*=\s*(fail|permerror|temperror)\b/i.test(h.value)));
  const match = /^Gebührenfreie EVENTIM Mastercard Gold - Rechnung (\d\d\.\d\d\.\d{4})$/i.exec(
    (mail.subject || "").normalize("NFKC").trim().replace(/\s+/g, " "),
  );
  check(match);
  const issued = iso(match[1]);
  const age = Date.now() - Date.parse(issued);
  check(age >= -DAY && age <= 46 * DAY);
  if (headerOnly) return issued;
  const attachments = mail.attachments.filter(a => !(a.disposition === "inline" && /^image\/(?:gif|png|jpeg)$/.test(a.mimeType)));
  check(attachments.length === 1);
  const file = attachments[0];
  check(["application/pdf", "application/octet-stream"].includes(file.mimeType));
  check(file.content instanceof ArrayBuffer || file.content instanceof Uint8Array);
  const result = await parseDocument(new Uint8Array(file.content), issued);
  check(result.as_of === issued && result.verification);
  result.verification.summary = matchesSummary(mail.text, mail.html, result.balance);
  return result;
}

// Bounded reader for tagged IMAP replies. A literal is consumed by length, never
// scanned for command tags embedded inside a message or its attachments.
class Imap {
  private tag = 0;
  private buf = new Uint8Array(16384);
  private start = 0;
  private end = 0;
  private total = 0;
  constructor(private conn: Deno.TlsConn) {}

  private async fill() {
    if (this.start < this.end) return;
    const count = await this.conn.read(this.buf);
    check(count && (this.total += count) <= 12 * 1024 * 1024);
    this.start = 0;
    this.end = count;
  }

  async line() {
    const data = new Uint8Array(16384);
    let i = 0;
    while (i < data.length) {
      await this.fill();
      const byte = this.buf[this.start++];
      if (byte === 10) {
        check(i && data[i-1] === 13);
        return decoder.decode(data.subarray(0, i-1));
      }
      data[i++] = byte;
    }
    throw new Error("invalid_reply");
  }

  private async literal(size: number) {
    const data = new Uint8Array(size);
    for (let i = 0; i < size;) {
      await this.fill();
      const n = Math.min(size-i, this.end-this.start);
      data.set(this.buf.subarray(this.start, this.start + n), i);
      this.start += n;
      i += n;
    }
    return data;
  }

  async command(cmd: string, limit = 0) {
    const tag = "PF" + ++this.tag;
    const bytes = encoder.encode(tag + " " + cmd + "\r\n");
    for (let i = 0; i < bytes.length;) {
      const n = await this.conn.write(bytes.subarray(i));
      check(n > 0);
      i += n;
    }
    const lines: string[] = [];
    let data: Uint8Array | undefined;
    for (let i = 0; i < 100; i++) {
      let line = await this.line();
      if (line.startsWith(tag + " ")) {
        check(/^OK\b/i.test(line.slice(tag.length + 1)));
        return { lines, data };
      }
      check(line.startsWith("* ") && !/^\* BYE\b/i.test(line));
      const marker = /\{(\d+)\}$/.exec(line);
      if (marker) {
        const n = Number(marker[1]);
        check(!data && n > 0 && n <= limit && /^\* \d+ FETCH \(/i.test(line));
        data = await this.literal(n);
        const tail = await this.line();
        check(tail.endsWith(")"));
        line += " " + tail;
      }
      lines.push(line);
    }
    throw new Error("invalid_reply");
  }

  async fetch(uid: string, size?: number) {
    const limit = size ?? 65536;
    const field = size ? "" : "HEADER.FIELDS (FROM SUBJECT AUTHENTICATION-RESULTS)";
    const reply = await this.command("UID FETCH " + uid + " (UID RFC822.SIZE BODY.PEEK[" + field + "]<0." + limit + ">)", limit);
    const rows = reply.lines.filter(line => /^\* \d+ FETCH \(/i.test(line));
    check(reply.data && rows.length === 1);
    const ids = [...rows[0].matchAll(/\bUID (\d+)\b/gi)];
    const sizes = [...rows[0].matchAll(/\bRFC822\.SIZE (\d+)\b/gi)];
    check(ids.length === 1 && ids[0][1] === uid && sizes.length === 1);
    const length = Number(sizes[0][1]);
    check(length > 0 && length <= MAX_EML);
    check(size ? size === length && reply.data.length === length : reply.data.length < limit);
    return { length, data: reply.data };
  }
}

async function read(conn: Deno.TlsConn, user: string, password: string) {
  const client = new Imap(conn);
  check(/^\* OK\b/i.test(await client.line()));
  await client.command('LOGIN "' + user + '" "' + password + '"');
  await client.command("EXAMINE INBOX");
  const cutoff = new Date(Date.now() - 45 * DAY);
  const month = "Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec".split(" ")[cutoff.getUTCMonth()];
  const stamp = [cutoff.getUTCDate(), month, cutoff.getUTCFullYear()].join("-");
  const search = await client.command('UID SEARCH SINCE ' + stamp + ' FROM "' + SENDER + '" SUBJECT "EVENTIM Mastercard Gold - Rechnung"');
  const lines = search.lines.filter(line => /^\* SEARCH\b/i.test(line));
  check(lines.length === 1 && /^\* SEARCH(?: [1-9]\d{0,9}){0,5} *$/i.test(lines[0]));
  const ids = lines[0].trim().split(/\s+/).slice(2);
  check(new Set(ids).size === ids.length && ids.every(id => Number(id) <= 4294967295));
  const output: Statement[] = [];
  let bytes = 0;
  for (const uid of ids) {
    const header = await client.fetch(uid);
    check((bytes += header.length) <= 10 * 1024 * 1024);
    const date = await message(header.data, true);
    const body = await client.fetch(uid, header.length);
    const item = await message(body.data, false);
    check(typeof item !== "string" && item.as_of === date);
    if (!output.some(row => row.key === item.key)) output.push(item);
  }
  return output.sort((a,b) => a.as_of.localeCompare(b.as_of));
}

async function withICloud<T>(work: (conn: Deno.TlsConn) => Promise<T>, timeout: number): Promise<T> {
  let connection: Deno.TlsConn | undefined;
  let expired = false;
  let timer: ReturnType<typeof setTimeout> | undefined;
  try {
    const deadline = new Promise<never>((_, reject) => {
      timer = setTimeout(() => { expired = true; reject(new Error("timeout")); }, timeout);
    });
    const task = Deno.connectTls({ hostname: "imap.mail.me.com", port: 993 }).then(conn => {
      if (expired) { conn.close(); throw new Error("timeout"); }
      connection = conn;
      return work(conn);
    });
    return await Promise.race([task, deadline]);
  } catch {
    throw new Error(expired ? "icloud_statement_check_timeout" : "icloud_statement_check_failed");
  } finally {
    clearTimeout(timer);
    try { connection?.close(); } catch { /* Socket may already be closed. */ }
  }
}

// Optional deployment diagnostic. A successful greeting confirms TLS egress
// only. No credentials, no commands and no returned server text.
export async function probeICloud(): Promise<boolean> {
  try {
    return await withICloud(async conn => /^\* OK\b/i.test(await new Imap(conn).line()), 6000);
  } catch {
    return false;
  }
}

export async function collect(user: string, password: string): Promise<Statement[]> {
  check(/^[a-zA-Z0-9][a-zA-Z0-9._+-]{0,63}(?:@(?:icloud|me|mac)\.com)?$/i.test(user));
  check(/^[A-Za-z]{4}(?:-[A-Za-z]{4}){3}$/.test(password));
  return await withICloud(conn => read(conn, user, password), 35000);
}
