// Stateless MCP over Streamable HTTP. The injected reader owns authentication,
// grant checks, scope, quotas and auditing. Nothing is cached across requests.
import { toolNames } from "./agent_spec.mjs";

type Dict = Record<string, unknown>;
type Read = (token: string, name: string, args: Dict) => Promise<unknown>;
const object = (v: unknown): v is Dict =>
  v !== null && typeof v === "object" && Object.getPrototypeOf(v) === Object.prototype;
const only = (obj: Dict, ...keys: string[]) => Object.keys(obj).every(k => keys.includes(k));
const modern = "2026-07-28";
const legacy = ["2025-11-25", "2025-06-18", "2025-03-26"];
const versions = [modern, ...legacy];
const serverInfo = { name: "Kontur", version: "1.0.0" };
const capabilities = { tools: {} };
const metadata = "io.modelcontextprotocol/";
const limit = 16384;
const utf8 = new TextEncoder();
const bearer = /^Bearer (ktr1_[a-f0-9]{32}_[a-f0-9]{64})$/;
const embedded = /ktr1_[a-f0-9]{32}_[a-f0-9]{64}/;
const invalid = "Invalid request";

function respond(status: number, body?: unknown) {
  const headers = new Headers({
    "Cache-Control": "private, no-store",
    "Referrer-Policy": "no-referrer",
    "X-Content-Type-Options": "nosniff",
    "Vary": "Authorization, Origin",
  });
  if (status === 405) headers.set("Allow", "POST");
  if (status === 401) headers.set("WWW-Authenticate", 'Bearer realm="Kontur"');
  if (body === undefined) return new Response(null, { status, headers });
  return Response.json(body, { status, headers });
}

// A streaming client need not send Content-Length. Never read more than the
// bounded envelope into memory, even with an incorrect or missing declaration.
async function parse(req: Request): Promise<unknown> {
  const length = req.headers.get("content-length");
  if (length !== null && !/^\d+$/.test(length)) throw Error(invalid);
  if (Number(length) > limit) throw Error("size");
  if (!req.body) throw Error(invalid);
  const stream = req.body.getReader();
  const bytes = new Uint8Array(limit);
  let offset = 0;
  try {
    for (;;) {
      const { value, done } = await stream.read();
      if (done) break;
      if (value.byteLength > limit - offset) {
        void stream.cancel().catch(() => {});
        throw Error("size");
      }
      bytes.set(value, offset);
      offset += value.byteLength;
    }
  } finally {
    stream.releaseLock();
  }
  if (length !== null && Number(length) !== offset) throw Error(invalid);
  const decoded = new TextDecoder("utf-8", { fatal: true }).decode(bytes.subarray(0, offset));
  if (embedded.test(decoded)) throw Error(invalid);
  return JSON.parse(decoded, (_key, value) => {
    if (embedded.test(_key) || (typeof value === "string" && embedded.test(value))) throw Error(invalid);
    return value;
  });
}

function matchesName(header: string, name: unknown) {
  if (typeof name !== "string") return false;
  const encoded = /^=\?base64\?([a-zA-Z0-9+/]+={0,2})\?=$/.exec(header);
  // All names in the allowlist are plain ASCII.
  try {
    return encoded ? atob(encoded[1]) === name : header === name;
  } catch {
    return false;
  }
}

export async function remoteMcp(req: Request, invoke: Read): Promise<Response> {
  const h = req.headers;
  if (h.has("origin") || h.has("cookie")) return respond(403);
  const url = new URL(req.url);
  if (url.search && url.search !== "?forceFunctionRegion=eu-central-1") return respond(400);
  if (req.method !== "POST") return respond(405);
  const token = bearer.exec(h.get("authorization") ?? "")?.[1];
  if (!token) return respond(401);
  if (h.get("content-type")?.split(";")[0].trim().toLowerCase() !== "application/json" ||
      (h.has("content-encoding") && h.get("content-encoding") !== "identity")) return respond(415);
  const accept = h.get("accept");
  if (accept && !accept.split(",").some(t =>
    ["application/json", "*/*", "application/*"].includes(t.split(";")[0].trim().toLowerCase()))) return respond(406);

  let message: unknown;
  let id: string | number | undefined;
  const error = (code: number, message: string, status = 400, data?: Dict) =>
    respond(status, { jsonrpc: "2.0", id, error: { code, message, data } });
  const paramsError = () => error(-32602, "Invalid params");
  try {
    message = await parse(req);
  } catch (e) {
    return e instanceof Error && e.message === "size" ? respond(413) : error(-32700, "Parse error");
  }
  if (!object(message) || !only(message, "jsonrpc", "id", "method", "params") ||
      message.jsonrpc !== "2.0" || typeof message.method !== "string") return error(-32600, invalid);
  if (typeof message.id === "string" && message.id.length <= 128) id = message.id;
  else if (typeof message.id === "number" && Number.isSafeInteger(message.id)) id = message.id;
  else if (message.id !== undefined) return error(-32600, invalid);
  const method = message.method;
  const p = message.params === undefined ? {} : message.params;
  if (!object(p) || (p._meta !== undefined && !object(p._meta))) return paramsError();

  // The current binding carries version and capabilities in every request.
  // Prior HTTP revisions use initialize + a version header on subsequent calls.
  const meta = object(p._meta) ? p._meta : {};
  const version = h.get("mcp-protocol-version");
  const declared = meta[metadata + "protocolVersion"];
  const current = declared !== undefined || version === modern;
  const mismatch = () => error(-32020, "Header mismatch");
  if (current && (typeof declared !== "string" || !object(meta[metadata + "clientCapabilities"]))) return paramsError();
  if (current && (declared !== version || !h.has("mcp-method") ||
      (method === "tools/call" && !h.has("mcp-name")))) return mismatch();
  if ((h.has("mcp-method") && h.get("mcp-method") !== method) ||
      (h.has("mcp-name") && !matchesName(h.get("mcp-name")!, p.name ?? p.uri))) return mismatch();
  if (version !== null && !versions.includes(version)) {
    return error(-32022, "Unsupported protocol version", 400, {
      supported: versions,
      ...(/^\d{4}-\d\d-\d\d$/.test(version) ? { requested: version } : {}),
    });
  }
  const reply = (result: Dict) => respond(200, {
    jsonrpc: "2.0", id,
    result: current ? {
      ...result, resultType: "complete", _meta: { [metadata + "serverInfo"]: serverInfo },
      ...(method === "server/discover" || method === "tools/list" ? { ttlMs: 0, cacheScope: "private" } : {}),
    } : result,
  });
  const unknownMethod = () => error(-32601, "Method not found", current ? 404 : 200);
  const listed = async () => {
    const result = await invoke(token, "tools/list", {});
    if (!object(result) || !Array.isArray(result.tools) || result.tools.some(t =>
      !object(t) || typeof t.name !== "string" || !toolNames.includes(t.name))) throw Error("unavailable");
    return { tools: result.tools };
  };
  try {
    if (id === undefined) {
      if (!["notifications/initialized", "notifications/cancelled"].includes(method)) return error(-32600, invalid);
      await listed();
      return respond(202);
    }
    switch (method) {
      case "initialize":
        if (current) return unknownMethod();
        if (!only(p, "protocolVersion", "clientInfo", "capabilities", "_meta") ||
            typeof p.protocolVersion !== "string") return paramsError();
        await listed();
        return reply({ protocolVersion: legacy.includes(p.protocolVersion) ? p.protocolVersion : legacy[0],
          capabilities, serverInfo });
      case "server/discover":
        if (!only(p, "_meta")) return paramsError();
        await listed();
        return reply({ supportedVersions: versions, capabilities, _meta: { [metadata + "serverInfo"]: serverInfo } });
      case "ping":
        if (!only(p, "_meta")) return paramsError();
        await listed();
        return reply({});
      case "tools/list":
        if (!only(p, "_meta", "cursor") || (p.cursor !== undefined && p.cursor !== "")) return paramsError();
        return reply(await listed());
      case "tools/call": {
        if (!only(p, "_meta", "name", "arguments") || typeof p.name !== "string" ||
            !toolNames.includes(p.name)) return paramsError();
        const args = p.arguments === undefined ? {} : p.arguments;
        if (!object(args) || Object.keys(args).some(k => ["__proto__", "constructor", "prototype"].includes(k)) ||
            utf8.encode(JSON.stringify({ name: p.name, args })).byteLength > 4096) return paramsError();
        const result = await invoke(token, p.name, args);
        if (!object(result)) return respond(503);
        const text = JSON.stringify(result);
        if (embedded.test(text)) return respond(503);
        return reply({ structuredContent: result, content: [{ type: "text", text }], isError: false });
      }
      default:
        return unknownMethod();
    }
  } catch (e) {
    const reason = e instanceof Error ? e.message : "";
    if (reason === "access") return respond(401);
    if (reason === "quota") return respond(429);
    if (reason === "unavailable" || method !== "tools/call") return respond(503);
    const text = reason === "snapshot_changed"
      ? "Data changed. Start again from the first page."
      : "Read failed. Check permissions and arguments.";
    return reply({ isError: true, content: [{ type: "text", text }] });
  }
}
