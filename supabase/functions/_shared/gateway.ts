// Optional managed-host ingress. Never relay caller-controlled destinations,
// schema selectors, owner tokens, cookies, forwarded headers or redirects.
// Supabase Auth and RLS remain responsible for identity and authorization.
import { answer } from "./billing.ts";
import { endpoint } from "./service.ts";
type Settings = (name: string) => string | undefined;
type Route =
  | "status"
  | "enroll"
  | "close"
  | "otp"
  | "verify"
  | "refresh"
  | "user"
  | "logout"
  | "read"
  | "metadata"
  | "insert"
  | "update"
  | "delete";
const identifier = "[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}";
const uuid = new RegExp("^" + identifier + "$", "i");
const owner = "\\?owner_id=eq\\." + identifier;
const edit = owner + "&workspace_id=eq\\." + identifier +
  "&revision=eq\\.[1-9][0-9]{0,15}&edit_id=eq\\." + identifier;
const lookup = new RegExp("^" + owner + "$", "i");
const projection = new RegExp(
  "^" + owner + "&select=owner_id,workspace_id,revision,edit_id$",
  "i",
);
const update = new RegExp("^" + edit + "$", "i");
const remove = new RegExp("^" + edit + "&select=owner_id,edit_id$", "i");
const jwt = /^Bearer [a-zA-Z0-9_-]+\.[a-zA-Z0-9_-]+\.[a-zA-Z0-9_-]+$/;
const publishable = /^sb_publishable_[a-zA-Z0-9_-]{10,160}$/;
const routes = new Map<string, Route>([
  ["POST /rest/v1/rpc/cumulus_status", "status"],
  ["POST /rest/v1/rpc/cumulus_enroll", "enroll"],
  ["POST /rest/v1/rpc/cumulus_close_account", "close"],
  ["POST /auth/v1/otp", "otp"],
  ["POST /auth/v1/verify", "verify"],
  ["POST /auth/v1/token?grant_type=refresh_token", "refresh"],
  ["POST /auth/v1/logout?scope=local", "logout"],
  ["GET /auth/v1/user", "user"],
  ["POST /rest/v1/cumulus_workspaces", "insert"],
]);
const common = {
  "Cache-Control": "private, no-store",
  "X-Content-Type-Options": "nosniff",
  "Referrer-Policy": "no-referrer",
};
function route(req: Request, path: string, query: string): Route | undefined {
  const action = routes.get(req.method + " " + path + query);
  if (action) return action;
  if (path !== "/rest/v1/cumulus_workspaces") return;
  if (req.method === "GET" && lookup.test(query)) return "read";
  if (req.method === "GET" && projection.test(query)) return "metadata";
  if (req.method === "PATCH" && update.test(query)) return "update";
  if (req.method === "DELETE" && remove.test(query)) return "delete";
}
class BadInput extends Error {}
function guard(value: unknown): asserts value {
  if (!value) throw new BadInput();
}
async function limited(obj: Request | Response, max: number) {
  const length = obj.headers.get("content-length");
  guard(!length || (/^[0-9]+$/.test(length) && Number(length) <= max));
  const stream = obj.body?.getReader();
  guard(stream);
  const parts: Uint8Array[] = [];
  let count = 0;
  try {
    for (;;) {
      const { value, done } = await stream.read();
      if (done) break;
      count += value.byteLength;
      guard(count <= max);
      parts.push(value);
    }
  } finally {
    await stream.cancel().catch(() => {});
  }
  const data = new Uint8Array(count);
  let at = 0;
  for (const p of parts) {
    data.set(p, at);
    at += p.byteLength;
  }
  return data;
}
async function payload(req: Request, action: Route, open: boolean) {
  if (["read", "metadata", "delete", "logout", "user"].includes(action)) {
    guard(!req.body || (await limited(req, 0)).length === 0);
    return undefined;
  }
  guard(
    req.headers.get("content-type")?.split(";")[0].trim().toLowerCase() ===
        "application/json" &&
      !req.headers.has("content-encoding"),
  );
  const bytes = await limited(
    req,
    ["insert", "update"].includes(action) ? 8390000 : 16384,
  );
  let v;
  try {
    v = JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(bytes));
  } catch {
    throw new BadInput();
  }
  guard(v && typeof v === "object" && !Array.isArray(v));
  const only = (...names: string[]) =>
    Object.keys(v).sort().join("\n") === names.sort().join("\n") &&
    names.every((n) => Object.hasOwn(v, n));
  const mail = () =>
    typeof v.email === "string" && v.email.length <= 254 &&
    /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(v.email);
  switch (action) {
    case "status":
    case "enroll":
      guard(only());
      break;
    case "close":
      guard(only("confirmation") && uuid.test(v.confirmation));
      break;
    case "otp":
      guard(
        only("email", "create_user") && mail() &&
          typeof v.create_user === "boolean",
      );
      if (!open) v.create_user = false;
      break;
    case "verify":
      guard(
        only("email", "token", "type") && mail() && v.type === "email" &&
          typeof v.token === "string" && /^\d{6,10}$/.test(v.token),
      );
      break;
    case "refresh":
      guard(
        only("refresh_token") && typeof v.refresh_token === "string" &&
          /^[\x21-\x7e]{8,4096}$/.test(v.refresh_token),
      );
      break;
    case "insert":
    case "update":
      guard(
        action === "insert"
          ? (only("edit_id", "workspace_id", "sealed") &&
            uuid.test(v.workspace_id))
          : (only("edit_id", "revision", "sealed") &&
            Number.isSafeInteger(v.revision) && v.revision >= 2),
      );
      guard(
        uuid.test(v.edit_id) && typeof v.sealed === "string" &&
          v.sealed.startsWith("CM1.") &&
          v.sealed.length >= 48 && v.sealed.length <= 8388608 &&
          !/[^a-zA-Z0-9+/=]/.test(v.sealed.slice(4)),
      );
      break;
    default:
      throw new BadInput();
  }
  return JSON.stringify(v);
}

// The conditional read has no caller-supplied field list. Never return the
// encrypted body or future additional columns through this metadata route.
function metadata(bytes: Uint8Array, query: string): Response {
  const values = JSON.parse(
    new TextDecoder("utf-8", { fatal: true }).decode(bytes),
  );
  if (!Array.isArray(values) || values.length > 1) return answer(503);
  if (!values.length) return Response.json([], { headers: common });
  const item = values[0];
  const target = new URLSearchParams(query).get("owner_id");
  if (
    !item || typeof item.owner_id !== "string" || !uuid.test(item.owner_id) ||
    target?.toLowerCase() !== "eq." + item.owner_id.toLowerCase() ||
    typeof item.workspace_id !== "string" || !uuid.test(item.workspace_id) ||
    !Number.isSafeInteger(item.revision) || item.revision < 1 ||
    typeof item.edit_id !== "string" || !uuid.test(item.edit_id)
  ) return answer(503);
  const { owner_id, workspace_id, revision, edit_id } = item;
  return Response.json([{ owner_id, workspace_id, revision, edit_id }], {
    headers: common,
  });
}

// Both RPCs return the same v1 contract. Only relay the fields used by the
// native apps. The anonymous status must never carry an owner's entitlement.
function membership(
  bytes: Uint8Array,
  action: "enroll" | "status",
  active: boolean,
  signedIn: boolean,
): Response {
  const data = JSON.parse(
    new TextDecoder("utf-8", { fatal: true }).decode(bytes),
  );
  if (
    data?.version !== 1 || data.mode !== "managed" ||
    typeof data.registered !== "boolean" ||
    typeof data.write !== "boolean" ||
    typeof data.account_deletion !== "boolean" ||
    typeof data.new_accounts !== "boolean"
  ) return answer(503);
  if (data.registered) {
    if (
      !signedIn || typeof data.store_token !== "string" ||
      !uuid.test(data.store_token) ||
      !(data.paid_until === null ||
        (typeof data.paid_until === "string" && data.paid_until.length <= 64 &&
          Number.isFinite(Date.parse(data.paid_until))))
    ) return answer(503);
  } else {
    if (
      data.write || data.account_deletion || data.store_token !== null ||
      data.paid_until !== null
    ) return answer(503);
    if (action === "enroll") return answer(403);
  }
  return Response.json({
    version: 1,
    mode: "managed",
    registered: data.registered,
    write: data.write,
    new_accounts: active && data.new_accounts,
    account_deletion: data.account_deletion,
    store_token: data.store_token,
    paid_until: data.paid_until,
  }, { headers: common });
}

export function gateway(read: Settings, transport: typeof fetch = fetch) {
  const upstream = read("SUPABASE_URL");
  const token = read("CUMULUS_PUBLIC_KEY");
  const active = read("CUMULUS_SIGNUP") === "enabled";
  const key = JSON.parse(read("SUPABASE_PUBLISHABLE_KEYS") || "{}")?.default;
  if (
    !upstream ||
    !/^https:\/\/[a-z0-9][a-z0-9.-]+(?::[0-9]+)?$/.test(upstream) ||
    !token || !publishable.test(token) || typeof key !== "string" ||
    !publishable.test(key) ||
    token === key
  ) {
    throw Error(
      "Configure a public gateway key and a separate upstream publishable key",
    );
  }
  const purchase = endpoint("purchase", read),
    notify = endpoint("notification", read);
  return async (req: Request): Promise<Response> => {
    try {
      const u = new URL(req.url);
      if (u.search.length > 320 || u.pathname.length > 80 || u.hash) {
        return answer(404);
      }
      if (u.pathname === "/functions/v1/cumulus-notifications" && !u.search) {
        return await notify(req);
      }
      if (req.headers.get("apikey") !== token) return answer(401);
      if (u.pathname === "/functions/v1/cumulus-billing" && !u.search) {
        return await purchase(req);
      }
      const action = route(req, u.pathname, u.search);
      if (!action) return answer(404);
      const auth = req.headers.get("authorization");
      if (auth !== null && (auth.length > 16384 || !jwt.test(auth))) {
        return answer(401);
      }
      if (!auth && !["otp", "verify", "refresh", "status"].includes(action)) {
        return answer(401);
      }
      if (auth && ["otp", "verify", "refresh"].includes(action)) {
        return answer(400);
      }
      const headers = new Headers({
        "apikey": key,
        "Accept": "application/json",
        "Content-Type": "application/json",
        "Cache-Control": "no-store",
      });
      if (auth) headers.set("Authorization", auth);
      if (["insert", "update", "delete"].includes(action)) {
        headers.set("Prefer", "return=representation");
      }
      const body = await payload(req, action, active);
      // Native clients call enroll on every sign-in. During a pause look
      // up current membership only. Never forward a registration write.
      const resource = action === "enroll" && !active
        ? "/rest/v1/rpc/cumulus_status"
        : u.pathname + u.search;
      const response = await transport(upstream + resource, {
        method: req.method,
        headers,
        body,
        redirect: "error",
        signal: AbortSignal.any([req.signal, AbortSignal.timeout(18000)]),
      });
      if (!response.ok) {
        await response.body?.cancel();
        return answer(
          [400, 401, 403, 404, 409, 413, 422, 429].includes(response.status)
            ? response.status
            : 503,
        );
      }
      if (action === "logout" || action === "otp") {
        await response.body?.cancel();
        return action === "otp"
          ? answer(200)
          : new Response(null, { headers: common, status: 204 });
      }
      const data = await limited(
        response,
        ["read", "insert", "update"].includes(action)
          ? 8400000
          : action === "metadata"
          ? 2048
          : 65536,
      );
      if (action === "metadata") return metadata(data, u.search);
      if (action === "status" || action === "enroll") {
        return membership(data, action, active, auth !== null);
      }
      return new Response(data, {
        status: response.status,
        headers: { ...common, "Content-Type": "application/json" },
      });
    } catch (e) {
      return answer(e instanceof BadInput ? 400 : 503);
    }
  };
}
