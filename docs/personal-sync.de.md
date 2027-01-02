# Eigene Finanzdaten für deine Boards

[English](personal-sync.md) · Quellcode-Vorschau 0.7.3. Prüfe zuerst deine installierte Version.

Öffne am Mac **Geräte und Sync → Daten**. Verwende pro Konto einen einzigen Importweg. Lege vor dem Zusammenführen eine private Sicherung an. Ein Kontoexport genügt für den Einstieg. Mehrere Wege für dasselbe Konto können zu doppelten Ausgaben führen.

## Mein Bericht läuft schon

1. Entsperre deinen gekoppelten Bericht am Mac und öffne dort **Geräte und Sync**. Behalte Server, Zeitpläne und Bankfreigaben. Führe die Einrichtung für den Geräteabgleich niemals in der bestehenden Datenbank aus.
2. Prüfe unter **Daten** die erste Übernahme in einen leeren Bereich. Beim Ersetzen eines bestehenden Bereichs können Boards verloren gehen. Sichere ihn vorher. Prüfe Konten, Währungen, Zeitraum und Buchungen vor der Bestätigung.
3. Für den optionalen [Geräteabgleich](self-hosting.de.md) verbindest du ein separates leeres Projekt. Verwende auf dem zweiten Gerät dieselbe E-Mail, denselben Server und denselben Wiederherstellungsschlüssel. Kläre offene Konflikte. Aktiviere den automatischen Abgleich vorher, falls du verschlüsselte Änderungen automatisch übertragen möchtest.
4. Wähle **Neue Buchungen prüfen** und bestätige die Änderungen. Wähle anschließend **Boards automatisch aus diesem Bericht aktualisieren** und prüfe das Ziel. Beide Ansichten bleiben dafür geöffnet und entsperrt. Während einer Freigabe oder Bearbeitung wartet die Übernahme. Ein anderer Bericht, eine veränderte Kontenauswahl, ein älterer Stand oder eine unklare Korrektur erfordern eine Prüfung.
5. Vergleiche die jüngste Buchung und den Monat im Board. Mit **Beenden** unter Daten stoppst du die Übernahme. Sperren pausiert sie. Die Zustimmung bleibt verschlüsselt auf diesem Mac. Nach einem Wechsel des Abgleichmodus oder einer erneuten Verbindung ist eine neue Prüfung nötig.

Die Buchungen fließen in eine Richtung. Auf dem bisherigen Server laufen die Abrufe weiter. Zugangsdaten, Bankfreigaben, Anhänge und Zugriffsregeln bleiben dort. Boards und persönliche Notizen gehören zum persönlichen Bereich. Änderungen dort schreiben weder ins ursprüngliche Kontobuch noch an die Bank zurück. Ein gesperrter Mac kann keine neuen Buchungen ans iPhone weitergeben.

## Ich habe meine eigene Enable-Banking-Anwendung

Prüfe zuerst die [Kontoverknüpfung](https://enablebanking.com/docs/api/linked-accounts/) und [Anbieterbedingungen](https://enablebanking.com/docs/faq/). Verwende nur eine dafür zugelassene eigene Anwendung für deine privaten Konten. Verfügbarkeit und Kosten hängen vom Anbieter ab. Die freie Softwarelizenz verleiht keine Bankrechte. Cumulus stellt keinen gemeinsamen Produktionszugang bereit. Ein Dienst für Dritte erfordert eine gesonderte rechtliche und vertragliche Prüfung.

1. Wähle im persönlichen Bereich **Bank verbinden**. Verwende deine Application ID, die lokale PEM und deine persönliche Sitzung. Lies für eine neue Freigabe vorab die [Anforderungen an die Rückkehrseite](../app/docs/Bank.md). Teile niemals Schlüssel oder Freigabecodes mit einem Agenten.
2. Prüfe Konto, Währung, Ziel und Buchungsanzahl. Bestätige erst danach. Der Mac fragt gebuchte Umsätze vom Beginn der letzten sechs vollen Monate bis heute ab. Die Bank kann weniger liefern. Der Abruf enthält keine Zahlungsauslösung oder Saldenabfrage.
3. Optional kannst du vor der Bestätigung **Dieses Konto alle 8 Stunden aktualisieren** wählen. Der Mac hält den Signaturschlüssel innerhalb der Freigabe bis zu 24 Stunden im Arbeitsspeicher. Der Bereich muss geöffnet, aktiv und entsperrt bleiben. Sperren, Schließen oder **Beenden** stoppt die Aktualisierung. Bei geänderter Identität, Lücken im bisherigen Zeitraum oder unklaren Buchungen prüfst du den nächsten Import erneut. Widerrufe eine Bankfreigabe separat beim Anbieter.
4. Den Geräteabgleich richtest du unabhängig davon ein. Weder Supabase noch das iPhone erhalten dadurch einen Bankzugang. Für einen separat betriebenen zeitgesteuerten Abruf gibt es den [Dienst für einen Inhaber](../app/Service/README.md).

## Ziel auf beiden Geräten prüfen

Gib unter [Agenten](agent-boards.de.md) nur die benötigten Konten und Summen frei. Erlaube das Speichern von Boards separat. Bitte um ein Monatsziel, den Verlauf und eine Erklärung. Prüfe das gespeicherte Board und beende die Freigabe. Prüfe das Board nach neuen Buchungen erneut. Für einen weiteren Chat brauchst du eine gültige Freigabe. Bei automatischem Abgleich prüfen geöffnete unterstützte Ansichten etwa alle 90 Sekunden auf Änderungen, sofern lokal alles gespeichert und abgeglichen ist. Sonst starte den Abgleich auf beiden Geräten von Hand. Konflikte erfordern eine Entscheidung. Ein KI-Anbieter kann empfangene Antworten aufbewahren.
