#!/bin/bash
# Use a new isolated home and disallow network. Never install into a real profile.
set -euo pipefail
umask 077
cli=$(command -v codex)
mkdir -p .build
lab=$(mktemp -d "$PWD/.build/cli-test.XXXXXXXX")
mkdir -p "$lab/home/.codex" "$lab/tmp"
cd "$lab"
sandboxed() {
    /usr/bin/sandbox-exec -D TEST_ROOT="$(pwd -P)" -p '(version 1) (allow default) (deny network*) (deny file-write*) (allow file-write* (subpath (param "TEST_ROOT")) (literal "/dev/null"))' /usr/bin/env -i \
        HOME="$lab/home" CODEX_HOME="$lab/home/.codex" CFFIXED_USER_HOME="$lab/home" TMPDIR="$lab/tmp" \
        PATH="/usr/bin:/bin:/usr/sbin:/sbin" "$cli" "$@"
}
test -e "$1/.agents/plugins/marketplace.json"
sandboxed plugin marketplace add "$1" >add.log 2>&1
sandboxed plugin add kontur@kontur-local --json >install.log 2>&1
found=$(find "$lab/home/.codex/plugins/cache" -path "*/kontur/*/bin/Kontur" -type f | head -1)
test -n "$found" && test -x "$found"
cmp "$1/plugins/kontur/bin/Kontur" "$found"
sandboxed plugin add cumulus-workspace@kontur-local --json >workspace.log 2>&1
extra=$(find "$lab/home/.codex/plugins/cache" -path "*/cumulus-workspace/*/bin/Kontur" -type f | head -1)
test -n "$extra" && test -x "$extra"
cmp "$1/plugins/cumulus-workspace/bin/Kontur" "$extra"
cmp "$1/plugins/cumulus-workspace/mcp.json" "$(dirname "$extra")/../mcp.json"
printf 'Both plugins installed into a disposable profile. Binaries match.\n'
# Prove the documented reversal in this same disposable profile.
sandboxed plugin remove cumulus-workspace@kontur-local >remove-workspace.log 2>&1
test ! -e "$extra"
test -x "$found"
sandboxed plugin remove kontur@kontur-local >remove.log 2>&1
sandboxed plugin marketplace remove kontur-local >remove-source.log 2>&1
sandboxed plugin marketplace list --json >sources.log 2>&1
if grep -q 'kontur-local' sources.log; then
    printf 'The test marketplace is still present.\n' >&2
    exit 1
fi
test ! -e "$found"
printf 'Uninstalled and removed the isolated marketplace and plugin cache.\n'
