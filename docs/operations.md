# Operating encrypted sync

**Current status** · Users can install their own backend. Managed distribution requires a separate deployment, security and operational review, working support, and Apple approval for any in-app sale. Registration and purchase are off in the distributed build. The commands below do not activate a production service.

## Installations and releases

Use distinct projects for development, Apple Sandbox and production. Isolate Auth directories, Postgres roles, service credentials, email settings, logs and backups. Do not repurpose an existing private ledger or rely on a URL path for isolation. The owner compatibility fixture exists to test boundaries with synthetic objects. The public deployment recommendation is a fresh, dedicated project.

1. Run the [test matrix](testing.md). From a clean checkout, run `node operator/render.mjs --sandbox` to inspect the complete Sandbox transaction, or `node operator/render.mjs --dedicated` for a future production installation. These commands only write SQL to standard output. Neither contacts a server. Do not use the self-host installer on a managed target.
2. Review the rendered transaction, backup and restore evidence, database role, change window, destination, and rollback procedure. Check Auth and exposed API schemas, views, functions and grants, publications, external jobs, buckets, Storage policies, extensions, webhooks and email configuration. The [additional guard](../operator/managed-guard.sql) and [catalog verifier](../operator/verify.sql) are defense in depth. They cannot prove the safety of an unknown host.
3. Have the operator apply the reviewed transaction atomically to the intended empty project. Verify `CUMULUS_MANAGED`, matching store environment, no unexpected grants, no active members, `accepting_members=false` and a `NOLOGIN` receipt writer. Keep signups closed. Store the audited SQL hash and post-checks in a separate, access-controlled change record.
4. Use a separate authenticated admin path for operations. Disable request and response body logging at every layer. Do not expose the private schema. Don't log codes, email addresses, authorization headers, receipts, owner IDs, query strings or sealed documents. Use aggregate metrics and short, documented retention. Configure rate limits, HTTPS, verified SMTP and abuse protection.

### Dedicated host check

Run this check on a new installation while admissions are still closed and the managed receipt writer is still locked. Run it again on a disconnected restore before reconnecting clients. Never point it at someone else's project or a private ledger. If you have an existing installation with a deliberately enabled writer, expect a hold. Review that state separately. The check never locks or changes a role.

The [offline renderer](../operator/review.mjs) needs only Node. It takes one mode, reads the [review template](../operator/review.sql) and the versioned routine and policy manifest, and prints one catalog query. It never connects. Inspect the query before running the [operator command](../operator/check-host.mjs).

```sh
node operator/review.mjs --managed
# For a free instance use --self-hosted instead of --managed in both commands.
node operator/check-host.mjs --pg --managed
```

For the second command install the pinned dependencies with `npm ci --ignore-scripts`. Verify the host against the intended project. Use a fresh direct database connection with read access to the catalogs. Configure `PGHOST`, `PGUSER`, `PGDATABASE`, optionally `PGPORT`, a protected libpq password file and, for private trust roots, `PGSSLROOTCERT`. Remote connections require certificate and hostname verification. Reserve loopback for a disposable local lab. No project URL, publishable key, service-role key or connection string belongs in the command. Do not pipe database errors or credentials to a public job log.

The command uses a read-only, repeatable-read transaction and a restricted search path. It reads no account, workspace, purchase, file or bucket rows. A result like `{"decision":"HOLD","findings":["delete_cascade"]}` means an expected account-deletion relationship is missing or disabled. The report returns fixed categories. Never fix a hold by blindly dropping an object, relaxing an access rule or deleting user data.

| Exit | Meaning | Next action |
| --- | --- | --- |
| 0 | `CATALOG_MATCH` | Record the result with the exact source revision and proceed with the remaining operator checks. |
| 2 | Invalid arguments | Check `--help`. No connection was requested. |
| 3 | `HOLD` | Keep enrollment and the writer closed. Review the categories on an isolated copy. |
| 4 or any other failure | Incomplete check | Keep the host isolated. Check TLS, server version, release and catalog visibility. |

The dedicated check is deliberately stricter than the installation fingerprint. It checks matching mode, policies, routine bodies, ownership, direct grants, client roles, table layout, user-to-document deletion cascades, custom triggers, protected publications and Storage policies. It also holds an owner-compatibility installation that passes its own structural check. Extra user schemas, unrelated application objects and even benign custom grants can require review. The SQL assumes trusted platform catalogs and Auth helpers. It allows known platform namespaces and extension-owned public objects. Review those separately.

A matching catalog cannot establish that the database is empty, the writer secret has never been issued, the store environment is correct or enrollment is closed. Review those facts using approved administrative evidence. Also review current and default privileges, provider-managed routines and extensions, role memberships, exposed REST and GraphQL schemas, public Storage buckets, Realtime channel settings, external jobs, webhooks, mail, rate limits, retention and restore results. Rehearse two-owner access and deletion on disposable data before enabling any service. See [Supabase API access](https://supabase.com/docs/guides/api/securing-your-api) and [Realtime authorization](https://supabase.com/docs/guides/realtime/authorization).

### Optional managed gateway

[managed.ts](../supabase/functions/managed.ts) listens on loopback port 8743. Terminate TLS at a reverse proxy. Reject large headers, unexpected hosts, oversized requests and long-lived uploads. Set a finite request limit that accommodates a valid 8.4 MB JSON payload. Disable caching. Do not route any other API surface through the gateway.

| Setting | Purpose |
| --- | --- |
| `SUPABASE_URL` | Trusted HTTPS upstream origin with no path or trailing slash |
| `SUPABASE_PUBLISHABLE_KEYS` | JSON object with the upstream publishable key under `default` |
| `CUMULUS_PUBLIC_KEY` | Separate public client value for this gateway. A routing identifier only. |
| `CUMULUS_SIGNUP` | Closed unless explicitly set to `enabled`. The database and Auth service must also allow registration. |
| `CUMULUS_STORE_ENVIRONMENT`, `CUMULUS_APPLE_ID` | Sandbox or Production matching the database. Use the numeric Apple app ID for production. |
| `CUMULUS_WRITER_HOST`, `CUMULUS_WRITER_PORT`, `CUMULUS_WRITER_USER`, `CUMULUS_WRITER_PASSWORD`, optional `CUMULUS_WRITER_CA` | Database TLS settings for the restricted receipt role. Load at runtime from a secret manager, never an app or public build. |

With Deno 2 and the frozen lockfile, prefetch dependencies from `supabase/functions` with `deno cache --frozen managed.ts`. Run `deno run --cached-only --frozen` with narrowly scoped environment and network permissions followed by `managed.ts`. Permit the loopback listener, upstream, database, official Apple root and certificate-status hosts. Include only the required driver settings. Use an unprivileged service account with no production service-role key or filesystem write privileges. Test your egress rules in Sandbox. The [integration lab](../tests/integration/) provides the loopback example.

**Pause new registrations.** Remove `CUMULUS_SIGNUP` from the gateway configuration or set it to `closed` and restart each replica. Confirm that anonymous status returns `new_accounts: false`. During a pause, the gateway sends email requests with `create_user: false`. For an authenticated enrollment request it only looks up current membership. Existing members can sign in again. A verified identity without membership receives HTTP 403 and cannot start a workspace through this route. Read, export and account closure for existing members remain available with their usual checks.

Check the Auth signup policy and the database enrollment flag separately. Pausing the gateway alone does not disable direct access to an upstream host, revoke sessions or cancel a purchase. During an incident isolate ingress first, close registration at all three layers and review in-flight changes. Reopen the gateway last, only after an authorized operational review.

The gateway validates methods, paths, query shapes and headers. It does not turn a public key into an authorization secret. Protect the upstream even when the gateway is unreachable. Direct requests to the upstream must independently pass authentication and row policies. Set Auth registration restrictions there as well. Personal document encryption is bound to the **external origin**. Use a stable origin or plan a user-assisted export and migration.

### Billing boundary

Use a dedicated role with only the grants in the migration. Provision a unique SCRAM secret of at least 32 characters and enable login only after reviewing TLS, network restrictions and the effective role permissions. Run with a bounded pool. Never grant table access, BYPASSRLS or membership in an admin role. Never pass a service-role key to an app, website or verifier.

Register the monthly auto-renewing product `com.bennetkoch.cumulus.cloud.monthly` only after contracts, price, tax, trial terms, territory and support are approved. Configure App Store Server Notifications V2 for the correct isolated endpoint and test with Apple. The verifier checks signed material using Apple's library with pinned root fingerprints, validation of identity, environment, dates, revocation and the app account token. A hash of bundle, environment and original transaction ID binds renewals. A fresh signature on an older period cannot supersede a newer one. Expiration blocks managed writes. Reading, exporting and deletion remain available.

Local StoreKit tests are insufficient evidence of Sandbox or production purchases. Prove account switching, refund and renewal notifications, retries, interrupted purchases, grace periods if offered, expiration, restore and cancellation in the appropriate store environment before a sale. Operators need a retry and reconciliation process, monitoring of missed events and documented handling of purchases associated with deleted accounts. Verify purchase and deletion support with the actual signed app. Leave sales off while any prerequisite is missing.

### Recover subscription state in Sandbox

Use the [Sandbox reconciliation guide](../operator/apple/README.md) to review attempted notifications after a service interruption. The command verifies the current signed Apple transaction for each affected subscription before any optional database change. The read step needs no database login. The separate apply step uses the existing restricted TLS writer with all-or-nothing recording. It is restricted to Sandbox. Missed events outside notification history, live service approval and the production response process remain separate.

## Backups and recovery

Schedule encrypted, access-controlled database and Auth backups appropriate to the host. Capture configuration, schema, privileges, functions, infrastructure and any separate Storage objects. Check provider retention and restoration scope. Practice recovery to a separate, isolated database with outbound mail, webhooks and scheduled jobs disabled. Treat snapshots as personal data. Define access, retention, on-call, user notice, deletion replay and maximum tolerated data loss. A conservative starting objective is one verified backup per day and a monthly restore rehearsal. This is an operating target, not a guarantee.

### Rehearse a recovery

Run `npm run test:restore` with the [local test prerequisites](testing.md). The [exercise](../tests/integration/restore.mjs) uses private temporary directories, synthetic identities and the same PostgreSQL build throughout. It never accepts a project URL or a backup from a user. It shows why reopening a restored database as soon as it starts can reverse account deletions, revive sessions and restore refunded access.

For a real incident, keep external traffic, mail, replication and background jobs disconnected. Verify backup provenance, database and extension compatibility, configuration, privileges, and the integrity of the deletion and provider event logs. Reconcile account and document deletions through the approved platform procedures, invalidate affected sessions and outstanding authentication challenges, and verify entitlements against the store before reopening. If the event history is incomplete, keep the restored environment isolated. Repeat the two-user and catalog checks on the target, record the recovery point and elapsed time, and obtain an independent review.

The lab models two known accounts and explicit events in memory. It does not implement a production event log or back up a running database. A full host restore must also cover the provider control plane, Auth configuration, third-party credentials, any object storage and all other connected services. Never copy a live PostgreSQL directory as a backup.

### Recover one encrypted document

[The small-host snapshot tool](../operator/snapshot.mjs) provides **additional** offline recovery of encrypted personal rows up to a 128 MiB archive. It does not back up Auth, billing, owner-service data or recovery keys. It runs a repeatable, read-only database transaction and fails if RLS would filter rows. Use a separate controlled backup identity, a verified TLS connection as in [setup](self-hosting.md), and protected directories outside the source tree. The snapshot key is separate from document keys. Supply the following variables through your protected job configuration.

```sh
# KEY_FILE and SNAPSHOT are unused paths on separate protected storage.
# ORIGIN is the exact app-facing HTTPS origin, without a trailing slash.
umask 077
node operator/snapshot.mjs new-key --key-file "$KEY_FILE"
node operator/snapshot.mjs create --origin "$ORIGIN" --file "$SNAPSHOT" --key-file "$KEY_FILE"
node operator/snapshot.mjs check --origin "$ORIGIN" --file "$SNAPSHOT" --key-file "$KEY_FILE"
```

Generate the key once per key rotation. Preserve previous keys for the corresponding retention period. Every snapshot needs a new file name. Check the backup, copy it off-host, monitor job success and confirm no oversize failures. Move to a suitable streaming backup strategy **before** the archive limit.

For a verified owner's recovery request, independently authenticate the requester. Prepare a private, owner-only file containing their lowercase account UUID. Confirm the origin, host and snapshot date, then run the following on the protected host.

```sh
node operator/snapshot.mjs extract --origin "$ORIGIN" --file "$SNAPSHOT" --key-file "$KEY_FILE" --account-file "$ACCOUNT_FILE" --out "$RESCUE"
```

The CLI writes one still-encrypted rescue file and never overwrites the database. It checks that the live account still owns the same workspace at the same or a later revision. It refuses deleted or replaced workspaces. Deliver through an authenticated private channel. The user supplies their original key on their own device. Never ask for it. Record completion and remove temporary recovery files under the retention policy.

When an active owner requests a copy, explain that a single rescue file is an older encrypted revision. Hand it off only after verifying the recipient independently. Its header reveals the service origin and technical identifiers. Keep the delivery private. Owners can use the native app or a trusted [offline reader](../recovery/README.md) with the sync recovery key for that workspace. Offer instructions separately. Do not send an executable reader and request a key by email. Never send the full host backup or host key. Once delivered, an offline file cannot be recalled by deleting the account.

### A bounded-memory backup for larger installations

When 17 workspaces reach the application's document limit, their encrypted rows alone already exceed 128 MiB. The [streaming command](../operator/snapshot-stream.mjs) can process them one at a time. It uses the same host key, origin, access requirements and encrypted CMSNAP01 envelope. Give each run a fresh destination outside the repository in a private directory on reliable storage.

```sh
node operator/snapshot-stream.mjs create --origin "$ORIGIN" --file "$SNAPSHOT" --key-file "$KEY_FILE"
node operator/snapshot-stream.mjs check --origin "$ORIGIN" --file "$SNAPSHOT" --key-file "$KEY_FILE"
```

The operator must keep a separate copy of the key and verify the off-host copy with `check`. The latter runs offline. The streaming writer places line breaks between complete JSON records. Use the streaming reader for those archives and the original reader for older compact archives. Small streamed files also work with the original reader up to its size limit. Both can provide the same one-person rescue file.

```sh
node operator/snapshot-stream.mjs extract --origin "$ORIGIN" --file "$SNAPSHOT" --key-file "$KEY_FILE" --account-file "$ACCOUNT_FILE" --out "$RESCUE"
```

The reader verifies the complete file before parsing and authenticates it again while reading the records in order. Extraction checks that the specified workspace still exists before writing one encrypted rescue. Recheck account status immediately before handing it over. No command restores a public service or reverses a deletion.

Only a successful exit after the final verification counts as a backup. A failed operation may leave an unusable partial file. Quarantine it, keep the previous known-good backup and try a fresh path. Monitor free space, duration, database activity, network transfer and platform timeouts. A long-running read transaction can delay cleanup on a busy server. The conservative preflight rejects estimates above 8 GiB including record allowances. That is an upper bound in code, not a tested deployment capacity. Plan a separate, independently verified backup mechanism well before it. This additional archive alone cannot restore the database, Auth or the deletion history.

## Scaling and rollback

Measure database and index bytes, WAL, egress and syncs per user. Whole-document sync can reach bandwidth limits long before Auth limits. For example, 30 users exchanging two 1 MB downloads per day each consume roughly 1.8 GB of egress in 30 days, excluding retries, writes returning a representation and other traffic. Set alerts at 50%, 70% and 85% of relevant quotas. Review [costs](pricing.md) and backup requirements before authorizing any paid plan.

On a failed rollout close enrollment, disable new sales and isolate the affected ingress. Keep safe read/export and deletion available wherever possible. Revert to the previous compatible application and gateway version. Preserve encrypted documents and evidence, revoke only the affected credentials, test any database repair in isolation, and reconcile deletions before restoring. Never run a reset or an automatic down migration on a populated host.
