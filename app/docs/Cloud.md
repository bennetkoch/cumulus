# Eigene Auswertung auf dem iPhone

> Diese Anleitung beschreibt die bestehende Kontur-Schnittstelle in Cumulus. Für den verschlüsselten persönlichen Bereich auf Mac und iPhone siehe [Cumulus](../../README.de.md) und [Self-Hosting](../../docs/self-hosting.md).

Das iPhone liest eine verschlüsselte Zusammenfassung aus deinem eigenen Supabase-Projekt. Der Mac kann nach dem Hochladen ausgeschaltet werden. Der Stand auf dem Telefon ändert sich erst, wenn du eine weitere Auswertung hochlädst. Für eine aktuelle Bankabfrage brauchst du die Quelle der Buchungen.

## Was du brauchst

- Die eigenständige Mac-App und ein eigenes, leeres Supabase-Projekt in einer von dir gewählten EU-Region. Prüfe vorab verfügbare [Free-Kontingente und Inaktivitätspausen](https://supabase.com/pricing). Lege kein kostenpflichtiges Projekt an. Wenn es keinen freien Platz gibt, nutze die lokale Ansicht.
- Deine E-Mail als Mitglied des Projekts. Der [Standardversand](https://supabase.com/docs/guides/auth/auth-smtp) ist begrenzt und für Teamadressen gedacht.
- Für das iPhone den [Quellordner](../Phone/), Xcode, iOS 17 oder neuer und deine eigene Apple-Signierung. Bei einem kostenlosen [Personal Team](https://developer.apple.com/help/account/basics/about-your-developer-account/) sind Bereitstellungsprofile zeitlich begrenzt. Plane eine erneute Installation nach sieben Tagen ein.

## Einmalige Einrichtung

1. Öffne in der Mac-App **Daten → Eigene Cloud** und aktiviere die erste Einrichtung. Verwende ein leeres persönliches Projekt. Bereits produktiv genutzte Projekte und fremde Konten bleiben unberührt.
2. Hinterlege im Dashboard unter **Authentication → Email Templates** in den beiden Vorlagen **Magic link or OTP** und **Confirm sign up** den Platzhalter `{{ .Token }}`. Prüfe, dass die Anmeldung per E-Mail aktiviert ist.
3. Übernimm die Projekt-URL und ausschließlich den Publishable Key mit Präfix `sb_publishable_`. Weder ein Admin-Schlüssel noch ein Datenbankpasswort gehören in Kontur. Fordere den Code für deine eigene Teamadresse an und bestätige ihn direkt in der App.
4. Prüfe im Dashboard, dass genau ein bestätigter, nicht anonymer Auth-Nutzer vorhanden ist und dir gehört. Deaktiviere neue Registrierungen. Bei jeder Abweichung anhalten und die Konten prüfen.
5. Verwende **SQL kopieren** in der App. Prüfe den vollständigen Text im SQL Editor deines eigenen Projekts und führe ihn dort einmal aus. Die App ergänzt die [Basisdatei](../supabase/migrations/20261227112645_kontur_snapshots.sql) vor dem Commit um die Prüfung und Eintragung des einzigen Eigentümers. Die Datei allein richtet keinen Eigentümer ein. Die Vorlage ist für ein neues Projekt bestimmt.
6. Über **Verbindung prüfen** liest du den eingerichteten Platz. Probiere zuerst **Beispiel sichern**. Der Client liest den gespeicherten Stand zurück. Bei einer neuen Version auf dem Server musst du neu laden, bevor du sie bewusst ersetzt.

## Telefon koppeln

1. Öffne `Phone/KonturPhone.xcodeproj` im vollständigen Quellordner, damit das lokale Swift-Paket erreichbar bleibt. Wähle das Ziel KonturPhone, ein eigenes Team und bei Bedarf eine eindeutige Bundle-ID. Wähle dein iPhone und starte die App über Xcode. Die Signierung nimmst du selbst vor.
2. Starte auf dem iPhone **Verbinden**. Übertrage die Anfrage **K1** direkt zum Mac und öffne dort im verbundenen Cloud-Fenster **iPhone verbinden**. Vergleiche die sichtbare Prüffolge auf beiden Geräten und bestätige sie nur bei Übereinstimmung.
3. Übertrage die verschlüsselte Antwort **K2** direkt auf das anfragende iPhone. Vergleiche auch die zweite Prüffolge. Die Kopplung ist kurzzeitig gültig. Anfragen und Antworten gehören weder in Notizen noch in Chats.
4. Melde dich auf dem iPhone mit dem bestätigten Eigentümerkonto und einem neuen Einmalcode an. Prüfe die Version und die angezeigten Monate. Das Gerät kann nach der Kopplung auch spätere Berichte dieses Eigentümers öffnen.
5. Änderungen an Sparziel und Simulationen auf dem Telefon bleiben vorübergehend. Der geladene private Bericht schließt beim Wechsel in den Hintergrund oder nach Ablauf der Sitzung. Gerätesperre und Schlüsselbund bleiben wichtig.

**Design übertragen** funktioniert davon unabhängig. Das Zahnrad zeigt einen Code für Farben, Modus, Kontrast und Tiefe. Dieser Code beginnt mit `KT1` und kann keine Kopplung herstellen.

## Grenzen und Verlust eines Geräts

Der Abgleich überträgt monatliche Summen, Kategorien, Muster, Abdeckungsangaben und Ziele in einem verschlüsselten Paket. Die persönliche Buchungsliste verbleibt beim Mac. Ein Bericht ersetzt keine Sicherung deiner Auszüge. Die Metadaten des Eigentümers, Anmeldezeitpunkte und Versionsnummern sind nicht verborgen.

Das Löschen des Berichts setzt den verschlüsselten Inhalt im aktuellen Serverstand zurück. Auf anderen Geräten bereits gelesene Inhalte, Backups und Kopien bei Chat-Anbietern sind davon nicht erfasst. Das lokale Trennen eines Telefons widerruft keine bereits kopierten Schlüssel. Verwende nach Verlust für weitere sensible Berichte eine neue Vertrauensbeziehung und überprüfe die Auth-Sitzungen. Bis dahin keine weiteren Berichte in den bisherigen Platz hochladen.

