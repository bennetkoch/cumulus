import KonturCore
import SwiftUI

struct ScopeMenu: View {
    @Environment(\.konturPalette) private var skin
    @EnvironmentObject var m: Workspace
    private func planLabel(_ choice: Commitment) -> String {
        let names = m.portfolio.accounts.filter { choice.members.contains($0.id) }.map(\.label).joined(
            separator: ", ")
        return m.month(choice.month, year: true) + " · " + choice.currency + " · " + String(names.prefix(44))
    }
    var body: some View {
        Menu {
            ForEach(m.portfolio.units, id: \.self) { unit in
                Section(unit) {
                    Button(konturText("Alle Konten in ") + unit) { m.selectScope(unit) }
                    ForEach(m.portfolio.selected(unit)) { account in
                        Button(account.label) { m.selectScope(unit, account.id) }
                    }
                }
            }
            if !m.notebook.commitments.isEmpty {
                Section(konturText("Festgehaltene Pläne")) {
                    ForEach(Array(m.notebook.commitments.reversed())) { choice in
                        Button(planLabel(choice)) { m.previousPlan(choice) }
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "square.stack")
                Text(m.caption).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
            }.font(.system(size: 13, weight: .medium)).foregroundStyle(skin.accent)
                .padding(.horizontal, 12).frame(height: 32).background(skin.tile, in: Capsule())
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).frame(maxWidth: 176, alignment: .trailing)
            .help(konturText("Konten und Währung auswählen"))
    }
}

struct DestinationCard: View {
    @Environment(\.konturPalette) private var skin
    @EnvironmentObject var m: Workspace
    let book: Book
    @State private var name = ""
    @State private var selected: UUID?
    @State private var create = false
    var eligible: [Account] {
        m.portfolio.selected(book.currency).filter { $0.book.origin == book.origin && m.matchingBinding($0) }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                Text(konturText("Zu welchem Konto gehört der Auszug?")).subheading()
                Spacer()
                Action("", "xmark", .light) { m.cancelImport() }.accessibilityLabel(konturText("Import abbrechen"))
            }
            Text((KonturLanguage.english ? "\(book.rows.count) entries · \(book.currency) · through \(m.month(book.lastMonth,year:true))" : "\(book.rows.count) Einträge · \(book.currency) · bis \(m.month(book.lastMonth,year:true))")).muted()
            if !eligible.isEmpty {
                Picker(konturText("Ziel"), selection: $create) {
                    Text(konturText("Auszug ergänzen")).tag(false)
                    Text(konturText("Weiteres Konto")).tag(true)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 328)
            }
            if create || eligible.isEmpty {
                TextField(konturText("Name des Kontos"), text: $name).textFieldStyle(.roundedBorder).controlSize(.large)
                Text(konturText("Nur ergänzen, wenn dieses Konto noch nicht im Arbeitsbereich ist.")).muted()
            } else {
                Picker(konturText("Konto"), selection: $selected) {
                    Text(konturText("Konto auswählen")).tag(UUID?.none)
                    ForEach(eligible) { item in Text(item.label).tag(UUID?.some(item.id)) }
                }.labelsHidden().frame(maxWidth: 320)
                Text(konturText("Nur Auszüge desselben Kontos zusammenführen. Gleiche Buchungsreferenzen zählen einmal.")).muted()
            }
            HStack {
                Action(konturText("Abbrechen"), nil, .light) { m.cancelImport() }
                Spacer()
                let add = create || eligible.isEmpty
                Action(add ? konturText("Konto hinzufügen") : konturText("Auszug ergänzen"), "arrow.right", .solid) {
                    m.acceptImport(add ? nil : selected, name: name)
                }.disabled(add ? name.trimmingCharacters(in: .whitespaces).isEmpty : selected == nil)
            }
        }.padding(22).card(skin.wash, stroke: false)
            .onAppear { name = (KonturLanguage.english ? "Account \(m.portfolio.accounts.count+1)" : "Konto \(m.portfolio.accounts.count+1)") }
    }
}
struct AccountsPanel: View {
    @Environment(\.konturPalette) private var skin
    @EnvironmentObject var m: Workspace
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(konturText("Benenne Konten und ändere die Reihenfolge. Für den Vergleich bleiben Währungen getrennt.")).muted(14)
                .fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(spacing: 12) {
                    ForEach(Array(m.portfolio.accounts.enumerated()), id: \.element.id) { index, account in
                        AccountRow(account: account, index: index)
                        Rule()
                    }
                }
            }.frame(height: min(CGFloat(m.portfolio.accounts.count) * 84, 350))
            if let error = m.error { Text(error).foregroundStyle(skin.signal) }
            HStack {
                Spacer()
                Action(konturText("Fertig"), "checkmark", .solid) { m.panel = nil }
            }
        }
    }
}
struct AccountRow: View {
    @Environment(\.konturPalette) private var skin
    @EnvironmentObject var m: Workspace
    let account: Account
    let index: Int
    @State private var name = ""
    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 5) {
                TextField(konturText("Kontoname"), text: $name).textFieldStyle(.roundedBorder)
                    .onSubmit { m.editAccount(account.id, name: name) }.onAppear { name = account.label }
                Text(
                    (KonturLanguage.english ? "\(account.book.currency) · \(account.book.rows.count) entries · " : "\(account.book.currency) · \(account.book.rows.count) Einträge · ")
                        + (account.book.origin == .camt ? "camt.053" : account.linked ? konturText("Bankzugang") : konturText("Datei"))
                ).muted(12)
            }
            if account.ruleCount > 0 {
                Action((KonturLanguage.english ? "Remove \(account.ruleCount) rules" : "\(account.ruleCount) Regeln lösen"), "xmark", .light) { m.forgetRules(account.id) }
            }
            Action("", "checkmark", .outline) { m.editAccount(account.id, name: name) }.accessibilityLabel(
                konturText("Name speichern")
            ).disabled(name == account.label)
            Action("", "arrow.up", .light) { m.editAccount(account.id, by: -1) }.disabled(index == 0)
                .accessibilityLabel(konturText("Nach oben"))
            Action("", "arrow.down", .light) { m.editAccount(account.id, by: 1) }.disabled(
                index == m.portfolio.accounts.count - 1
            ).accessibilityLabel(konturText("Nach unten"))
        }.frame(height: 59)
    }
}
struct ReviewPanel: View {
    @Environment(\.konturPalette) private var skin
    @EnvironmentObject var m: Workspace
    @State private var openOnly = true
    @State private var query = ""
    @State private var limit = 30
    @State private var edit: Entry?
    @State private var category = Cluster.other
    @State private var kind = Movement.purchase
    @State private var remember = false
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let row = edit {
                Button(konturText("‹ Zurück")) { edit = nil }.buttonStyle(.plain)
                name(row)
                Picker(konturText("Art"), selection: $kind) {
                    if row.amount < 0 {
                        Text(konturText("Kauf")).tag(Movement.purchase)
                    } else {
                        Text(konturText("Erstattung")).tag(Movement.refund)
                        Text(konturText("Eingang")).tag(Movement.income)
                    }
                    Text(konturText("Umbuchung / Kartenausgleich")).tag(Movement.transfer)
                }
                if [.purchase, .refund].contains(kind) {
                    Picker(konturText("Kategorie"), selection: $category) {
                        ForEach(Cluster.allCases) { c in Text(c.displayTitle).tag(c) }
                    }
                }
                let rule =
                    row.kind == .review && kind != .transfer && !row.normalized.isEmpty && row.id.contains(":r-")
                if rule {
                    Toggle(konturText("Gleichartige offene Buchungen automatisch zuordnen"), isOn: $remember)
                }
                Text(
                    rule && remember
                        ? konturText("Gilt auf demselben Konto auch für spätere offene Einträge mit demselben normalisierten Namen, gleicher Richtung und eindeutiger Referenz. Unter Konten kannst du Regeln lösen.")
                        : konturText("Gilt nur für diese Buchung. Die Originaldaten bleiben erhalten.")
                ).muted().fixedSize(horizontal: false, vertical: true)
                HStack {
                    Spacer()
                    Action(konturText("Zuordnen"), "checkmark", .solid) {
                        m.resolve(row, kind: kind, category: category, remember: rule && remember)
                        edit = nil
                    }
                }
            } else {
                HStack {
                    TextField(konturText("Nach Händler oder Monat suchen"), text: $query).textFieldStyle(.roundedBorder)
                    Toggle(konturText("Nur offene Einträge"), isOn: $openOnly)
                }
                let rows = m.book.rows.filter { r in
                    (!openOnly || r.kind == .review || (r.category == .other && r.expense != 0))
                        && (query.isEmpty || r.merchant.localizedCaseInsensitiveContains(query)
                            || r.date.contains(query))
                }.sorted { $0.date > $1.date }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        if let error = m.error { Text(error).foregroundStyle(skin.signal) }
                        if openOnly && query.isEmpty {
                            ForEach(m.book.transfers().prefix(4)) { pair in
                                VStack(alignment: .leading, spacing: 10) {
                                    Text(konturText("Mögliche Umbuchung")).fontWeight(.semibold)
                                    HStack {
                                        name(pair.outgoing)
                                        Spacer()
                                        Image(systemName: "arrow.right")
                                        Spacer()
                                        name(pair.incoming)
                                    }
                                    Action(konturText("Als eigene Umbuchung bestätigen"), "checkmark", .outline) { m.pair(pair) }
                                }.padding(14).card(skin.tile, stroke: false)
                            }
                        }
                        if rows.isEmpty {
                            Text(konturText("Keine passenden Buchungen.")).muted(14).padding(.vertical, 16)
                        }
                        ForEach(rows.prefix(limit)) { row in
                            HStack {
                                name(row)
                                Spacer()
                                if row.resolvable && row.amount != 0 && row.kind != .pending {
                                    Action(konturText("Zuordnen"), "pencil", .light) {
                                        remember = false
                                        edit = row
                                        kind = row.amount < 0 ? .purchase : .income
                                        category = row.category
                                    }
                                } else {
                                    Text(konturText("Quelle prüfen")).muted(12)
                                }
                            }
                            Rule()
                        }
                        if rows.count > limit { Action(konturText("Mehr laden"), "chevron.down", .outline) { limit += 30 } }
                    }
                }.frame(height: 360)
                HStack {
                    Text((KonturLanguage.english ? "\(rows.count) entries · only on this Mac" : "\(rows.count) Einträge · nur auf diesem Mac")).muted()
                    Spacer()
                    if m.hasUndo { Action(konturText("Zurücknehmen"), "arrow.uturn.backward", .light) { m.undo() } }
                }
            }
        }
    }
    func name(_ row: Entry) -> some View {
        let label = m.portfolio.accounts.first { row.id.hasPrefix($0.id.uuidString + ":") }?.label ?? ""
        let type =
            switch row.kind {
            case .purchase: row.category.displayTitle
            case .refund: konturText("Erstattung")
            case .income: konturText("Eingang")
            case .transfer: konturText("Umbuchung")
            case .review: konturText("Ungeklärt")
            case .pending: konturText("Vorgemerkt")
            }
        return VStack(alignment: .leading, spacing: 4) {
            Text(row.merchant.isEmpty ? konturText("Ohne Händlerangabe") : row.merchant).lineLimit(1).fontWeight(.medium)
            Text(row.date + " · " + label + " · " + type).muted(12).lineLimit(1)
            Text(row.resolvable ? m.amount(row.amount, full: true, signed: true) : konturText("Richtung oder Buchung offen"))
                .numeric(13)
        }
    }
}

struct StoragePanel: View {
    @Environment(\.konturPalette) private var skin
    @EnvironmentObject var m: Workspace
    @State private var action: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 16) {
                Image(systemName: "lock.shield").font(.system(size: 31)).foregroundStyle(skin.accent)
                Text(
                    konturText("Deine Auszüge, Korrekturen und Monatsziele werden erst beim Speichern verschlüsselt auf diesem Mac abgelegt. Der Schlüssel bleibt im macOS-Schlüsselbund.")
                ).lineSpacing(3)
            }.padding(18).card(skin.tile, stroke: false)
            if let message = m.error {
                Text(message).foregroundStyle(skin.signal)
            } else if let feedback = m.feedback {
                Label(feedback, systemImage: "checkmark.circle").foregroundStyle(skin.accent)
            }
            if let action {
                Text(
                    action == "delete"
                        ? konturText("Gespeicherte Kopie wirklich löschen? Das lässt sich nicht rückgängig machen.")
                        : konturText("Ungespeicherte Änderungen in diesem Fenster verwerfen?")
                ).fontWeight(.medium)
                HStack {
                    Action(konturText("Abbrechen"), nil, .light) { self.action = nil }
                    Spacer()
                    Action(action == "delete" ? konturText("Kopie löschen") : konturText("Verwerfen"), nil, .outline) {
                        self.action = nil
                        if action == "delete" {
                            m.deleteLocal()
                        } else if action == "load" {
                            m.restoreLocal()
                        } else {
                            m.panel = nil
                            m.showDemo()
                        }
                    }
                }
            } else {
                HStack {
                    Action(konturText("Stand öffnen"), "lock.open", .outline) {
                        if m.dirty { action = "load" } else { m.restoreLocal() }
                    }.disabled(m.pendingBook != nil)
                    Spacer()
                    if !m.book.isDemo {
                        Action(konturText("Auf dem Mac speichern"), "lock", .solid) { m.saveLocal() }
                            .disabled(m.pendingBook != nil || (!m.dirty && m.version != nil))
                    }
                }
                Text(
                    konturText("Ein Speicherplatz pro macOS-Benutzer. Beim Öffnen in der Agentensitzung ist eine neue, ausdrückliche Freigabe nötig. Bewahre deine Originalauszüge auf. Ohne den Schlüssel kann Cumulus diese Kopie nicht öffnen.")
                ).muted().fixedSize(horizontal: false, vertical: true).lineSpacing(3)
                if !m.book.isDemo {
                    Rule()
                    HStack {
                        Action(konturText("Sitzung schließen"), "xmark", .light) {
                            if m.dirty {
                                action = "close"
                            } else {
                                m.panel = nil
                                m.showDemo()
                            }
                        }
                        Spacer()
                        if m.version != nil {
                            Button(konturText("Lokale Kopie löschen")) { action = "delete" }.buttonStyle(.plain).foregroundStyle(
                                skin.signal)
                        }
                    }
                }
            }
        }.disabled(m.loading).interactiveDismissDisabled(m.loading)
    }
}
