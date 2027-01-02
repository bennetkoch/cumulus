# Mac und Web mit einem gemeinsamen Datenstand

> Diese Anleitung beschreibt die bestehende Kontur-Schnittstelle in Cumulus. Für den verschlüsselten persönlichen Bereich auf Mac und iPhone siehe [Cumulus](../../README.de.md) und [Self-Hosting](../../docs/self-hosting.md).

**Ist dein Mac bereits registriert?** Öffne Kontur und wähle **Entsperren**. Bestätige den macOS-Dialog. Nach dem Abgleich zeigt **Start** deine Daten. „Abgeglichen“ bezieht sich auf den Server. Wie alt die Bankdaten sind, steht unter **Konten**.

## Vom gekoppelten Bericht zum Agentenboard

Ab dem Quellcode für 0.7.3 kannst du in **Geräte und Sync → Daten** nach der ersten bestätigten Übernahme **Boards automatisch aus diesem Bericht aktualisieren** wählen. Prüfe die Zieladresse im Dialog. Beide Ansichten müssen geöffnet und entsperrt sein. Bei einer Abweichung prüfst du den Stand erneut. **Beenden** stoppt diese Übernahme. Dein Server und seine Abrufe bleiben dabei unverändert. [Übernahme, Geräteabgleich und Grenzen](../../docs/personal-sync.de.md)

## Parallel arbeiten

- **Im Web öffnen** führt zur konfigurierten privaten Website. Melde dich dort mit deinem bestehenden Webzugang an. Kontur übergibt keine Anmeldedaten an Safari.
- Unter **Zahnrad → Nebeneinander arbeiten** bleibt das Mac-Fenster beim Wechsel in eine andere App sichtbar. Aktiviere das nur an einem privaten Arbeitsplatz. Beim Sperren endet diese Einstellung.
- Die App fragt bei der Rückkehr und während der Nutzung etwa alle 45 Sekunden nach Änderungen. Über den Kreispfeil oder ⌘R kannst du direkt neu laden. Bankabrufe haben ihren eigenen Zeitplan.
- Der Webclient kann bei einer neuen Version **Neuer Stand verfügbar** anzeigen. Beende zuerst deine Eingabe. Eine Bearbeitung auf einer alten Version wird abgelehnt. Prüfe die Änderung an der aktuellen Fassung und übernimm sie bei Bedarf erneut.
- **⌘L** sperrt die Mac-Ansicht. Spätestens 15 Minuten nach der Bestätigung ist eine neue Gerätefreigabe nötig. Die Websitzung und die Bankfreigaben laufen unabhängig davon.

| Aufgabe | Gemeinsamer Stand |
| --- | --- |
| Konto umbenennen oder positionieren | **Konten → Stift** oder im Web unter **Verwalten** |
| Umsätze suchen und zuordnen | **Buchungen** in beiden Oberflächen. Vorgemerkte und widersprüchliche Positionen bleiben geschützt. |
| Budget oder Sparziel anlegen und ändern | **Planung** auf beiden Geräten |
| Ersetzungen und Sparmodelle vergleichen | **Szenarien** nutzt lokale Annahmen. Ein verändertes Modell überschreibt kein Budget. |
| [Agenten](Agents.md) | Berechtigungen, Vorschau, Protokoll, Pause und Widerruf in beiden Oberflächen. Beim ersten Verbinden den passenden Client wählen. |
| Belege und Buchungen | Im gemeinsamen Bestand prüfen. Nur der Inhaber kann die Originalanhänge öffnen. |
| Manuelle Konten, Bewertungen und Saldenbelege | Mit eigener Währung, Art und Stand erfassen. |
| Quellen, Zeitplan und Regeln | Unter **Agenten** verwalten. Bankfreigaben und die persönliche Einrichtung von zusätzlichen Abrufen im privaten Webclient abschließen. |
| Getrennte Zugänge | Frühere Leseschlüssel haben eigene Rechte. Eine lokale MCP-Menüleiste für das eigenständige Haushaltsbuch braucht eine befristete Summenfreigabe. |

Eine angezeigte Buchungssumme ist kein Nachweis vollständiger Bankhistorie. Buchsalden werden nur mit dem passenden Typ und Datum angenommen. Verfügbare Beträge, manuelle Nachweise, Schuldpositionen und historische Beobachtungen bleiben getrennt. Fremdwährungen werden separat ausgewertet.

## Voraussetzungen für Betreiber

Der gemeinsame Modus setzt einen bestehenden kompatiblen Dienst und dessen privates Webfrontend voraus. Ein neues leeres Supabase-Projekt oder die optionale Tabelle für verschlüsselte iPhone-Berichte allein stellen diesen Dienst nicht bereit. Die Datei aus `web-pack.py` ist ein Offline-Beispiel. Sie hat keinen Zugriff auf den privaten Dienst. Das Quellpaket enthält die Clients, ein synthetisches Beispiel und eine [Vorlage für einen neuen privaten Dienst](../Service/README.md). Darin sind weder echte Verbindungen noch Schlüssel enthalten. Die Ersteinrichtung darf niemals auf einen bestehenden Dienst angewendet werden.

Zuerst die lokale Anwendung prüfen. Ein bereits funktionierendes Bank-Backend behält die Provider-Anwendung, den Authentifizierungsrückweg, die Sitzungen, die Kontenkennungen und die alleinige Zuständigkeit für den Abruf. Für die Mac-App muss kein zweiter Bankzugang angelegt werden. Eine bankseitige Erneuerung bleibt möglich, wenn eine Bank sie verlangt.

**Registrierung auf einem neuen Mac** ist ein administrativer Vorgang. Der folgende Aufruf ist ausschließlich für einen eigenen, betriebsbereiten Dienst vorgesehen. Er prüft die Zieladresse und erzeugt den lokal geschützten Gerätebezug. Dabei wird nur der öffentliche Prüfschlüssel ausgegeben.

```sh
"$HOME/Applications/Kontur.app/Contents/MacOS/Kontur" --prepare-workspace "$PROJECT_REF" "$PRIVATE_WEB_ORIGIN"
"$HOME/Applications/Kontur.app/Contents/MacOS/Kontur" --check-device
```

1. Lege die Projektkennung und den HTTPS-Ursprung der privaten Website über einen vertrauenswürdigen Weg fest. Das App-Ziel muss genau dieselbe Instanz sein, die den Bankabruf betreibt.
2. Hinterlege den öffentlichen P-256-Prüfschlüssel über den bereits autorisierten Verwaltungszugang im geschützten Geräteregister des Eigentümers. Erlaube keine Selbstregistrierung per öffentlicher Anfrage. Vergleiche den Fingerabdruck auf beiden Seiten. Er ist SHA-256 über die UTF-8-Bytes der kleingeschriebenen Hexdarstellung des unkomprimierten Schlüssels.
3. Die App erkennt das lokale Profil beim nächsten Start. Ein ungültiges vorhandenes Profil führt zur gesperrten Ansicht. Ein anderes Projekt lässt sich nicht still über ein bestehendes Profil legen. Ein fabrikneuer Mac ohne Profil beginnt im separaten Beispielmodus des gleichen Programms.
4. Zum Entzug im unterstützten Webclient **Verwalten → Kontur auf dem Mac → Gerätestatus prüfen → Mac-Zugriff widerrufen** wählen. Damit enden weitere Abfragen und Speicherungen über diesen Geräteschlüssel. Bereits geladene Daten können bis zur Sperre sichtbar bleiben. Der Entzug kann die weitere Verarbeitung bereits geteilter Informationen außerhalb des Geräts nicht rückgängig machen.

## Vertrag des Dienstes

- [SharedAPI.swift](../Sources/KonturCore/SharedAPI.swift) bindet Anfragen an HTTPS auf dem konfigurierten Supabase-Host, Pfad `/functions/v1/finance/workspace`, mit Regionsheader für Frankfurt. Keine Cookies, Bankzugangsdaten, dauerhaften Bearer-Tokens oder Weiterleitungen. Die Daten liegen während der Verarbeitung im Arbeitsspeicher des Clients und des Dienstes vor. Ein Betreiber muss Empfang, Speicherung und Protokollierung entsprechend schützen.
- [DeviceProfile.swift](../Sources/KonturCore/DeviceProfile.swift) nutzt die Secure Enclave mit Benutzerbestätigung. Das lokale Profil liegt unter `~/Library/Application Support/Kontur/owner-v1.json`. Es enthält die Zielangaben, den öffentlichen Schlüssel und die gerätegebundene Schlüsselrepräsentation. Es gehört weder in eine Client-Verteilung noch in einen Supportbericht.
- [workspace_auth.ts](../contract/workspace_auth.ts) prüft Besitznachweise, Zeitfenster, Ziel und Nachrichtentyp. **Die Signatur allein gewährt keinen Zugriff.** Der Dienst muss die registrierte Identität, den Status des Geräts, die erlaubten Aktionen und die einmalige Verwendung jeder Anfrage durchsetzen.
- Halte je Gerät und Bereich die Öffnungszeit, den öffentlichen Sitzungsschlüssel und die letzte akzeptierte Nummer atomar fest. Akzeptiere einen neueren Sitzungsbeginn oder bei identischer Sitzung eine höhere Nummer. Widerruf und Ablauf sind vor Ausgabe und in der Transaktion vor dem Schreiben nochmals zu prüfen. Der Vorschaubereich für die Menüleiste akzeptiert nur `sync`.
- Ein ungekürztes `sync` liefert [das Schema des Beispiels](../examples/workspace.json). Zeitstempel und Summen müssen den aktuellen Stand wiedergeben. Bei gleichem Stand kann ein bedingter Abruf mit `{"unchanged":true}` beantwortet werden. Eine Aktualisierung ist nie ein Auftrag zum Bankabruf.
- Jede Änderung nennt die erwartete Version aus `seq`, `base`, `edition` und `day`. Der Dienst muss diese Version unter einer Schreibsperre mit dem für Webänderungen verwendeten Stand vergleichen. Jeder Schreibbefehl hat ein festes Schema, etwa für Zuordnungen, Budget- und Zieländerungen, Belege, Konten oder Agentenrechte. Übernimm die Validierungen des Webclients auch auf dem Server. Dasselbe Commit aktualisiert die getrennt verschlüsselten Lesestände. Bei Konflikt gilt HTTP 409. Bei unbestätigtem Ergebnis lädt die App zuerst neu.
- Für das gebündelte Beispiel gibt es keine nutzbaren Zugangsdaten. `scripts/verify.sh` testet den Client offline einschließlich der Übertragung von fünf Swift-Anfragen an die Referenzprüfung, beider Berechtigungsbereiche, der Ablehnung alter Versionen sowie der Summenprüfung. Für eine Inbetriebnahme sind zusätzlich die Prüfung der echten Zugriffsrechte und ein bestätigter Geräteabruf nötig.
