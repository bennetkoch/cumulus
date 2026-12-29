# Architecture

> The companion, private service and paired reader use the stable Kontur identifiers. For personal Mac and iPhone sync see the [Cumulus architecture](../../docs/architecture.md) and [self-hosting guide](../../docs/self-hosting.md).

## App surfaces

`Sources/Kontur` hosts the standalone Mac window, a separate menu-bar process for each MCP companion, and the isolated comparison view. The executable accepts exactly the documented mode arguments. The [phone project](../Phone/KonturPhone.xcodeproj) depends on the same `KonturCore` Swift package for arithmetic, privacy checks, pairing and appearance. The browser preview is an offline calculation over generated fictional data.

`Look` validates a portable `KT1` preference. The device resolves theme, contrast and elevation locally. The illustrative curves are generated from a fixed drawing, independent of any financial series. Each Web release embeds the licensed Inter and Sora fonts, two stylesheets, local drawings and scripts with CSP digests. Keep the font license text embedded when distributing the file.

## One client, two startup modes

On macOS the [entry point](../Sources/Kontur/EntryPoint.swift) checks for a device profile before selecting the initial model. The [registered workspace](Shared.md) starts with an empty model, asks for hardware-backed authentication and checks the current report against its transaction rows. The server performs every shared mutation under the same concurrency rules used by the private web client. The signed application contains no personal URL or bank identifiers. Without a profile the normal local laboratory, vault and optional direct import paths remain available. The report for the standalone iPhone reader is a distinct protocol.

## Import and evidence

One staged file or AIS result belongs to one account and one currency. The original rows are immutable evidence for the selected scope. Category corrections, individual decisions and optional account-specific rules form a separate view. A user's decision takes precedence over a rule. Re-importing a known reference is idempotent, except for an eligible pending-to-booked transition. Conflicts abort the staged change.

The camt.053.001.08 reader counts a booked top-level entry once. OPBD and CLBD together permit an arithmetic consistency check. It does not reconstruct a running balance from ITAV or card limits. Cross-format overlap, changed reference batches and unresolved anonymous transactions have explicit checks. Normalized names are a heuristic. A changed format, incomplete history or independently reissued identifiers may still need source review.

The workspace supports multiple accounts. A calculation always has one currency and a known account selection. Combined views check per-account observation coverage. Equal opposing amounts across accounts require a unique match in both directions and confirmation. A fee or exchange rate can make a transfer unrecognizable. Missing months are not evidence of zero activity.

## Spending decisions

- **Clusters.** Net spending is purchases less refunds, in integer minor units. The change between periods is split into purchase frequency at the earlier mean price, a remaining basket effect and refunds. The residual absorbs cent rounding. A different product mix can change the basket without any price change.
- **Limits.** Use the median of the first three monthly net totals as baseline for adjustable categories. Stable single-purchase series, protected or insufficient groups are excluded. Candidate cuts are 15, 30 or 45 percent according to intensity, rounded down to whole currency units. Search minimizes target shortfall, then the sum of effort scores `4 + level²`, then overshoot. Replay on the last three months is capped by both the selected percentage and spend above the limit.
- **Habits.** A cap on purchases or a number of substitutions uses the observed mean ticket price in each month and explicit cost per alternative. A combination minimizes the shortfall in the weakest training month, then substitutes, affected habits and finally maximizes the margin. The last three months are used only after selection. The average-ticket assumption can fail. Do not add the outputs to the limit plan.
- **Short periods.** At least four purchases can support a sensitivity range for a limited number of replacements. Subtract unmatched refunds at the conservative endpoint. Cap the other endpoint by net spending. Deduct replacement costs at both ends. Never turn it into an annual forecast.
- **Follow-up.** A pinned commitment retains its members, target, baseline and caps for a future month. A completed month needs evidence from every selected account, no unresolved rows and explicit confirmation. Revisions change the evidence fingerprint. An observed difference does not prove causality or money saved in another account.

## Shared agent interface

The owner Mac and private web UI use the same versioned service. The Edge Function checks the owner separately from the delegated read endpoint. [Profiles](../Service/edge/control.ts) bind the caller, account and asset identities, expiry, tool list and optional fields. The [projector](../contract/agent_kit.ts) performs deterministic calculations over a restricted copy. The same function powers the preview, the local example and read requests. A preview never delegates access. The native local client uses `--agent PROFILE_ID` over stdio with a separate device key. The hosted adapter runs on the private worker. See [the SDK](Extensions.md) for protocol and extension boundaries.

[Service](../Service/README.md) includes the single-owner web app, collector, encrypted ledger, worker and scheduler template. Original receipt files use a separate protected path. An audit entry records the read outcome without the financial response. A client can send fields on to a third party, so even optional fields need an explicit purpose.

## Standalone agent interface

[Sharing.swift](../Sources/KonturCore/Sharing.swift) defines eight read-only tools. [Transport.swift](../Sources/KonturCore/Transport.swift) accepts bounded JSON-RPC messages over stdio. The process has a single active grant. The grant records a selected rollup, constraints and optional progress. A proposal updates a preview in the owner UI. Only the owner can accept changes. No HTTP server is started by these modes.

| Mode | Input | Output |
| --- | --- | --- |
| `--mcp` | Local MCP client | Fictional report only |
| `--companion` | Local MCP client and owner UI | Fictional or explicitly granted summaries |
| `--check-handoff` | Private, bounded ledger pipe | Counts only on success |
| `--review-handoff` | Private, bounded ledger pipe | Temporary, masked, read-only window |

The human-reviewed chat text is a separate path. The iPhone uses local clipboard expiration. The Mac clears an unchanged copy on a timer while the process is active. Clipboard managers and remote recipients can retain other copies.

## Storage and network

The [vault](../Sources/KonturCore/Vault.swift) uses authenticated encryption and a Keychain key. Its path is `~/Library/Application Support/Kontur/workspace.kontur`. File locking and revision checks reject stale saves. The same local identity can explicitly open a saved revision from the companion. The public candidate knows no existing private installation or its credentials.

The [network transport](../Sources/KonturCore/Network.swift) limits hosts, sizes and redirects. The [personal AIS client](../Sources/KonturCore/EnableClient.swift) signs provider requests using Security.framework and a selected local key. Only the fixed directory, application, account information and read authorization paths are exposed. The browser itself visits the provider and bank.

An optional [checkpoint](../Sources/KonturCore/Checkpoint.swift) encrypts a fixed 32 KiB padded report with CryptoKit AES-GCM. Authenticated context includes owner, project and revision. The database stores the base64 ciphertext, owner and revision. A successful update uses an expected prior version and a separate read-back. Auth checks and RLS are independent of client validation. The guided SQL enrolls exactly one verified non-anonymous owner. A paired phone gets the report key via a short-lived HPKE exchange and checks both human-visible fingerprints. Neither an Access Token nor the provider signing key is in the report.

[Private setup](Cloud.md) · [Bank setup](Bank.md) · [Trust boundaries](../SECURITY.md)
