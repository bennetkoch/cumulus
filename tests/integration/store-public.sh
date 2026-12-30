#!/usr/bin/env bash
# Optional public sample check, never a request to an App Store API.
# Usage: npm run test:store-fixtures
set -euo pipefail
umask 077
cd "$(dirname "$0")/../../supabase/functions"
for cmd in curl deno mktemp; do
  command -v "$cmd" >/dev/null || { echo "Missing $cmd" >&2; exit 2; }
done
fixtures=$(mktemp -d /tmp/cumulus-fixtures-XXXXXXXX)
trap 'rm -rf -- "$fixtures"' EXIT
base="https://raw.githubusercontent.com/apple/app-store-server-library-node/b29d9f898b6614aa78fc445f6bad3836f49df199/tests/resources"
download_apple_fixture() {
  curl --disable --proto '=https' --max-filesize 32768 --max-time 45 --retry 1 \
    -fsS "$1" -o "$fixtures/$2"
}
download_apple_fixture "$base/certs/testCA.der" testCA.der
for example in testNotification transactionInfo renewalInfo; do
  download_apple_fixture "$base/mock_signed_data/$example" "$example"
done
for label in G2 G3; do
  download_apple_fixture "https://www.apple.com/certificateauthority/AppleRootCA-$label.cer" "$label.cer"
done
deno run --config=./deno.json --cached-only --frozen --deny-net --no-prompt \
  --allow-env=USER,USERNAME,NODE_PG_FORCE_NATIVE --allow-read="$fixtures" \
  ../../tests/integration/store-public.ts "$fixtures"
