import KonturCore
import SwiftUI

struct LinkView: View {
    @Environment(\.konturPalette) private var skin
    @ObservedObject var model: PhoneSession
    @State private var packet = ""
    @State private var confirm = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 21) {
                if model.phase == .link, let pairing = model.pairing {
                    Text(cm("Pair a Mac","Mac verbinden")).font(.title.bold()).tracking(-1)
                    if let offer = model.offer {
                        Text(cm("Does this second code match the reply on your Mac?","Stimmt diese zweite Folge mit der Antwort auf deinem Mac überein?"))
                        Text(offer.fingerprint).font(.system(.title2, design: .monospaced, weight: .semibold))
                        Text(
                            cm("Save the link in your iPhone’s keychain only if both codes match. You’ll also need your one-time code to read reports.","Nur dann die Verbindung im Schlüsselbund auf diesem iPhone speichern. Für den Abruf brauchst du zusätzlich deinen Einmalcode.")
                        ).font(.subheadline).foregroundStyle(skin.quiet)
                        Button(cm("Codes match · Pair","Stimmt überein · Koppeln")) { model.confirm() }.cloudPrimary()
                    } else {
                        Text(
                            cm("On your Mac, go to Data → Paired reports → Pair iPhone. Copy this request and paste it on your Mac.","Öffne am Mac Datenquellen → Gekoppelte Berichte → iPhone verbinden. Kopiere diese Anfrage und füge sie am Mac ein.")
                        )
                        Text(pairing.fingerprint).font(.system(.title2, design: .monospaced, weight: .semibold))
                        Button(cm("Copy request","Anfrage kopieren")) {
                            UIPasteboard.general.setItems(
                                [["public.utf8-plain-text": pairing.request]],
                                options: [.expirationDate: Date().addingTimeInterval(300)])
                        }.cloudPrimary()
                        Text(
                            cm("Check the code on your Mac. Paste the encrypted reply here within five minutes.","Vergleiche die Folge am Mac. Füge hier die verschlüsselte Antwort innerhalb von fünf Minuten ein.")
                        ).font(.subheadline)
                        TextField(cm("Reply starting with K2.…","Antwort mit K2.…"), text: $packet).textInputAutocapitalization(.never)
                            .autocorrectionDisabled().textFieldStyle(.roundedBorder)
                        Button(cm("Check reply","Antwort prüfen")) {
                            model.receive(packet)
                            packet = ""
                        }.cloudPrimary().disabled(packet.isEmpty)
                    }
                    Button(cm("New request","Neue Anfrage")) {
                        packet = ""
                        model.startPairing()
                    }
                } else if model.phase == .code {
                    Text(cm("One-time code","Einmalcode")).font(.title.bold())
                    Text(cm("Enter the code in the email from Supabase.","Gib den Code aus deiner Supabase-E-Mail ein."))
                    SecureField("Code", text: $model.otp).textContentType(.oneTimeCode).keyboardType(.numberPad)
                        .textFieldStyle(.roundedBorder)
                    Button(cm("Load report","Auswertung laden")) { model.verify() }.cloudPrimary().disabled(
                        model.otp.count < 6)
                } else if model.phase == .email {
                    Text(cm("Open report","Auswertung öffnen")).font(.title.bold())
                    Text(cm("Sign in with the address for your own project.","Melde dich mit der Adresse aus deinem eigenen Projekt an."))
                    TextField(cm("Email","E-Mail"), text: $model.email).textInputAutocapitalization(.never).keyboardType(
                        .emailAddress
                    ).textContentType(.emailAddress).autocorrectionDisabled().textFieldStyle(.roundedBorder)
                    Button(cm("Request a code","Einmalcode anfordern")) { model.send() }.cloudPrimary().disabled(
                        model.email.isEmpty)
                    Text(
                        cm("Your private report closes after 15 minutes or when you leave the app. A rate limit may apply to codes.","Nach 15 Minuten oder beim Wechsel in den Hintergrund wird der private Bericht geschlossen. Der Versand von Codes kann begrenzt sein.")
                    ).font(.footnote).foregroundStyle(skin.quiet)
                    Button(cm("Unpair","Kopplung aufheben"), role: .destructive) { confirm = true }
                        .confirmationDialog(cm("Remove the local key?","Lokalen Schlüssel entfernen?"), isPresented: $confirm) {
                            Button(cm("Remove from this iPhone","Von diesem iPhone entfernen"), role: .destructive) { model.forget() }
                        }
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(22).lineSpacing(3).controlSize(.large)
        }
    }
}
