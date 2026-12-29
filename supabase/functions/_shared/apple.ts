import { Buffer } from "node:buffer";
import {
  Environment,
  SignedDataVerifier,
  VerificationException,
  VerificationStatus,
} from "npm:@apple/app-store-server-library@4.0.0";
import { bundle, InvalidProof, type Store, Unavailable } from "./billing.ts";

// Only official Apple PKI roots, checked against pinned certificate fingerprints.
// No certificate or private signing material from a contributor is committed.
const pins: Record<string, string> = {
  G2: "c2b9b042dd57830e7d117dac55ac8ae19407d38e41d88f3215bc3a890444a050",
  G3: "63343abfb89a6a03ebb57e9b3f5fa7be7c4f5c756f3017b3a8c488c3653e9179",
};
export async function appleRoot(label: string, request: typeof fetch = fetch) {
  if (!Object.hasOwn(pins, label)) throw new Unavailable();
  const response = await request(
    "https://www.apple.com/certificateauthority/AppleRootCA-" + label + ".cer",
    {
      redirect: "error",
      signal: AbortSignal.timeout(6500),
    },
  );
  if (!response.ok) throw new Unavailable();
  const data = await response.arrayBuffer();
  if (
    data.byteLength > 8192 ||
    Buffer.from(await crypto.subtle.digest("SHA-256", data)).toString("hex") !==
      pins[label]
  ) throw new Unavailable();
  return Buffer.from(data);
}
export function apple(environment: Store, id: number | undefined) {
  if (
    environment === "Production" && (!id || !Number.isSafeInteger(id) || id < 1)
  ) throw new Unavailable();
  let pending: Promise<SignedDataVerifier> | undefined;
  const verifier = () => {
    if (!pending) {
      pending = Promise.all(Object.keys(pins).map((x) => appleRoot(x))).then(
        (roots) =>
          new SignedDataVerifier(
            roots,
            true,
            environment === "Production"
              ? Environment.PRODUCTION
              : Environment.SANDBOX,
            bundle,
            id,
          ),
      ).catch(() => {
        pending = undefined;
        throw new Unavailable();
      });
    }
    return pending;
  };
  async function verify<T>(read: (v: SignedDataVerifier) => Promise<T>) {
    const v = await verifier();
    try {
      return await read(v);
    } catch (e) {
      if (
        e instanceof VerificationException &&
        e.status !== VerificationStatus.RETRYABLE_VERIFICATION_FAILURE
      ) throw new InvalidProof();
      throw new Unavailable();
    }
  }
  return {
    decodeTransaction: (proof: string) =>
      verify((v) => v.verifyAndDecodeTransaction(proof)),
    decodeNotification: (proof: string) =>
      verify((v) => v.verifyAndDecodeNotification(proof)),
  };
}
