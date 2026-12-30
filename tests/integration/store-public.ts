// The only non-Apple test issuer is scoped to an isolated com.example
// verifier with official, unmodified fixtures from Apple's repository.
// The application verifier below always uses the pinned official roots.
import { strict as assert } from "node:assert";
import { Buffer } from "node:buffer";
import {
  Environment,
  SignedDataVerifier,
  VerificationException,
} from "@apple/app-store-server-library";
import { apple, appleRoot } from "../../supabase/functions/_shared/apple.ts";
import {
  bundle,
  InvalidProof,
} from "../../supabase/functions/_shared/billing.ts";

assert.equal(Deno.args.length, 1);
const [dir] = Deno.args;
const fixture = (name: string) =>
  Buffer.from(Deno.readFileSync(dir + "/" + name));
const resources = {
  "testCA.der":
    "48aa70550eab2cd71d51dced44e88f9143b6bc0e1a6f430c19ba9a7cf36654e6",
  testNotification:
    "e1fc5e5795383a5d672a3f355b86407c95a0eb01eb35397dee7e6d76270ef579",
  transactionInfo:
    "6f3027507d63abc7736c14642c7aa2ccc978510cba6f0d09244e657293ea7ce6",
  renewalInfo:
    "d9b9f1e70277de27e73b1d0dd42558b62e29631c0dc094ebb65067991e66c71d",
};
for (const [f, digest] of Object.entries(resources)) {
  assert.equal(
    Buffer.from(await crypto.subtle.digest("SHA-256", fixture(f))).toString(
      "hex",
    ),
    digest,
  );
}
const signed = (name: string) => fixture(name).toString("utf8").trim();
const txn = signed("transactionInfo"),
  notice = signed("testNotification"),
  renewal = signed("renewalInfo");
const sandbox = Environment.SANDBOX;
const checker = new SignedDataVerifier(
  [fixture("testCA.der")],
  false,
  sandbox,
  "com.example",
  1234,
);
const transaction = await checker.verifyAndDecodeTransaction(txn);
assert.equal(transaction.bundleId, "com.example");
assert.equal(transaction.environment, sandbox);
assert.equal(
  (await checker.verifyAndDecodeNotification(notice)).notificationType,
  "TEST",
);
assert.equal(
  (await checker.verifyAndDecodeRenewalInfo(renewal)).environment,
  sandbox,
);
console.log(
  "PASS Apple v4.0.0 signed samples: transaction, notification, renewal",
);

const otherApp = new SignedDataVerifier(
  [fixture("testCA.der")],
  false,
  sandbox,
  bundle,
  1234,
);
await assert.rejects(
  () => otherApp.verifyAndDecodeTransaction(txn),
  VerificationException,
);
const previous = globalThis.fetch;
const loads = new Map<string, number>();
try {
  // Serve the downloaded Apple public certificates as-is. The production
  // loader rechecks the digest for each one. Network access stays disabled.
  globalThis.fetch = (input, opts) => {
    assert.equal(opts?.redirect, "error");
    const path =
      /^https:\/\/www\.apple\.com\/certificateauthority\/AppleRootCA-(G[23])\.cer$/
        .exec(String(input));
    assert(path);
    const label = path[1];
    loads.set(label, (loads.get(label) ?? 0) + 1);
    return Promise.resolve(new Response(fixture(label + ".cer")));
  };
  for (const label of ["G2", "G3"]) await appleRoot(label);
  const target = apple("Sandbox", undefined);
  await assert.rejects(() => target.decodeNotification(notice), InvalidProof);
  await assert.rejects(() => target.decodeTransaction(txn), InvalidProof);
  assert.deepEqual([...loads.entries()].sort(), [["G2", 2], ["G3", 2]]);
} finally {
  globalThis.fetch = previous;
}
console.log(
  "PASS official root pins and separate test trust. No example accepted for Cumulus.",
);
