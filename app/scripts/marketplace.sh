#!/bin/bash
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
dest=$1
binary=$2
test -f "$binary"
mkdir -p "$dest/.agents/plugins" "$dest/plugins/kontur/bin" "$dest/plugins/kontur/skills/optimize-money"
cp plugin/.agents/plugins/marketplace.json "$dest/.agents/plugins/"
cp plugin/plugin.json plugin/mcp.json "$dest/plugins/kontur/"
cp plugin/skills/optimize-money/SKILL.md "$dest/plugins/kontur/skills/optimize-money/"
cp "$binary" "$dest/plugins/kontur/bin/Kontur"
chmod 755 "$dest/plugins/kontur/bin/Kontur"
