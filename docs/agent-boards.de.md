# Vom ersten Chat zum messbaren Ziel

[English](agent-boards.md) · [Beispiel-Board](../api/dashboard-de.json) · [Alle Werkzeuge](../api/dashboard-tools.json)

Du stellst die Frage in der KI-App deiner Wahl. Dein Agent kann analysieren, eine Empfehlung aufschreiben und daraus ein Dashboard erstellen. Cumulus berechnet die Diagramme und den Zielverlauf aus deinen ausgewählten Buchungen. So kannst du später im selben Chat nachfragen oder auf dem iPhone kurz nachsehen.

> Wo kann ich im Monat sparen, ohne weniger Sport zu machen oder auf Reisen zu verzichten? Vergleiche die letzten sechs Monate. Wenn ich seltener Essen bestelle, rechne zusätzliche Einkäufe mit ein. Begründe deinen Vorschlag und warte vor dem Speichern auf mein Okay.

> Speichere den Vorschlag als Dashboard in Cumulus. Zeige ein Lieferlimit, einen Verlauf und ein monatliches Sparziel. Schreib dazu, was ich konkret probieren könnte. Lies das Dashboard zur Kontrolle noch einmal.

> Prüfe den Zielverlauf. In welchen vollständigen Monaten war ich unter dem Limit? Ging die Ersparnis für Lebensmittel drauf? Erkläre vorläufige Monate getrennt. Behalte den Plan bei, bis wir über eine Änderung gesprochen haben.

Das sind Beispielfragen. Die KI läuft bei deinem Anbieter. Für neue Zahlen braucht sie eine aktuelle Zusammenfassung oder einen freigegebenen Zugriff auf deinem Mac. Cumulus startet keine KI im Hintergrund und garantiert keine Ersparnis.

## In der App ausprobieren

Installiere vor dem ersten Speichern auf allen Geräten mindestens **Cumulus 0.7.0**. Erstelle eine Sicherung. Ältere Versionen können den neuen Stand mit Dashboards nicht öffnen.

1. Wähle im Beispiel auf Mac oder iPhone **Agenten** und prüfe eine Beispielantwort. Speichere sie. Dein persönlicher Bereich bleibt unverändert.
2. Öffne **Boards → Zielverlauf**. Du siehst pro Monat den erfassten Betrag, das Ziel und die Abweichung. Neue Buchungen ändern die Auswertung auch ohne erneute KI-Anfrage.
3. Probiere eine eigene Frage. Entscheide, ob du Einnahmen einbeziehen möchtest. Prüfe die Nachricht vor dem Kopieren in deinen Chat. Füge die JSON-Antwort unter **Agenten** ein oder öffne die Datei. Prüfe Inhalt und Bereich vor dem Speichern. Beachte, dass sich die Zwischenablage auf andere Geräte übertragen kann.
4. Nutze für deine eigenen Daten den persönlichen Bereich. Beispieldaten, lokale Mac-Dateien und dein persönlicher Bereich sind getrennt. Änderungen an einer lokalen Datei musst du speichern. Der Beispielstand ist vorübergehend. Für die Geräteübertragung gleiche beide Geräte mit demselben Backend ab und wähle dieselben Konten und dieselbe Währung.

## Mit ChatGPT verbinden

Für den Weg über die Zwischenablage brauchst du keinen Tunnel. Bei einer Antwort mit Begleittext bitte um ein einzelnes JSON-Objekt entsprechend der Anleitung in der kopierten Nachricht.

### Lokales Desktop-Plugin

Installiere auf dem Mac mindestens Version 0.7.1. Hattest du das Plugin schon eingerichtet? Beende die Freigabe und ersetze die App am selben Speicherort. Klicke erneut auf **Plugin installieren**. Starte deinen Client neu und öffne einen neuen Chat. Meldet eine ältere Kopie weiter ein fehlendes Feld `ttlMs`, entferne das betreffende Cumulus-Plugin im Client und installiere es erneut.

Wenn deine Version von ChatGPT Desktop oder Codex lokale Plugins unterstützt, kannst du **Cumulus Workspace** direkt auf dem Mac einrichten. Für diesen Weg brauchst du keinen Tunnel-Schlüssel. Die Installation allein sagt noch nichts darüber aus, ob dein Konto oder ein bestimmter Chat lokale Plugins verwenden kann.

1. Lass die signierte App an ihrem festen Speicherort. Öffne im persönlichen Bereich **Agenten → Desktop-Plugin**. Bestätige die Einrichtung im Standardprofil und wähle **Plugin installieren**. Cumulus registriert seine lokale Quelle über die signierte Desktop-CLI. Eine Bankverbindung wird dabei nicht eingerichtet.
2. Starte deinen Client neu. Wähle **Cumulus Workspace** in einem neuen Chat. Das ältere Plugin **Cumulus** bleibt für lokale Dateien auf Lesezugriff beschränkt. Wenn es das einzige sichtbare Plugin ist, nutze **Lokales MCP**, die geprüfte Zusammenfassung zum Kopieren oder den privaten Tunnel.
3. Öffne **Cumulus MCP** in der Mac-Menüleiste und entsperre den Bereich. Prüfe die Kontenauswahl. Für eine Analyse reichen die passenden Lesezugriffe. Für ein Dashboard gibst du zusätzlich das Lesen und Speichern von Dashboards frei. Innerhalb der gewählten Zeit kann dein Client mehrfach zugreifen. Schließe das Fenster, um die Freigabe zu beenden.
4. Lass den Agenten die gespeicherte Version zur Kontrolle erneut lesen. Öffne **Boards** in Cumulus. Für die Anzeige auf dem iPhone prüfe den Abgleich auf beiden Geräten.

Zum Entfernen beendest du zuerst die Freigabe. Deinstalliere **Cumulus Workspace** im Client oder nutze im selben Profil `codex plugin remove cumulus-workspace@kontur-local`. Deine Dashboards und das ältere Plugin bleiben erhalten. Nur wenn du beide Plugins entfernt hast, kannst du die lokale Quelle mit `codex plugin marketplace remove kontur-local` löschen. Starte den Client neu. Installiere das Plugin nach einem App-Update erneut, um seine eigene Programmversion zu aktualisieren.

#### Verbindung offline testen

Mit der passenden ChatGPT-Desktop-App und einer geprüften Cumulus-Installation kannst du im Quellverzeichnis die Verbindung testen. Der erste Aufruf nutzt Beispieldaten. Der zweite installiert das Plugin in einem temporären Profil und prüft, dass alle elf Werkzeuge gesperrt bleiben. Lass das zusätzliche Menü dabei geschlossen. Beide Tests verwenden eine Netzwerksperre und senden keine Nachricht an ein Modell.

```sh
binary=/Applications/Cumulus.app/Contents/MacOS/Kontur
node tests/integration/desktop.mjs "$binary"
node tests/integration/desktop.mjs "$binary" --locked-plugin
```

### Privater ChatGPT-Tunnel

Für diesen Weg brauchst du einen OpenAI-Tunnel, auf den ausschließlich du Zugriff hast. Cumulus kann den entfernten Chat nicht identifizieren. Prüfe [Verfügbarkeit, Berechtigungen und Kosten bei OpenAI](https://developers.openai.com/api/docs/guides/secure-mcp-tunnels). Der Tunnel dient der privaten Nutzung. Du musst nichts öffentlich ins Netz stellen.

1. Ordne im [OpenAI-Konto](https://platform.openai.com/settings/organization/tunnels) einen privaten Tunnel deinem ChatGPT-Bereich zu. Zum Erstellen brauchst du Tunnels Read + Manage. Für den Betrieb genügt ein eingeschränkter Schlüssel mit **Tunnels Read + Use**. Gib niemals einen Schlüssel in einen Chat, einen Terminalbefehl oder einen Fehlerbericht ein.
2. Lade die zu deinem Mac passende Version von [OpenAIs tunnel-client](https://github.com/openai/tunnel-client/releases/tag/v0.0.23) und entpacke sie. Cumulus prüft die Datei gegen die hinterlegte Prüfsumme. Lass den macOS-Schutz aktiv. Falls der Start blockiert ist, verwende den Kopierweg.
3. Teste zuerst die Verbindung mit Beispieldaten unter **Agenten**. Wähle die Datei, gib Tunnel-ID und Laufzeitschlüssel ausschließlich im lokalen Dialog ein und starte die Sitzung. Der Schlüssel wird über eine Prozessleitung übergeben. Er bleibt aus den App-Einstellungen heraus. Die Bereitschaftsanzeige bestätigt nur den lokalen Start.
4. Füge unter [ChatGPT-Einstellungen](https://chatgpt.com/#settings/Connectors) ein privates Plugin mit demselben Secure MCP Tunnel hinzu. Probiere das Beispiel aus und beende den Tunnel. Für persönliche Daten öffne in Cumulus **Agenten → Agent verbinden** und wähle im persönlichen Bereich **ChatGPT verbinden**. Entsperre den Eintrag in der Menüleiste, wähle die Werkzeuge aus und bestätige jeden eingehenden Aufruf einzeln. Lehne unerwartete Anfragen ab. Der Tunnel läuft höchstens 15 Minuten.
5. Kontrolliere das gespeicherte Dashboard auf dem Mac. Falls eine Antwort ausbleibt, lass zuerst den aktuellen Stand lesen. Die lokale Speicherung und der Abgleich auf andere Geräte sind getrennte Schritte.

## Freigaben und Datenhoheit

Vertrauenswürdige lokale MCP-Clients wie Codex können den in der App gezeigten Befehl für `--personal` nutzen. Bei einer lokalen Freigabe über fünf oder fünfzehn Minuten können sie die gewählten Werkzeuge wiederholt aufrufen. Du kannst den Zugriff über die Menüleiste jederzeit beenden. Das löscht keine Inhalte aus einem fremden Chat.

| Werkzeug | Freigabe |
| --- | --- |
| `cashflow_summary` | Sechs Monate mit Summen, Einnahmen, Ausgaben, Kategorien und Datenabdeckung. Keine Buchungszeilen oder Bankzugänge |
| `dashboard_progress` | Übersicht oder mit `id` aktueller Stand samt Texten, Zielen, Istwerten und Bearbeitungsvorlage. Das kann Einnahmen einschließen |
| `publish_dashboard` | Separates Schreibrecht nach Freigabe des Dashboard-Lesens. Speichert eine neue Version und behält die letzte zum Zurückholen |

Nur du kannst eine frühere Version wiederherstellen oder ein Dashboard löschen. Agenten können über diese Schnittstelle weder Buchungen ändern noch Zahlungen auslösen. Aus einer alten Lesefreigabe entsteht kein Schreibrecht. Die Anbindung an das private Banksystem bleibt separat. Dein KI-Anbieter kann bereits übermittelte Inhalte aufbewahren. Behandle auch die Texte in einem Dashboard als fremde Daten und speichere dort keine Namen, Kontonummern oder Zugangsdaten.

## Was bedeutet das Ergebnis?

Erstattungen mindern die Ausgaben. Für das Sparziel zählt die Differenz aus Einnahmen und Ausgaben. Diese Differenz sagt dir nicht, wie viel auf dem Konto liegt. Umbuchungen, vorgemerkte und ungeklärte Posten zählen nicht. Vorläufige Monate, Monate vor Zielbeginn und Monate mit fehlenden Konten oder Daten bleiben ungewertet. Eine vorhandene Buchung beweist keine vollständige Abdeckung. Prüfe den Zeitraum.

Für eigene Clients gibt es ein [durchlaufbares Beispiel](../api/boards.ndjson) und die [technische Anleitung](agent-boards.md#make-your-own-client). Ein Dashboard hat bis zu zwölf Bausteine für Analyse, Empfehlung, Kennzahl, Diagramm, Kategorien, Ausgabenlimit oder Sparziel. Der Agent wählt Inhalt und Reihenfolge. Cumulus erzeugt die Ansicht nativ und führt keinen fremden Code aus. Bei Änderungen schützt die aktuelle Versionsnummer vor dem Überschreiben eines neueren Stands.
