#!/bin/bash
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
command -v swift >/dev/null
command -v node >/dev/null
command -v npm >/dev/null
node -e 'if (Number(process.versions.node.split(".")[0]) < 24) {console.error("Verification needs Node.js 24+");process.exit(1)}'
mkdir -p .build/client .build/screens
cp scripts/package.json scripts/package-lock.json scripts/client-check.mjs scripts/rls-check.mjs .build/client/
(cd .build/client && npm ci --ignore-scripts --no-fund --no-audit)
mkdir -p .build/kit/sdk
cp -R contract examples .build/kit/
cp sdk/*.mjs sdk/package{,-lock}.json .build/kit/sdk
cp -R sdk/tests .build/kit/sdk/
(cd .build/kit/sdk && npm ci --ignore-scripts --no-fund --no-audit && npm test)
service=$(mktemp -d "$PWD/.build/service.XXXXXXXX")
cp -R Service/{setup,phone,edge,server,tests} "$service/"
cp Service/{package.json,package-lock.json,source-map.json,prepare.mjs} "$service/"
(cd "$service" && npm ci --ignore-scripts --no-fund --no-audit && npm test)
node scripts/callback-check.mjs
KONTUR_SQL_TEST=1 swift test -j 3
swiftc -parse-as-library -I .build/debug/Modules .build/debug/KonturCore.build/*.swift.o scripts/SharedProbe.swift -o .build/shared-probe
node --experimental-strip-types scripts/check-shared.mjs
swiftc -parse-as-library -I .build/debug/Modules .build/debug/KonturCore.build/*.swift.o "$service/tests/Client.swift" -o .build/service-client
node --experimental-transform-types "$service/tests/native.mjs"
.build/debug/Kontur --verify-flow
python3 scripts/web-pack.py --check
node scripts/web-check.mjs
node scripts/check-boards.mjs .build/debug/Kontur
tmp_web="$(mktemp -d "$PWD/.build/preview.XXXXXXXX")"
python3 scripts/web-pack.py "$tmp_web/Kontur-Web.html"
node --experimental-transform-types Service/tests/demo.mjs "$tmp_web/Kontur-Agenten.html"
printf '%s\n' "$tmp_web/Kontur-Agenten.html" > .build/agents-path
if [[ "$*" == *--web-test* ]]; then
    node Service/tests/browser.cjs "$tmp_web/Kontur-Agenten.html"
    node scripts/test-web.cjs "$tmp_web/Kontur-Web.html"
fi
printf '%s\n' "$tmp_web/Kontur-Web.html" > .build/web-path
.build/debug/Kontur --preview .build/screens
mkdir -p .build/screens/shared
.build/debug/Kontur --preview-workspace .build/screens/shared
node .build/client/client-check.mjs .build/debug/Kontur
scripts/build-mac.sh
app=$(cat .build/product-path)
market="$app/Contents/Resources/KonturMarketplace"
test -x "$market/plugins/kontur/bin/Kontur"
codesign --verify --strict "$market/plugins/kontur/bin/Kontur"
test -x "$market/plugins/cumulus-workspace/bin/Kontur"
codesign --verify --strict "$market/plugins/cumulus-workspace/bin/Kontur"
cmp "$market/plugins/kontur/bin/Kontur" "$market/plugins/cumulus-workspace/bin/Kontur"
node .build/client/client-check.mjs "$market/plugins/kontur/bin/Kontur"
if [[ "$*" == *--menu-test* ]]; then
    # A developer may have a registered workspace. The UI probe has its own
    # temporary home, no profile and no network access.
    demo=$(mktemp -d "$PWD/.build/menu-test.XXXXXXXX")
    mkdir -p "$demo/home" "$demo/tmp"
    cp "$market/plugins/kontur/bin/Kontur" "$demo/Kontur"
    cat >"$demo/run" <<'SHELL'
#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
lab=$(pwd -P)
exec /usr/bin/sandbox-exec -p '(version 1) (allow default) (deny network*)' /usr/bin/env -i \
    HOME="$lab/home" CFFIXED_USER_HOME="$lab/home" TMPDIR="$lab/tmp/" PATH="/usr/bin:/bin:/usr/sbin:/sbin" \
    "$lab/Kontur" "$@"
SHELL
    chmod 700 "$demo/run"
    node .build/client/client-check.mjs "$demo/run" --menu-test
    node .build/client/client-check.mjs "$demo/run" --personal-test
fi
if [[ "$*" == *--installer-test* ]]; then
    scripts/installer-check.sh "$market"
    scripts/test-install.sh "$market"
fi
dest=$(dirname "$app")
ditto -c -k --norsrc --keepParent "$app" "$dest/Cumulus-Mac.zip"
ditto -x -k "$dest/Cumulus-Mac.zip" "$dest/unpacked"
codesign --verify --strict --deep "$dest/unpacked/Cumulus.app"
python3 scripts/check-handoff.py "$dest/unpacked/Cumulus.app/Contents/MacOS/Kontur"
printf 'Verified local archive %s\n' "$dest/Cumulus-Mac.zip"
