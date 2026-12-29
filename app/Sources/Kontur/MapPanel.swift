import KonturCore
import SwiftUI

struct MapPanel: View {
    @Environment(\.konturPalette) private var skin
    @EnvironmentObject var m: Workspace
    let input: BankSheet
    @State private var draft: BankSheet.Mapping
    @State private var checked = false
    init(input: BankSheet) {
        self.input = input
        _draft = State(initialValue: input.guess)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text((KonturLanguage.english ? "\(input.count) rows detected. Compare the suggested fields with the first row of your file." : "\(input.count) Zeilen erkannt. Vergleiche die Vorschläge mit der ersten Zeile deiner Datei.")).muted(
                14)
            HStack {
                Eyebrow(konturText("Feld")).frame(width: 117, alignment: .leading)
                Eyebrow(konturText("Spalte")).frame(width: 215, alignment: .leading)
                Eyebrow(konturText("Vorschau"))
            }
            mapping(konturText("Buchungstag"), $draft.date)
            mapping(konturText("Betrag"), $draft.amount)
            mapping(konturText("Empfänger"), $draft.merchant)
            mapping(konturText("Währung"), $draft.currency, optional: konturText("Einheit wählen …"))
            if draft.currency < 0 {
                HStack {
                    Text(konturText("Für alle Zeilen")).muted().frame(width: 117, alignment: .leading)
                    Picker(konturText("Einheit"), selection: $draft.unit) {
                        Text(konturText("Auswählen")).tag("")
                        ForEach(Importer.currencies.sorted(), id: \.self) { Text($0).tag($0) }
                    }.labelsHidden().frame(width: 215)
                }
            }
            mapping("Status", $draft.status, optional: konturText("Nur gebuchte Einträge"))
            mapping(konturText("Buchungsart"), $draft.operation, optional: konturText("Über Anbieter erkennen"))
            mapping(konturText("Referenz"), $draft.reference, optional: konturText("Keine eindeutige ID"))
            Rule()
            Toggle(
                konturText("Der Auszug enthält ein Konto. Käufe sind negativ. Ohne Statusspalte sind alle Einträge gebucht."),
                isOn: $checked
            ).toggleStyle(.checkbox).fixedSize(horizontal: false, vertical: true)
            HStack {
                Text(konturText("Ersetzt die aktuelle Auswertung bis zum Schließen.")).muted(12)
                Spacer()
                Action(konturText("Auswerten"), "arrow.right", .solid) { m.importBank(input, draft) }.disabled(
                    !draft.ready || !checked)
            }
        }.onChange(of: draft) { _, _ in checked = false }
    }
    func mapping(_ label: String, _ field: Binding<Int>, optional: String? = nil) -> some View {
        HStack(spacing: 8) {
            Text(label).fontWeight(.medium).frame(width: 117, alignment: .leading)
            Picker(label, selection: field) {
                Text(optional ?? konturText("Bitte auswählen …")).tag(-1)
                ForEach(input.headers.indices, id: \.self) { i in
                    Text(String(i + 1) + " · " + input.headers[i]).tag(i)
                }
            }.labelsHidden().frame(width: 215)
            Text(input.sample(field.wrappedValue)).muted().lineLimit(1).truncationMode(.tail)
        }
    }
}
