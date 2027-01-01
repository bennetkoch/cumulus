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
        case .method: cm("How dashboards work", "So funktionieren Dashboards")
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
        Blurb(
            title: cm("A question for your agent", "Eine Frage an deinen Agenten"),
            copy: cm("In Agents, review a summary before you copy it into chat. Paste the dashboard from the reply back here. On Mac, you can also give an MCP client temporary access to your personal workspace.",
                     "Prüfe unter Agenten die Zusammenfassung, bevor du sie in den Chat kopierst. Füge das Dashboard aus der Antwort hier ein. Am Mac kannst du einem MCP-Client auch zeitweise Zugriff auf deinen persönlichen Bereich geben.")
        )
        Blurb(
            title: cm("The agent proposes. Cumulus measures.", "Dein Agent schlägt vor. Cumulus rechnet nach."),
            copy: cm("The agent can write an analysis, next steps, limits and savings goals. Cumulus fills in each chart from the selected records. A dashboard cannot change entries or move money.",
                     "Dein Agent kann Analysen, Empfehlungen, Limits und Sparziele speichern. Cumulus berechnet die Diagramme aus den gewählten Buchungen. Ein Dashboard kann weder Buchungen ändern noch Zahlungen auslösen.")
        )
        Blurb(
            title: cm("How to read progress", "So liest du den Zielverlauf"),
            copy: cm("Refunds reduce spending. Savings means income less spending. Transfers are excluded. Months with missing accounts, unreviewed entries or pending transactions do not count toward your results. Check that the selected records cover the full month.",
                     "Erstattungen mindern die Ausgaben. Für das Sparziel zählt, was nach den Ausgaben von den Einnahmen bleibt. Umbuchungen zählen nicht. Monate mit fehlenden Konten, ungeklärten oder vorgemerkten Umsätzen bleiben ungewertet. Prüfe, ob die Daten den ganzen Monat abdecken.")
        )
        Blurb(
            title: cm("Keep control", "Du bestimmst den Zugriff"),
            copy: cm("Grant dashboard writing separately. Revoke access on your Mac at any time. A chat service can retain information already shared with it.",
                     "Gib das Schreiben von Dashboards separat frei. Den Zugriff kannst du am Mac jederzeit beenden. Bereits geteilte Informationen können beim Chatdienst verbleiben.")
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
