import Foundation
import KonturCore
import SwiftUI

struct DeviceNewAccount: View {
    @ObservedObject var device: CumulusController
    @State private var name = ""
    @State private var unit = "EUR"
    @State private var notice: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(cm("Start with a local account", "Mit einem lokalen Konto starten")).font(.headline)
            HStack {
                TextField(cm("Account name", "Kontoname"), text: $name).textFieldStyle(.roundedBorder)
                Picker(cm("Currency", "Währung"), selection: $unit) {
                    ForEach(Importer.currencies.sorted(), id: \.self) { Text($0).tag($0) }
                }.frame(width: 155)
                Action(cm("Add account", "Konto hinzufügen"), "plus", .solid) {
                    do {
                        let doc: CumulusDocument
                        if var next = device.document {
                            try next.addAccount(name: name, currency: unit)
                            doc = next
                        } else {
                            doc = try CumulusDocument.empty(name: name, currency: unit)
                        }
                        Task {
                            if await device.replace(with: doc) {
                                name = ""
                                notice = cm("Account saved.", "Konto gesichert.")
                            }
                        }
                    } catch { notice = cm("Choose a different account name.", "Wähle einen anderen Kontonamen.") }
                }.disabled(device.working || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if let notice { Text(notice).muted(13) }
        }
    }
}

struct DeviceEntries: View {
    @ObservedObject var device: CumulusController
    @ObservedObject var ledger: Workspace
    let doc: CumulusDocument
    @Environment(\.konturPalette) private var skin
    @State private var filter = ""
    @State private var month = ""
    @State private var showing = 40
    @State private var add = false
    @State private var remove: Entry?
    private var months: [String] { Set(ledger.book.rows.map(\.month)).sorted(by: >) }
    private var date: String {
        months.contains(month) ? month : (months.first ?? Book.shift(Book.previousMonth, 1))
    }
    var body: some View {
        let selected = date
        let all = ledger.book.rows.filter { $0.month == selected }
        let debit = all.reduce(0) { $0 + $1.expense }
        let credit = all.filter { $0.kind == .income }.reduce(0) { $0 + $1.amount }
        let rows = all.filter {
            filter.isEmpty || $0.merchant.localizedCaseInsensitiveContains(filter)
                || $0.category.displayTitle.localizedCaseInsensitiveContains(filter) || $0.date.contains(filter)
        }
        .sorted { $0.date == $1.date ? $0.id < $1.id : $0.date > $1.date }
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                ScopeMenu()
                Action(cm("Accounts", "Konten"), "rectangle.stack", .outline) { ledger.panel = .accounts }
                Spacer()
                if !months.isEmpty {
                    Picker(
                        cm("Month", "Monat"),
                        selection: Binding(
                            get: { selected },
                            set: {
                                month = $0
                                showing = 40
                            })
                    ) {
                        ForEach(months, id: \.self) { id in Text(ledger.month(id, year: true, long: true)).tag(id) }
                    }.labelsHidden().frame(width: 184)
                }
                Action(cm("New entry", "Buchung"), "plus", .solid) { add.toggle() }
            }
            HStack(spacing: 40) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(cm("Spending after refunds", "Ausgaben nach Erstattungen")).muted()
                    Text(ledger.amount(debit, full: true)).numeric(53).lineLimit(1).minimumScaleFactor(0.45)
                    HStack(spacing: 24) {
                        total(cm("Income", "Einnahmen"), credit)
                        total(cm("Difference", "Differenz"), credit - debit)
                    }
                }
                Spacer()
                HomeCards().frame(width: 209, height: 164)
            }
            if add {
                DeviceEntryEditor(device: device, doc: doc) { newMonth in
                    add = false
                    if let newMonth {
                        month = newMonth
                        filter = ""
                    }
                }.cloudSurface()
            }
            Rule()
            HStack {
                Label(
                    device.connected
                        ? (device.dirty
                            ? cm("Waiting to sync", "Abgleich ausstehend") : cm("Connected", "Verbunden"))
                        : cm("This Mac only", "Nur dieser Mac"), systemImage: device.connected ? "icloud" : "lock"
                )
                .foregroundStyle(skin.quiet).font(.subheadline)
                Spacer()
                TextField(cm("Search this month", "Diesen Monat durchsuchen"), text: $filter)
                    .textFieldStyle(.roundedBorder).frame(width: 235)
            }
            if rows.isEmpty {
                Text(
                    cm(
                        "No entries for this selection. Use Data to import statements or add an account.",
                        "Keine Buchungen für diese Auswahl. Unter Daten kannst du Auszüge importieren oder ein Konto anlegen."
                    )
                )
                .muted().padding(.vertical, 12)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(Array(rows.prefix(showing))) { row in
                        HStack(spacing: 14) {
                            Text(KonturLanguage.date(row.date)).muted(13).frame(width: 100, alignment: .leading)
                            Text(row.merchant).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Text(row.category.displayTitle).muted(13).lineLimit(1)
                            Text(ledger.amount(row.amount, full: true, signed: true)).monospacedDigit().fontWeight(
                                .medium
                            )
                            .frame(minWidth: 115, alignment: .trailing)
                            Menu {
                                if row.resolvable && row.kind != .income {
                                    Menu(cm("Category", "Kategorie")) {
                                        ForEach(Cluster.allCases) { item in
                                            Button(item.displayTitle) {
                                                ledger.resolve(
                                                    row,
                                                    kind: row.kind == .review
                                                        ? (row.amount < 0 ? .purchase : .refund) : row.kind,
                                                    category: item)
                                            }
                                        }
                                    }
                                }
                                if row.id.contains(":m-") {
                                    Button(cm("Delete entry", "Buchung löschen"), role: .destructive) {
                                        remove = row
                                    }
                                }
                                Button(cm("Copy amount", "Betrag kopieren")) {
                                    LocalPasteboard.copy(ledger.amount(row.amount, full: true))
                                }
                            } label: {
                                Image(systemName: "ellipsis.circle")
                            }
                            .menuStyle(.borderlessButton).frame(width: 38)
                            .accessibilityLabel(cm("Entry actions", "Aktionen zur Buchung"))
                        }.frame(minHeight: 45)
                        Rule()
                    }
                    if rows.count > showing {
                        Button(cm("Show more", "Mehr anzeigen")) { showing += 60 }.padding(.top, 12)
                    }
                }
            }
            if let error = ledger.error { Text(error).foregroundStyle(skin.signal) }
        }
        .alert(item: $remove) { entry in
            Alert(
                title: Text(cm("Delete this entry?", "Diese Buchung löschen?")),
                message: Text(
                    cm(
                        "The change will sync to connected devices.",
                        "Die Änderung wird mit verbundenen Geräten abgeglichen.")),
                primaryButton: .destructive(Text(cm("Delete", "Löschen"))) {
                    guard device.document?.updated == doc.updated else {
                        device.report(CumulusIssue.stale)
                        return
                    }
                    do {
                        var next = doc
                        try next.removeEntry(entry.id)
                        let nextDoc = next
                        Task { await device.replace(with: nextDoc) }
                    } catch { device.report(error) }
                }, secondaryButton: .cancel(Text(cm("Cancel", "Abbrechen"))))
        }
    }
    private func total(_ label: String, _ cents: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).muted(12)
            Text(ledger.amount(cents, full: true)).font(.title3.weight(.semibold)).monospacedDigit()
        }
    }
}

private struct DeviceEntryEditor: View {
    @ObservedObject var device: CumulusController
    let doc: CumulusDocument
    let done: (String?) -> Void
    @State private var label = ""
    @State private var amount = ""
    @State private var when = Date()
    @State private var group = Cluster.other
    @State private var type = Movement.purchase
    @State private var id: UUID?
    @State private var warning: String?
    var body: some View {
        let accounts = doc.notebook.portfolio.accounts.filter { $0.book.origin == .workspace }
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(cm("New entry", "Neue Buchung")).font(.headline)
                Spacer()
                Button(cm("Cancel", "Abbrechen")) { done(nil) }
            }
            if accounts.isEmpty {
                Text(
                    cm(
                        "Add a manual account in Data to keep imported statements unchanged.",
                        "Lege unter Daten ein manuelles Konto an, damit importierte Auszüge unverändert bleiben."))
            } else {
                HStack {
                    TextField(cm("Description", "Beschreibung"), text: $label)
                    TextField(cm("Amount", "Betrag"), text: $amount).frame(width: 115)
                    DatePicker(cm("Date", "Datum"), selection: $when, in: ...Date(), displayedComponents: .date)
                        .labelsHidden()
                    Picker(cm("Type", "Art"), selection: $type) {
                        Text(cm("Expense", "Ausgabe")).tag(Movement.purchase)
                        Text(cm("Income", "Einnahme")).tag(Movement.income)
                        Text(cm("Refund", "Erstattung")).tag(Movement.refund)
                    }.labelsHidden().frame(width: 135)
                }.textFieldStyle(.roundedBorder)
                HStack {
                    Picker(cm("Account", "Konto"), selection: $id) {
                        ForEach(accounts) { a in Text(a.label + " · " + a.book.currency).tag(Optional(a.id)) }
                    }.frame(width: 284)
                    if type != .income {
                        Picker(cm("Category", "Kategorie"), selection: $group) {
                            ForEach(Cluster.allCases) { c in Text(c.displayTitle).tag(c) }
                        }.frame(width: 271)
                    }
                    Spacer()
                    Action(cm("Save", "Sichern"), "checkmark", .solid) { save() }.disabled(id == nil)
                }
                if let warning { Text(warning).foregroundStyle(.secondary) }
            }
        }.onAppear { id = accounts.first(where: { $0.id == doc.notebook.account })?.id ?? accounts.first?.id }
    }
    private func save() {
        guard let id, let account = doc.notebook.portfolio.accounts.first(where: { $0.id == id }) else { return }
        do {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd"
            let date = formatter.string(from: when)
            let value = try CumulusDocument.amount(amount)
            var next = doc
            try next.addEntry(
                account: id, day: date, name: label, amount: type == .purchase ? -value : value,
                kind: type, category: type == .income ? .other : group)
            if next.notebook.account != nil || next.notebook.currency != account.book.currency {
                try next.notebook.select(account.book.currency, account: id)
            }
            let ready = next
            Task { if await device.replace(with: ready) { done(String(date.prefix(7))) } }
        } catch { warning = cm("Check the amount and description.", "Prüfe den Betrag und die Beschreibung.") }
    }
}
