import KonturCore
import SwiftUI

struct Panels: View {
    @Environment(\.konturPalette) private var skin
    let panel: Panel
    @State private var tools: Set<String> = ["spending_clusters", "explain_changes", "recurring_costs"]
    @State private var minutes = 5
    @EnvironmentObject var m: Workspace
    @Environment(\.dismiss) var dismiss
    var title: String {
        switch panel {
        case .target: konturText("Monatliches Sparziel")
        case .priorities: konturText("Was ist dir wichtig?")
        case .details: m.selected.displayTitle
        case .method: konturText("Wie dein Plan entsteht")
        case .access: konturText("Zusammenfassungen freigeben?")
        case .takeout: KonturLanguage.english ? "Export transactions" : "Buchungen exportieren"
        case .formats: konturText("Auszug vorbereiten")
        case .alternatives: konturText("Varianten vergleichen")
        case .proposal: konturText("Vorschlag deines Agenten")
        case .connect: konturText("Agent verbinden")
        case .mapping: konturText("Spalten prüfen")
        case .accounts: konturText("Konten verwalten")
        case .storage: konturText("Lokaler Speicher")
        case .review: konturText("Buchungen prüfen")
        case .confirm: konturText("Monat abschließen")
        case .cloud: konturText("Privates Projekt")
        case .bank: konturText("Bank verbinden")
        case .brief: konturText("Frage ohne Plugin")
        case .appearance: konturText("Einstellungen · Design")
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 21) {
            HStack {
                Text(title).font(.system(size: 23, weight: .semibold)).tracking(-0.65)
                Spacer()
                Action("", "xmark", .light) { dismiss() }.keyboardShortcut(.cancelAction).accessibilityLabel(
                    konturText("Schließen"))
            }
            switch panel {
            case .target: TargetPanel()
            case .priorities: Priorities()
            case .details: CategoryDetails()
            case .method: method
            case .access: access
            case .takeout: LocalJournalPanel()
            case .formats: formats
            case .alternatives: Alternatives()
            case .proposal: Proposal()
            case .connect: ConnectPanel()
            case .mapping: if let sheet = m.sheet { MapPanel(input: sheet) }
            case .accounts: AccountsPanel()
            case .storage: StoragePanel()
            case .review: ReviewPanel()
            case .confirm: ConfirmMonth()
            case .cloud: CloudPanel()
            case .bank: BankPanel()
            case .brief: BriefPanel()
            case .appearance: ScrollView { LookEditor().padding(6).padding(.bottom, 10) }.frame(height: 540)
            }
        }.font(.system(size: 14)).foregroundStyle(skin.text).padding(28)
            .frame(width: panel == .target ? 440 : 610)
            .background { skin.sheetCanvas }.tint(skin.accent)
            .environment(\.locale, KonturLanguage.locale)
    }
    @ViewBuilder var method: some View {
        let t = m.data.months
        let first = m.month(t[0]) + " – " + m.month(t[2])
        let last = m.month(t[3]) + " – " + m.month(t[5])
        Blurb(
            title: first + konturText("  ·  Muster erkennen"),
            copy:
                konturText("Der mittlere der drei Monatswerte ist dein Richtwert. In Frage kommen veränderbare Kategorien, in denen du jeden Monat Geld ausgegeben hast und deren Richtwert mindestens ")
                + m.amount(1000)
                + konturText(" beträgt. Drei gleich hohe Einzelabbuchungen bleiben als mögliche Fixkosten außen vor. Erstattungen mindern die Ausgaben.")
        )
        Blurb(
            title: konturText("Wenige Änderungen mit möglichst wenig Aufwand"),
            copy:
                konturText("Cumulus prüft pro Kategorie 0, 15, 30 oder 45 Prozent, jeweils bis zur gewählten Intensität. Die Reduktion wird auf ganze Währungseinheiten abgerundet. Zuerst zählt, wie viel vom Ziel fehlt. Danach bevorzugt Cumulus wenige, kleinere Eingriffe und zuletzt die geringste Überschreitung.")
        )
        Blurb(
            title: last + konturText("  ·  Gegenprobe"),
            copy:
                konturText("Diese Monate bleiben bei der Auswahl außen vor. Cumulus rechnet für jeden Monat durch, wie viel oberhalb der empfohlenen Limits lag, maximal jedoch den gewählten Prozentsatz der jeweiligen Ausgabe. Die Markierung zeigt dein Ziel.")
        )
        Blurb(
            title: konturText("Eine Simulation mit Grenzen"),
            copy:
                konturText("Das Ergebnis beschreibt, was du theoretisch hättest einsparen können. Kosten für Alternativen sind nicht eingerechnet. Fehlende Buchungen und falsch erkannte Zahlungen können die Auswertung verzerren.")
        )
        HStack {
            Spacer()
            Action(konturText("Verstanden"), nil, .solid) { dismiss() }
        }
    }
    @ViewBuilder var formats: some View {
        Blurb(
            title: konturText("CSV oder TSV"),
            copy:
                konturText("UTF-8, ein Konto und eine Währung mit zwei Nachkommastellen. Erlaubt sind Komma, Semikolon oder Tab als Trenner. Verwende für Käufe negative Beträge, für Erstattungen positive. Keine Tausendertrennzeichen.")
        )
        Text("id,date,amount,currency,merchant,kind,category\np1,2025-01-15,-3.90,EUR,Café,purchase,coffee")
            .font(.system(size: 13, design: .monospaced)).textSelection(.enabled).padding(16).frame(
                maxWidth: .infinity, alignment: .leading
            ).card(skin.tile, stroke: false)
        Blurb(
            title: konturText("Optionale Spalten"),
            copy:
                konturText("id muss pro Buchung eindeutig sein. kind unterscheidet purchase, refund, income, pending, transfer und review. category darf leer bleiben. Fehlt kind, zählen nur erkannte Belastungen als Kauf. Unklare Einträge bleiben außen vor.")
        )
        Blurb(
            title: "camt.053.001.08",
            copy:
                konturText("Ein XML-Auszug pro IBAN und Währung. Nur gebuchte Einträge mit Buchungstag. Bei einem Widerspruch zwischen Anfangsbestand, Posten und Endbestand stoppt der Import.")
        )
        Blurb(
            title: "Enable Banking",
            copy:
                konturText("Eine abgeschlossene JSON-Seite mit transactions. Für die Ausgaben zählen eindeutig referenzierte, gebuchte Belastungen mit erkanntem Händler. Gutschriften lassen sich unter Datenquellen einzeln zuordnen. Keine Schlüssel oder Zugangsdaten einfügen.")
        )
        Action(konturText("Beispiel-CSV speichern"), "arrow.down.doc", .solid) { m.saveTemplate() }
    }
    @ViewBuilder var access: some View {
        let en = KonturLanguage.english
        Text(konturText("Gib nur frei, wenn du diese Sitzung selbst in deinem Agenten gestartet hast. Cumulus kann die Identität des lokalen Clients nicht bestätigen."))
            .muted().fixedSize(horizontal: false, vertical: true)
        Label(m.visibleMonths + " · " + m.book.currency, systemImage: "calendar")
        ReadChoices(tools: $tools, minutes: $minutes)
        Text(konturText("Buchungstexte und Namen bleiben in Cumulus. Einzelne Beträge können dennoch erkennbar sein. Der Client kann die Ergebnisse an seinen KI-Anbieter senden und speichern. Ein Widerruf stoppt künftige Abfragen."))
            .muted().lineSpacing(2).fixedSize(horizontal: false, vertical: true)
        HStack {
            Spacer()
            Action(konturText("Abbrechen")) { dismiss() }
            Action(en ? "Allow for \(minutes) minutes" : "\(minutes) Minuten freigeben", "lock.open", .solid) {
                m.grant(tools: tools, minutes: minutes)
                if m.active { dismiss() }
            }.disabled(tools.isEmpty || m.loading || m.pendingBook != nil)
        }
    }
}

struct TargetPanel: View {
    @Environment(\.konturPalette) private var skin
    @EnvironmentObject var m: Workspace
    @Environment(\.dismiss) var dismiss
    @State var value = ""
    @FocusState var focused: Bool
    private var target: Int? { Goal.cents(value) }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField(konturText("Betrag"), text: $value).textFieldStyle(.plain).standardNumber(30, .semibold).focused($focused)
                    .onSubmit { save() }
                Text(m.symbol).standardNumber(24).foregroundStyle(skin.quiet)
            }.padding(15).card(skin.tile, stroke: false)
            Text(konturText("Von 1 bis 50.000 ") + m.symbol + konturText(" · ohne Tausenderpunkt")).muted(12)
        }.onAppear {
            value = m.goal.inputValue
            focused = true
        }
        HStack {
            ForEach([50, 100, 150, 250], id: \.self) { v in
                Action(m.amount(v * 100), nil, .outline) { value = String(v) }
            }
        }
        HStack {
            Spacer()
            Action(konturText("Plan berechnen"), "arrow.right", .solid) { save() }.disabled(target == nil)
        }
    }
    func save() {
        if let target {
            m.applyTarget(target)
            dismiss()
        }
    }
}

struct Priorities: View {
    @Environment(\.konturPalette) private var skin
    @EnvironmentObject var m: Workspace
    @Environment(\.dismiss) var dismiss
    @State var draft = Set<Cluster>()
    var body: some View {
        Text(
            konturText("Markierte Kategorien bleiben bei allen Sparvorschlägen unangetastet. Wohnen, Lebensmittel, Bahn und laufende Verträge sind ohnehin ausgenommen.")
        ).muted(14).lineSpacing(3)
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
            ForEach(Cluster.allCases.filter(\.adjustable)) { c in
                let yes = draft.contains(c)
                Button {
                    if yes { draft.remove(c) } else { draft.insert(c) }
                } label: {
                    HStack(spacing: 12) {
                        Glyph(group: c)
                        Text(c.displayTitle).fontWeight(.medium)
                        Spacer()
                        Image(systemName: yes ? "checkmark.circle.fill" : "circle").font(.system(size: 18))
                            .foregroundStyle(yes ? skin.accent : skin.quiet)
                    }.padding(11).card(yes ? skin.wash : skin.tile).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }.onAppear { draft = m.goal.protect }
        HStack {
            Spacer()
            Action(konturText("Übernehmen"), "checkmark", .solid) {
                m.applyLocks(draft)
                dismiss()
            }
        }
    }
}
