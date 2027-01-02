<p align="center"><img alt="" width="84" src="assets/kontur.png"></p>

# Cumulus

**Deine Bankdaten für KI-Agenten. Du bestimmst, was sie dürfen.**

[Website](https://cumulus.bennetk.com/de/) · [Mac-Download](https://github.com/bennetkoch/cumulus/releases/latest/download/Cumulus-Mac.zip) · [Eigener Server](docs/self-hosting.de.md) · [ChatGPT](docs/agent-boards.de.md) · [MCP](api/) · [English](README.md)

[Sync ohne Terminal einrichten](https://cumulus.bennetk.com/de/setup/) · [Prüfung lesen](setup/check.sql) · [Einrichtung lesen](setup/install.sql)

![Monatsübersicht, Kategorien und Agenten-Dashboard auf dem Mac mit Beispieldaten](assets/de/plan-small.webp)

**„Ich bestelle weniger Essen. Ist der Einkauf dafür teurer geworden?“**

Stell die Frage in deinem Chat. Gib deinem Agenten für wenige Minuten die passenden Summen frei. Lass ihn einen Vorschlag machen, ein Monatslimit speichern und die Entwicklung im Dashboard zeigen. Cumulus berechnet die Zahlen aus deinen Buchungen. Frag nächsten Monat im Chat nach oder sieh auf dem iPhone nach, wie es läuft.

[Beispiel-App öffnen](https://cumulus.bennetk.com/sample/?lang=de) · [Chat ansehen](https://cumulus.bennetk.com/de/#demo) · [Agent verbinden](docs/agent-boards.de.md) · [Alle elf Werkzeuge](api/dashboard-tools.json)

**Im Browser ausprobieren** · Die [Beispiel-App](https://cumulus.bennetk.com/sample/?lang=de) nutzt sechs fiktive Monate. Wähle **Agenten → Beispielantwort** oder kopiere die Beispielfrage in einen Chat. Füge nur die JSON-Antwort wieder ein. Lade den Entwurf herunter, wenn du ihn behalten möchtest. Beim Neuladen verschwindet er. Bitte gib keine privaten Daten ein.

Cumulus ist Open Source. Du kannst offline arbeiten oder deinen verschlüsselten Bereich über einen eigenen Server abgleichen. Du brauchst kein Abo bei Cumulus. Dein KI-Anbieter sieht die Informationen, die du mit ihm teilst. Aktualisiere vor dem ersten Dashboard alle Geräte auf mindestens 0.7.0 und erstelle eine Sicherung.

**Mit ChatGPT starten** · Richte auf einem kompatiblen Mac das [lokale Plugin](docs/agent-boards.de.md#lokales-desktop-plugin) ein. Du kannst auch eine geprüfte Zusammenfassung kopieren und die Antwort zurück in die App holen. Der Desktop-Zugriff startet gesperrt. Du entscheidest getrennt, ob dein Agent lesen und ob er Dashboards speichern darf.

## So startest du

- **Mac** · [Signierte und von Apple notarisierte ZIP-Datei](https://github.com/bennetkoch/cumulus/releases/latest) für Apple Silicon ab macOS 14 laden. Eine ältere Version beenden, Cumulus.app nach Programme ziehen, öffnen und oben auf DE wechseln. Probiere **Agenten → Beispielantwort ansehen** aus. Nutze für das [Desktop-Plugin](docs/agent-boards.de.md#lokales-desktop-plugin) mindestens Mac 0.7.1. Wähle nach dem Update erneut **Plugin installieren**. Bevor du das erste Dashboard speicherst, aktualisiere alle Geräte auf mindestens 0.7.0 und lege eine Sicherung an.
- **iPhone** · Native App ab iOS 17, derzeit [aus dem Quellcode mit Xcode](docs/development.md#iphone). Buchungen, Monatsansicht, Dashboards, Zielverlauf, Importe und verschlüsselter Abgleich sind enthalten. Noch kein öffentlicher TestFlight- oder App-Store-Download. Auf dem iPhone prüfst du eine Frage vor dem Teilen. Der MCP-Prozess läuft auf dem Mac.
- **Andere Systeme** · Den [Offline-Reader](journal/Cumulus-Reader.html) und die [Beispieldaten](journal/example.json) herunterladen. Öffne die HTML-Datei und wähle die JSON-Datei. Kompatible Finanze- und Open-Banking-Rails-Exporte lassen sich lokal prüfen. Das ist keine Live-Verbindung zur Bank.

<p align="center">
  <img src="assets/de/iphone-overview.webp" width="29%" alt="Übersicht auf dem iPhone">
  <img src="assets/de/iphone-scenario.webp" width="29%" alt="Monatlichen Zielverlauf prüfen">
  <img src="assets/de/iphone-agent.webp" width="29%" alt="Frage vor dem Teilen prüfen">
</p>

## Eigene Daten für ein Board

**Quellcode-Vorschau 0.7.3.** Öffne am Mac **Geräte und Sync → Daten**. Starte mit einer Datei oder deiner eigenen zulässigen privaten Enable-Banking-Anwendung. Prüfe vor dem Import die Kontenauswahl. Bei einem bereits gekoppelten Bericht startest du direkt dort. Dein bisheriger Abruf läuft weiter. Du bestimmst, was du übernimmst. [Weg auswählen und Ergebnis prüfen](docs/personal-sync.de.md).

## Von der Frage zum Zielverlauf

1. **Fragen.** Im Beispiel könnte der Haushalt im Schnitt 106,98 € im Monat sparen. Die [Simulation](api/habit.json) setzt 6 € je selbst gekochtem Ersatzessen an.
2. **Speichern.** Bitte den Agenten um ein Lieferlimit von 150 € pro Monat. Öffne [die Beispielantwort](api/dashboard-de.json) unter Agenten. Im Beispiel bleibt alles in der jeweiligen Sitzung.
3. **Prüfen.** Im Oktober lag der Haushalt 63,40 € über dem Limit. Für November steht ein Posten aus. Der Monat bleibt vorerst ungewertet.

![Analyse, Ausgabenlimit und Verlauf auf dem Mac](assets/de/scenarios-small.webp)

Für eigene Daten öffne am Mac **Agenten → Agent verbinden**. Wähle die erlaubten Werkzeuge und die Dauer. Speichern gibst du separat frei. Diese Schnittstelle kann Dashboards ändern. Buchungen, Konten und Zahlungen bleiben geschützt.

## Du bestimmst den Speicherort

Wähle beim Export im persönlichen Bereich **Journal** und dann ein Konto. Öffne die JSON-Datei im [Offline-Reader](journal/). So kannst du die Monatsbeträge auch ohne Cumulus prüfen. Konto- und Händlernamen fehlen bewusst. Einzelne Zahlungen können trotzdem erkennbar sein. Für den Umzug mit allen Plänen nimm die verschlüsselte Sicherung.

Lokal ist Cumulus kostenlos und ohne Konto nutzbar. Auch für den [Abgleich über dein eigenes Supabase-Projekt](docs/self-hosting.de.md) zahlst du nichts an Cumulus. Es können Kosten bei deinem Anbieter anfallen. Für **Cumulus Cloud** sind 2,99 € monatlich für den Betrieb vorgesehen. Registrierung und Verkauf sind geschlossen. [Kalkulation](docs/pricing.md)

Der Inhalt deines persönlichen Bereichs wird vor dem Abgleich verschlüsselt. Der Betreiber sieht unter anderem Konto-, Größen- und Zugriffsmetadaten. Sichere Schlüssel und verschlüsselte Datei getrennt und teste die Wiederherstellung. CSV und JSON liegen unverschlüsselt vor. Ein KI-Client kann freigegebene Ergebnisse an seinen Anbieter weiterleiten. Ein Widerruf löscht bereits übermittelte Antworten nicht. Für den optionalen separaten Betreiberdienst gelten andere Zugriffsrechte.

**Zweites Gerät verbinden** · Ab Version 0.6.1 kannst du die Serveradresse und den öffentlichen Schlüssel als Einrichtungsdatei mitnehmen. Vergleiche die Adresse vor dem Verbinden. Melde dich auf dem zweiten Gerät an und gib den Wiederherstellungsschlüssel separat ein. [Anleitung](docs/self-hosting.de.md#5-zweites-gerät-prüfen)

## Selbst bauen und prüfen

```sh
git clone https://github.com/bennetkoch/cumulus.git
cd cumulus
(cd app && swift build --product Kontur)
app/.build/debug/Kontur --agent-demo < api/boards.ndjson
```

Das Beispiel nutzt fiktive Daten. Der interne Name Kontur bleibt für vorhandene Installationen erhalten. [Entwicklung](docs/development.md) · [Datentransfer und Löschung](docs/portability.md) · [Tests](docs/testing.md) · [Sicherheit](SECURITY.md) · [Mitmachen](CONTRIBUTING.md) · [Apache-2.0](LICENSE)
