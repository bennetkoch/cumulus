<p align="center"><img alt="" width="84" src="assets/kontur.png"></p>

# Cumulus

**Deine Bankdaten für KI-Agenten. Du bestimmst, was sie sehen.**

[Website](https://bennetkoch.github.io/kontur-mac/de/) · [Mac-Download](https://github.com/bennetkoch/cumulus/releases/latest/download/Cumulus-Mac.zip) · [Eigener Server](docs/self-hosting.de.md) · [MCP](api/) · [English](README.md)

[Sync ohne Terminal einrichten](https://bennetkoch.github.io/kontur-mac/de/setup/) · [Prüfung lesen](setup/check.sql) · [Einrichtung lesen](setup/install.sql)

![Sparplan und Rückblick auf dem Mac mit fiktiven Beispieldaten](assets/de/plan-small.webp)

Reichen vier Bestellungen pro Monat, um 150 € zu sparen? Für den Beispielhaushalt ergeben sich **106,98 € pro Monat**, wenn eine selbst gekochte Mahlzeit 6 € kostet. [Ändere die Annahmen](https://bennetkoch.github.io/kontur-mac/de/#demo) oder [prüfe die Berechnung](api/habit.json).

Cumulus wertet Kontoauszüge aus, zeigt Veränderungen und testet Sparpläne anhand vergangener Monate. Acht Werkzeuge stehen lokalen KI-Clients auf dem Mac zur Verfügung. Du wählst die Werkzeuge und die Zugriffszeit. Cumulus löst keine Zahlungen aus.

## So startest du

- **Mac** · [Signierte und von Apple notarisierte ZIP-Datei](https://github.com/bennetkoch/cumulus/releases/latest) für Apple Silicon ab macOS 14 laden. Eine ältere Version beenden, Cumulus.app nach Programme ziehen, öffnen und oben auf DE wechseln. Mit dem Beispielhaushalt kannst du sofort loslegen.
- **iPhone** · Native App ab iOS 17, derzeit [aus dem Quellcode mit Xcode](docs/development.md#iphone). Buchungen, Monatsansicht, Pläne, Importe und verschlüsselter Abgleich sind enthalten. Noch kein öffentlicher TestFlight- oder App-Store-Download. Auf dem iPhone prüfst du eine Frage vor dem Teilen. Der MCP-Prozess läuft auf dem Mac.
- **Andere Systeme** · Den [Offline-Reader](journal/Cumulus-Reader.html) und die [Beispieldaten](journal/example.json) herunterladen. Öffne die HTML-Datei und wähle die JSON-Datei. Kompatible Finanze- und Open-Banking-Rails-Exporte lassen sich lokal prüfen. Das ist keine Live-Verbindung zur Bank.

<p align="center">
  <img src="assets/de/iphone-overview.webp" width="29%" alt="Beispielziel auf dem iPhone">
  <img src="assets/de/iphone-scenario.webp" width="29%" alt="Sparpotenzial berechnen">
  <img src="assets/de/iphone-agent.webp" width="29%" alt="Frage vor dem Teilen prüfen">
</p>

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
app/.build/debug/Kontur --mcp < api/demo.ndjson
```

Das Beispiel nutzt fiktive Daten. Der interne Name Kontur bleibt für vorhandene Installationen erhalten. [Entwicklung](docs/development.md) · [Datentransfer und Löschung](docs/portability.md) · [Tests](docs/testing.md) · [Sicherheit](SECURITY.md) · [Mitmachen](CONTRIBUTING.md) · [Apache-2.0](LICENSE)
