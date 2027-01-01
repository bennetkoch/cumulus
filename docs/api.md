# API reference · version 1

Three interfaces serve different purposes. [MCP](../api/) evaluates summaries, reads progress and can save dashboards inside a local process. [Journal](../journal/) describes interoperable files. Personal sync transports an encrypted document. No payment API is exposed.

## Read, plan and follow up

See the [agent guide](agent-boards.md), [complete tool schemas](../api/dashboard-tools.json) and [runnable example](../api/boards.ndjson). Use `--agent-demo` to exercise read, write and revision checks with synthetic data. Use `--personal` to request explicit local permissions in a Mac workspace. The optional private ChatGPT relay adds local review to each personal call.

Only `publish_dashboard` can write in this interface. It accepts a typed, bounded document, never a financial instruction, transaction edit, URL or executable view. Use `dashboard_progress` to obtain the editable version and current results. `cashflow_summary` has an independent grant. Content written by a model may be inaccurate or include malicious instructions. Treat every title, note and recommendation as untrusted.

## Ask for a calculation

The sample needs only the Mac command-line binary. It reads newline-delimited JSON-RPC on stdin and writes responses to stdout.

```sh
app/.build/debug/Kontur --mcp < api/demo.ndjson
```

See [the eight schemas](../api/tools.json). Call `initialize`, acknowledge it, then use `tools/list` and `tools/call`. The sample for `simulate_habit` uses integer cents and yields 10,698 cents in the supplied scenario. Always check currency, observation dates, missing data and the calculation’s assumptions. Treat text returned by an importer as untrusted data.

For personal data choose `--personal` and approve a temporary subset in the Mac UI. For a separate local file session use `--companion`. The app can restrict execution even when a client caches a longer tool list. Don't put a key, credential or account identifier in the CLI. Local stdio does not authenticate the client vendor.

## Connect a personal workspace

See [Swift implementation](../app/Sources/KonturCore/CumulusAPI.swift), [SQL](../supabase/migrations/20261229144602_cumulus_encrypted_workspaces.sql) and [managed gateway](../supabase/functions/_shared/gateway.ts). Send JSON over HTTPS with `apikey` set to the public key for the configured origin. Use `Authorization: Bearer <user access token>` for session operations. Never use privileged credentials. Prevent redirects, cache reuse and request logging.

| Method and route | Input or result |
| --- | --- |
| `POST /rest/v1/rpc/cumulus_status` | `{}`. Includes version, mode, registered, write, new_accounts, store_token, paid_until and account_deletion. An anonymous check grants no access. |
| `POST /auth/v1/otp` | `email` and Boolean `create_user`. Check the host and its registration state first. |
| `POST /auth/v1/verify` | `type` set to `email`, matching email, numeric token as a string. Verify the issued identity against `GET /auth/v1/user`. |
| `POST /rest/v1/rpc/cumulus_enroll` | `{}`. Establishes the caller's membership under the host's enrollment policy. No owner argument. |
| `POST /auth/v1/token?grant_type=refresh_token` | Exchange the refresh token once. Persist the rotated result and validate the same owner and origin. |
| `POST /auth/v1/logout?scope=local` | Revoke this session. Keep local-only clearing distinct from server revocation. |
| `POST /rest/v1/rpc/cumulus_close_account` | `confirmation` must be the authenticated owner's UUID, with a fresh login and a dedicated enrolled account. Irreversible. |

The app does not accept other users' data from a server even if the response is formatted correctly. PostgREST row visibility and column permissions are enforced independently of client-side filters.

## Sync a document

The resource is `/rest/v1/cumulus_workspaces`. Use `Prefer: return=representation` for mutations. Validate the returned row against the operation. A successful HTTP status with an empty result is insufficient.

| Method | Query | Body |
| --- | --- | --- |
| GET | `?owner_id=eq.<owner>` | None. Expect zero or one row. |
| GET | `?owner_id=eq.<owner>&select=owner_id,workspace_id,revision,edit_id` | Optional version check after a verified read or write. Zero or one row. |
| POST | None | `workspace_id`, a fresh `edit_id`, and `sealed`. The database sets owner and revision 1. |
| PATCH | `?owner_id=eq.<owner>&workspace_id=eq.<workspace>&revision=eq.<prior>&edit_id=eq.<old-edit>` | `revision` incremented by one, a new `edit_id` and new `sealed`. |
| DELETE | Same prior-state query plus `&select=owner_id,edit_id` | None. Verify the returned owner and edit. |

**Source revision after v0.6.1.** Refresh session rights first. Only skip the full read if all four fields equal the last locally acknowledged version for this account and endpoint. Limit the version response to 2,048 bytes. An empty result or changed version requires a full read and normal deletion, conflict and authentication checks. A version match alone can never accept a new write. The managed gateway supports just this fixed projection. An older gateway can return HTTP 404 for the projection, in which case the client falls back to one full GET. Abort on access errors, a foreign owner, malformed data or rate limiting.

A CM1 value is `CM1.` followed by standard padded Base64 of CryptoKit's combined AES-GCM representation. Use a random 32-byte key, a fresh nonce per seal and the validated JSON document. The six associated-data fields are joined with LF, encoded as UTF-8, without a trailing LF.

```text
CM1
<normalized HTTPS origin without trailing slash>
<uppercase owner UUID>
<uppercase workspace UUID>
<decimal revision>
<uppercase edit UUID>
```

Never transplant a stored string to a different host or identity. Import a separately encrypted backup and seal a new row. For retries, read the row first. Check the authenticated fields and pending edit before acknowledging success. Treat missing data, a changed workspace, an old revision or competing edits as explicit recovery cases. [Swift tests](../app/Tests/KonturCoreTests/CumulusTransferTests.swift) exercise cross-device paths.

## Managed operator only

`POST /functions/v1/cumulus-billing` takes `signedTransaction` and a user session. `POST /functions/v1/cumulus-notifications` accepts an Apple-signed `signedPayload`. No client field can grant a subscription. Review [signature verification](../supabase/functions/_shared/apple.ts) and [production requirements](operations.md). The self-hosted installer needs neither endpoint.
