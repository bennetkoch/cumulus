# Verification matrix

Use disposable fixtures. No CI job needs a bank account, production Supabase project, real inbox, Apple account, AI key or live card. The server tests deliberately create and remove dummy accounts and must only run on the loopback lab they provision.

## 1. Portable checks

Use Node 24, Python 3.9+, Git and Deno 2.9. Run from the repository root.

```sh
npm ci --ignore-scripts
npm test
npm run test:edge
node --test journal/test.mjs journal/bridge.test.mjs
node journal/build.mjs --check
node scripts/assemble-setup.mjs
python3 scripts/render-setup.py --check
python3 scripts/render-site-de.py --check
python3 scripts/render-guides.py --check
python3 scripts/check-site.py
python3 scripts/check-docs.py
```

These cover catalog consistency, self-hosted and managed policies in local Postgres WASM, installer behavior, pricing, mocked receipt and gateway boundaries, journal parsing, export adapters, generated files and links. npm and Deno need the package registry on first use. The tests don't authenticate to a production tenant.

### Agent replies in the offline app

From the repository root, run `python3 app/scripts/web-pack.py --check` to verify that the [public offline sample](../sample/index.html) matches the browser source. Generate a fresh file with `python3 app/scripts/web-pack.py new-sample.html`, compare it, then use it to update `sample/index.html`. The shipped page includes the same scripts, styles, typefaces and font licenses as the offline file.

Build the Mac binary with `swift build --package-path app`. Run `node app/scripts/check-boards.mjs app/.build/debug/Kontur` with Node 24 or newer. This runs three fresh, fictional MCP sessions. It checks the exposed summary, dashboard definitions, monthly observations and the difference between spending-only and income-enabled questions. It also checks malformed drafts and protected categories.

For browser tests, use an environment with Playwright, Chromium and WebKit. Set `CHROMIUM_PATH` and `WEBKIT_PATH` if the corresponding executables are outside Playwright's cache. From `app/`, run `python3 scripts/web-pack.py .build/Cumulus-Web.html` with an unused output path, then `node scripts/test-web.cjs .build/Cumulus-Web.html`. This opens a local file, denies network requests and tests both languages, mobile widths, inert text, goal history, export and removal.

### Offline hosting worksheet

Use the [pricing instructions](pricing.md) to create the file. With Playwright installed, run `node tests/browser/planner.cjs chromium ../Cumulus-Cloud.html` and repeat with `webkit`. The test first compares the entire file to the build from the current source, then checks the rendered results against the command-line formulas, including the gross price ceiling, missing quotes, limits, language changes and reset. Set `CUMULUS_AXE=1` with axe-core installed for the Chromium accessibility checks.

### Swift on Linux

After the Node install, `python3 tests/portable/check.py` builds an isolated test package from the [shared sources](../app/Sources/KonturCore/). The [Linux instructions](../tests/portable/) explain dependency pins and platform differences. Use `--services` for both Swift sync tests on the local backend described below. `--services --move /path/to/deno-cache` also runs the transfer through the managed gateway with an already warmed dependency cache. Keep the existing Xcode and native Apple checks.

### Independent backup reader

Build the [standalone reader](../recovery/README.md) locally. The Node suite covers both authenticated file formats, key selection, version and size limits and invalid headers. The browser runs compare the complete download with the original bytes, check a single-account journal, hide labels, reset consent on account changes and reject a simulated hosted page. The separate [macOS probe](../tests/integration/BackupProbe.swift) checks an actual CryptoKit export, a synthetic single-workspace recovery through the host code, native re-imports and single-account classification against Swift. Run the Node install above first. Keep these results distinct when qualifying a release.

### Dedicated host check

The [policy suite](../tests/policies.test.mjs) runs the [catalog review](operations.md#dedicated-host-check) for both modes in a local Postgres WASM fixture. It changes one condition at a time inside a rolled-back transaction. Cases cover policies, role inheritance, grants to a third party, additional relations, missing foreign keys, publications, triggers and Storage. It checks the expected reason for every hold and a clean result after rollback. It also checks the operator command for invalid input and redaction.

The real loopback lab runs the SQL directly in a read-only transaction and independently exercises the command as a child process before starting the API. A dedicated self-hosted, managed or Sandbox fixture must match. A managed fixture with a separate synthetic owner application must return `HOLD` even if that installation passes its own structural checks. The host command never applies the installer.

### Self-hosting guide

The [browser test](../tests/browser/setup.cjs) serves a fixed set of static files on a random loopback port. It visits the English and German guides, exercises both setup paths and tests the fallback for browsers without clipboard access. It verifies that a mismatched installer stays blocked. The test clipboard exists only in memory. No SQL runs in the browser.

Install Playwright and axe-core in a separate tools directory. Expose its node_modules via NODE_PATH, install the matching Chromium and WebKit runtimes and run

```sh
CUMULUS_AXE=1 node tests/browser/setup.cjs chromium
node tests/browser/setup.cjs webkit
```

Set CUMULUS_SETUP_CAPTURES to an empty output directory outside the repository for screenshots. The browser checks are optional on headless build hosts. The [Postgres tests](../tests/onboarding.test.mjs) run with `npm test` and include rollback, rechecks, stale project selection, reused projects and partial SQL selection. For changes to the installer, rerun both browser checks and the real Auth lab below.

### Supabase CLI transport

The optional Linux x86-64 [CLI lab](../tests/integration/cli.mjs) uses the pinned official 3.8.0 binary on a disposable loopback database. The Linux job verifies the package digest and the lab verifies the executable digest. For a manual run, point `CUMULUS_TEST_CLI` at the extracted Linux binary and use the integration prerequisites below. There is no hosted project login, and the test fails before using an unrecognized executable.

The harness intercepts the tool invocation from the real installer, asserts all arguments and replaces the fictional reference with a local database URL before executing Supabase. It switches between user JSON and the agent warning envelope. It checks refusal with an existing Storage bucket, read-only checks, noninteractive cancellation, one installation and safe reuse. It then runs the existing Auth and REST suite on the same host. This tests the prepared-query path. The hosted Management API transport and a real dashboard session need a separate approved project.

### Offline journal

Use the same Playwright installation to test the [standalone reader](../tests/browser/journal.cjs) directly from a local file.

```sh
node tests/browser/journal.cjs chromium
node tests/browser/journal.cjs webkit
```

The test opens the fictional Open Banking Rails and Finanze files through the file picker. It checks hidden names, explicit classification, undo, download, duplicate rejection and the exact monthly totals after reopening the export. Both browser contexts block HTTP and HTTPS and fail if either is attempted. Chromium also emulates an offline device. WebKit's offline emulation interferes with local file reads, so the WebKit check leaves file access enabled. Neither check establishes support for every browser or for the Files preview on a phone.

### Apple signature fixtures

The optional check uses the [test resources](https://github.com/apple/app-store-server-library-node/tree/b29d9f898b6614aa78fc445f6bad3836f49df199/tests/resources) from Apple's MIT-licensed App Store Server Library 4.0.0. Use a credential-free test shell with curl and Bash. Cache the locked Deno dependencies first. The script downloads the four pinned public fixtures and the official G2 and G3 certificates from the [Apple PKI](https://www.apple.com/certificateauthority/). It keeps them only for this check.

```sh
(cd supabase/functions && deno cache --config=./deno.json --frozen ../../tests/integration/store-public.ts)
npm run test:store-fixtures
```

During verification, Deno has no network permission. An isolated verifier for Apple's example app checks the supplied transaction, renewal and TEST signatures at signing time. It uses only the example issuer. A distinct verifier checks app identity. Cumulus loads its real pinned public roots and must reject the example transaction and notification. Test trust is never added to Cumulus. This does not check live certificate status, purchases or webhook delivery. The [operator instructions](../operator/apple/README.md#check-a-sandbox-notification-endpoint) cover the separate Sandbox checks.

## 2. Real local database, Auth, REST and email

Use a non-root account on a Unix-like host. Put PostgreSQL `initdb` and `postgres`, Supabase Auth as `gotrue`, PostgREST as `postgrest` and OpenSSL on PATH. Provide the vendor libraries required by the binaries. Versions exercised on Apple silicon include PostgreSQL 17, Supabase Auth 2.201.0 and PostgREST 18.0. Deno and its cached dependencies are needed for the writer path. The ordinary self-hosted run of `npm run test:integration` compares the UTF-8 response sizes of a full read and a version projection with a one-MiB synthetic Base64 payload. It checks both directions of tenant isolation and the winning version after competing edits. These are uncompressed JSON body sizes. The measurement excludes headers, TLS, status calls and actual provider billing.

Allocate free loopback ports 56286–56290. Run these commands **one at a time**.

```sh
npm run test:integration
npm run test:dedicated
npm run test:capacity
npm run test:writer
npm run test:reconcile
npm run test:restore
npm run test:native
npm run test:move
npm run test:phone
npm run test:phone -- --close-on-phone
```

| Command | Verifies |
| --- | --- |
| `test:integration` | Real setup CLI via `--pg`, public status and repeat install. Version-only reads, independent users on self-hosted and managed schemas, synthetic owner compatibility, row and column boundaries, session invalidation, revisions, backup recovery and deletion. |
| `test:capacity` | Four envelope sizes up to the application limit on two temporary installations. Tests reads, acknowledgements, metadata, deletion and isolation directly and through the managed gateway. |
| `test:dedicated` | Clean, distinct Production-mode and Sandbox-mode test installations. Uses synthetic local entitlements. Tests duplicate refunds, same-time and older updates, a newer reversal and the next revocation in signed-event order. |
| `test:reconcile` | [Sandbox recovery](../operator/apple/README.md) on loopback with two owners. Mocked Apple events, real TLS, all-or-nothing rollback, duplicate renewal, stale replay and readback. |
| `test:setup-cli` | Pinned Linux Supabase CLI, fresh local database, synthetic Storage, both JSON modes and one verified installation. |
| `test:writer` | Local TLS database, dedicated billing role and the Deno gateway. With database enrollment temporarily open, a paused gateway recognizes an existing member while a second verified user remains unregistered. Both users are then enrolled and tested for workspace isolation. No real Apple receipt or charge. |
| `test:restore` | With fictional users on self-hosted and managed Sandbox installations, stop all database clients, copy a closed PostgreSQL cluster and simulate a later logout, account deletion and managed refund. Restore to a new directory with Auth and REST offline. Reconcile those events before reconnecting, reject stale access and refresh tokens, and recover the other user's original document with a new email login. |
| `test:native` | macOS with Swift 6. Starts a disposable self-hosted backend, then runs the Swift device and transfer suites against it. Exercises two clients, lost writes, recovery keys and the Node-to-Swift rescue format. |
| `test:move` | macOS with Swift 6. Moves a fictional workspace from self-hosting to a managed test installation and back to a third independent project. Checks email sign-in, a second device, an agent dashboard and its earlier revision, revocation, offline edits, export and account deletion. While connected, it also copies the bundled owner report, waits through the automatic sync interval and verifies that the second client cannot see the change until a manual sync. Add `-- --through-gateway` after warming the frozen Deno cache to include the managed router. |
| `test:phone` | Starts a local self-hosted project. The shipping Swift controller on Mac uploads a sample entry. The iPhone UI signs in, opens it, adds a second entry, syncs and locks on restart. A fresh Mac profile verifies both entries and the plan, then deletes the test account. |
| `test:phone -- --close-on-phone` | Opens the Mac fixture on iPhone, signs in again and cancels the first deletion. After confirmation the phone must reopen at setup. The lab checks removal of the user, sessions, refresh tokens, encrypted document and membership. A separate account must still read its own unchanged document and sign in. |

The [iPhone round trip](../tests/integration/phone.mjs) needs Xcode, an installed iOS simulator and the same binaries as the other lab tests. Run it explicitly. It builds a separate Debug test target, provisions a fresh simulator and checks the XCTest summary. Only the test runner receives a one-time capability for an example.com identity on loopback. No test hooks are added to the release clients. Never upload test logs or result bundles with generated codes. Simulated unlocking cannot verify physical Face ID.

The Mac creates a dashboard through the same locked MCP server code after approving a test-only device. It revises a €60 limit to €50 before transfer. Check the phone shows €12.75, then €55.75 after adding a €43 entry and reopening. The Mac checks both versions of the limit and recomputes the provisional result when it pulls the new document. Only the test target drives the phone. The normal device unlock and keychain are outside this isolated check.

The [Linux job](../.github/workflows/checks.yml) runs the three platform-independent suites on every push to main and pull request. To repeat it after installing the Node dependencies, run `bash tests/integration/linux.sh` as a non-root user on Linux x86-64 with PostgreSQL and its contrib extensions, Node, Deno, curl, OpenSSL, tar and xz. The [script](../tests/integration/linux.sh) downloads the official Auth and PostgREST release archives, verifies both SHA-256 digests before extraction, and deletes its private tool directory on exit. The three native suites still require a Mac.

[The harness](../tests/integration/local.mjs) uses a temporary cluster, fresh test secrets, an isolated data directory and a loopback SMTP sink. It renders the [distributed email template](../supabase/templates/code.html) for both signup and returning users through Supabase Auth and verifies the English and German instructions and one usable numeric code. Only the synthetic recipient and code are kept for the test clients. It checks that the connected database belongs to the lab. The optional owner fixture is synthetic. The harness never needs `supabase link` or a production URL. A successful lab run doesn't verify a cloud provider's actual proxy, Auth configuration, quotas or email delivery.

### Measure the sync responses

Run `npm run test:capacity` with the same local prerequisites. This [size check](../tests/integration/capacity.mjs) uses random bytes of the same length as an encrypted document including its nonce and tag. It never uses a real file, bank connection, hosted project or live purchase. Actual native encryption and restoration have separate tests.

Example body lengths in bytes on the local managed route with the Deno gateway and PostgREST 18 were as follows. Timestamps, revision digits and service versions can change the last few bytes.

| Modeled document | CM1 text | Full read | Write response | Version only | Status |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 1,024 | 1,408 | 1,636 | 1,636 | 169 | 203 |
| 250,000 | 333,376 | 333,605 | 333,605 | 169 | 203 |
| 1,048,576 | 1,398,144 | 1,398,373 | 1,398,373 | 169 | 203 |
| 6,000,000 | 8,000,044 | 8,000,273 | 8,000,273 | 169 | 203 |

The direct route returned 161 bytes for status in this run. Both routes returned zero rows to a second user targeting the first user's data or metadata. Each write returns a full representation so the sender can verify the stored document. A cursor match avoids the full read on clients with conditional sync. Older clients still fetch the entire row.

Use these as body lengths for the local test only. HTTP overhead, compression, authentication, retries, gateway and database traffic, replication and backup transfers affect real usage. The reported relation size includes earlier row versions and index allocation in this short run. It is not a storage cost per user. Recheck upstream request limits and actual metering on an approved, independent host.

### Test streaming backup and single-owner rescue

`npm run test:capacity` also compares both backup formats using two accounts on each server. It checks refusal under a filtered database identity, after removing a workspace and after erasing an account.

For an optional larger run, give the isolated test directory at least 1.2 GiB of free disk and run `npm run test:backup-volume`. This [local exercise](../tests/integration/large-backup.mjs) creates 30 test identities through the loopback email sink and uploads 30 opaque full-size rows. It expects the compact job to refuse the group. It then invokes the streaming CLI with a 112 MiB V8 old-space limit to write and check the archive and extract three separate records. The limit covers V8 old space only. The process also uses native buffers and other memory. A fourth extraction must fail after deleting its source row. The cluster and all private fixtures are temporary.

These volume checks verify the transport, permissions and exact encrypted bytes. The [Swift tests](../tests/portable/README.md) separately open real backups with the device's recovery code. A full host restore is a different exercise described in [operations](operations.md).

## 3. Apple clients

The Apple job runs [the MCP contract check](../tests/integration/mcp.mjs) on its built Mac executable in sample mode. It compares the eight original tool schemas and the eleven-tool dashboard catalog, the public server version, both text and structured results, the example habit calculation and the 2025-11-25 and 2026-07-28 dialects. It also checks rejection of malformed calls and stream resynchronization after an oversized message. Separate Swift tests cover personal grants, expiry, date ranges and revocation.

To test local plugin registration, start with a trusted Mac build and a compatible signed desktop CLI. From the repository root in a logged-in macOS session run

```sh
market="$(cat app/.build/product-path)/Contents/Resources/KonturMarketplace"
node tests/integration/locked.mjs "$market/plugins/cumulus-workspace"
app/scripts/installer-check.sh "$market"
# Requires the compatible codex executable on PATH.
(cd app && scripts/test-install.sh "$market")
```

These checks use disposable homes. Do not interact with the brief status items. The first check starts both personal entry points and requires all eleven calls to fail while locked. The other checks verify the two installed plugins against their source and exercise removal. They do not prove availability inside a given ChatGPT account.

For the optional tunnel, `node tests/integration/chatgpt.mjs "$(cat app/.build/product-path)/Contents/MacOS/Kontur" /path/to/verified/tunnel-client` uses the pinned official client and a simulated service on loopback. Run it on a Mac with Xcode selected. No live OpenAI credentials are required.

```sh
cd app
swift test -j 3
scripts/build-mac.sh
scripts/check-phone.sh
scripts/verify.sh
```

The default Swift run skips integrations requiring the isolated lab, the separate legacy SQL harness or explicit interop. The verification script builds the SDK and owner-service fixtures in private scratch directories, exercises the older SQL path and MCP clients and packages a local Mac build. For local browser and companion UI checks, install Playwright and its WebKit and Chromium binaries in a disposable tool directory, expose Playwright to Node via NODE_PATH and run `scripts/verify.sh --web-test --menu-test`. Use a graphical macOS session. The menu test uses a separate home, no personal profile and denied network access.

Use a disposable simulator for both iPhone targets. From `app/` run

```sh
python3 scripts/test-iphone.py check
python3 scripts/test-iphone.py store
python3 scripts/test-iphone.py ui
```

The [iPhone workflow](../.github/workflows/iphone.yml) uses the standard Apple silicon `macos-26` runner by default. To exercise the Intel path, enable **Use an Intel runner** on a manual run. Both paths prefer Xcode 26.6, the release toolchain. The iOS 26.2 runtime supports the local StoreKit tests. The UI tests use the latest compatible runtime, such as 26.5. Building directly against a simulator UUID produced incompatible Swift modules on hosted runners with multiple architectures. The script now compiles the package and test host for a single architecture on the generic simulator, then runs the resulting plan on a newly created device. It uses the SDK and CPU of the selected Xcode installation and host. The script checks the XCTest result bundle for missing, skipped or failing tests, then removes only the simulator it created. The StoreKit suite uses Apple's local Xcode environment and a fictional product. It checks price, purchase, reading back the entitlement, refusal while signed out, cancellation through the paid period, expiry and refund. It avoids simulator runtimes 26.3 through 26.5 due to the [SKTestSession connection problem](https://developer.apple.com/documentation/ios-ipados-release-notes/ios-ipados-26_6-release-notes). If no supported runtime is installed, it stops without altering any device. Choose an installed iOS 26.6 or later runtime, or iOS 26.2. The `check` command tests runtime selection and result handling only.

A cold host can fail before the first screen opens. The runner permits one complete rerun on the same simulator if accessibility never initialized before any test, or if Xcode timed out launching the first UI case and **every other named case passed**. It preserves the first attempt separately and requires a complete, clean result on retry. A failed UI assertion, missing case, StoreKit failure or crash stops the suite.

The subscription test observes verified status updates as well as product snapshots. It must see the specific purchase start with automatic renewal enabled, then see renewal switch off while the same entitlement remains current. Explicit expiry and refund each have their own checks. No external Apple account or real purchase is involved.

For a manual iPhone UI test choose an installed simulator in Xcode. Run only `CumulusUITests` on a dedicated test simulator. For example, from app/ with a matching runtime installed,

```sh
xcodebuild test -project Phone/KonturPhone.xcodeproj -scheme KonturPhone \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro Max' \
  -parallel-testing-enabled NO -only-testing:CumulusUITests
```

With `CUMULUS_INTEROP=1`, Swift tests also review both fictional Finanze and Open Banking Rails fixtures, read the resulting CSV through the native importer, export the selected account as a personal journal and compare it with the independent JavaScript reader. They check each row, the monthly amounts and the exclusions. No request goes to either provider.

Check the sample, English/German navigation, dashboard preview and save, monthly goal history, income opt-in, month picker, invalid connection, explicit sharing, local entry and restart lock. The German welcome test launches at the largest accessibility text size. It checks that the enlarged wordmark occupies one line, with the working language control on its own row. Exercise a small phone as well as a large one. Scroll all the way through the lock, sync and agent screens. The Debug simulator fixture has an isolated scope and simulated authorization. It cannot establish real Face ID or physical-device security. The accessibility suite records system findings and measures rendered label pixels when the simulator reports low contrast on gradients. Inspect retained attachments and run manual VoiceOver, Dynamic Type, reduced transparency and high contrast checks. A passing numerical result alone doesn't prove universal accessibility.

## 4. Store and release gates

- `app/scripts/test-store-mac.sh` runs the local StoreKit configuration in a disposable Mac host. The `CumulusStoreTests` target is also available in the iOS project. SKTestSession uses simulated transactions. Verify purchases and restoration separately with Apple Sandbox, including the server notifications, before claiming that billing works in production.
- Rebuild from a fresh clone. Review every dependency and asset. Run `python3 scripts/audit.py --history` with a full Git history and Gitleaks 8.30.1. Review any change to the audit itself. Hash the [source archive](development.md#release-archives) twice and compare.
- On a distribution Mac build verify the bundle with `codesign --verify --deep --strict`, `spctl --assess --type execute` and `xcrun stapler validate`. Re-download the release anonymously and check it against the published digest. A local ad-hoc build cannot satisfy notarization checks.
- Keep real provisioning, export options with identifiers, certificates, account records, server secrets, private documents and test output outside the repository. A signed IPA alone does not verify TestFlight or App Review.
