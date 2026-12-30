# Open a Cumulus backup offline

[Deutsch](#deutsch) · [Swift format](../app/Sources/KonturCore/CumulusDocument.swift) · [Other export types](../docs/portability.md)

You can retrieve the original workspace JSON from two kinds of encrypted files on a computer.

| Choose one file | Enter only on your own device |
| --- | --- |
| Personal backup you made in Cumulus | Backup key you saved for that export |
| Single rescue file from your host | Sync recovery key for that workspace at the time of the snapshot |

A rescue file can be older than your latest edits. The tool cannot check for a newer revision or verify the person who sent the file. Verify its source independently. Never send keys to an operator or support. No subscription, account, installed Cumulus app or live server is required. This tool cannot recover a lost key. It never writes to the original backup or a workspace.

## Use a copy you trust

1. Build the tool from a reviewed checkout using Node 24, or independently verify the SHA-256 digest of a trusted copy. A checksum delivered next to a file only helps detect accidental damage. Never enter a key in a website, cloud preview, support request, chat or untrusted copy.
2. On a private computer open the downloaded **Cumulus-Backup.html** in a current desktop browser. You can disconnect from the internet. This tool deliberately disables file and key entry in a web page or embedded preview. Some environments restrict local files. Keep those protections in place and use the native app if needed.
3. Choose your **.cumulus** backup or a single encrypted rescue file. The file format determines which key to use. Check the prompt and the table above. A sign-in code cannot open a file. Changing tabs closes an open preview.
4. Check the counts. **Close without saving** clears the preview. Neither export is selected by default.
5. For a smaller file, select **One account**, choose a nonempty account and check the currency and entry count. Names stay hidden unless you select **Show names**. Only accounts in the saved view are available. Confirm that dates, amounts and categories in **Cumulus-Journal.json** are readable. The [journal](../journal/README.md) omits names, persistent IDs, notes and plans. It cannot restore a workspace.
6. For the original authenticated JSON, choose **Full workspace**. Confirm that **Cumulus.json** contains sensitive plaintext. Pick a private destination, avoid a shared or synced Downloads folder and check your browser's download list. Retain the encrypted original and its separate key.

**Both files require care.** A journal can be identifying even with names removed. The full export contains the entire workspace, including names, amounts, notes, identifiers and plans. It does not contain a transferable subscription or bank consent. A browser, extension, password manager, clipboard history or device backup can retain material. The page clears its inputs and byte arrays, but JavaScript cannot guarantee erasure of memory, downloaded files or OS caches. Never share private data in an issue.

## Build and verify

Run from the root of the repository. The build reads the project's mark, background, fonts and licenses. No package installation or network connection is needed for the build or the Node tests.

```sh
node recovery/build.mjs --write Cumulus-Backup.html
node recovery/build.mjs --check Cumulus-Backup.html
node --test tests/backup.test.mjs tests/backup-journal.test.mjs
```

The first command refuses to overwrite a file. Build into a fresh path. Keep the output offline. Test only with synthetic data. With Playwright and its engines installed in a separate test tool directory, set `NODE_PATH` to those tools. Set `CUMULUS_AXE=1` with axe-core installed for the Chromium accessibility checks.

```sh
node tests/browser/backup.cjs chromium Cumulus-Backup.html
node tests/browser/backup.cjs webkit Cumulus-Backup.html
# Additional round trips on macOS with Xcode and Node
npm ci --ignore-scripts --no-fund --no-audit
bash tests/integration/backup-mac.sh
```

The browser tests check the correct key prompt for each format, file selection, drag and drop, keyboard input, German and English, rejected files and keys, counts up to 24 accounts and 12,000 entries, consent, clear-on-hide, byte equality of the download, storage and network use, and a simulated hosted page with disabled inputs. The Mac probe creates two temporary fictional exports with CryptoKit. For the rescue round trip, the operator code receives a single synthetic encrypted row from Swift. The probe verifies the extracted file with both native and Web Crypto readers and checks the exact JSON with the native importer. It compares a single-account journal with the actual Swift export, including decisions, merchant rules, groups, pending entries and a separate account. No user file is accepted by the probe.

## Document contract

[open.mjs](open.mjs) keeps the personal-only entry point and provides a separate portable reader. A personal export begins with the ASCII header `CUMULUS1`. The remaining bytes are CryptoKit's standard AES-GCM combined representation with a 12-byte nonce and 16-byte authentication tag. The header is authenticated as additional data.

A [single rescue file](../operator/snapshot.mjs) starts with `CMRESC01`, then an unsigned 32-bit big-endian byte count, a context of 1–640 bytes and the combined AES-GCM payload. The six context lines are CM1, HTTPS origin, owner UUID, workspace UUID, decimal revision and edit UUID. UUIDs are uppercase. The original context bytes are authenticated as additional data. Treat that unencrypted header as private. It is never displayed or used to make a connection. A history file can be valid even when newer edits exist. A key holder can still open their own offline copy after a server account closes.

In each case the matching key is a random 32-byte value, encoded as `CMK1-` followed by unpadded Base64URL. Only the authenticated document is considered. The reader checks the version, bounds and fields needed to count accounts and entries. It never interprets user text as HTML and returns the original bytes with no reserialization. Full import rules remain in `CumulusDocument.validated()`. Always test a restore before discarding the original.

The optional [journal export](journal.mjs) follows the [Swift exporter](../app/Sources/KonturCore/LedgerExchange.swift). It uses the current UTC day as the export date, preserves integer amounts and keeps pending or unresolved rows out of spending. If the saved account has a merchant rule or category group that would need a name outside the tested Latin folding set, use the native app. The reader refuses that journal instead of changing its classification. The full export remains available with a separate confirmation.

The browser artifact uses the built-in Web Crypto API. Script and style hashes are derived at build time. There is no network or tracking library, remote asset, service worker, remote file picker or key storage. A modified copy could remove these safeguards, so verify its provenance. Don't host an input form for backup keys. The reader excludes local device vaults, full host snapshots, raw sync rows, journal files and setup files.

## Deutsch

Mit der lokal gespeicherten **Cumulus-Backup.html** kannst du ein persönliches Backup oder eine einzelne Rettungsdatei unabhängig von der App als JSON-Datei öffnen. Die verschlüsselte Originaldatei bleibt unverändert.

1. Nutze eine vertrauenswürdige, lokal geprüfte Kopie auf deinem eigenen Rechner. Öffne sie direkt im Browser. Das funktioniert auch ohne Internet. In Webseiten und Vorschaufenstern bleibt die Eingabe gesperrt. Schalte keine Schutzfunktion des Browsers ab.
2. Wähle **DE**, dann **Backup auswählen**. Für ein persönliches **.cumulus**-Backup brauchst du den Backup-Schlüssel für genau diesen Export. Für die Rettungsdatei deines Anbieters brauchst du den ursprünglichen Wiederherstellungsschlüssel für die Synchronisierung. Ein Anmeldecode öffnet keine der beiden Dateien. Sende keinen Schlüssel an Support, Chat oder eine Webseite.
3. Vergleiche die Zahl der Konten und Buchungen. **Ohne Speichern schließen** beendet die Vorschau. Auch ein Tabwechsel schließt sie. Ein verlorener Schlüssel lässt sich hier nicht ersetzen.
4. Für ein einzelnes Konto wähle **Ein Konto**, prüfe Währung und Anzahl der Buchungen und bestätige den Hinweis. Zur Auswahl stehen die Konten mit Buchungen in der gespeicherten Ansicht. Über **Namen anzeigen** kannst du sie unterscheiden. **Cumulus-Journal.json** enthält Datum, Beträge, Währung, Kategorien und Buchungsstatus. Namen, dauerhafte Kennungen, Notizen und Pläne fehlen. Trotzdem können die Buchungen Rückschlüsse auf dich zulassen. Das Journal eignet sich für die Auswertung, nicht zur Wiederherstellung.
5. Falls der Browser eine gespeicherte Händlerregel oder Gruppenzuordnung nicht sicher nachbilden kann, speichert er kein Journal. Nutze dafür die App. Nach einem Kontowechsel oder einer Änderung der Auswahl musst du den Download erneut bestätigen.
6. Für eine vollständige, lesbare Kopie wähle **Alles**. Bestätige den Hinweis und speichere die Datei an einem geschützten Ort. **Cumulus.json** enthält den gesamten Arbeitsbereich im Klartext einschließlich Namen, Beträgen, Notizen und Planung. Prüfe den Download. Meide gemeinsam genutzte Ordner und automatische Cloud-Sicherungen. Browser, Erweiterungen, Passwortmanager und Zwischenablage können Kopien behalten.
7. Hebe das verschlüsselte Backup und den getrennt aufbewahrten Schlüssel auf. Prüfe eine Wiederherstellung in der App, bevor du ein Original entfernst. Für einen Transfer zu einem anderen Server kannst du das verschlüsselte Backup direkt in Cumulus importieren. Dazu ist der lesbare Export nicht erforderlich.

Eine Serverkopie kann älter als dein aktueller Stand sein. Die Datei enthält im Kopf die Serveradresse und technische Kennungen im Klartext. Prüfe die Herkunft, bewahre die Datei privat auf und gib sie auch nach der Kontolöschung nicht weiter. Sie lässt sich mit dem passenden Schlüssel weiterhin offline öffnen. Das Werkzeug ruft keinen Server auf und überschreibt keine neueren Änderungen.

Die Befehle oben erzeugen eine neue HTML-Datei und vergleichen sie mit dem geprüften Quellstand. Ein Prüfsummenvergleich mit einer Datei aus demselben Paket allein belegt nur die Unversehrtheit beim Kopieren. Der Aufbau der Sicherungsdateien ist im Abschnitt „Document contract“ dokumentiert.
