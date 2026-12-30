# Third-party materials

The [Apache-2.0 license](LICENSE) covers project-authored work. The following items retain separate terms. The repository does not grant rights to third-party trademarks, services or credentials.

## Included fonts and images

| Material | Origin and notice |
| --- | --- |
| Inter | Copyright 2020 The Inter Project Authors. [SIL Open Font License 1.1](assets/inter-OFL.txt). Also included alongside the app's web fonts. |
| Sora | Copyright 2019 The Sora Project Authors. [SIL Open Font License 1.1](app/Web/fonts/sora-OFL.txt). The owner-service web bundle includes the same notice. |
| Cumulus Figures | Project display font. See [numeral renderer and font build](design/figures/) for the source and generator. |
| Cumulus visual assets | The project's own identity, illustrations and synthetic product captures. No financial institution or design studio endorses the project. Platform UI may appear in app screenshots. |

Apple platforms supply SwiftUI, CryptoKit, LocalAuthentication, StoreKit, system fonts and system symbols at runtime. Apple SDKs, signing identities, certificates and OS font files are not redistributed as dependencies here. Apple, GitHub, Supabase, Codex, Finanze, Open Banking Rails and other names identify the relevant platform, data format or service.

## Dependencies fetched by the developer

The repository pins package versions and integrity metadata. Package managers install code under each upstream license. The lockfiles list the resolved trees. Do not copy node_modules, local caches, frameworks or signing material into a release.

- The optional [Linux Swift checks](tests/portable/) use [Swift Crypto 5.4.0](https://github.com/apple/swift-crypto/tree/df01f95c89b1e93435419ed15ffd51c9d98293db) and [Swift ASN.1 1.8.1](https://github.com/apple/swift-asn1/tree/298eca20ac3bff311aea140d21ee221f1cc04460), both Apache-2.0. Review the additional BoringSSL and third-party notices shipped with Swift Crypto before redistributing binaries. The temporary packages are fetched separately and are absent from our Apple builds and source archives.
- [Root Node packages](package-lock.json) include node-postgres (MIT) and PGlite (Apache-2.0). Tests run against an embedded database or separately installed PostgreSQL, Supabase Auth and PostgREST.
- The [Linux integration test](tests/integration/linux.sh) fetches the official [Supabase CLI](https://github.com/supabase/cli) 3.8.0 (MIT) from npm. It verifies the archive and executable before use. The Cumulus source and app archives contain no copy of that binary.
- [MCP SDK](app/sdk/package-lock.json) and [verification tooling](app/scripts/package-lock.json) use Model Context Protocol packages, including the SDK under MIT. The Swift runtime implements its local interface separately.
- [Managed functions](supabase/functions/deno.lock) import Apple's App Store Server Library and node-postgres. The verifier fetches the public Apple roots at runtime and verifies pinned fingerprints. Apple service access is governed by Apple's terms. The optional [signature check](tests/integration/store-public.sh) downloads public samples from [Apple's MIT-licensed test suite](https://github.com/apple/app-store-server-library-node/blob/b29d9f898b6614aa78fc445f6bad3836f49df199/LICENSE.txt) and public certificate files into a temporary directory. They are not included in this repository.
- [Owner service](app/Service/) imports postgres.js, unpdf and PostalMime separately. Its [development lockfile](app/Service/package-lock.json) includes PDF.js and PGlite. Live provider integrations may require a separate authorized agreement.
- [Design tooling](design/figures/package-lock.json) uses sharp (Apache-2.0) and platform packages including libvips under LGPL terms. These are build tools. This tree ships neither their native libraries nor a bundled toolchain. Python packages used to generate the font are [pinned separately](design/figures/requirements.txt).

For a derivative distribution, review any additional runtime code or compiled libraries you package, include their licenses and fulfill applicable source and relinking obligations. Keep attribution with subsets and inline fonts. The official project license does not confer access to the managed service, a bank API, or someone else's data.
