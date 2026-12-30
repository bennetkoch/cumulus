# Build Cumulus

Use a clean checkout with no private ledger, production project, provider keys or real statement files. Commands begin at the repository root. Node 24 works across the JavaScript packages. Use Deno 2 with the supplied lockfile, Python 3.9+, a current Xcode with Swift 6, and Git.

## Mac

```sh
cd app
swift build --product Kontur
.build/debug/Kontur --mcp < ../api/demo.ndjson
swift test -j 3
scripts/build-mac.sh
APP="$(cat .build/product-path)"
codesign --verify --deep --strict "$APP"
```

The script creates a local ad-hoc signed application in a fresh staging directory. The application name is Cumulus. The internal executable is Kontur. Open the bundle directly for development without replacing a downloaded copy. Use a disposable macOS account for integration tests involving local files or Keychain. A developer build does not carry the release signing identity, team secrets or an Apple notarization ticket.

## iPhone

1. Open [KonturPhone.xcodeproj](../app/Phone/KonturPhone.xcodeproj) in Xcode. It references the package in the parent app directory.
2. Choose scheme **KonturPhone** and a recent iPhone simulator with iOS 17 or later. Run the app and choose the sample. The UI defaults to English. Switch to German in the app.
3. For a physical device, select your own development team and a unique bundle identifier in a private checkout. Use development provisioning and follow Apple's device trust instructions. StoreKit requires a matching configuration. Don't commit provisioning changes or claim the official bundle ID.
4. Run `app/scripts/check-phone.sh` on macOS to compile the Debug simulator and unsigned Release device variants in a temporary directory.

Both apps support a self-hosted server selected in the UI without build-time credentials. For managed distribution only, `CUMULUS_CLOUD_URL` and `CUMULUS_PUBLIC_KEY` are optional build inputs. Supply only an approved HTTPS origin and a public client value. The default build leaves managed registration unavailable.

## Cross-platform tools

```sh
npm ci --ignore-scripts
npm test
npm run test:edge
node --test journal/test.mjs journal/bridge.test.mjs
node journal/build.mjs --check
python3 scripts/render-site-de.py --check
```

The [test matrix](testing.md) covers the local Auth and database lab, native UI and store checks. Use [the guide](self-hosting.md) for your own backend. The repository has no automatic deployment to a user database.

To exercise the shared Swift logic without Apple hardware, see the [Linux Swift checks](../tests/portable/). The optional `--services` run starts a local Auth and REST stack and checks two sessions against synthetic data.

## Self-hosting assistant

The public SQL editor path and the CLI use the same transactional installer. `node scripts/assemble-setup.mjs` compares all files with the pinned migration and catalog. Keep applied migrations immutable. The setup wrappers check for an empty project and validate the result before commit. Both dashboard statements use the hosted Storage schema. The CLI’s direct Postgres preflight supports compatible instances without Storage. The installer checks both Storage tables whenever that schema exists.

Run `node scripts/assemble-setup.mjs --write` and then `python3 scripts/render-setup.py` after reviewing any generator changes. Review the generated SQL and both languages. Run the onboarding tests and the real local integration harness before publishing. Never embed credentials or contact user projects from the static page. File digests catch accidental differences between the page and the SQL. They cannot defend against an untrusted host. Verify against a checkout you trust.

## Website and assets

The landing page uses HTML, CSS, JavaScript and self-hosted assets. Edit `index.html` and its German text attributes, then regenerate `de/index.html` with `python3 scripts/render-site-de.py`. For the privacy, support, legal and sitemap routes, edit [site-copy.json](../scripts/site-copy.json) and run `python3 scripts/render-guides.py`. Run `node journal/build.mjs` after editing the reader template. Preview the public files locally with a loopback server on a clean checkout. Do not serve a directory with personal files or an installed production configuration.

```sh
python3 -m http.server 8080 --bind 127.0.0.1
```

The design source in [design/figures](../design/figures/) builds the display figures with C++17, Node and pinned Python dependencies. To change them, create a Python virtual environment, install `requirements.txt` and run `npm ci` there before `bash build.sh`. Check the native and web outputs, the separate owner-service asset integrity manifest and the contrast of the rendered amounts. Normal app builds use the checked-in font.

## Release archives

Run `python3 scripts/audit.py --history` with Gitleaks 8.30.1 on a complete clone. After the [manual review](../CONTRIBUTING.md), a clean Git commit and an unused path outside the checkout are required for reproducible packaging.

```sh
python3 app/scripts/archive.py ../Cumulus-source.zip
```

The archive uses the exact Git blobs, fixed timestamps, POSIX modes, a commit identifier and no compression. It does not include generated caches, credentials or untracked files. Re-run with another unused path and compare SHA-256. This reproducibility claim applies to the source ZIP. Signatures, provisioning and notarization metadata make a distribution binary a separate artifact.
