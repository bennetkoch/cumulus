// Narrow the official Apple client to two Sandbox reads. There is no API
// request here that creates, changes or cancels an Apple transaction.
import { apple } from "../../supabase/functions/_shared/apple.ts";
import { type Read, SandboxClient } from "./client.ts";
import type { Source } from "./plan.ts";

export function source(read: Read, transport: typeof fetch = fetch): Source {
  const client = new SandboxClient(read, "history", transport);
  return {
    getNotificationHistory: (token, range) =>
      client.getNotificationHistory(token, range),
    getAllSubscriptionStatuses: (id) => client.getAllSubscriptionStatuses(id),
    ...apple("Sandbox", undefined),
  };
}
