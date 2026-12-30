// Synthetic only. Node's high-level cipher API writes the documented
// CUMULUS1 frame. Native CryptoKit coverage runs in the separate Mac probe.
import { createCipheriv, randomBytes, randomUUID } from "node:crypto";

export function workspace(count = 2, rows = 2) {
  return {
    format: 1,
    note: "Fictional note / Rücklage",
    updated: "2026-11-02T10:15:00Z",
    notebook: {
      currency: "EUR", goals: {}, commitments: [], scenarios: {},
      portfolio: {
        accounts: Array.from({ length: count }, (_, n) => ({
          id: randomUUID().toUpperCase(), label: "Fictional " + (n + 1),
          decisions: {}, groups: {}, rules: {},
          book: {
            currency: n === 0 ? "EUR" : "USD", origin: "workspace",
            duplicates: 0, lastMonth: "2026-10", accountCount: 1, missingAccountMonths: 0,
            rows: Array.from({ length: rows }, (_, i) => ({
              id: "local-" + (i + 1), merchant: "Example <tag> & café",
              category: "other", kind: i % 2 ? "income" : "purchase",
              amount: i % 2 ? 1100 : -399, date: "2026-10-14", resolvable: true,
            })),
          },
        })),
      },
    },
  };
}

export function synthetic(document = workspace()) {
  const key = randomBytes(32);
  try {
    const code = "CMK1-" + key.toString("base64url");
    const payload = Buffer.isBuffer(document)
      ? document : Buffer.from(JSON.stringify(document, null, 2) + "\n");
    const tag = Buffer.from("CUMULUS1");
    const nonce = randomBytes(12);
    const cipher = createCipheriv("aes-256-gcm", key, nonce, { authTagLength: 16 });
    cipher.setAAD(tag);
    const bytes = Buffer.concat([
      tag, nonce, cipher.update(payload), cipher.final(), cipher.getAuthTag(),
    ]);
    return { bytes, code, payload };
  } finally {
    key.fill(0);
  }
}
