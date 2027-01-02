# Eigener Server für Mac und iPhone

[English](self-hosting.md) · [Technik und Datenzugriff](architecture.md) · [Umzug und Löschung](portability.md)

Der Abgleich über dein eigenes Supabase-Projekt kostet bei Cumulus nichts. Du brauchst weder eine Bankanbindung noch ein KI-Konto oder einen Apple-Kauf. Der Anbieter deines Servers kann Gebühren berechnen.

## 1. Eigenes Projekt anlegen

Erstelle ein [leeres Supabase-Projekt](https://supabase.com/dashboard/new) in einer passenden Region. Prüfe die Grenzen des Tarifs, mögliche Pausen und die Sicherungen. Nutze ein Projekt, in dem es **keine** anderen Anwendungen, Nutzer, hochgeladenen Dateien oder fremden Finanzdaten gibt. Die Vorprüfung erkennt viele Konflikte, aber nicht alle Abhängigkeiten.

Für den Assistenten brauchst du die 20 Zeichen der Projektreferenz. In die App kommen nur die Projektadresse oder diese Referenz und der **Publishable Key**. Administratorzugänge, Datenbankpasswörter, Service-Role-Schlüssel und Mailpasswörter bleiben außerhalb der App.

## 2. Einmal einrichten

Wähle einen Weg. Für das Supabase-Dashboard gibt es den [Assistenten ohne Terminal](https://cumulus.bennetk.com/de/setup/). Führe im SQL Editor [check.sql](../setup/check.sql) aus. Nur bei `CUMULUS_EMPTY` in einem neuen Projekt darfst du [install.sql](../setup/install.sql) prüfen und als **vollständige neue Abfrage** ausführen. Starte die Prüfung danach erneut. Bei `CUMULUS_READY_V1` ist die Einrichtung bereits vorhanden. Bei jedem anderen Ergebnis, Fehler oder unerwarteten Hinweis anhalten. Die Seite fragt keine Zugangsdaten ab und verbindet sich nicht mit deinem Server. Die eigentlichen Prüfungen laufen in deiner Datenbank und später in der App.

Die Einrichtung prüft vorhandene Nutzer, Sitzungen, Trigger, Dateien, Richtlinien und Anwendungsobjekte. Vor dem Commit prüft sie die effektiven Rechte und Funktionen. Solche Prüfungen können nicht alle anderen Dienste und Zugangsdaten erkennen. Führe keine Ausschnitte aus. Verwende nur ein neues, separates Projekt.

### Alternative im Terminal

Installiere Git, Node 24 und die [Supabase CLI](https://supabase.com/docs/guides/local-development/cli/getting-started) ab 3.8. Öffne das Terminal auf deinem Rechner.

```sh
git clone https://github.com/bennetkoch/cumulus.git
cd cumulus
npm ci --ignore-scripts
supabase login
npm run setup -- --de
```

Gib nur die Projektreferenz ein. Prüfe das angezeigte Ziel. Erst nach deiner Bestätigung installiert der Assistent das [Schema](../setup/install.sql) in einer Transaktion. Er [prüft](../operator/verify.sql) danach Rollen, Spaltenrechte, Funktionen und Zugriffsregeln. Ist die Installation schon vorhanden und intakt, wird sie wiederverwendet. Bei einem Konflikt bricht der Assistent ab. Mit `npm run verify:cloud -- --de` wiederholst du die Prüfung ohne Schreibzugriff.

Die CLI nutzt einen [einzigen atomaren SQL-Block](../operator/cli-install.sql) aus demselben Installationscode wie der Assistent im Dashboard. Eine separate Abfrage prüft anschließend den gespeicherten Zustand. Bei einer unterbrochenen Verbindung zuerst dasselbe Projekt mit `npm run verify:cloud` prüfen. Für eine direkte Datenbankverbindung wieder die Option `--pg` verwenden. Bei widersprüchlichen, unvollständigen oder unbekannten Ergebnissen anhalten.

**Für eigene Server** brauchst du PostgreSQL ab Version 15, kompatibles Supabase Auth mit Sitzungen, die üblichen Rollen und Hilfsfunktionen, PostgREST und einen HTTPS-Zugang. Setze `PGHOST`, `PGUSER` und `PGDATABASE` lokal, bei Bedarf `PGPORT` und `PGSSLROOTCERT`. Verwende eine geschützte Passwortdatei. Nutze `npm run setup -- --de --pg` und anschließend `npm run verify:cloud -- --de --pg`. Veröffentliche weder `cumulus_private` noch die Admin-Oberfläche oder den Datenbankport. [Details auf Englisch](self-hosting.md)

Für einen eigenen neuen Server kannst du zusätzlich die [Datenbankstruktur prüfen](operations.md#dedicated-host-check). Prüfe zuerst das Ziel, dann führe `node operator/check-host.mjs --pg --self-hosted` aus. Die Prüfung liest nur den Systemkatalog. Bei `HOLD` bleibt der Server isoliert, bis du die gemeldeten Ursachen geklärt hast. Ein Treffer allein ersetzt keinen Wiederherstellungstest.

## 3. Anmeldecodes einrichten

Aktiviere unter Authentication die Anmeldung und Bestätigung per E-Mail. Erlaube die Registrierung nur für die gewünschte Zielgruppe. Schalte anonyme Zugänge und ungenutzte Anmeldeverfahren ab. Kopiere die [zweisprachige Vorlage](../supabase/templates/code.html) in **Confirm signup** und **Magic link**. Der Platzhalter `{{ .Token }}` liefert den sechs- bis zehnstelligen Code. Behalte diese Möglichkeit für ältere Versionen bei.

Steht im Feld **Code oder Anmeldelink**, kannst du auch den Link aus deiner eigenen Bestätigungs- oder Anmeldemail kopieren, ohne ihn zu öffnen. Füge ihn direkt in Cumulus ein. Nur ein direkter HTTPS-Link zu `/auth/v1/verify` auf dem eingerichteten Server funktioniert. Cumulus sendet nur den Einmalnachweis an diesen Server und ignoriert die Weiterleitung. Teile den Link mit niemandem, füge ihn in keinen Chat ein und verwende keine Mail zum Zurücksetzen des Passworts.

Vor dem ersten externen Nutzer brauchst du normalerweise [eigenes SMTP](https://supabase.com/docs/guides/auth/auth-smtp). Die Standardzustellung ist beschränkt. Setze Grenzen für Anmeldeversuche und erneuten Versand. Ein öffentlicher Schlüssel schützt nicht vor fremden Registrierungen.

## 4. Erstes Gerät verbinden

1. Erstelle einen persönlichen Bereich mit einer fiktiven Testbuchung. Der Beispielbereich kann nicht hochgeladen werden.
2. Öffne am Mac **Geräte und Sync → Sync** oder auf dem iPhone **Daten → Sync und Konto**. Wenn die Auswahl erscheint, wähle **Eigener Server**.
3. Trage Projektreferenz oder HTTPS-Adresse und den öffentlichen Schlüssel ein. Die Adresse darf keinen zusätzlichen Pfad oder eine Weiterleitung enthalten. Wähle **Verbindung prüfen** und kontrolliere die Domain.
4. Fordere die Anmeldemail an und bestätige die E-Mail-Adresse. Erzeuge den Wiederherstellungsschlüssel. Bewahre ihn vollständig an einem zweiten sicheren Ort auf. Bestätige die letzten sechs Zeichen und starte den Abgleich.
5. Kontrolliere die Revision und den letzten erfolgreichen Abgleich. Der erste Verbindungstest prüft noch keinen Schreibzugriff.

## 5. Zweites Gerät prüfen

**Ab 0.6.1** kannst du dir das Abtippen sparen. Wähle auf dem verbundenen Gerät unter Sync **Weiteres Gerät einrichten → Einrichtungsdatei sichern**. Tippe auf dem zweiten Gerät auf **Einrichtungsdatei öffnen**. Vergleiche die ganze Adresse mit der im Projekt. Wähle **Einstellungen übernehmen** und dann **Verbindung prüfen**.

Die lesbare Datei enthält eine Formatkennung, die HTTPS-Adresse und den öffentlichen Projektschlüssel. Übertrage sie privat und prüfe die Adresse unabhängig, denn Dateien lassen sich ändern. Die App liest sie lokal und wartet vor dem ersten Verbindungsversuch auf deine Bestätigung. E-Mail-Codes, Anmeldesitzungen, Wiederherstellungsschlüssel und Buchungen sind getrennt. Die Datei allein gibt keinen Kontozugriff. Ältere anonyme Schlüssel kannst du manuell eingeben.

Für das Terminal kannst du lokal `CUMULUS_PUBLISHABLE_KEY` setzen. Ergänze `npm run verify:cloud -- --de --ref PROJEKTREFERENZ` um `--save-setup ./Cumulus-Setup.json`. Mit `--pg` setzt du zusätzlich `CUMULUS_PUBLIC_URL`. Dabei bleibt das Projekt unverändert. Die Datei entsteht erst nach erfolgreicher Prüfung von Schema und öffentlicher Schnittstelle. Bestehende Dateien bleiben erhalten. Lege sie weder in einem öffentlichen Repository noch zusammen mit dem Wiederherstellungsschlüssel ab.

Melde dich am zweiten Gerät mit derselben Projektadresse, demselben öffentlichen Schlüssel und deiner E-Mail-Adresse an. Öffne die Serverkopie mit dem Wiederherstellungsschlüssel. Vergleiche Testbuchung und Revision. Ändere eine Buchung auf dem ersten Gerät, starte den Abgleich und prüfe das Ergebnis auf dem anderen. Ein zweiter Testnutzer mit anderer E-Mail-Adresse muss in einem eigenen, leeren Bereich landen.

Fehlt der Code, kontrolliere beide Vorlagen, Empfängerbeschränkungen und Versandgrenzen. Ein E-Mail-Code ersetzt keinen verlorenen Schlüssel. Erscheinen zwei Versionen, sichere deine Änderungen vor der Auswahl. Cumulus führt sie nicht automatisch zusammen. Teste auch eine Wiederherstellung, bevor du dich auf den Server verlässt. Auf deinem eigenen Server kannst du dich per E-Mail-Code oder mit einem unterstützten Link anmelden. Bei zusätzlicher verpflichtender Mehrfaktor-Anmeldung bleibt der Zugriff gesperrt. Lass bestehende Schutzmaßnahmen aktiviert.
