# Open a Cumulus backup offline

[Deutsch](#deutsch) · [Swift format](../app/Sources/KonturCore/CumulusDocument.swift) · [Other export types](../docs/portability.md)

A personal backup and the key you saved with that export are enough to retrieve the original JSON document on a computer. No subscription, account, installed Cumulus app or live server is required. This tool cannot recover a lost key. It never writes to the original backup or a workspace.

## Use a copy you trust

1. Build the tool from a reviewed checkout using Node 24, or independently verify the SHA-256 digest of a trusted copy. A checksum delivered next to a file only helps detect accidental damage. Never enter a key in a website, cloud preview, support request, chat or untrusted copy.
2. On a private computer open the downloaded **Cumulus-Backup.html** in a current desktop browser. You can disconnect from the internet. This tool deliberately disables file and key entry in a web page or embedded preview. Some environments restrict local files. Keep those protections in place and use the native app if needed.
3. Select the personal **.cumulus** backup and enter the backup key generated for this specific export. Each new export has its own key. A sync recovery key or email code cannot substitute for it. Changing tabs closes an open preview.
4. Review the counts. To finish without a download, choose **Close without saving**. If you need the exact original bytes, acknowledge that **Cumulus.json** contains sensitive plaintext. Pick a private destination, avoid a shared or synced Downloads folder and check your browser's download list. Retain the encrypted original and its separate key.

**The output requires care.** It contains the entire workspace, including names, amounts, notes, identifiers and plans. It does not contain a transferable subscription or bank consent. A browser, extension, password manager, clipboard history or device backup can retain material. The page clears its inputs and byte arrays, but JavaScript cannot guarantee erasure of memory, downloaded files or OS caches. Never share private data in an issue.

## Build and verify

Run from the root of the repository. The build reads the project's mark, background, fonts and licenses. No package installation or network connection is needed for the build or the Node tests.

```sh
node recovery/build.mjs --write Cumulus-Backup.html
node recovery/build.mjs --check Cumulus-Backup.html
node --test tests/backup.test.mjs
```

The first command refuses to overwrite a file. Build into a fresh path. Keep the output offline. Test only with synthetic data. With Playwright and its engines installed in a separate test tool directory, set `NODE_PATH` to those tools. Set `CUMULUS_AXE=1` with axe-core installed for the Chromium accessibility checks.

```sh
node tests/browser/backup.cjs chromium Cumulus-Backup.html
node tests/browser/backup.cjs webkit Cumulus-Backup.html
# Additional round trip on macOS with Xcode and Node
bash tests/integration/backup-mac.sh
```

The browser tests check file selection, drag and drop, keyboard input, German and English, rejected files and keys, counts up to 24 accounts and 12,000 entries, consent, clear-on-hide, byte equality of the download, storage and network use, and a simulated hosted page with disabled inputs. The Mac probe creates a temporary fictional export with the project's CryptoKit implementation, passes it through the same reader core, then calls the native JSON importer. No user file is accepted by the probe.

## Document contract

[open.mjs](open.mjs) accepts a version 1 personal export only. The first eight bytes are the ASCII header `CUMULUS1`. The remaining bytes are CryptoKit's standard AES-GCM combined representation with a 12-byte nonce and 16-byte authentication tag. The header is authenticated as additional data. The matching key is a random 32-byte value, encoded as `CMK1-` followed by unpadded Base64URL. Only the authenticated document is considered. The reader checks the version, bounds and fields needed to count accounts and entries. It never interprets user text as HTML and returns the original bytes with no reserialization. Full import rules remain in `CumulusDocument.validated()`. Always test a restore before discarding the original.

The browser artifact uses the built-in Web Crypto API. Script and style hashes are derived at build time. There is no network or tracking library, remote asset, service worker, remote file picker or key storage. A modified copy could remove these safeguards, so verify its provenance. Don't host an input form for backup keys. The reader excludes local device vaults, operator snapshots, rescue files, sync rows, journal files and setup files.

## Deutsch

Mit der lokal gespeicherten **Cumulus-Backup.html** kannst du ein persönliches Backup unabhängig von der App als JSON-Datei öffnen. Die verschlüsselte Originaldatei bleibt unverändert.

1. Nutze eine vertrauenswürdige, lokal geprüfte Kopie auf deinem eigenen Rechner. Öffne sie direkt im Browser. Das funktioniert auch ohne Internet. In Webseiten und Vorschaufenstern bleibt die Eingabe gesperrt. Schalte keine Schutzfunktion des Browsers ab.
2. Wähle **DE**, dann **Backup auswählen**. Wähle die Datei mit der Endung **.cumulus** und gib den Backup-Schlüssel für genau diesen Export ein. Verwechsle ihn nicht mit dem Anmeldecode oder dem Wiederherstellungsschlüssel für die Synchronisierung. Sende keinen Schlüssel an Support, Chat oder eine Webseite.
3. Vergleiche die Zahl der Konten und Buchungen. **Ohne Speichern schließen** beendet die Vorschau. Auch ein Tabwechsel schließt sie. Ein verlorener Schlüssel lässt sich hier nicht ersetzen.
4. Nur wenn du eine lesbare Kopie benötigst, bestätige den Hinweis und speichere die Datei an einem geschützten Ort. **Cumulus.json** enthält den gesamten Arbeitsbereich im Klartext einschließlich Namen, Beträgen, Notizen und Planung. Prüfe den Download. Meide gemeinsam genutzte Ordner und automatische Cloud-Sicherungen. Browser, Erweiterungen, Passwortmanager und Zwischenablage können Kopien behalten.
5. Hebe das verschlüsselte Backup und den getrennt aufbewahrten Schlüssel auf. Prüfe eine Wiederherstellung in der App, bevor du ein Original entfernst. Für einen Transfer zu einem anderen Server kannst du das verschlüsselte Backup direkt in Cumulus importieren. Dazu ist der lesbare Export nicht erforderlich.

Die Befehle oben erzeugen eine neue HTML-Datei und vergleichen sie mit dem geprüften Quellstand. Ein Prüfsummenvergleich mit einer Datei aus demselben Paket allein belegt nur die Unversehrtheit beim Kopieren. Der Aufbau der Sicherungsdateien ist im Abschnitt „Document contract“ dokumentiert.
