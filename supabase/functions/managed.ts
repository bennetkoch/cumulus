// Standalone alternative for hosts that must not inherit service-role secrets.
// Run behind an HTTPS proxy with body, connection, timeout and rate limits.
import { gateway } from "./_shared/gateway.ts";
const serve = gateway((name) => Deno.env.get(name));
Deno.serve({
  hostname: "127.0.0.1",
  port: 8743,
  onError: () => new Response(null, { status: 503 }),
}, serve);
