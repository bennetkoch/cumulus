# Your first encrypted sync

[Deutsch](self-hosting.de.md) · [What the server sees](architecture.md) · [Move or leave](portability.md)

Start on one device. The other device will need the same email address, the server's public settings and your **recovery key**. No Apple purchase, payment provider, AI account or bank connection is required. This guide sets up personal sync. It doesn't install the separate owner service.

## 1. Pick an empty project

Create a [dedicated Supabase project](https://supabase.com/dashboard/new) in a suitable region. Consider the provider's quotas, pauses, applicable data-processing terms and backup policy. Never use a database with another app, an existing user directory, uploaded files or other people's financial data. Preflight checks catch common mistakes and can't identify every dependency.

Keep these three values separate.

| Value | Where to use it |
| --- | --- |
| Project reference, the 20-character identifier in your project URL | Installer and optionally the app |
| HTTPS project URL and publishable key from Connect or API Keys | Mac and iPhone |
| Administrator login, database password and mail credentials | Your admin tools only. Never paste them into Cumulus. |

## 2. Install once

Choose one route. If you have the Supabase dashboard, open the [setup guide](https://cumulus.bennetk.com/setup/) next to it. Run [check.sql](../setup/check.sql) in the SQL Editor. It returns a single status. Only on a fresh project with `CUMULUS_EMPTY`, review and run the **entire** [install.sql](../setup/install.sql) in a new query. Check again in a new query for `CUMULUS_READY_V1`. An existing ready installation skips setup. Stop for any other status, error or unexpected warning. The page has no credential fields, does not contact your server and cannot certify the answer you select. The real checks happen inside the database and then in your app.

The installer tests for existing users, sessions, hooks, files, bucket policies and application objects. It runs the effective privilege and routine checks before committing. Never rely on a preflight to discover all other services or credentials attached to an existing project. Do not run fragments. The only supported destination is a new dedicated project.

### Command-line alternative

Use Node 24, Git, and the [Supabase CLI](https://supabase.com/docs/guides/local-development/cli/getting-started) 3.8 or newer with `supabase db query --remote`. Run this in a terminal on your computer.

```sh
git clone https://github.com/bennetkoch/cumulus.git
cd cumulus
npm ci --ignore-scripts
supabase login
npm run setup
```

Enter only the project reference when asked. Check the target before confirming. The CLI runs the [catalog check](../operator/verify.sql), asks before installing the [transactional installation](../setup/install.sql), then verifies roles, functions, policies and column grants. A compatible installation is reused. A conflicting schema stops setup. No CLI account or database password is bundled in either app.

Run `npm run verify:cloud` at any time for a read-only check. Set `CUMULUS_PUBLISHABLE_KEY` in your process environment to also test the anonymous status RPC with a modern publishable key. You can do the equivalent public test in the app. Do not use `db reset`, the legacy migrations under app/ or the managed renderer.

The CLI uses a [single atomic statement](../operator/cli-install.sql) generated from the same installation body as the dashboard file. It checks readiness again in a separate read. If you lose a response, run `npm run verify:cloud` for the same project before attempting a new installation. For a direct database connection, use the same `--pg` option as before. Keep conflicting, incomplete or unrecognized results on hold.

### Already operating a Supabase stack?

Use Postgres 15+ with compatible Auth, session tables, Auth helpers, PostgREST, the standard roles and an HTTPS gateway. Plain PostgreSQL alone is insufficient. Set `PGHOST`, `PGUSER`, `PGDATABASE`, and if necessary `PGPORT` in your trusted terminal. Use your credential manager or a protected libpq password file and set `PGSSLROOTCERT` for a private CA. Never put passwords in a command, screenshot or issue. The direct installer verifies the server's TLS certificate off loopback. Run `npm run setup -- --pg`, then `npm run verify:cloud -- --pg`. For the optional HTTP check also set `CUMULUS_PUBLIC_URL` to your exact HTTPS origin and `CUMULUS_PUBLISHABLE_KEY`.

Expose only the intended public API schema. Never expose `cumulus_private`, the database port, the dashboard or a service-role key. The clients use a modern publishable key, or a legacy anon JWT on self-hosted servers. They require a bare HTTPS origin without a subpath or a redirect. Configure limits for a JSON request and response of up to about 8.4 MB each.

For a new server you administer, the optional [dedicated host check](operations.md#dedicated-host-check) inspects the catalog in a read-only transaction. Use `node operator/check-host.mjs --pg --self-hosted` after confirming the database target. If you get `HOLD`, keep the server isolated and review the reported categories before use.

## 3. Enable email codes

In **Authentication**, enable email sign-in, confirmation and new accounts for the intended users. Disable anonymous access and unrelated providers. Put [this bilingual template](../supabase/templates/code.html) in both **Confirm signup** and **Magic link**. Keep `{{ .Token }}`. Cumulus accepts a 6–10 digit email code. Keep codes enabled for older clients.

If the field says **Code or sign-in link**, you can also copy the link in your own confirmation or sign-in email without opening it. Paste it directly into Cumulus. Only a direct HTTPS link to the configured project at `/auth/v1/verify` works. Cumulus submits the single-use token to that project and ignores the redirect. Never share the link, paste it into chat or use a password reset email.

Configure [custom SMTP](https://supabase.com/docs/guides/auth/auth-smtp) with a verified sending domain before inviting anyone else. Default Supabase mail has restricted recipients and rates. Set expiry, resend and abuse limits. For a private project restrict signups at the Auth boundary. The app's public key is intentionally public. An accessible signup service with no allowlist can enroll others and consume your quota.

## 4. Connect the first device

1. Use a disposable, fictional entry in a new **personal** workspace. The built-in demo cannot be synced.
2. On Mac open **Devices and sync → Sync**. On iPhone choose **Data → Sync and account** or **Connect an existing workspace** during setup.
3. If the hosting picker is visible, select **My server**. Enter the reference or HTTPS URL and the publishable key. Choose **Test connection**. Check the host before requesting the sign-in email.
4. Confirm your email. Choose **Create recovery key**. Save the entire key separately from the app and confirm the last six characters. Only then start sync.
5. Check the revision and the last successful sync. A connection test alone doesn't prove a write succeeded.

## 5. Verify on a second device

**From 0.6.1** you can take the settings with you. In Sync on a connected device, expand **Set up another device → Save setup file**. On the other device choose **Open setup file**. Compare the entire server address with your project before choosing **Use these settings**, then **Test connection**. You can always type the values instead.

The file contains only a format identifier, an HTTPS origin and a publishable key. It is readable. Transfer it privately and check the destination against an independent source. A file can be edited. The app reads it locally and waits for your confirmation before contacting the server. Email codes, sign-in sessions, recovery keys and entries are separate. A file alone cannot sign you in or recover your data. Manual setup remains available for legacy anon keys.

If you prefer the CLI, set `CUMULUS_PUBLISHABLE_KEY` locally. Add `--save-setup ./Cumulus-Setup.json` to `npm run verify:cloud -- --ref PROJECT_REF` or to the `--pg` equivalent with `CUMULUS_PUBLIC_URL`. This read-only check writes a new file only after both the schema and anonymous status tests pass. It refuses to overwrite an existing file. Never put this file in a public repo or in a folder with your recovery key.

Use the same project, public key and email on both devices. Enter the saved recovery key to open the encrypted copy. Check the fictional entry and revision. Edit one device, press **Sync now**, and verify the other. Try another email in a separate test profile. It must start with a different, empty workspace. Export a backup and verify you can restore it before relying on the host.

| Symptom | First check |
| --- | --- |
| Setup refuses the project | Review the catalog and Auth directory. Use a separate project instead of clearing an existing one. |
| Status check fails | Check the HTTPS host, public key, exposed schema, REST schema reload and service availability. |
| No email or a rewritten link | Check both templates, SMTP recipient restrictions, rate limits, spam and the latest code. |
| Login succeeds but data won't open | The login code and recovery key serve different purposes. Check the host, email and original key. A new key can't open an existing copy. |
| Two versions appear | Export the local changes first. Review which copy you want to keep. There is no automatic merge. |

Sign in by email using a code or a supported link on your own server. If the server requires an additional verified MFA factor, access remains blocked until a compatible authentication flow is available. Do not disable existing account security to work around it.
