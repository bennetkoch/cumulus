# Recover missed subscription events in a dedicated Sandbox

[Operator guide](../../docs/operations.md) · [Local tests](../../docs/testing.md) · [Apple history](https://developer.apple.com/documentation/appstoreserverapi/get-notification-history) · [Subscription status](https://developer.apple.com/documentation/AppStoreServerAPI/Get-All-Subscription-Statuses)

If a notification fails during an outage, replaying an old purchase can restore access that was refunded later. This operator command uses a short window of notification history to find affected subscriptions. It verifies the current signed transaction for each original subscription before proposing a change. It runs outside the client and the public gateway.

**Boundaries.** Sandbox only. The command cannot create an Apple purchase, cancel a subscription, issue a refund, enable signups, enroll an owner, change an account or update a production installation. Its optional database action only calls the existing receipt function. A successful response under the local test harness does not confirm Apple delivery, credentials or entitlement behavior on a real device.

## What the command checks

1. Read all pages for a completed UTC window of at most one hour, starting less than 30 days ago. Use the same dates for each page. Include successful deliveries too. A server may have acknowledged an event just before losing its state.
2. Use Apple's server library and Cumulus's [existing verifier](../../supabase/functions/_shared/apple.ts) to check each notification and nested transaction. Ignore signed TEST events and verified, unrelated products. Hold incomplete or ambiguous records. Require a consistent app, environment and account token.
3. Group by original transaction ID. For each chain use Get All Subscription Statuses. Require exactly one match, verify its signed transaction and match the original ID, the app account token, product and environment. A later signature on an earlier renewal period does not replace the newer period.
4. Derive dates and revocations from the signed transaction. Confirm that the reported status agrees. Auto-renewal being off does not end an active paid period early. An expired period or retry without grace cannot extend access. A revoked status needs a signed revocation. A grace period stops the batch for separate review.
5. The check command prints counts only. The apply command repeats the checks and starts a short TLS transaction under the restricted receipt role. A missing member, different store environment, newer recorded state or rejected row rolls back the batch. The database checks account binding and renewal ordering again. Repeating an identical event updates the same record. A count of accepted rows is not a count of new sales.

Apple's history only covers notifications attempted for your V2 endpoint. It cannot discover an event outside that window, an account that never produced a notification or all missed payments by itself. A plan with no records proves only that no applicable records appeared in the selected window. Keep separate recovery evidence and use the user's normal restore flow when appropriate. Do not copy purchase IDs into support tickets.

## Start with the local lab

From a clean source checkout, use the [test prerequisites](../../docs/testing.md). No Apple credentials or external database are required.

```sh
npm run test:edge
npm run test:reconcile
```

The first command includes a transport test against the pinned Apple client with an ephemeral, in-memory test identity and no network access at runtime. The second runs a temporary TLS database with two fictional accounts. The test substitutes decoded Apple data, checks rollback on a non-member, repeats the same renewal, rejects a stale one and confirms the second user receives no access. This is separate from StoreKit in Xcode and Apple's Sandbox.

## Operator use with real Sandbox credentials

Only proceed after the account holder has configured the product, V2 Sandbox endpoint, eligible test account and a separate, approved Sandbox database. Review permissions, the source checkout, backup and recovery controls first. Never point this process at a personal ledger or a production host. No signing material is included.

Use a dedicated runtime with no inherited application or database variables. Add only the following values through the operator's secret manager. Keep them out of source, shell history, chat, logs, screenshots and command arguments.

| Setting | Meaning |
| --- | --- |
| `CUMULUS_STORE_ENVIRONMENT` | Exactly `Sandbox`. Other environments are rejected. |
| `CUMULUS_IAP_ISSUER` | Issuer UUID of the approved App Store in-app purchase key |
| `CUMULUS_IAP_KEY_ID` | Ten-character key identifier |
| `CUMULUS_IAP_PRIVATE_KEY` | Multiline signing key in PEM format, injected for this process only |
| `CUMULUS_WRITER_*` | Only for a separately authorized apply run. Use the [restricted writer settings](../../docs/operations.md#optional-managed-gateway). Never provide a service-role key. |

Use the [frozen Deno configuration](../../supabase/functions/deno.json). Prefetch and verify the dependencies in a credential-free build environment. Set Deno permissions for each mode independently. Restrict outbound access to Apple's Sandbox API, the pinned Apple root download and required certificate status services. Only the apply process also needs TLS access to the approved database host and port. Use the secret manager to provide the named environment variables and a clean runtime. The pg driver may inspect the names in `DRIVER_ENV`. They must be unset in the actual environment except for the operating system username when required.

```sh
cd supabase/functions
deno cache --config=./deno.json --frozen ../../operator/apple/reconcile.ts
deno run --cached-only --frozen --config=./deno.json --no-prompt \
  --allow-env=USER,USERNAME,NODE_PG_FORCE_NATIVE \
  ../../operator/apple/reconcile.ts --help
```

Run the following separate steps in the restricted runtime. Set `APPLE_HOSTS` to an approved comma-separated host allowlist including api.storekit-sandbox.apple.com, www.apple.com and the required Apple certificate validation destinations. Set `WRITER_ENDPOINT` to the approved database hostname and port only if applying. The examples require nonempty host lists, not unrestricted network access. Set FROM and TO to two UTC timestamps in the form `YYYY-MM-DDTHH:MM:SSZ`. The process accepts no custom API endpoint, DSN, local receipt file or interactive data entry.

```sh
READ_ENV=USER,USERNAME,NODE_PG_FORCE_NATIVE,CUMULUS_STORE_ENVIRONMENT,CUMULUS_IAP_ISSUER,CUMULUS_IAP_KEY_ID,CUMULUS_IAP_PRIVATE_KEY
deno run --cached-only --frozen --config=./deno.json --no-prompt \
  --allow-env="$READ_ENV" --allow-net="${APPLE_HOSTS:?}" \
  ../../operator/apple/reconcile.ts --check-sandbox "${FROM:?}" "${TO:?}"
```

Stop unless this completes with `CHECKED_SANDBOX` and the counts match the incident. Confirm the full environment again and obtain approval before applying. A check does not reserve a plan or authenticate an operator.

```sh
DRIVER_ENV=PGUSER,PGDATABASE,PGPORT,PGHOST,PGPASSWORD,PGBINARY,PGOPTIONS,PGCLIENT_ENCODING,PGREPLICATION,PGAPPNAME,PGCONNECT_TIMEOUT
WRITE_ENV=CUMULUS_WRITER_HOST,CUMULUS_WRITER_PORT,CUMULUS_WRITER_USER,CUMULUS_WRITER_PASSWORD,CUMULUS_WRITER_CA
deno run --cached-only --frozen --config=./deno.json --no-prompt \
  --allow-env="$READ_ENV,$DRIVER_ENV,$WRITE_ENV" \
  --allow-net="${APPLE_HOSTS:?},${WRITER_ENDPOINT:?}" \
  ../../operator/apple/reconcile.ts --apply-sandbox "${FROM:?}" "${TO:?}"
```

After `APPLIED_SANDBOX`, re-read each affected test user's own status on their device. Confirm that the entitlement and expiration agree with Apple. Keep unrelated users isolated. Include the UTC window, mode, source revision, aggregate counts and outcome in a restricted incident record. Do not log request URLs, transaction IDs, receipts, sign-in identities or error bodies.

## Stop conditions

- `HOLD` and exit 3 indicate that the command could not confirm the entire result. Any other unexpected exit also requires review. A disconnected process during commit can leave an uncertain outcome. For `UNCERTAIN`, check the current status first. Never assume a rollback or automatically reapply.
- For `CONFLICT`, check for an already deleted account, wrong installation, newer transaction or changed account binding using approved operational evidence. Do not recreate an account or override a revocation. Split time windows to isolate unrelated events. Escalate unresolved ownership or state changes.
- For `LIMIT`, use a shorter window. Each pass accepts up to 20 pages of 20 notices and up to 30 matching subscription chains. Stop if the query takes more than two minutes or crosses a known expiration before applying.
- For `PAGE`, `NOTICE`, `IDENTITY`, `STATE`, `PERIOD` or `GRACE`, keep sales closed until the discrepancy is explained. New unsupported Apple notification types or purchase states require explicit handling.
- For `INTERVAL`, `CONFIG`, `ENVIRONMENT`, `UNVERIFIED` or `WRITER`, check dates, clock, permissions, service status, TLS and credentials privately. Keep online certificate validation enabled. Follow Apple's rate-limit guidance and recheck later with a bounded window. Do not run an automatic retry loop.

A production rollout still requires a provider exercise, monitoring, privacy review, export and deletion checks, missed-event reconciliation independent of notification history, a policy for deleted accounts and the appropriate App Store approvals.

## Check a Sandbox notification endpoint

Apple provides [Request a Test Notification](https://developer.apple.com/documentation/appstoreserverapi/request-a-test-notification) and [Get Test Notification Status](https://developer.apple.com/documentation/appstoreserverapi/get-test-notification-status). These calls check HTTP delivery for the app's configured endpoint. A success does not establish that the receiver handled purchases, that its database is correct, or that the app is approved for sale.

**Before contacting Apple**, confirm with the account holder that the Sandbox URL points to the intended isolated receiver and that it is configured for App Store Server Notifications V2. Confirm its TLS, ingress limits, signature verification, clock, and intended app identifier. Check the environment in App Store Connect even if an operator has set `CUMULUS_STORE_ENVIRONMENT`. The API does not tell this command which URL the account holder configured.

Run the offline tests first. The [public fixture check](../../docs/testing.md#apple-signature-fixtures) checks the library in this runtime. `npm run test:edge` checks the actual Sandbox client with network calls replaced by in-memory responses, including an uncertain POST and two out-of-order attempts. Neither command asks Apple to contact a server.

To check **an existing recent TEST**, use the read environment described above. Supply Apple's test notification token through a protected env binding named `CUMULUS_TEST_NOTIFICATION_TOKEN`. Do not put its value in commands, tickets or logs. From `supabase/functions`, with the same restricted runtime and host allowlist as above, run the following. The check issues one status read. It never requests a notification.

```sh
deno run --cached-only --frozen --config=./deno.json --no-prompt \
  --allow-env="${READ_ENV:?},CUMULUS_TEST_NOTIFICATION_TOKEN" --allow-net="${APPLE_HOSTS:?}" \
  ../../operator/apple/delivery.ts --check-sandbox-test
```

Prefetch with `deno cache --config=./deno.json --frozen ../../operator/apple/delivery.ts` in the credential-free build environment before using the restricted runtime. The check requires a fresh signed TEST for the Cumulus bundle and Sandbox environment, then considers the latest recorded delivery attempt. A fifteen-minute freshness window and five minutes of clock tolerance are local release checks. No database or writer credential is needed.

**Only after explicit approval to generate a test**, an operator can use the separate request command below. It asks Apple to send one real TEST to the configured endpoint. It never initiates a purchase or grants a subscription. It keeps the token in memory and checks up to four times, with pauses of 5, 15 and 30 seconds if attempts are still pending. No automatic POST retry is permitted.

```sh
deno run --cached-only --frozen --config=./deno.json --no-prompt \
  --allow-env="${READ_ENV:?}" --allow-net="${APPLE_HOSTS:?}" \
  ../../operator/apple/delivery.ts --request-sandbox-test
```

| Result | Operator response |
| --- | --- |
| `SANDBOX_TEST_HTTP_ACCEPTED` | Compare the time with an independently observed, verified TEST at the intended ingress. Continue with separate lifecycle tests. |
| `HOLD / CONFIG` | Check the command, isolated settings and token source. |
| `HOLD / REQUEST_UNKNOWN` | A request might already have reached Apple. Inspect the receiver and account evidence before considering any new test. |
| `HOLD / PENDING` | Apple has not reported an attempt yet. Check ingress evidence. The request command does not save or print a token. |
| `HOLD / DELIVERY` | Check TLS, routing and HTTP response handling. |
| `HOLD / UNVERIFIED` | No valid conclusion. Check the clock, approved hosts, credentials, trust chain and Apple service availability. |

A hold exits with status 3. Do not pipe this into an automatic release or retry job. The tool has no production mode, subscription writer or account action.
