# Enable Banking für das eigene Konto

Die Verbindung ist optional. Für den Einstieg genügt eine lokale Datei. Kontur greift über die persönliche Anwendung ausschließlich auf Kontoinformationen zu. Es enthält keine Funktion zum Anlegen oder Bestätigen von Zahlungen.

## Voraussetzungen

Prüfe im [Enable-Banking-Portal](https://enablebanking.com/cp/) die Bedingungen für deine eigene Anwendung, die unterstützten Konten und die Kosten. Nutze diesen Weg nur, wenn dein privater Einsatz kostenfrei zulässig ist. Die Möglichkeit, eigene Konten in einer beschränkten Anwendung freizugeben, lässt sich nicht pauschal auf weitere Nutzer oder eine öffentliche Dienstleistung übertragen. Jeder Betreiber benötigt seinen eigenen Zugang. [Linked accounts](https://enablebanking.com/docs/api/linked-accounts/) · [Anwendungsregistrierung](https://enablebanking.com/docs/api/quick-start/)

Für den Abruf brauchst du eine aktive Produktionsanwendung mit AIS, die dazugehörige Anwendungs-ID und den privaten RSA-Schlüssel als PEM-Datei. Auf dem Mac unter **Daten → Bank verbinden** wählst du die Datei aus. Ein öffentliches Zertifikat im Format `.crt` genügt nicht zum Signieren. Behalte den privaten Schlüssel außerhalb von Chat, Projekt, Git und Freigabeordnern. Kontur speichert den gewählten Schlüssel nicht im Arbeitsbereich. Die Originaldatei bleibt an ihrem bisherigen Ort.

## Bestehende Freigabe

Wenn du bereits eine gültige API-Sitzung deiner eigenen Anwendung hast, verwende deren Session-ID oder die zuvor im lokalen Schlüsselbund gemerkte Sitzung. Die Liste der erlaubten Konten im Control Panel ist keine Liste aktiver Datensitzungen. Die ID einer laufenden Autorisierung hat einen anderen Zweck als die spätere Session-ID. [API-Ablauf](https://enablebanking.com/docs/api/reference/)

Kontur prüft Anwendung, persönlichen Sitzungstyp, Ablauf und Kontozuordnung. Wähle das passende Konto anhand von Bank, Kontotyp, Währung und den gegebenenfalls sichtbaren Endziffern. Gib ihm einen eindeutigen Namen. Ein nicht eindeutig identifiziertes Konto bleibt offen. Eine im Schlüsselbund gemerkte ID allein genügt für spätere Abrufe nicht. Du wählst den passenden privaten Schlüssel erneut aus.

## Neue persönliche Freigabe

1. Hierfür brauchst du eine eigene registrierte HTTPS-Rückkehradresse. Die Vorschau akzeptiert genau `https://deine-domain.example/kontur/callback` mit deiner wirklichen Domain, ohne Parameter, Port, Fragment oder weiteren Schrägstrich. Nutze keine fremde Rückkehrseite und keine unbestätigte Kostenoption.
2. Liefere [die mitgelieferte Seite](../bank/callback.html) auf diesem Pfad als HTML aus. Prüfe den Betrieb vorab mit Testwerten. Der Origin, vorgeschaltete Proxys, CDN, Fehlerberichte und Zugriffsprotokolle dürfen keine vollständigen URLs oder Abfrageparameter aufbewahren. Verzichte auf Weiterleitungen, Tracking und Drittcode. Empfohlen sind die Header `Cache-Control: no-store`, `Referrer-Policy: no-referrer` und `X-Frame-Options: DENY`. Die Seite allein kann serverseitige Logs und Browserhistorien nicht kontrollieren. Wenn du das nicht sicherstellen kannst, nutze den Dateiimport.
3. Wähle in Kontur **Neue Freigabe**, bestätige die eigene Seite und wähle Land und genauen Bankeintrag. Schließe die Bankfreigabe selbst in Safari beziehungsweise der Bank-App ab. Gib eine Bank-PIN nur im vorgesehenen Bankverfahren ein.
4. Übernimm die Rückgabe der eigenen Seite innerhalb von zehn Minuten in die wartende Kontur-Sitzung. Behandle sie wie ein Geheimnis. Keine Screenshots, Freigaben oder Chatnachrichten damit erstellen. Prüfe die Option zum Leeren der Zwischenablage. Kontur gleicht die einmalige Anfrage, den Rückkehrpfad und die Bank ab.
5. Prüfe die freigegebenen Konten und lies die Buchungen ein. Eine Zustimmung kann ablaufen oder vorher von der Bank beendet werden. Ein erneuter Zugriff ist nur mit gültiger Sitzung möglich.

## Welche Daten landen im Plan?

Die Mac-App fordert für ein gewähltes Konto die sechs abgeschlossenen Kalendermonate als gebuchte Umsätze an. Eine Bank kann weniger liefern. Pro Abruf gelten Grenzen von 50 Seiten, insgesamt 4 MB und 12.000 Zeilen. Bei Seitenfehler, abweichender Währung oder ungeklärter Identität wird der neue Stapel abgewiesen. Eine erfolgreiche letzte Seite belegt keine lückenlose Historie. [Importregeln](Import.md)

Dieser Adapter fragt keine Kontostände ab. Im lokalen Projekt gibt es keinen unbeaufsichtigten Abruf und keine gemeinsam betriebene Bankanwendung. Für eine bestehende persönliche Installation nutze zuerst den [lesenden Vergleich](Migration.md).

