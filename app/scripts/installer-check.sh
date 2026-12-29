#!/bin/bash
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
test -e "$1/.agents/plugins/marketplace.json"
lab=$(mktemp -d "$PWD/.build/installer-test.XXXXXXXX")
mkdir -p "$lab/home/.codex" "$lab/tmp" "$lab/Probe.app/Contents/MacOS" "$lab/Probe.app/Contents/Resources"
touch "$lab/home/.kontur-disposable"
cp -R "$1" "$lab/Probe.app/Contents/Resources/KonturMarketplace"
cp packaging/Info.plist "$lab/Probe.app/Contents/Info.plist"
swiftc Sources/Kontur/LocalPlugin.swift scripts/InstallerProbe.swift -o "$lab/Probe.app/Contents/MacOS/Kontur"
cd "$lab"
# Allow writes to the isolated folder only. No network. Never run this probe unsandboxed.
policy='(version 1) (allow default) (deny network*) (deny file-write*) (allow file-write* (subpath (param "TEST_ROOT")) (literal "/dev/null"))'
/usr/bin/sandbox-exec -D TEST_ROOT="$(pwd -P)" -p "$policy" /usr/bin/env -i \
    HOME="$lab/home" CODEX_HOME="$lab/home/.codex" CFFIXED_USER_HOME="$lab/home" \
    KONTUR_INSTALL_LAB="$lab/home" TMPDIR="$lab/tmp/" PATH="/usr/bin:/bin:/usr/sbin:/sbin" \
    "$lab/Probe.app/Contents/MacOS/Kontur"
test -s "$lab/home/.codex/config.toml"
