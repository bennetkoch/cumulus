# Test the shared Swift code on Linux

You can check the calculations, encrypted document format, setup files, sample MCP transport and actual client API before opening Xcode. Use a disposable checkout. All accounts, imports, keys and credentials are synthetic. There is no signing, bank access, hosted project, real email or paid AI endpoint.

## Run

Use an unprivileged x86-64 Linux account, Swift 6.2–6.4, Git, Python 3.9+ and Node.js 22+. The development profile was exercised on Debian 13 with Swift 6.4.3. Allow space for a temporary build, a C++ compiler and the Swift toolchain's normal prerequisites. Run from the repository root.

```sh
npm ci --ignore-scripts --no-fund --no-audit
python3 tests/portable/check.py
```

By default the command fetches two public Apple repositories from GitHub over HTTPS. It verifies both commit IDs before SwiftPM runs and uses local package dependencies. For an offline run after installing the Node dependencies, pass `--dependencies /path/to/checkouts`. The folder must contain Git checkouts called `swift-crypto` and `swift-asn1` with the exact commits in [check.py](check.py). The runner fetches those commits into a temporary directory, ignoring working-copy changes. Use `--jobs 1` on a smaller machine.

To include the two device sync tests, install the [loopback prerequisites](../../docs/testing.md#2-real-local-database-auth-rest-and-email) and keep ports 56286–56290 free. Run this instead of the default command. Do not start a second service lab at the same time.

```sh
python3 tests/portable/check.py --services
```

The service run creates PostgreSQL, Supabase Auth, a local mail sink and PostgREST for this invocation. It verifies account boundaries and has the Swift client sign in twice, observe an unchanged version, receive a newer encrypted document, refuse an obsolete write and verify logout and erasure. All temporary credentials and test databases are disposable. No server configuration or secrets are accepted.

## Move a workspace between hosts

Add `--move` with a prewarmed Deno cache for the optional managed router. Use Deno 2.9.10 and a fresh cache. Only the cache preparation fetches the public dependencies. The Deno child runs with the frozen lockfile, a loopback-only network allowance, no file access grant and a short list of environment variables.

```sh
export DENO_DIR="$(mktemp -d)"
(cd supabase/functions && deno cache --frozen managed.ts)
python3 tests/portable/check.py --services --move "$DENO_DIR"
```

The [transfer test](../../app/Tests/KonturCoreTests/CumulusMoveTests.swift) runs the same five phases as the Mac test. It moves a personal export through three separate installations created one at a time. The first is self-hosted. The middle installation runs in managed Sandbox mode. The third is a fresh self-hosted account. The test uses private temporary files and a local pipe for one fictional backup and its disposable key. Never supply a real backup.

The middle phase routes the Swift client's HTTP calls through [the actual gateway](../../supabase/functions/_shared/gateway.ts) with a different temporary public key. The only configured upstream goes back to the local Auth and REST lab. The harness counts successful routes without recording addresses, headers, IDs, login codes or payloads. The test uses a simulated post-verification entitlement change. It makes no Apple requests and exercises no payment, StoreKit UI or live provider.

The first managed client cannot upload before a grant. The next one uploads an encrypted workspace and a second client opens it. After revocation, with gateway registration paused, an existing member can sign in, retain a local edit, export it and close the account. The test restores that edit on the last server. Each installation checks that deletion removed the account, sessions, refresh tokens, membership and workspace. The middle one also checks the purchase binding.

## Scope

- [project.py](project.py) stages selected application and test sources in a new private directory. It maps CryptoKit imports to Apple's Swift Crypto, brings in FoundationNetworking and CoreFoundation as needed and uses the Linux mutex in the language preference. The source profile omits views, file-picker APIs, Combine observation and Apple-only default initializers. The controller and encrypted file actor require an injected directory, ephemeral key and explicit test authorization. The actor keeps file locking, permissions and generation checks through Glibc. Backup exclusion flags and system key storage remain Apple-only.
- The [loopback transport](Loopback.swift) keeps the application's request construction and target validation. Its HTTP implementation accepts only the local test port. Linux checks response length after buffering. Apple's streaming limit, app sandbox, TLS and redirect behavior still need native verification.
- Swift tests exercise both directions of the Finanze and Open Banking Rails file examples, the encrypted host rescue format, a PGlite session policy fixture, import rules, journal selection, transfer detection, planning, language and agent grants. The offline run verifies that exactly three service-dependent methods were deferred. With services enabled it defers only the cross-host test. With the move option that method must then pass independently in every phase. Skipping any other case fails the run.
- [SampleMCP](SampleMCP.swift) runs the built-in household only. The [contract check](../integration/mcp.mjs) compares it with the published examples. [BackupProbe](../integration/BackupProbe.swift) checks personal and host rescue files through Web Crypto and back into Swift, plus one-account journal parity.
- Three Apple-only suites remain out of scope. Use [the native matrix](../../docs/testing.md#3-apple-clients) for secure key storage, owner authorization, platform networking, app lifecycle, StoreKit and UI. These checks do not build, distribute or sign an Apple or Linux client.

The runner uses SwiftPM's native build system to keep XCTest discovery and executable paths consistent across the supported compilers. This build-system option is deprecated in Swift 6.4. Recheck discovery before raising the upper version bound. See the [dependency terms](../../THIRD_PARTY.md).
