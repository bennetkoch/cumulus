// Constant public texts only. No request values, storage access, sessions or credentials.
const privacy = `Privatfinanzen
Datenschutzhinweise · Stand 29. Dezember 2026

Privatfinanzen dient ausschließlich der persönlichen Finanzübersicht des Inhabers. Der Inhaber betreibt die Anwendung für die eigenen Konten. Für Datenschutzfragen gilt die im Registrierungs- und Freigabeprozess hinterlegte Kontaktadresse.

Daten und Zweck
Nach persönlicher Freigabe ruft die Anwendung über Enable Banking Kontokennungen, Währungen, Salden, Umsatzdaten und den Status der Einwilligung ab. Sie nutzt diese Informationen für den Kontoabgleich, die Einordnung von Umsätzen und die Budget- und Liquiditätsplanung. Bank-PINs und TANs werden in der Anwendung weder abgefragt noch gespeichert.

Verarbeitung
Die Bank und Enable Banking bearbeiten die Kontofreigabe. Supabase verarbeitet die freigegebenen Daten für den regelmäßigen Abruf und die verschlüsselte Speicherung. Die Projektdatenbank steht in Frankfurt. Zum Abgleich dient außerdem ein lokales verschlüsseltes Hauptbuch. Auf Anfrage können persönlich freigegebene Assistenten ausgewählte Auszüge verarbeiten. Bei einem Cloud-Zugang erhält der gewählte Anbieter den befristeten Leseschlüssel und die abgerufenen Daten. Es gelten auch seine Regeln zur Speicherung und Verarbeitung. Die Freigabe lässt sich pausieren oder widerrufen. Bereits übermittelte Antworten können beim Anbieter verbleiben. Im Zugriffsprotokoll stehen Werkzeug, Zeitpunkt und Ergebnisstatus bis zu 30 Tage lang. Der Inhaber kann Buchungen zuordnen sowie eigene Pläne und Belege verschlüsselt speichern. Dateianhänge sind nur über die persönliche Verwaltung zugänglich. Der optionale Mailabruf verarbeitet ausgewählte Abrechnungen aus einem freigegebenen Postfach. Die beteiligten Anbieter können technische Verbindungsdaten verarbeiten. Es erfolgt keine Nutzung zu Werbezwecken und kein Verkauf von Daten.

Speicherung und Kontrolle
Die Kontofreigabe kann bei der Bank oder über Enable Banking widerrufen werden. Das Trennen einer Verbindung beendet zukünftige Abrufe für das betreffende Konto. Bereits importierte Daten bleiben für die persönliche Historie und den Abgleich gespeichert, bis der Inhaber sie löscht. Lokale Kopien, Sicherungen und gegebenenfalls Chatverläufe sind getrennt zu verwalten. Der optionale Mailabruf lässt sich abschalten und die zugehörige Berechtigung beim Anbieter widerrufen.
`;

const terms = `Privatfinanzen
Nutzungsbedingungen · Stand 26. Dezember 2026

Privatfinanzen ist eine kostenfreie private Anwendung für den persönlichen Gebrauch des Inhabers. Ausschließlich eigene Konten dürfen mit persönlicher Zustimmung verknüpft werden. Eine Registrierung für Dritte oder eine gewerbliche Nutzung ist nicht vorgesehen.

Die Anwendung verwendet ausschließlich Kontoinformationsdienste (AIS). Sie kann Kontoinformationen abrufen und eigene Finanzunterlagen auswerten. Sie veranlasst keine Zahlungen, Überweisungen oder sonstigen Änderungen am Bankkonto. Leseassistenten dürfen Informationen nur im dafür eingerichteten privaten Zugang abrufen.

Der Inhaber hält Zugangsdaten und persönliche Freigaben vertraulich und prüft, welche Konten und Daten er freigibt. Für die Bank und die beteiligten Dienste gelten deren jeweilige Bedingungen. Die Verbindung kann beendet und die Freigabe beim jeweiligen Anbieter widerrufen werden.

Daten können unvollständig oder zeitverzögert sein. Kategorien und Prognosen sind Schätzungen. Für Entscheidungen sind die Angaben der jeweiligen Bank zu prüfen. Die Anwendung bietet keine Finanzberatung. Die Verfügbarkeit hängt von den beteiligten Diensten ab.
`;

export function notice(req: Request): Response | null {
  const path = new URL(req.url).pathname;
  const match = /^\/(?:functions\/v1\/)?finance\/(privacy|terms)\/?$/.exec(
    path,
  );
  if (!match) return null;
  if (req.method !== "GET" && req.method !== "HEAD") {
    return new Response(null, { status: 405, headers: { Allow: "GET, HEAD" } });
  }
  const text = match[1] === "privacy" ? privacy : terms;
  return new Response(req.method === "HEAD" ? null : text, {
    headers: {
      "Content-Type": "text/plain; charset=utf-8",
      "Cache-Control": "public, max-age=600",
      "Referrer-Policy": "no-referrer",
      "X-Robots-Tag": "noindex, nofollow, noarchive",
      "X-Content-Type-Options": "nosniff",
      "Content-Security-Policy": "default-src 'none'; frame-ancestors 'none'",
    },
  });
}
