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
personal="$dest/plugins/cumulus-workspace"
mkdir -p "$personal/bin" "$personal/skills/cumulus-workspace"
cp plugin/workspace/{plugin,mcp}.json "$personal/"
cp plugin/workspace/skills/cumulus-workspace/SKILL.md "$personal/skills/cumulus-workspace/"
cp "$binary" "$personal/bin/Kontur"
chmod 755 "$personal/bin/Kontur"
