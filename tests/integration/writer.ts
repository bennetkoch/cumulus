// Only speaks to the disposable server on loopback. No credentials from
// outside the integration test are accepted. All input arrives over stdin.
import { receiptWriter } from "../../supabase/functions/_shared/writer.ts";
const { ca, secret, event } = await new Response(Deno.stdin.readable).json();
const config: Record<string, string> = {
  CUMULUS_WRITER_HOST: "localhost",
  CUMULUS_WRITER_PORT: "56287",
  CUMULUS_WRITER_USER: "cumulus_receipt_writer",
  CUMULUS_WRITER_PASSWORD: secret,
};
try {
  let rejected = false;
  try {
    await receiptWriter((name) => config[name])(event);
  } catch {
    rejected = true;
  }
  if (!rejected) throw Error("unexpected trust");
  config.CUMULUS_WRITER_CA = ca;
  const write = receiptWriter((name) => config[name]);
  if (!await write(event)) throw Error("event rejected");
  if (await write({ ...event, account_token: crypto.randomUUID() })) {
    throw Error("unknown account accepted");
  }
  if (await write({ ...event, store_environment: "Sandbox" })) {
    throw Error("wrong environment accepted");
  }
  console.log("Writer TLS and role verified");
  Deno.exit(0);
} catch (e) {
  const code = e instanceof Error && "code" in e ? e.code : "";
  console.error(
    e instanceof Error ? e.name : "Error",
    typeof code === "string" && /^[A-Z0-9_]{1,48}$/.test(code) ? code : "",
  );
  Deno.exit(1);
}
