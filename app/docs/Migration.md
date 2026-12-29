# Eine bestehende Installation übernehmen

> Diese Anleitung beschreibt die bestehende Kontur-Schnittstelle in Cumulus. Für den verschlüsselten persönlichen Bereich auf Mac und iPhone siehe [Cumulus](../../README.de.md) und [Self-Hosting](../../docs/self-hosting.md).

Bei einer kompatiblen Installation reicht [der gemeinsame Mac- und Webmodus](Shared.md). Beide Oberflächen arbeiten dann gegen dieselbe Datenquelle. Dieser Wechsel der Oberfläche lässt die Bankfreigaben im bestehenden Dienst. Für einen Wechsel des eigentlichen Backends oder der Provider-Anwendung gelten zusätzliche Prüfungen.

## Vergleich vor einem Backendwechsel

Die risikoärmste erste Stufe ist eine neue Oberfläche über dem bisherigen, geschützten Leser. Die ursprüngliche Installation bleibt für Salden, Bankfreigaben, automatische Abrufe, Belege und Korrekturen zuständig. Ein zweiter paralleler Abruf kann Kontingente belasten und Daten auseinanderlaufen lassen.

## Lesender Vergleich

Ein Adapter des Eigentümers kann der Mac-App einen einmaligen Stand per Standardeingabe übergeben. [Handoff.swift](../Sources/KonturCore/Handoff.swift) definiert das Format. Das Quellpaket enthält keinen solchen Zugang zu einer realen Installation. Der [Pakettest](../scripts/check-handoff.py) erzeugt nur erfundene Daten.

- `--check-handoff` akzeptiert eine Pipe mit höchstens 4 MB. Eine interaktive Eingabe im Terminal wird abgelehnt. Das Ergebnis sind lediglich Anzahlen. Bei einem Widerspruch endet der Vergleich mit Status 65 und ohne Teilergebnis.
- `--review-handoff` öffnet eine maskierte Ansicht für höchstens 15 Minuten. Bei Fokusverlust werden Namen und Beträge wieder verborgen. Der Bericht erhält keine Schreibfunktion, kein MCP-Werkzeug und keinen Cloud-Export.
- Der Adapter liefert Version 1, Kontrollsummen für Anzahl und Konten, einen UTC-Zeitstempel, Stichtag, Währungen, lokale Kontonamen, Status und Bewegungsart je Zeile sowie die unabhängig errechneten Summen je Währung und Monat. Er verwendet eindeutige gehashte Buchungsschlüssel. Keine API-Sitzung, Bankkennung, vollständige Kontonummer oder Zugangsdaten übertragen.
- Die App prüft die Kontenzuordnung und die eindeutigen Zeilen. Nur gebuchte Käufe und Erstattungen verändern die Nettoausgaben. Einnahmen zählen separat. Vorgemerkte oder unklare Zeilen bleiben außerhalb der Beträge. Der Abgleich prüft jede Kategorie und jeden Cent.
- **Was wäre, wenn?** vergleicht die günstigsten und teuersten ersetzbaren Käufe einer vom Eigentümer gewählten Kategorie. Es müssen mindestens vier gebuchte Käufe vorliegen. Erstattungen und die eingestellten Ersatzkosten mindern das Ergebnis. Die Spanne gilt für die vorhandenen Daten und ist keine monatliche Prognose.

## Was eine Übereinstimmung bedeutet

Sie zeigt, dass der Adapter die übergebenen Zeilen nach denselben Regeln wie die Quelle zusammenfasst. Sie beweist weder die Vollständigkeit der Bankhistorie noch die Höhe eines Buchsaldos. Gleichartige Fehler auf beiden Seiten oder gemeinsame fehlende Zeilen kann der Vergleich nicht erkennen. Ein Quellenhinweis kann sich auf mehrere Prüfpunkte beziehen.

## Vor einem tatsächlichen Wechsel

1. Halte die bisherige Installation, den gesicherten Wiederherstellungsweg und die Bankfreigaben aktiv. Vergleiche mehrere Stände einschließlich mindestens eines Monatswechsels und einer Vormerkung, die gebucht wird.
2. Ordne Konten anhand stabiler Identität und Währung zu. Vergleiche Belege, Schulden, ausstehende Zuordnungen, Saldoart und Stichtag separat. Kreditrahmen, Wertpapiere und verfügbare Beträge dürfen keine Buchsalden ersetzen.
3. Prüfe vor jedem Wechsel der Provider-Anwendung, ob der Anbieter die Sitzung im gleichen Anwendungskontext weiter akzeptiert. Ein neuer Schlüssel oder ein anderer Betreiber kann eine persönliche Freigabe erfordern. Bankzugänge gehören weder ins Repository noch in die Befehlszeile.
4. Prüfe das Datenmodell, das Verhalten bei fehlenden Seiten, Rechte beider Agenten und den Rückweg. Lege erst danach fest, welche Instanz künftig schreibt. Die aktuelle Vorschau führt keine Umschaltung aus.

Zurück zur bisherigen Oberfläche genügt während der Vorschau jederzeit. Schließe die Leseansicht. Am bisherigen Backend wurde dabei nichts verändert.

