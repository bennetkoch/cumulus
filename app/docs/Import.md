# Auszüge importieren

Die Vorschau wertet **ein Konto und eine Währung pro Datei** aus. Der Arbeitsbereich umfasst bis zu 24 Konten und insgesamt 12.000 Zeilen. Weitere Dateien ergänzen ein vorhandenes Konto oder werden ausdrücklich einem neuen Konto zugeordnet. Die verschlüsselte lokale Speicherung ist optional. In den drei [Beispieldateien](../examples/) steckt jeweils derselbe erfundene Haushalt.

## Standard-CSV

```csv
id,date,amount,currency,merchant,kind,category
example-1,2025-03-07,-12.45,EUR,Example Cafe,purchase,coffee
example-2,2025-03-08,2.45,EUR,Example Cafe,refund,coffee
```

| Feld | Bedeutung |
| --- | --- |
| date | Buchungstag im Format YYYY-MM-DD |
| amount | Belastung negativ, Gutschrift positiv. Punkt oder Komma und maximal zwei Nachkommastellen. Keine Tausendertrennzeichen. |
| currency | Einheitlicher Code wie EUR, USD oder CHF. Die unterstützten Währungen stehen in [Import.swift](../Sources/KonturCore/Import.swift). |
| merchant | Empfänger bzw. Händler. Am besten den stabilen Namen ohne variable Referenzen verwenden. |
| id | Optional. Nur eine stabile, pro Konto eindeutige Referenz verwenden. |
| kind | Optional. purchase, refund, transfer, income, pending oder review. Ohne Angabe zählen nur erkannte negative Belastungen als Ausgabe. |
| category | Optional. home, bills, groceries, transit, dining, takeaway, coffee, shopping, taxi, digital, sport, travel oder other. |

Erlaubt sind UTF-8, höchstens 4.000.000 Bytes, 12.000 Datenzeilen, Komma, Semikolon oder Tab als Trennzeichen und genau eine physische Zeile je Datensatz. Felder mit dem Trennzeichen müssen in doppelten Anführungszeichen stehen. Eingebettete Anführungszeichen werden verdoppelt. Bei einer Standard-CSV sind zusätzliche Spalten unerwünscht.

## Bank-CSV

Kontur sucht in den ersten 30 Zeilen nach passenden deutschen oder englischen Spalten. Kontrolliere den vorgeschlagenen Buchungstag, Betrag und Empfänger anhand der Vorschau. Wenn die Währung fehlt, wähle sie für die gesamte Datei. Ein Export mit separaten Soll- und Haben-Spalten muss zuvor auf eine einzige vorzeichenbehaftete Betragsspalte gebracht werden.

Die Zuordnung akzeptiert ISO-Buchungstage und TT.MM.JJJJ. Eindeutige Tausendertrennzeichen mit separatem Dezimalzeichen sind erlaubt. Mehrdeutige Werte wie `1.234` werden verworfen. Ohne Statusspalte darf die Datei ausschließlich gebuchte Umsätze enthalten. Kontrolliere auch, ob die Buchungsart echte Käufe von Umbuchungen trennt. Die Erkennung ist eine Heuristik. Ein Zahlungsdienstleister als Empfänger kann den eigentlichen Händler verdecken.

## Kontoauszug als XML

Unterstützt wird ein begrenzter Ausschnitt von [camt.053.001.08](https://www.iso20022.org/standardsrepository/type/BankToCustomerStatementV08). Nutze genau einen vollständigen UTF-8-Auszug mit einer IBAN, Kontowährung, gebuchten Einzelposten und Buchungstagen als Datum. Das Programm prüft die IBAN-Prüfsumme und hält für die Zuordnung einen Fingerabdruck aus IBAN und Währung fest. Der Fingerabdruck ist vertraulich.

Wenn der Auszug beide Buchsalden enthält, muss Anfang plus alle vorzeichenrichtigen Hauptposten gleich Ende sein. Ein fehlender Gegenwert, mehrere gleichartige Buchsalden, widersprüchliche Summen oder Seitenangaben stoppen den Import. Fehlen beide Buchsalden, kann die Liste ohne Saldenabgleich eingelesen werden. Ein erfolgreicher Rechentest belegt nur, dass die Zahlen in dieser Datei zusammenpassen. Verfügbarkeitsangaben und Kreditrahmen bleiben außen vor.

Jeder Hauptposten zählt höchstens einmal. Abweichende Detailwährungen, Gebührenangaben innerhalb einer Buchung und Sammelpositionen erzeugen keine zusätzlichen Zahlungen. Nur eindeutig erkannte Kartenkäufe mit stabiler Referenz gelangen direkt in die Ausgaben. Unklare Posten, Stornos und Sammelposten brauchen eine Prüfung. XML-Kommentare, DTDs und externe Inhalte sind im unterstützten Profil ausgeschlossen.

## Enable Banking

Die App versteht eine abgeschlossene JSON-Seite mit `transactions`. Ein nicht leerer Fortsetzungsbedarf blockiert den Import. Beim [direkten Abruf](Bank.md) sammelt Kontur über [EnablePages.swift](../Sources/KonturCore/EnablePages.swift) bis zu 50 Seiten derselben Sitzung und desselben Kontos. Der neue Abruf wird erst übernommen, wenn die letzte Seite vorliegt.

Das Modul nimmt positive Betragswerte mit separater Richtung an. Als Ausgabe zählt eine gebuchte Belastung mit Buchungstag, belastbarer Referenz und erkanntem Empfänger. Negative Betragswerte mit zusätzlicher Richtung werden abgewiesen. Gutschriften können Erstattungen, Gehalt oder Transfers sein und bleiben bis zu einer eindeutigen Zuordnung ungeklärt. In **Daten → Buchungen** lassen sich geeignete Zeilen einzeln auflösen. Bei fehlender Richtung oder einem ungesicherten Buchungstag bleibt die Zeile gesperrt. Deshalb kann eine JSON-Auswertung die Nettoausgaben überschätzen. Mehr zu [Transaktionen und Paginierung](https://enablebanking.com/docs/api/reference/).

## Was in die Berechnung eingeht

Kontur betrachtet die sechs Monate bis einschließlich des letzten erfassten abgeschlossenen Monats. Der laufende Kalendermonat bleibt außen vor. Eine ausreichende Zahl an Monaten ist kein Nachweis der Vollständigkeit.

- Bei identischer stabiler Referenz zählt eine identische Buchung einmal. Eine endgültige Buchung ersetzt den zugehörigen vorgemerkten Eintrag. Widersprechende gebuchte Einträge stoppen den Import.
- Bei CSV-Zeilen ohne ID bleiben gleichartige Mehrfacheinträge mit demselben Datum, Betrag und normalisiertem Namen ungeklärt. Dadurch können echte Mehrfachkäufe fehlen.
- Nur Käufe und explizit erkannte Erstattungen wirken auf die Ausgaben. Verträge werden aus ähnlichen monatlichen Mustern vermutet. Kontur kennt weder deine Vertragsbedingungen noch die tatsächliche Kündbarkeit.
- Für die Übersicht kannst du mehrere Konten derselben Währung auswählen. Ein Konto ohne erfassten Abschnitt lässt eine Lücke sichtbar. Es gibt keine automatische Währungsumrechnung oder Fortschreibung von Kontoständen.
- Änderungen an Händlerkategorien und bestätigte Zuordnungen liegen als lokale Korrekturen über dem unveränderten Import. Eine ausdrücklich aktivierte Regel gilt nur für das betreffende Konto, die Buchungsrichtung und denselben normalisierten Namen bei passenden offenen Zeilen mit stabiler Referenz.
- Gleich hohe gegenläufige Beträge mit eindeutigem Gegenstück auf einem anderen Konto werden zur Prüfung vorgeschlagen. Erst deine Bestätigung übernimmt die Umbuchung. Wechselkursdifferenzen und Gebühren werden nicht automatisch ausgeglichen.
- Ein Formatwechsel oder neue Referenzen können dieselbe Zahlung erneut liefern. Kontur lehnt erkennbare Überschneidungen ab. Verwende für ein Konto möglichst dieselbe Quelle. Zwei ähnliche Käufe allein beweisen keine Dublette.
