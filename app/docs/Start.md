# Kontur in drei Minuten

> Diese Anleitung beschreibt die bestehende Kontur-Schnittstelle in Cumulus. Für den verschlüsselten persönlichen Bereich auf Mac und iPhone siehe [Cumulus](../../README.de.md) und [Self-Hosting](../../docs/self-hosting.md).

Die Vorschau läuft auf einem Mac mit Apple-Chip und macOS 14 oder neuer. Öffne die entpackte App oder probiere die einzelne HTML-Datei im Browser aus. Wenn macOS das Öffnen verhindert, lass die Sicherheitseinstellungen unverändert. Im Quellpaket erzeugt `scripts/build-mac.sh` eine lokale App.

Im Mac-Client kannst du zwischen Deutsch und Englisch wechseln. **Unlock** entspricht **Entsperren**, **Agents** entspricht **Agenten**. Die folgenden Schritte verwenden die deutschen Beschriftungen.

## Bereits registrierter Mac

**Kontur → Entsperren** öffnet die gemeinsame Ansicht. Lass die bestehenden Bankfreigaben im bisherigen Dienst. Unter **Zahnrad → Nebeneinander arbeiten** bleibt die Mac-Ansicht bei einem Wechsel in Safari sichtbar. Für einen Test öffne **Agenten → Zugriff**. Wähle Konten, Werkzeuge und ein Ablaufdatum. Vergleiche vor der Bestätigung die **Vorschau** mit deiner Auswahl. Weitere Schritte je Client stehen unter [Agenten](Agents.md). [Mac und Web](Shared.md) erklärt den Parallelbetrieb.

## Agenten ohne Konto testen

Öffne die einzelne Datei **Kontur-Agenten.html**. Unter **Ansicht testen** kannst du mit Beispieldaten prüfen, was ein Agent sehen würde. Probiere einen Zeitraum oder entferne eine Berechtigung. Pausieren und Widerrufen wirken hier nur bis zum Neuladen. Die [Bauanleitung](../README.md) erzeugt diese Datei aus dem Quellpaket.

Die weiteren Schritte gelten für die eigenständige Finanzvorschau auf einem Gerät ohne Profil.

## Erst ausprobieren

1. Auf **Start** siehst du einen fiktiven Haushalt. Das Ziel beträgt 150 € im Monat. Öffne **Ziel**, gib einen eigenen Betrag ein oder wechsle zwischen Sanft, Ausgewogen und Intensiv. **Prioritäten** schützt das, woran du festhalten möchtest.
2. Öffne **Kombination finden**. Im Beispiel kosten selbst gekochte Alternativen 6 € oder 8 €. Die Rechnung zieht diese Beträge ab. Ändere Häufigkeit und Ersatzkosten und prüfe den schwächsten Monat.
3. **Pläne vergleichen** stellt Varianten nebeneinander. Die Vorschläge betreffen zum Teil dieselben Käufe. Addiere die Effekte nicht.
4. Halte auf **Start** die Limits für den nächsten Monat fest. Unter **Monat** bleibt der gespeicherte Vergleich erhalten, auch wenn du weitere Ziele testest. Das Beispiel zeigt ein erfundenes Monatsende. Die Webvorschau behält diesen Plan nur bis zum Neuladen.

## Eigene Daten auf dem Mac

Unter **Daten → Datei öffnen** wählst du einen [Auszug](Import.md). Der erste Import trennt die Echtdaten vom Beispiel. Wähle danach das bestehende Konto zum Ergänzen oder gib dem neuen Konto einen eigenen Namen. Prüfe unter **Daten → Buchungen** die offenen Zeilen und mögliche Umbuchungen. **Konten** ändert Reihenfolge und Namen. Eine Währung bleibt immer für sich.

**Ausgaben** erklärt, ob sich die Zahl der Käufe, der durchschnittliche Betrag oder die Erstattungen verändert haben. Mit **Zuordnen** änderst du die Kategorie. Unter **Fixkosten** ist ein regelmäßiger Betrag ein Hinweis, keine Vertragsbestätigung. Es wird nichts gekündigt.

Bei weniger als sechs Monaten können für einzelne Kategorien bereits Spannen angezeigt werden. Sie beziehen sich auf den erfassten Zeitraum. Der nächste Import ergänzt die vorhandenen Buchungen. Prüfe vor dem Bestätigen eines Monats alle beteiligten Konten und Auszüge. Veränderte Buchungen machen einen erneuten Abgleich nötig.

Über **Daten → Speicher** kannst du den Arbeitsbereich verschlüsselt auf diesem Mac sichern. Speichere Änderungen vor dem Schließen und bewahre deine Originalauszüge unabhängig auf. Der Schlüssel liegt im lokalen Schlüsselbund. Ohne ihn kann die Datei nicht wiederhergestellt werden.

## Agent verbinden

**Schnellster Weg** · **Agent fragen** bereitet einen Text mit den sichtbaren Auswertungen vor. Lies ihn vor dem Kopieren. In der Webvorschau stammen alle Werte aus dem Beispiel. Ein eingefügter Text kann beim Chat-Anbieter verbleiben.

**Direkter Lesezugriff** · Lege Kontur zuerst an seinen endgültigen Speicherort. Öffne in der normalen Mac-App **Agenten → Agent verbinden** und wähle einen Weg.

- **ChatGPT Desktop** registriert nach deiner Bestätigung die lokale Quelle `kontur-local` und das Plugin im Standardprofil der unterstützten Desktop-CLI. Öffne den Desktop-Client danach neu und wähle Kontur in einem neuen Chat. Falls nur die Quelle registriert ist, wähle dort das Plugin aus. Die Verfügbarkeit hängt vom Client und deinem Konto ab.
- **Codex CLI** zeigt den passenden Befehl an. Für **Anderer MCP-Client** übernimm nur den angezeigten Servereintrag in deine bestehende Konfiguration. Überschreibe keine anderen Server.

Sobald der Client Kontur aufruft, erscheint die verbundene Sitzung in der Mac-Menüleiste. Sie ist vom normalen Fenster getrennt. Teste sie mit Beispieldaten. Lade für eigene Auswertungen den lokal gespeicherten Stand in dieser Sitzung. **Agenten → Freigabe prüfen** öffnet die befristete Freigabe. Prüfe Kontoauswahl und Währung. Der Client kann die Summen an seinen Modellanbieter übertragen. Er erhält über die Werkzeuge keine Händlernamen, Buchungstexte oder Zugangsdaten.

Eine private Freigabe endet nach 15 Minuten, nach Widerruf oder bei einem Wechsel der ausgewerteten Daten. Ein Vorschlag braucht deine Bestätigung in der App. Ein Widerruf verhindert weitere Abfragen. Er löscht keine bereits übertragenen Chatnachrichten.

## Gestaltung und iPhone

Das Zahnrad öffnet **Design**. Spektrum ist der Standard. Ändere Akzent, Kontrastfarbe, Hintergrund, Tiefe oder erhöhten Kontrast. Über **Design übertragen** kannst du denselben Code auf die anderen Geräte übernehmen. Der Code enthält nur die Darstellung.

Die [native iPhone-App](Cloud.md) ist ein optionaler Leser für verschlüsselte Auswertungen. Sie lässt dich lokal Ziele ausprobieren und Fragen für einen Chat vorbereiten. Sie übernimmt keine Bankfreigaben. Für eigene Bankabrufe siehe [Enable Banking](Bank.md).

## Entfernen

Widerrufe eine laufende Freigabe und entferne im verwendeten Client nur den Eintrag für Kontur. Falls gewünscht, lösche die separate Cloud-Kopie nach Anmeldung, trenne das iPhone und entferne gemerkte Sitzungs-IDs. Lösche einen lokalen Arbeitsbereich nur, wenn du seine Inhalte nicht mehr benötigst. Entferne zuletzt die App. Eine Bankfreigabe kannst du bei der Bank oder beim Anbieter widerrufen. Das Entfernen der App allein beendet diese Freigabe nicht.
