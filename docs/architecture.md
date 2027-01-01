# Where the data goes

Cumulus is usable offline. The signed app, local API, sync protocol and optional owner service have different trust boundaries. Start by identifying the workspace.

```mermaid
flowchart LR
    FI[Statement or manual entry] --> SW[Personal document in Swift]
    SW --> M[Mac views]
    SW --> P[iPhone views]
    SW -->|device key| D[Encrypted local file]
    SW -->|separate recovery key| DB[(Supabase ciphertext and revision)]
    SW -->|approved results on Mac| MCP[Local MCP client]
    MCP -->|optional scoped dashboard writes| SW
    MCP -. client policy .-> AI[Chosen AI provider]
    SW -->|explicit export| F[Backup or readable file]
    O[Optional separate owner service] -->|explicit local copy on Mac| SW
```

## Who can see what?

| Component | Can see | Important limits |
| --- | --- | --- |
| Unlocked Mac or iPhone | Your personal document, session and any available recovery key | Device security, signed code and OS isolation matter. Malware running as you, screen recording or a compromised build can expose data. |
| Selected sync host | Email, account identifiers, session metadata, access times, IP addresses, document size and frequency, revisions, encrypted document, and when managed, purchase state | The standard clients never upload the document key. A host can withhold or delete data. A newly installed client has no independent record of the last revision. |
| Mail service | Destination and temporary login code, delivery metadata | Protect your inbox. Email access can allow account disruption or deletion even without the decryption key. |
| Mac agent | Approved calculation results and optional access to saved dashboards for a limited time | A result can reveal very small groups, individual amounts and patterns. A client may send results to its provider and keep a transcript. |
| Reader and exports | Whatever is in the chosen file | The standalone reader can run offline. A JSON or CSV export can be readable by any process with file access. |
| Optional owner deployment | Data and credentials its operator has configured for that service | Different protocol and permissions. The owner service can process financial records on the server. Its earlier snapshot and bank features do not inherit the new document encryption. |

### On device

[KonturCore](../app/Sources/KonturCore/) holds the calculation engine, import rules, document format, storage, session and conflict controller. The Mac target hosts the MCP process. The SwiftUI phone app uses the same Swift package. No AI model, AI provider credentials or bank login are needed for a calculation.

[Device storage](../app/Sources/KonturCore/CumulusDevice.swift) seals personal state, including sync tokens and available key material, with AES-GCM. A device-only Keychain item is available when unlocked. The app checks the local version before an atomic replacement. iOS uses complete file protection and owner authentication via LocalAuthentication, including passcode fallback when supported. App lock clears the active model and revokes the personal grant. The device key is distinct from a recovery key and an export key. A UI lock cannot defend a compromised system.

### The agent boundary

The [personal companion](../app/Sources/Kontur/PersonalAgent.swift) unlocks locally. A model cannot select an owner, bank connection, server or account by passing a field to a tool. Personal permissions use a local expiry and version check. Approving older tools does not authorize the three new ones. `--agent-demo` cannot open a personal store. Publishing requires a separate dashboard grant and an up-to-date draft or a fresh ID.

[BoardDraft](../app/Sources/KonturCore/AgentBoard.swift) represents text, typed views and goals. The device computes [monthly observations](../app/Sources/KonturCore/BoardFacts.swift) from the current selection on each read. A model may write inaccurate or malicious prose. The UI renders it as text, and the MCP response marks it as untrusted. Never delegate permission changes to a model. The same account set and currency are required to see a stored board.

The optional [private ChatGPT connection](agent-boards.md#connect-chatgpt-on-a-mac) starts a digest-checked helper with a runtime credential on stdin. The helper connects to OpenAI. A personal call travels through a dedicated process and requires an additional Mac confirmation. The relay cannot prove the identity of a remote user or isolate callers on a shared tunnel. Reserve it for the owner. Never share a tunnel with another user. Your provider can retain shared data.

### In transit and at rest

The [client](../app/Sources/KonturCore/CumulusAPI.swift) accepts an HTTPS origin without user info, query or redirect. A debug-only local HTTP exception exists for simulator/lab work. Sessions are bound to the configured endpoint and verified user. Email OTP starts a session, refresh rotates it, and local logout invalidates that session. Failed network operations leave unsent changes local.

The client serializes a validated document of at most 6,000,000 bytes and seals it under a random 256-bit recovery key. Associated data binds the format, origin, owner, workspace, revision and edit. The [row format](api.md) has no financial columns visible to PostgREST. Each revision replaces the whole encrypted value. This design precludes server-side search, bank import and hosted AI over personal plaintext. Those tasks must run on a device or in a separately trusted service.

The [controller](../app/Sources/KonturCore/CumulusController.swift) schedules sync after edits when automatic sync is enabled, on return to the foreground or by explicit request. There is no continuous background guarantee. A stale write fails. A pending local change alongside a changed remote document triggers a choice of versions. An echoed edit can acknowledge a lost success response. A deleted or replaced remote workspace cannot be silently resurrected by a stale client. [Recovery and conflict guidance](portability.md).

The source after v0.6.1 checks an existing local version against four remote fields before fetching ciphertext. This saves bandwidth on unchanged syncs. A changed version costs an additional small request. The host still knows the timing and the identifiers. It can report stale metadata or withhold a newer version. Only a locally stored version and the authenticated encrypted document anchor conflict detection. The version check does not attest server honesty, replace backups or weaken the conditional write filter.

### Tenant boundary

One Auth identity owns at most one personal row. There is no family-wide sharing of a decryption key or user-selectable owner ID. PostgREST uses the bearer token. The database verifies the live Auth session, confirmed email, account state and applicable assurance level. The public client key carries no ownership. Schema grants, column grants and four forced RLS policies check individual operations. The private schema contains configuration, membership and entitlements. Direct client access is denied. The application adds no Storage bucket, public view or Realtime feed. Run the [catalog verifier](../operator/verify.sql) and [isolated negative tests](testing.md) whenever the schema changes.

A database administrator can bypass RLS and a malicious API may deny service. The app's ciphertext boundary is independent. Backups, audits, separate deployments, restricted credentials, protected support channels and an incident response process remain necessary. The repository has automated checks, no certification or independent penetration-test claim.
