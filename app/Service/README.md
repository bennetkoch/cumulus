# Cumulus · single-owner service

> Separate compatibility deployment. The personal app uses the [encrypted Cumulus schema](../../docs/self-hosting.md). Keep these installations separate.

This directory is for an operator preparing a **new single-owner service**. Using an existing installation? Keep its project, registered application, keys, aliases, bank grants, callback and scheduler. Read [Mac und Web](../docs/Shared.md). **Never run the new installation SQL or replace a working function to enable a second client.**

The service includes the web interface, a worker for a trusted private site, a Supabase Edge Function, an encrypted store, a scheduler and a restricted reader. It ships without a deployment, credentials, user history or pre-authorized readers. It does not buy a plan. Local testing has no hosting requirement. Check your [current project allowances](https://supabase.com/docs/guides/platform/manage-your-usage/edge-function-invocations), hosting access and [function limits](https://supabase.com/docs/guides/functions/limits) before considering a live deployment. A successful local run does not guarantee availability of any third-party service.

## 1. Try it with fake records

From this directory on Node.js 24 with npm, keep the sibling `examples`, `contract` and `sdk` directories in place.

```sh
npm ci --ignore-scripts --no-fund --no-audit
npm test
npm run demo
node prepare.mjs --example
```

Open `Kontur-Agenten.html` in a browser. It uses the shared browser controls and projection code. It has no live connectors, network or persistent storage. Reload to reset. The file builder refuses to overwrite an existing file. The separate synthetic build in `.build` is for tests only.

The integration test creates a disposable PGlite instance, runs the real handlers, worker and policies, exercises one-time setup and verifies a signed device edit, a stale edit, narrow profile reads, masking, pause, resume and revocation. It simulates Vault, cron, HTTP dispatch, host identity and PostgreSQL transport. No bank, mail or PDF service is contacted. From the project root on a Mac, `scripts/verify.sh` also builds a Swift loopback client. That client exercises first sync, an owner edit, every tool preview, a separate signed MCP key, a denied request and revocation. Test material belongs outside the deployment. Source digests in `source-map.json` detect changes to the listed files. They do not authenticate the publisher.

## 2. Decide whether the runtime fits

- Use a **dedicated empty project in Frankfurt**, a trusted owner-only ChatGPT Sites runtime with server-side secrets, and a browser controlled by that owner. The stock worker requires the host to set and protect both identity headers. An ordinary HTTP server has no such trust boundary. Never expose it behind a proxy forwarding caller-supplied identity headers. Do not make the site public or invite other users.
- The site origin is its exact HTTPS origin, with no trailing slash. The database project reference has 20 lowercase letters or digits. The starter account uses a short stable alias such as `daily`, a kind (`cash`, `wallet`, `card`, `loan` or `investment`) and a supported currency. Use no personal identifier. The starter account opens with **unknown** balance and no history. The names `paypal` and `advanzia` have specific optional adapter semantics.
- Use a Supabase project with Vault, pg_net and pg_cron available. The function reads the platform database URL on the server. It checks the Frankfurt region. A project administrator can access decryption material. The worker can process owner data. Limit operator access, avoid payload logs, review platform retention and establish encrypted backup and recovery before entering real data.
- The portal is the only configured reader slot. **No agent profile exists at installation.** A discovery request can list the twelve tools. It cannot authorize a query. No legacy broad reader is provided by this template.

## 3. Prepare, review and provision

Use only non-secret settings at the terminal. This step generates files locally. It performs no authentication, upload, SQL execution or bank request.

```sh
node prepare.mjs "$PROJECT_REF" "$PRIVATE_WEB_ORIGIN" daily cash EUR
```

Review the new `.build/install-…` directory. Check the site origin and function project against the intended empty project before each of the following operator actions.

1. Restrict the private site to the owner and make sure its identity and server-side secret features are available. If unavailable, keep the demo offline.
2. From the generated directory deploy **only** `supabase/functions/finance` with its supplied `supabase/config.toml` to that empty project. The function uses [custom request checks](https://supabase.com/docs/guides/functions/auth-headers). The gateway JWT check is off for this specific function. Verify unsigned owner and reader requests to `/workspace` and `/agent` receive denial. Do not copy this setting to other functions.
3. Review and execute `supabase/install.sql` once in the same project as its administrator. The SQL refuses an existing finance schema and conflicting secrets. It creates the protected tables, generates the secrets in Vault, queues the initial setup and schedules the collector at minute 17 every six hours UTC. It never grants personal bank access.
4. Check only metadata using `select envelope is not null as ready, seq, run_at from pf_internal.engine;`. A successful first setup has an envelope and positive revision. If setup failed, check the region, installed function and dispatch first. After 150 seconds the database owner may call `select pf_internal.start_once();` **only if no envelope exists**. Do not reinstall to retry.
5. Using the trusted secret UI, set `PF_OWNER` to the exact authenticated email, `PF_OWNER_ID` to the exact platform user identifier, `PF_PUBLISHABLE` to the project's publishable key and `PF_READER` to the complete JSON value of the Vault entry `pf_web_config`. Never paste these into source, a URL, shell history, screenshots, chat or an agent. Keep the engine key in Vault.
6. Deploy **only the generated `dist`** as the private server worker, with `server/index.js` as its entry. Set the private site's MCP route to `/mcp` only in a runtime supporting authenticated owner identity. No other generated files belong on the site. Verify the anonymous and wrong-user paths before continuing. Owner data and live tools must remain unavailable to them.
7. Open the private site as owner and enter the current Vault `pf_phone_pair` value in the pairing form. It rotates on use. Follow the bank setup in the private web interface if desired. Use only the generated **public certificate** with your own AIS application. Copy the callback exactly as displayed without query parameters. Manually approve bank consent in the bank's interface. Verify individual account identities and currencies before mapping.
8. To add a Mac, follow [device enrollment](../docs/Shared.md). For an empty device registry the administrator may bind the verified uncompressed public key with `insert into pf_internal.kontur_device(public_key) values ('VERIFIED_PUBLIC_KEY_HEX');`. Replace only the placeholder. Never insert a private key, grant self-enrollment or overwrite another device. Check that the registered owner can read and lock again, with a second unauthenticated client denied.
9. Create the smallest [agent profile](../docs/Agents.md), compare its preview with a real client, pause it and require a fresh query to fail. Check that no other profile gained access. In the UI check the source's last successful import, coverage and exceptions separately from the scheduler.

## Operating limits

The on-demand owner functions and the scheduled collector use the same ledger version. The schedule wakes the engine even when no sources are due. Enable Banking collection requires a registered application, supported institution and valid consent. PDF review and optional mail or PayPal enrichment require separate setup. No payment tools are included. Stale, available-only or ambiguous data must remain marked.

Keep Vault, the registered callback, account identities, bank consents and encrypted state together. Never copy them into a source distribution. Rebuilding for another project cannot transfer a bank authorization. For upgrades, test the migration on a synthetic fixture and verify reader scopes, device continuity and the prior version's rollback path before touching the service. Do not point the fresh-install template at a real existing installation.

## Remote MCP

The same Edge Function also serves `/functions/v1/finance/mcp?forceFunctionRegion=eu-central-1`. This is a separate [Streamable HTTP](https://modelcontextprotocol.io/specification/latest/basic/transports) endpoint for server-side clients with a per-profile bearer. The private site's own plugin route remains separate. There is no public tool listing, OAuth flow, browser CORS session, payment tool, extra scheduler or third-party relay. See [client setup](../docs/Agents.md). The template needs no new database objects for this transport.

The key is copied once in the private UI. Every read checks the current account bindings, tool and optional fields, expiry and revision through the shared reader. Discovery, initialization, supported notifications and pings also charge the read budget as tool listings. Caps are 40 calls per minute and 400 per rolling day per profile, with a shared cap of 1,200 per rolling day. Invalid requests can still consume platform invocations. Monitor the existing [Supabase allowance](https://supabase.com/docs/guides/platform/manage-your-usage/edge-function-invocations). Regional routing [pins the function](https://supabase.com/docs/guides/functions/regional-invocation), while an authorized client can process its results elsewhere.

After deployment verify that an empty POST without authorization returns 401 with no data and a GET returns 405. Confirm that an unrelated Origin is denied. The local service test exercises a temporary synthetic reader, a redacted query, misuse of a verifier and revocation. Run `deno test --node-modules-dir=none --no-lock edge/remote_mcp_test.ts` for transport-only fixtures. Complete a real positive test only with a deliberate owner grant. If a provider does not support a personal bearer, use the manual comparison or a supported client.
