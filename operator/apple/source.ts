// Narrow the official Apple client to two Sandbox reads. There is no API
// request here that creates, changes or cancels an Apple transaction.
import {
  AppStoreServerAPIClient,
  Environment,
} from "@apple/app-store-server-library";
import type { Buffer } from "node:buffer";
import { apple } from "../../supabase/functions/_shared/apple.ts";
import { bundle } from "../../supabase/functions/_shared/billing.ts";
import { check, type Source } from "./plan.ts";
type Read = (name: string) => string | undefined;
const base = "https://api.storekit-sandbox.apple.com";
const history = "/inApps/v1/notifications/history";

class Reader extends AppStoreServerAPIClient {
  constructor(
    signingKey: string,
    keyId: string,
    issuer: string,
    private readonly send: typeof fetch,
  ) {
    super(signingKey, keyId, issuer, bundle, Environment.SANDBOX);
  }
  protected override async makeFetchRequest(
    path: string,
    query: URLSearchParams,
    method: string,
    body: string | Buffer | undefined,
    headers: Record<string, string>,
  ) {
    check(
      this.urlBase === base && (
        (method === "GET" &&
          /^\/inApps\/v1\/subscriptions\/[1-9][0-9]{0,30}$/.test(path) &&
          body === undefined && !query.toString()) ||
        (method === "POST" && path === history && typeof body === "string" &&
          body.length < 200 &&
          [...query.keys()].every((k) => k === "paginationToken"))
      ),
      "CONFIG",
    );
    const url = new URL(base + path);
    url.search = query.toString();
    const response = await this.send(url, {
      method,
      headers,
      body: typeof body === "string" ? body : undefined,
      signal: AbortSignal.timeout(12500),
      redirect: "error",
      cache: "no-store",
    });
    // Keep the response bounded. A history page contains at most 20 signed notices.
    const reader = response.body?.getReader();
    check(reader, "PAGE");
    try {
      check(
        response.status === 200 &&
          response.headers.get("content-type")?.split(";")[0].trim()
              .toLowerCase() === "application/json",
        "PAGE",
      );
      const data = new Uint8Array(3000000);
      let length = 0;
      while (true) {
        const part = await reader.read();
        if (part.done) break;
        check(length + part.value.byteLength <= data.length, "LIMIT");
        data.set(part.value, length);
        length += part.value.byteLength;
      }
      return new Response(data.subarray(0, length), {
        headers: { "Content-Type": "application/json" },
      });
    } finally {
      await reader.cancel().catch(() => {});
    }
  }
}

export function source(read: Read, transport: typeof fetch = fetch): Source {
  check(read("CUMULUS_STORE_ENVIRONMENT") === "Sandbox", "ENVIRONMENT");
  const issuer = read("CUMULUS_IAP_ISSUER"),
    keyId = read("CUMULUS_IAP_KEY_ID"),
    key = read("CUMULUS_IAP_PRIVATE_KEY");
  check(
    issuer && /^[\da-f]{8}-(?:[\da-f]{4}-){3}[\da-f]{12}$/i.test(issuer) &&
      keyId && /^[A-Z0-9]{10}$/.test(keyId) && key && key.length < 8192 &&
      key.startsWith("-----BEGIN " + "PRIVATE KEY-----"),
    "CONFIG",
  );
  const client = new Reader(key, keyId, issuer, transport);
  return {
    getNotificationHistory: (token, range) =>
      client.getNotificationHistory(token, range),
    getAllSubscriptionStatuses: (id) => client.getAllSubscriptionStatuses(id),
    ...apple("Sandbox", undefined),
  };
}
