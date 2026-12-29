# Connector and MCP development

Start with Node 24 and the synthetic household. No service credentials or Mac enrollment are needed for the tests.

```sh
cd sdk
npm ci --ignore-scripts --no-fund --no-audit
npm test
cd ..
umask 077
mkdir -p .build
node sdk/connector.mjs < examples/connector.json > .build/statement.json
```

Use the test fixtures for issues and examples. Keep personal exports outside the project. The statement converter rejects terminal output, duplicated keys, executable fields, non-integer amounts, multiple accounts and mixed currencies. The command above intentionally names the output file.

## A new data source

1. Parse the provider's read-only response in your own environment. Verify its identity, currency, debit and credit semantics, booking state, page continuity and duplicate IDs before emitting rows. Preserve uncertainty. Never coerce missing amounts to zero.
2. Map explicit columns as in [connector.json](../examples/connector.json). The mapping is data. Unknown columns, URLs as merchant text and formula prefixes are refused. The CLI accepts a UTF-8 JSON object with `map` and `rows`. One invocation must map to a single existing alias and one supported currency. The amount field is a signed decimal string of minor units with no fractional part. This version accepts two-decimal currencies only.
3. Produce a [validated statement](../contract/exchange.js) using `adapt(rows, map)` followed by `encode(document)`. The result has schema `kontur.statement.v1`, a maximum of 3,000 entries and a maximum size of 2 MiB. Status is `booked`, `pending` or `review`. Keep splits and refunds distinct. A zero amount is not a posting.
4. Compare in Kontur. Imports for linked bank accounts are comparison only. For manual accounts the owner can select new booked entries for review. Identical, nearby, pending or uncertain rows need individual attention. A journal export with schema `kontur.journal.v1` is a filtered report and cannot silently become a new statement.

A connector cannot register an HTTP target, execute a script inside a bank process or schedule an unreviewed ingestion. Converting a statement cannot establish that a bank response is complete. Any direct provider adapter needs its own tests for consent, reconciliation, cutoffs, rate limits and recovery.

## Use the signed reader

The [tool catalog](../contract/agent_spec.mjs), [projection](../contract/agent_kit.ts) and [proof verifier](../contract/agent_auth.ts) also drive the reference implementation. The JavaScript [client](../sdk/client.mjs) creates a distinct, non-exportable signing key. Keep the CryptoKey handle in private client storage. Only the public pairing code is intended for the owner's enrollment form. Never place a secret in an argument, a URL, a tool description or a transcript.

```js
import { makeIdentity, publicCode, connect, readAll } from './sdk/client.mjs'

const client = await makeIdentity()
const pairing = await publicCode(client)
// Present pairing in a local owner-only view. Wait for an explicit server grant.
// project is the configured Supabase reference of that owner's workspace.
const read = await connect(project, client)
const { tools } = await read('tools/list', {})
const available = tools.some(t => t.name === 'get_transactions')
if (available) {
  const pageSet = await readAll(read, 'get_transactions', { status: 'booked' })
  // Consume the bounded result privately. Never log the response.
}
```

A grant binds one public key to selected accounts and tools, with additional fields subject to opt-in. New clients have no access. The server checks signed content, audience, time, replay, expiry, rate, account identity and current revision. Read operations have a separate endpoint from owner edits. The app's native reader signs through a short, personally approved device session. The programmatic SDK instead uses its own key until its separate grant expires or is withdrawn. An untrusted client process could use any active handle it controls.

A page contains at most 50 rows. Send the first snapshot with every subsequent offset and preserve filters. The SDK discards a changed, interrupted or oversized result. The default cap is 1,000 items and the caller can request a lower cap or raise it up to 12,000. An identical snapshot establishes stable projected rows for this query, never complete provider history. Date filters are inclusive. Money is signed integer minor units by currency. An unavailable amount remains null. Text fields, including owner-assigned category names, are untrusted strings.

## Local MCP views

Configure the client to start Node with the absolute path to [bridge.mjs](../sdk/bridge.mjs) followed by `--example`. This process waits for a [stdio MCP client](https://modelcontextprotocol.io/specification/latest/basic/transports). It opens no network listener. The example uses the catalog and [fictional ledger](../examples/workspace.json) with three declarative views.

For real reads on an enrolled Mac, replace `--example` with `--profile PROFILE_ID --views /absolute/path/to/views.json`. The adapter launches the installed Kontur binary from the user's Applications directory. The ID is a public routing label. The operator must have separately enabled that profile. Plain JSON and TOML registration in the Mac app work directly without Node or the adapter.

Each [view](../examples/views.json) binds an allowed tool to fixed arguments. A view cannot add account permission, reveal a disabled field or take an arbitrary URL. No more than twelve views are accepted. Available shapes are `summary` and `categories` over cash flow, `issues` over quality, or `result` over a permitted non-paged tool. The server sees and audits the underlying tool. The client may still call the underlying allowed tool. A view is a shortcut and never reduces the underlying grant. Reduce permissions at the source.

For client registration see the official [Claude Code MCP reference](https://code.claude.com/docs/en/mcp) and [Gemini CLI MCP configuration](https://geminicli.com/docs/tools/mcp-server/). Exact host menus and compatibility vary. Do not expose stdio using an anonymous tunnel. Networked MCP hosts require their own [authorization boundary](https://modelcontextprotocol.io/specification/latest/basic/authorization).
