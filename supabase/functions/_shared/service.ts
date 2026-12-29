import { receiptWriter } from "./writer.ts";
import { apple } from "./apple.ts";
import { answer, handle, type Services, Unavailable } from "./billing.ts";

type Settings = (name: string) => string | undefined;
function readKey(
  read: Settings,
  plural: string,
  legacy: string,
  modern: string,
) {
  const values = read(plural);
  if (values) {
    const key = JSON.parse(values)?.default;
    if (typeof key === "string" && key.startsWith(modern)) return key;
  }
  const compact = read(legacy);
  if (
    !compact ||
    !/^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(compact)
  ) throw new Unavailable();
  return compact;
}
export function backend(
  read: Settings,
  transport: typeof fetch = fetch,
  record: Services["record"] = receiptWriter(read),
): Pick<Services, "member" | "record"> {
  const base = read("SUPABASE_URL");
  if (!base || !/^https:\/\/[a-z0-9][a-z0-9.-]+(?::[0-9]+)?$/i.test(base)) {
    throw new Unavailable();
  }
  const client = readKey(
    read,
    "SUPABASE_PUBLISHABLE_KEYS",
    "SUPABASE_ANON_KEY",
    "sb_publishable_",
  );
  async function post(
    route: string,
    credentials: Record<string, string>,
    body: unknown,
  ) {
    const response = await transport(base + "/rest/v1/rpc/" + route, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "Accept": "application/json",
        ...credentials,
      },
      body: JSON.stringify(body),
      redirect: "error",
      signal: AbortSignal.timeout(6000),
    });
    if (response.ok) return await response.json();
    await response.body?.cancel();
    if (route === "cumulus_status" && [401, 403].includes(response.status)) {
      return null;
    }
    throw new Unavailable();
  }
  return {
    async member(authorization: string) {
      // PostgREST verifies the session JWT. The RPC checks a live Supabase
      // session and enrollment before revealing the caller's purchase token.
      const profile = await post("cumulus_status", {
        apikey: client,
        Authorization: authorization,
      }, {});
      if (
        profile?.mode !== "managed" || profile.registered !== true ||
        typeof profile.store_token !== "string"
      ) return null;
      return profile.store_token as string;
    },
    record,
  };
}
export function endpoint(kind: "purchase" | "notification", read: Settings) {
  let services: Services | undefined;
  return async (req: Request) => {
    try {
      if (!services) {
        const environment = read("CUMULUS_STORE_ENVIRONMENT");
        if (environment !== "Production" && environment !== "Sandbox") {
          return answer(503);
        }
        const id = read("CUMULUS_APPLE_ID");
        services = {
          environment,
          ...backend(read),
          ...apple(environment, id ? Number(id) : undefined),
        };
      }
      return await handle(req, services, kind);
    } catch {
      return answer(503);
    }
  };
}
