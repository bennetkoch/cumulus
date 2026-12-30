#!/usr/bin/env bash
# Run the same disposable local service tests as the Linux CI job.
set -euo pipefail
umask 077
if [[ $(uname -sm) != "Linux x86_64" ]] || [[ $EUID = 0 ]]; then
  echo "Use an unprivileged Linux x86-64 account." >&2
  exit 2
fi
cd "$(dirname "$0")/../.."
for cmd in npm node deno sha256sum sha512sum curl tar xz gzip openssl; do
  command -v "$cmd" >/dev/null || { echo "Missing $cmd" >&2; exit 2; }
done
if ! command -v initdb >/dev/null && command -v pg_config >/dev/null; then
  export PATH="$(pg_config --bindir):$PATH"
fi
initdb --version
postgres --version
tools=$(mktemp -d /tmp/cumulus-tools-XXXXXXXX)
trap 'rm -rf -- "$tools"' EXIT
(
  cd "$tools"
  curl --disable --proto '=https' --proto-redir '=https' -fsSL --max-time 150 --retry 2 \
    https://github.com/supabase/auth/releases/download/v2.201.0/auth-v2.201.0-amd64.tar.xz -o auth.tar.xz
  curl --disable --proto '=https' --proto-redir '=https' -fsSL --max-time 150 --retry 2 \
    https://github.com/PostgREST/postgrest/releases/download/v18.0/postgrest-v18.0-linux-static-x86-64.tar.xz -o rest.tar.xz
  sha256sum --check --strict <<'DIGESTS'
6a2110cdb80b5931993e9def0c01c0e844d4aa5eef70753343d336c1dd87e63c  auth.tar.xz
28729c0247706677e65ceeeea73f39601eddcd86006721593c888dc031e93776  rest.tar.xz
DIGESTS
  curl --disable --proto '=https' --proto-redir '=https' -fsSL --max-time 150 --retry 2 \
    https://registry.npmjs.org/@supabase/cli-linux-x64/-/cli-linux-x64-3.8.0.tgz -o cli.tar.gz
  sha512sum --check --strict <<'CLI_DIGEST'
4360ffd1a25b7a005ad8a61c17af3702871b6d45fe07789d08163ea6d15da4233c40ca14eefe7b8880492705a85369ed608e5bbb74c0b12d48e4e497d98bbbed  cli.tar.gz
CLI_DIGEST
  tar -xzOf cli.tar.gz package/bin/supabase > supabase-fixture
  chmod 700 supabase-fixture
  tar -xJOf auth.tar.xz auth > gotrue
  tar -xJOf rest.tar.xz postgrest > postgrest
  chmod 700 gotrue postgrest
)
export PATH="$tools:$PATH"
# The writer will access only the local TLS database, with Deno in
# cached-only mode. Populate that cache once from the frozen lock.
(cd supabase/functions && deno cache --config=./deno.json --frozen ../../tests/integration/{writer,gateway,reconcile}.ts)
CUMULUS_TEST_CLI="$tools/supabase-fixture" npm run test:setup-cli
npm run test:integration
npm run test:dedicated
npm run test:capacity
npm run test:writer
npm run test:reconcile
npm run test:restore
