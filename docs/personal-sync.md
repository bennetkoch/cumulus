# Bring a financial history into your boards

[Deutsch](personal-sync.de.md) · Source preview 0.7.3. Check your installed version first.

On the Mac, open **Devices and sync → Data**. Choose one source for each account. Keep a private backup before merging records. Start with an export if your bank access is still pending. Importing the same account through several routes can double count spending.

## My report is already running

1. Open the paired Mac report and unlock it. Open **Devices and sync** from there. Keep the report’s existing server, schedules and bank permissions intact. Never run the sync installer on its database.
2. In **Data**, review the first transfer into an empty workspace. Replacing a populated workspace can remove boards. Back up first. Check the accounts, currencies, period and entries before you confirm.
3. For optional [device sync](self-hosting.md), connect a separate empty project. Use the same email, server and recovery key on the second device. Finish resolving any conflicts. Choose automatic sync first if you want encrypted changes to leave this Mac automatically.
4. Choose **Check for new entries** and confirm any differences. Choose **Automatically update boards from this report** and check the destination. Both views must stay open and unlocked. Updates wait while you share or edit. A different profile, account list, earlier report or unclear correction requires review.
5. Check the latest entry and the month on the board. Choose **Stop** in Data to end follow mode. Locking pauses the link. Permission stays in the encrypted record on this Mac. Changing sync mode or reconnecting requires a new check.

This is a one-way projection of entries. Your original service continues to run. Its credentials, bank consents, files and access rules stay there. Boards and personal notes live in the personal workspace. Editing them does not edit the bank or rewrite your original ledger. A locked Mac cannot forward fresh entries to the phone.

## I have my own Enable Banking application

Check [account linking](https://enablebanking.com/docs/api/linked-accounts/) and the [provider FAQ](https://enablebanking.com/docs/faq/) first. Use only your own eligible personal application and accounts. Availability, terms and costs depend on the provider. The software license grants no bank access. Cumulus does not supply a shared production application. Operating a service for other people requires a separate legal and provider assessment.

1. Open **Connect bank** in the personal workspace. Supply your own Application ID, local PEM and valid personal session. For a new session, read the [callback requirements](../app/docs/Bank.md) before registering a return URL. Never share keys or consent codes with an agent.
2. Select the account. Check the currency, proposed destination and number of entries. Confirm only after reviewing. The Mac requests booked entries from the start of the previous six complete months through today. A bank may supply less. No payments or bank balance queries are made here.
3. Optionally select **Refresh this account every 8 hours** before confirming. The Mac holds the signer in memory for up to 24 hours within the consent period. The workspace must stay active, open and unlocked. Locking, closing or pressing **Stop** ends this refresh. A changed identity, incomplete overlap or ambiguous entry stops the automatic import. Review the next import yourself. Revoke bank consent separately with the provider.
4. Configure sync independently if desired. Neither a Supabase account nor the iPhone grants access to the bank. For a separate, operator-run scheduled collector see the [single-owner service](../app/Service/README.md).

## Check a goal on both devices

Use [Agents](agent-boards.md) to share only the accounts and totals you select. Allow a board write separately. Ask for a monthly target, progress and an explanation of the change. Review the saved board, then close the grant. After new entries arrive, check the board again. A new chat needs a valid grant. With automatic sync enabled, open supported views check a clean workspace about every 90 seconds. Otherwise choose sync on both devices. A conflict requires a decision before further updates. The AI provider can retain the answers it receives.
