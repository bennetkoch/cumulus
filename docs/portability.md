# Keep, move or erase your workspace

A safe migration starts while the original still works. Move one device first. Leave your other device disconnected from the destination until you've verified the new copy.

## Before saving a dashboard

Make an encrypted backup first. Dashboards require at least 0.7.0 on every device. Optional report details require 0.7.4 on every device. Earlier clients reject format 3 to prevent a lossy rewrite. A full workspace backup includes the saved dashboards and their previous versions. The single-account journal omits those texts and goals. Dashboard visibility depends on the selected accounts and currency. Check that selection before assuming data is missing. Removing a board in the app removes its previous version as well. It cannot delete copies kept in backups or chat transcripts.

## Choose the right file

| Output | Useful for | Key |
| --- | --- | --- |
| Encrypted personal backup | Moving a whole personal document, including the plan, to a new device or host | New **backup key** generated for this export |
| Workspace JSON | Inspecting or restoring the supported document format | None. Protect it as sensitive plaintext. |
| Spreadsheet CSV | Independent review or transfer of rows | None. It is not a complete workspace backup. |
| Personal journal JSON | Check one account in the offline reader, on either platform | None. The file omits merchant and account names. |
| Journal JSON from the desktop journal | Offline reader and other tools using [the journal format](../journal/schema.json) | None. Distinct from personal workspace JSON. |
| Operator rescue file | Reopening one encrypted historical revision from a host snapshot | Original **sync recovery key** |

Neither the export nor the sync payload contains a transferable Apple subscription, Auth session or direct bank authorization. Store original statement files separately. Keep keys in a password manager or an independent protected location. Anyone with the encrypted file and matching key can open it. The email sign-in code cannot replace a lost key.

## Bring an existing Mac report into a personal workspace

On the Mac, open the report in the original window and choose **Devices and sync → Data → Review transfer**. This action is available only with an open source document. **Copy and replace** replaces the destination document, so first export an encrypted backup of any work there. A changed destination or an expired owner report requires another review.

For a later report opened from the same Mac profile, choose **Check for new entries**. Review the counts and select **Update local copy**. This preserves the local account identities, corrections, labels, dashboard layouts and their previous versions. Only the same set of source accounts and currencies can be updated. New entries and pending entries that have posted under the same ID are eligible. Cumulus rejects missing or conflicting rows, ambiguous new entries matching a manual amount on the same day, a stale document, and older copies without a profile binding. It never silently switches sources. Keep both backups and inspect any mismatch before replacing anything.

The owner-report transfer copies accounts and entries, including names. A format 3 workspace also carries original categories, balances, budgets, goals, recurring items, assets and receipt counts. Full JSON and encrypted backups preserve these details. A CSV export does not. The snapshot cannot schedule payments or grant agents access. It leaves the original report, bank connections, sign-in permissions, attachments and agent grants in their own system. Importing an ordinary Mac notebook also includes its saved plans and boards. Copying a new report over an existing document replaces its boards. The copy on this Mac is independent. Check the accounts and totals before using **Sync now** or turning automatic sync back on. Copying a report does not enroll anyone in the original service.

## Check a single account without a server

In version 0.6.1 and later, use **Devices and sync → Data → Backup & export** on Mac or **Data → Export and backup** on iPhone. Choose **Journal**, explicitly select one account with entries and check the number of rows and the currency. Only confirm the plaintext export in a private location.

Open the JSON in the [downloaded reader](../journal/), or run `node journal/read.mjs Cumulus-Journal.json` on a computer. The account is called `account_1` inside this file only. The reader needs dates, amounts, currency, categories, transaction types and settlement status. It receives no login, key, plan, notes, merchant names or persistent identifiers. Even one amount or date may be identifying. Use the complete backup for a restore.

## Open a personal backup or rescue file without the app

The optional [offline backup reader](../recovery/README.md) can return a complete workspace JSON file from a version 1 personal backup and its matching backup key. A single rescue file from the host instead needs the sync recovery key you held for that revision. This file may be older than the current workspace. The reader cannot check for newer edits or write anything back. Build or verify it locally first. Never enter keys into a hosted page. The exported JSON is unencrypted. To move between devices, prefer importing the encrypted backup directly into Cumulus.

If you need to analyse a single account without handing a second tool the whole workspace, choose **One account** in the reader, check the currency and row count and explicitly approve **Cumulus-Journal.json**. A saved view can limit the account list. Unsupported merchant rules require the native app. A journal contains financial details even though it omits names. Keep the encrypted original and the corresponding key separately.

## Move from one host to another

1. Finish sync and compare revisions. Export or save any offline edits on every device first. Stop automatic sync on devices you aren't moving yet.
2. In the personal workspace's data tools select **Backup → Create a backup key**. Save the complete backup key separately. Confirm the last six characters and save the encrypted file.
3. On a clean device or profile, open **Import or restore → Choose file**. Enter the backup key and choose **Check backup**. Compare account and entry counts. Restoring replaces a local workspace, so save any existing data before confirming.
4. If moving the same device, retain the old recovery key, then use **Disconnect and keep local data**. A new host uses a new account and key. Only proceed after verifying your new host with [the setup guide](self-hosting.md).
5. Sign in on the new, empty host. Create and save its recovery key. Upload the document and confirm the revision. If you find an existing server copy, stop and identify it before deciding whether to replace anything.
6. Connect the other device, open the encrypted copy with the new recovery key and compare totals, accounts, dates and plan settings. Verify a test edit in both directions. Only then consider removal of the old copy.

The procedure works between compatible installations in either direction. The managed service must be available and have write access to accept an upload. Public Cumulus Cloud enrollment is currently closed. Expiration of write access does not disable the user's own read, export or removal paths.

### Reproduce the move with fictional data

On macOS, follow the [local test setup](testing.md) and run `npm run test:move`. The [Swift clients](../app/Tests/KonturCoreTests/CumulusMoveTests.swift) use the same document, controller, encryption and API implementation as the apps. The test exports a plan and one entry, confirms the managed host refuses an unpaid upload, simulates a grant, downloads the copy on another client and revokes the grant. It checks that the user can still open their copy, edit offline, back it up and restore that edit on a fresh self-hosted account. Each installation checks that account deletion removed the test identity, sessions and workspace.

To run the managed phase through the released router, use `npm run test:move -- --through-gateway` on macOS with the frozen Deno cache prepared. On Linux, follow the [portable setup](../tests/portable/README.md#move-a-workspace-between-hosts). The managed gateway pauses new registrations after revocation. Existing members can still sign in, make an offline copy and close their account. The test uses a synthetic entitlement, without Apple credentials or transactions.

The [test driver](../tests/integration/move.mjs) uses disposable projects on loopback, no real email, live billing or bank access. A local pipe carries a small synthetic archive with a throwaway key from one test process to the next. For a real migration, always keep the key separate from the backup.

## Resolve a conflict without losing either version

Stop editing. Make an independent backup of the local version. Preserve the server version on a clean device before replacing it. **Use the server version** replaces this device's copy. **Keep my edits** writes a new revision after validating the remote version. A concurrent change will require a new review. There is no automatic transaction merge.

## Remove only what you intend

| Action | Effect |
| --- | --- |
| Lock | Clears the active personal state. Encrypted copies remain. |
| Disconnect | Requests local session logout and keeps this device's document. Clearing a sign-in offline cannot invalidate the live session. |
| Erase data on this device | Removes that device's personal workspace. An offline device may fail to notify the server. |
| Delete server copy | Removes the matching cloud revision while keeping the local document and account. |
| Delete account and data | After a fresh sign-in, removes a dedicated enrolled Auth account, its sessions, membership, entitlement rows, encrypted workspace and the initiating device's personal copy. |

For account deletion sign in again and confirm within five minutes. The database rejects an account that predates the installation. A host operator must separately verify and handle such an account. If a connection is lost during deletion, check the outcome before trying again. Local cleanup may require **Erase data on this device**.

Erase remaining offline copies separately. Statements, exports, Apple purchase records, chat transcripts, service logs, retained backups and upstream services follow separate policies. If you ever subscribed through Apple, [manage or cancel it with Apple](https://apps.apple.com/account/subscriptions). Account deletion doesn't cancel an Apple subscription. A provider consent or legacy owner-service connection must also be revoked at its own origin.
