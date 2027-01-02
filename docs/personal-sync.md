# Bring a financial history into your boards

[Deutsch](personal-sync.de.md) · Mac 0.7.4. Check your installed version first.

Use 0.7.4 or newer on both devices before including report details. A workspace containing them uses format 3. Older versions can refuse to open it. Keep an encrypted backup before upgrading.

On the Mac, open **Devices and sync → Data**. Choose one source for each account. Keep a private backup before merging records. Start with an export if your bank access is still pending. Importing the same account through several routes can double count spending.

## My report is already running

1. On the paired Mac select **Review private import** and unlock the report. If the report is open, go to **Devices and sync → Data**. Keep the existing service active. Never run the generic sync installer on an existing ledger.
2. In **Data**, review the first transfer into an empty workspace. Replacing a populated workspace can remove boards. Back up first. Check the accounts, currencies, period and entries before you confirm. Optionally choose **Include plans, balances and original categories**. This adds savings goals, budgets, recurring items, assets and receipt counts. Find the dated, read-only snapshot under **Data**. Upgrade all devices to a version with format 3 support (0.7.4) first. Leave this option off to keep the current file format.
3. For optional [device sync](self-hosting.md), use a separate empty project by default. If your operator has already provisioned a verified personal workspace on the existing server, check the suggested address under **Sync** and select **Test my server**. A suggestion alone does not establish access. Use only your own email code or the direct sign-in link from the latest email. Use the same email, server and recovery key on the second device. Finish resolving any conflicts. Choose automatic sync first if you want encrypted changes to leave this Mac automatically.
4. Choose **Check report changes** and confirm any differences. Choose **Automatically update boards from this report** and check the destination. Both views must stay open and unlocked. Updates wait while you share or edit. A different profile, account list, earlier report or unclear correction requires review.
5. Check the latest entry and the month on the board. Choose **Stop** in Data to end follow mode. Locking pauses the link. Permission stays in the encrypted record on this Mac. Changing sync mode or reconnecting requires a new check.

This is a one-way projection of entries. Your original service continues to run. Its credentials, bank consents, files and access rules stay there. Boards and personal notes live in the personal workspace. Editing them does not edit the bank or rewrite your original ledger. A locked Mac cannot forward fresh entries to the phone. If you include report details, follow mode updates those fields too. JSON exports contain these details in clear text. Keep exports private and use encrypted backups for transfers.

## I have my own Enable Banking application

Check [account linking](https://enablebanking.com/docs/api/linked-accounts/) and the [provider FAQ](https://enablebanking.com/docs/faq/) first. Use only your own eligible personal application and accounts. Availability, terms and costs depend on the provider. The software license grants no bank access. Cumulus does not supply a shared production application. Operating a service for other people requires a separate legal and provider assessment.

1. Open **Connect bank** in the personal workspace. Supply your own Application ID, local PEM and valid personal session. For a new session, read the [callback requirements](../app/docs/Bank.md) before registering a return URL. Never share keys or consent codes with an agent.
2. Select the account. Check the currency, proposed destination and number of entries. Confirm only after reviewing. The Mac requests booked entries from the start of the previous six complete months through today. A bank may supply less. No payments or bank balance queries are made here.
3. Optionally select **Refresh this account every 8 hours** before confirming. The Mac holds the signer in memory for up to 24 hours within the consent period. The workspace must stay active, open and unlocked. Locking, closing or pressing **Stop** ends this refresh. A changed identity, incomplete overlap or ambiguous entry stops the automatic import. Review the next import yourself. Revoke bank consent separately with the provider.
4. Configure sync independently if desired. Neither a Supabase account nor the iPhone grants access to the bank. For a separate, operator-run scheduled collector see the [single-owner service](../app/Service/README.md).

## Check a goal on both devices

Use [Agents](agent-boards.md) to share only the accounts and totals you select. Allow a board write separately. Ask for a monthly target, progress and an explanation of the change. Review the saved board, then close the grant. After new entries arrive, check the board again. A new chat needs a valid grant. With automatic sync enabled, open supported views check a clean workspace about every 90 seconds. Otherwise choose sync on both devices. A conflict requires a decision before further updates. The AI provider can retain the answers it receives.
