# Test the shared Swift code on Linux

You can check the calculations, encrypted document format, setup files, sample MCP transport and actual client API before opening Xcode. Use a disposable checkout. All accounts, imports, keys and credentials are synthetic. There is no signing, bank access, hosted project, real email or paid AI endpoint.

## Run

Use an unprivileged x86-64 Linux account, Swift 6.2–6.4, Git, Python 3.9+ and Node.js 22+. The development profile was exercised on Debian 13 with Swift 6.4.3. Allow space for a temporary build, a C++ compiler and the Swift toolchain's normal prerequisites. Run from the repository root.

```sh
npm ci --ignore-scripts --no-fund --no-audit
python3 tests/portable/check.py
```

By default the command fetches two public Apple repositories from GitHub over HTTPS. It verifies both commit IDs before SwiftPM runs and uses local package dependencies. For an offline run after installing the Node dependencies, pass `--dependencies /path/to/checkouts`. The folder must contain Git checkouts called `swift-crypto` and `swift-asn1` with the exact commits in [check.py](check.py). The runner fetches those commits into a temporary directory, ignoring working-copy changes. Use `--jobs 1` on a smaller machine.

To cover the final two-device test, install the [loopback prerequisites](../../docs/testing.md#2-real-local-database-auth-rest-and-email) and keep ports 56286–56290 free. Run this instead of the default command. Do not start a second service lab at the same time.

```sh
python3 tests/portable/check.py --services
```

The service run creates PostgreSQL, Supabase Auth, a local mail sink and PostgREST for this invocation. It verifies account boundaries and has the Swift client sign in twice, observe an unchanged version, receive a newer encrypted document, refuse an obsolete write and verify logout and erasure. All temporary credentials and test databases are disposable. No server configuration or secrets are accepted.

## Scope

- [project.py](project.py) stages selected application and test sources in a new private directory. It maps CryptoKit imports to Apple's Swift Crypto, brings in FoundationNetworking and CoreFoundation as needed and uses the Linux mutex in the language preference. The CSV exporter, setup model, localization helper and sync decision logic come from the Apple sources without views, file-picker APIs or key storage.
- The [loopback transport](Loopback.swift) keeps the application's request construction and target validation. Its HTTP implementation accepts only the local test port. Linux checks response length after buffering. Apple's streaming limit, app sandbox, TLS and redirect behavior still need native verification.
- Swift tests exercise both directions of the Finanze and Open Banking Rails file examples, the encrypted host rescue format, a PGlite session policy fixture, import rules, journal selection, transfer detection, planning, language and agent grants. The offline run expects a single explicit skip for local Auth. The service run requires zero skips.
- [SampleMCP](SampleMCP.swift) runs the built-in household only. The [contract check](../integration/mcp.mjs) compares it with the published examples. [BackupProbe](../integration/BackupProbe.swift) passes an ephemeral encrypted backup and key to Web Crypto over pipes, then restores the byte-identical JSON in Swift.
- Five Apple-only suites remain out of scope. Use [the native matrix](../../docs/testing.md#3-apple-clients) for secure key storage, owner authorization, server moves, app lifecycle, StoreKit and UI. These checks do not build, distribute or sign an Apple or Linux client.

The runner uses SwiftPM's native build system to keep XCTest discovery and executable paths consistent across the supported compilers. This build-system option is deprecated in Swift 6.4. Recheck discovery before raising the upper version bound. See the [dependency terms](../../THIRD_PARTY.md).
