#!/usr/bin/env bash
# Run as "bash tests/integration/backup-mac.sh" on a Mac.
set -euo pipefail
umask 077
cd "$(dirname "$0")/../.."
test "$(uname -s)" = Darwin
test "$#" = 0
node -e 'if (Number(process.versions.node.split(".")[0]) < 22) process.exit(2)'
swift build --package-path app --target KonturCore -j 2
out=$(swift build --package-path app --show-bin-path)
lab=$(mktemp -d "$out/cumulus-backup.XXXXXXXX")
swiftc -parse-as-library -I "$out/Modules" "$out"/KonturCore.build/*.swift.o \
  tests/integration/BackupProbe.swift -o "$lab/probe"
"$lab/probe"
