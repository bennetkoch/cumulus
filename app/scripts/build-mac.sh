#!/bin/bash
set -euo pipefail
umask 077
export COPYFILE_DISABLE=1
cd "$(dirname "$0")/.."
root=$PWD
mkdir -p .build
stage=$(mktemp -d "${TMPDIR:-/tmp}/Kontur-package.XXXXXXXX")
app="$stage/Cumulus.app"
resources="$app/Contents/Resources"
mkdir -p "$app/Contents/MacOS" "$resources" "$stage/Kontur.iconset"
swift build --configuration release -j 3 --product Kontur \
    -Xswiftc -gnone \
    -Xswiftc -file-prefix-map -Xswiftc "$root=."
binary="$stage/Kontur"
cp .build/release/Kontur "$binary"
chmod 755 "$binary"
strip -S -x "$binary"
codesign --force --sign - --identifier local.kontur.companion --timestamp=none "$binary"
if LC_ALL=C grep -aqF '/Users/' "$binary"; then
    echo 'Build unexpectedly contains a home directory. Stopping.' >&2
    exit 1
fi
cp "$binary" "$app/Contents/MacOS/Kontur"
cp packaging/Info.plist "$app/Contents/Info.plist"
# Managed deployments are opt-in build inputs. Never use service credentials.
if [[ -n "${CUMULUS_CLOUD_URL:-}${CUMULUS_PUBLIC_KEY:-}" ]]; then
    [[ "${CUMULUS_CLOUD_URL:-}" =~ ^https://[a-z0-9.-]+$ ]]
    [[ "${CUMULUS_PUBLIC_KEY:-}" =~ ^sb_publishable_[0-9A-Za-z_-]{10,160}$ ]]
    plutil -insert CumulusCloudURL -string "$CUMULUS_CLOUD_URL" "$app/Contents/Info.plist"
    plutil -insert CumulusPublishableKey -string "$CUMULUS_PUBLIC_KEY" "$app/Contents/Info.plist"
fi
cp bank/callback.html "$resources/callback.html"
cp packaging/KonturSky.webp "$resources/KonturSky.webp"
cp packaging/CumulusFigures.ttf "$resources/CumulusFigures.ttf"
for mood in cumulus cirrus stratus nimbus; do
    cp "packaging/cloud-$mood.webp" "$resources/cloud-$mood.webp"
done
cp supabase/migrations/*_kontur_snapshots.sql "$resources/setup.sql"
swift packaging/Icon.swift "$stage/Kontur.iconset"
iconutil -c icns "$stage/Kontur.iconset" -o "$resources/Kontur.icns"
scripts/marketplace.sh "$resources/KonturMarketplace" "$binary"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict --deep "$app"
plutil -lint "$app/Contents/Info.plist"
printf '%s\n' "$app" > .build/product-path
printf 'Built %s\n' "$app"
