#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
d="$(mktemp -d "${TMPDIR:-/tmp}/cumulus-figures.XXXXXXXX")"
trap 'rm -rf -- "$d"' EXIT
mkdir -p "$d/small"
"${CXX:-c++}" -std=c++17 -ffp-contract=off -O3 numerals.cpp -o "$d/draw"
"$d/draw" "$d" >"$d/metrics.tsv"
"$d/draw" "$d/small" small > "$d/small/metrics.tsv"
cmp "$d/metrics.tsv" "$d/small/metrics.tsv"
node pack.cjs "$d"
python3 font.py "$d"
for location in ../../app/packaging ../../app/Phone/Reader; do
  cp "$d/CumulusFigures.ttf" "$location/CumulusFigures.ttf"
done
for location in ../../assets ../../app/Web/fonts ../../app/Service/phone/fonts; do
  cp "$d/CumulusFigures.woff2" "$location/cumulus-figures.woff2"
done
echo 'Rebuilt the native and browser fonts. Verify and update the Service asset manifest.'
