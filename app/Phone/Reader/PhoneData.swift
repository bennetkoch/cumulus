import KonturCore
import SwiftUI

struct DataPhone: View {
    @EnvironmentObject var flow: PhoneFlow
    @EnvironmentObject var model: CumulusController
    @Environment(\.konturPalette) var skin
    let s: MobileSnapshot
    private var workspaceSummary: String {
        if s.isDemo { return cm("Fictional entries", "Fiktive Buchungen") }
        let accounts = s.notebook.portfolio.accounts.count
        let entries = s.notebook.portfolio.count
        let accountUnit = accounts == 1 ? cm("account", "Konto") : cm("accounts", "Konten")
        let entryUnit = entries == 1 ? cm("entry", "Buchung") : cm("entries", "Buchungen")
        return "\(accounts) \(accountUnit) · \(entries) \(entryUnit)"
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    PhoneCloud(name: "cumulus").frame(width: 52, height: 42)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(
                            s.isDemo
                                ? cm("Sample workspace", "Beispielbereich")
                                : cm("Personal workspace", "Persönlicher Bereich")
                        )
                        .font(.headline)
                        Text(verbatim: workspaceSummary)
                            .font(.footnote).foregroundStyle(skin.quiet)
                            .accessibilityIdentifier("workspace-count")
                    }
                }
                if s.isDemo {
                    Text(
                        cm(
                            "Explore without signing in. Sample data stays separate from your own entries.",
                            "Probiere die App ohne Anmeldung aus. Beispieldaten bleiben von deinen Buchungen getrennt."
                        )
                    )
                    .font(.subheadline).foregroundStyle(skin.quiet)
                    Button(cm("Start your own workspace", "Eigenen Bereich erstellen")) { flow.create() }
                        .cloudPrimary().controlSize(.large)
                } else {
                    Label(
                        cm("Encrypted on this device", "Auf diesem Gerät verschlüsselt"), systemImage: "lock.shield"
                    ).font(.subheadline)
                }
            }.cloudSurface()
            if !s.isDemo, let details = s.document.reportDetails { ReportDetailsView(details) }
            VStack(spacing: 0) {
                if !s.isDemo {
                    row(
                        cm("Accounts and currencies", "Konten und Währungen"), "building.columns", flow.showAccounts
                    )
                    Divider()
                    row(cm("New transaction", "Neue Buchung"), "plus.circle", flow.newEntry)
                    Divider()
                }
                row(cm("Import or restore", "Import oder Wiederherstellung"), "square.and.arrow.down", flow.file)
                if !s.isDemo {
                    Divider()
                    row(cm("Export and backup", "Export und Sicherung"), "square.and.arrow.up", flow.backup)
                }
                Divider()
                row(cm("Sync and account", "Sync und Konto"), "lock.icloud", flow.showSync)
                Divider()
                row(cm("Design", "Design"), "slider.horizontal.3", flow.showSettings)
                if model.version != nil {
                    Divider()
                    row(cm("Lock Cumulus", "Cumulus sperren"), "lock", { model.lock() })
                }
            }.cloudSurface()
            VStack(alignment: .leading, spacing: 10) {
                Label(
                    model.connected
                        ? cm("Connected", "Verbunden") : cm("Offline by default", "Standardmäßig offline"),
                    systemImage: model.connected ? "checkmark.icloud" : "iphone"
                ).font(.headline)
                Text(
                    model.connected
                        ? model.endpoint?.host ?? ""
                        : cm(
                            "Keep your ledger on this iPhone or connect your own server. Save your recovery key before syncing.",
                            "Lass deine Buchungen auf diesem iPhone oder verbinde deinen Server. Sichere deinen Wiederherstellungsschlüssel vor dem ersten Abgleich."
                        )
                )
                .font(.subheadline).foregroundStyle(skin.quiet)
                if model.dirty {
                    Text(cm("Local changes waiting to sync.", "Lokale Änderungen warten auf den Abgleich.")).font(
                        .footnote)
                }
                Button(cm("Manage connection", "Verbindung verwalten")) { flow.showSync() }.buttonStyle(.bordered)
                    .foregroundStyle(skin.text)
            }.cloudSurface()
            Button {
                flow.legacy()
            } label: {
                Text(cm("Open a paired Mac report", "Gekoppelten Mac-Bericht öffnen"))
                    .font(.subheadline).frame(minHeight: 44).contentShape(Rectangle())
            }
            HStack {
                Link(destination: CumulusPage.privacy.url) {
                    Text(cm("Privacy", "Datenschutz")).frame(minWidth: 52, minHeight: 44).contentShape(Rectangle())
                }
                Spacer()
                Link(destination: CumulusPage.support.url) {
                    Text(cm("Support", "Hilfe")).frame(minWidth: 52, minHeight: 44).contentShape(Rectangle())
                }
            }.font(.footnote)
        }
    }
    private func row(_ title: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.body).foregroundStyle(skin.accent).frame(width: 24)
                Text(title).font(.body.weight(.medium)).multilineTextAlignment(.leading)
                Spacer(minLength: 5)
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(skin.quiet)
            }.frame(minHeight: 51).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}
struct PhoneFiles: View {
    @EnvironmentObject var model: CumulusController
    @EnvironmentObject var flow: PhoneFlow
    var body: some View {
        if model.document == nil {
            Button(cm("Start with an empty account", "Mit einem leeren Konto beginnen")) { flow.create() }
                .cloudPrimary().controlSize(.large)
        }
        CumulusFiles(model: model, export: false)
        if model.document == nil {
            Button(cm("Connect an existing workspace", "Bestehenden Bereich verbinden")) { flow.showSync() }
                .buttonStyle(.bordered)
        }
    }
}

private struct CurrencyList: View {
    @Binding var value: String
    var body: some View {
        Picker(cm("Currency", "Währung"), selection: $value) {
            ForEach(Importer.currencies.sorted(), id: \.self) { Text($0).tag($0) }
        }.pickerStyle(.menu)
    }
}
struct PhoneNewWorkspace: View {
    @EnvironmentObject var model: CumulusController
    @EnvironmentObject var flow: PhoneFlow
    @Environment(\.konturPalette) var skin
    @State private var title = cm("Personal", "Privat")
    @State private var currency = "EUR"
    @State private var err: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PhoneCloud(name: "cumulus").frame(width: 87, height: 68)
            Text(cm("Start with one account", "Dein erstes Konto")).font(.title2.bold()).tracking(-0.6)
            Text(
                cm(
                    "Give it a name. You won’t need banking credentials or a subscription.",
                    "Wähle einen Namen. Du brauchst weder Bankzugangsdaten noch ein Abo.")
            )
            .foregroundStyle(skin.quiet)
            VStack(alignment: .leading, spacing: 12) {
                TextField(cm("Account name", "Kontoname"), text: $title).accessibilityIdentifier("account-name")
                Divider()
                CurrencyList(value: $currency)
            }.cloudSurface()
            Label(
                cm(
                    "This device protects your workspace with its screen lock. Keep a separate backup.",
                    "Die Gerätesperre schützt deinen Bereich. Lege eine eigene Sicherung an."),
                systemImage: "lock.shield"
            )
            .font(.footnote).foregroundStyle(skin.quiet)
            if let err { Text(err).foregroundStyle(skin.signal) }
            Button {
                Task {
                    do {
                        let next = try CumulusDocument.empty(name: title, currency: currency)
                        if await model.replace(with: next) {
                            flow.begin()
                        } else {
                            err = model.issue?.text ?? CumulusIssue.unavailable.text
                        }
                    } catch { err = cm("Check the account name.", "Prüfe den Kontonamen.") }
                }
            } label: {
                Text(cm("Create on iPhone", "Auf dem iPhone erstellen")).frame(maxWidth: .infinity)
            }
            .controlSize(.large).cloudPrimary().disabled(model.document != nil || model.working)
            .accessibilityIdentifier("create-offline")
        }
    }
}

struct PhoneAccounts: View {
    @EnvironmentObject var model: CumulusController
    @EnvironmentObject var flow: PhoneFlow
    @Environment(\.dismiss) var dismiss
    @Environment(\.konturPalette) var skin
    @State private var name = ""
    @State private var currency = "EUR"
    @State private var selected: UUID?
    @State private var err: String?
    var body: some View {
        if let doc = model.document {
            VStack(alignment: .leading, spacing: 18) {
                ForEach(doc.notebook.portfolio.units, id: \.self) { unit in
                    VStack(alignment: .leading, spacing: 12) {
                        Button(cm("All ", "Alle ") + unit + cm(" accounts", "-Konten")) { select(doc, unit, nil) }
                            .font(.headline)
                        ForEach(doc.notebook.portfolio.selected(unit)) { account in
                            Divider()
                            HStack(spacing: 12) {
                                Button {
                                    select(doc, unit, account.id)
                                } label: {
                                    HStack {
                                        Image(
                                            systemName: doc.notebook.account == account.id
                                                ? "checkmark.circle.fill" : "circle")
                                        Text(account.label)
                                        Spacer(minLength: 4)
                                        Text(String(account.book.rows.count)).font(.footnote)
                                    }.contentShape(Rectangle())
                                }
                                Button {
                                    selected = account.id
                                    name = account.label
                                    currency = unit
                                } label: {
                                    Image(systemName: "pencil").frame(width: 44, height: 44)
                                }
                                .accessibilityLabel(cm("Rename", "Umbenennen"))
                            }.buttonStyle(.plain)
                        }
                    }.cloudSurface()
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text(
                        selected == nil
                            ? cm("Add a cash account", "Bargeldkonto hinzufügen")
                            : cm("Rename account", "Konto umbenennen")
                    ).font(.headline)
                    TextField(cm("Name", "Name"), text: $name).padding(.vertical, 7)
                    Divider()
                    if selected == nil { CurrencyList(value: $currency) }
                    Button(cm("Save", "Speichern")) {
                        var d = doc
                        do {
                            if let selected {
                                try d.notebook.portfolio.rename(selected, name)
                            } else {
                                try d.addAccount(name: name, currency: currency)
                            }
                            commit(d)
                        } catch {
                            err = cm(
                                "Choose a unique name (1–48 characters).",
                                "Wähle einen eindeutigen Namen mit 1–48 Zeichen.")
                        }
                    }.cloudPrimary().controlSize(.large)
                    if selected != nil {
                        Button(cm("Cancel rename", "Umbenennen abbrechen")) {
                            selected = nil
                            name = ""
                        }
                    }
                }.cloudSurface()
                if let err { Text(err).foregroundStyle(skin.signal) }
            }
        }
    }
    private func select(_ doc: CumulusDocument, _ unit: String, _ account: UUID?) {
        var next = doc
        do {
            try next.notebook.select(unit, account: account)
            commit(next)
        } catch { err = CumulusIssue.invalid.text }
    }
    private func commit(_ next: CumulusDocument) {
        Task {
            if await model.replace(with: next) {
                flow.month = nil
                dismiss()
            } else {
                err = model.issue?.text
            }
        }
    }
}

struct PhoneAddEntry: View {
    @EnvironmentObject var model: CumulusController
    @EnvironmentObject var flow: PhoneFlow
    @Environment(\.dismiss) var dismiss
    @Environment(\.konturPalette) var skin
    @State private var account: UUID?
    @State private var label = ""
    @State private var value = ""
    @State private var type = Movement.purchase
    @State private var group = Cluster.other
    @State private var date = Date()
    @State private var err: String?
    var body: some View {
        if let doc = model.document {
            let accounts = doc.notebook.portfolio.accounts.filter { $0.book.origin == .workspace }
            if accounts.isEmpty {
                Text(
                    cm(
                        "Imported statements are kept intact. Add a cash account for manual entries.",
                        "Importierte Auszüge bleiben unverändert. Lege für manuelle Buchungen ein Bargeldkonto an.")
                )
                Button(cm("Add account", "Konto hinzufügen")) { flow.showAccounts() }
            } else {
                Picker(cm("Type", "Art"), selection: $type) {
                    Text(cm("Expense", "Ausgabe")).tag(Movement.purchase)
                    Text(cm("Income", "Einnahme")).tag(Movement.income)
                    Text(cm("Refund", "Erstattung")).tag(Movement.refund)
                }.pickerStyle(.segmented)
                VStack(alignment: .leading, spacing: 13) {
                    HStack {
                        TextField("0.00", text: $value).keyboardType(.decimalPad).font(.largeTitle.bold())
                            .minimumScaleFactor(0.65)
                            .accessibilityLabel(cm("Amount", "Betrag")).accessibilityIdentifier("entry-amount")
                        Text(accounts.first(where: { $0.id == account })?.book.currency ?? "").font(.headline)
                    }
                    Divider()
                    TextField(cm("Merchant or description", "Händler oder Beschreibung"), text: $label)
                        .accessibilityIdentifier("entry-label").frame(minHeight: 40)
                    Divider()
                    Picker(cm("Account", "Konto"), selection: $account) {
                        ForEach(accounts) { Text($0.label).tag(Optional($0.id)) }
                    }.pickerStyle(.menu)
                    if type != .income {
                        Picker(cm("Category", "Kategorie"), selection: $group) {
                            ForEach(Cluster.allCases) { Text($0.localized).tag($0) }
                        }.pickerStyle(.menu)
                    }
                    DatePicker(cm("Date", "Datum"), selection: $date, in: ...Date(), displayedComponents: .date)
                }.cloudSurface().onAppear {
                    if account == nil {
                        account = accounts.first(where: { $0.id == doc.notebook.account })?.id ?? accounts.first?.id
                    }
                }
                if let err { Text(err).foregroundStyle(skin.signal) }
                Button {
                    guard let account, let acc = accounts.first(where: { $0.id == account }) else { return }
                    let fmt = DateFormatter()
                    fmt.locale = Locale(identifier: "en_US_POSIX")
                    fmt.dateFormat = "yyyy-MM-dd"
                    let day = fmt.string(from: date)
                    var next = doc
                    do {
                        let amount = try CumulusDocument.amount(value)
                        try next.addEntry(
                            account: account, day: day, name: label, amount: type == .purchase ? -amount : amount,
                            kind: type, category: type == .income ? .other : group)
                        if next.notebook.currency != acc.book.currency || next.notebook.account != nil {
                            try next.notebook.select(acc.book.currency, account: account)
                        }
                        let updated = next
                        Task {
                            if await model.replace(with: updated) {
                                flow.month = String(day.prefix(7))
                                flow.tab = .month
                                dismiss()
                            } else {
                                err = model.issue?.text
                            }
                        }
                    } catch {
                        err = cm(
                            "Enter a name, date and positive amount.",
                            "Gib einen Namen, ein Datum und einen positiven Betrag ein.")
                    }
                } label: {
                    Text(cm("Save transaction", "Buchung sichern")).frame(maxWidth: .infinity)
                }
                .cloudPrimary().controlSize(.large).disabled(account == nil || model.working)
                .accessibilityIdentifier("save-entry")
            }
        }
    }
}

struct EntrySheet: View {
    @EnvironmentObject var flow: PhoneFlow
    @EnvironmentObject var model: CumulusController
    @Environment(\.dismiss) var dismiss
    @Environment(\.konturPalette) var skin
    let entry: Entry
    let s: MobileSnapshot
    @State private var kind = Movement.purchase
    @State private var category = Cluster.other
    @State private var confirm = false
    @State private var notice: String?
    var body: some View {
        NavigationStack {
            ZStack {
                PhoneSky().ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 17) {
                        Text(entry.merchant.isEmpty ? entry.category.localized : entry.merchant).font(
                            .title2.bold())
                        AirNumber(text: s.amount(entry.amount, full: true, signed: true), size: 54)
                        Text(KonturLanguage.date(entry.date)).foregroundStyle(skin.quiet)
                        if entry.resolvable && entry.kind != .pending && !s.isDemo {
                            VStack(alignment: .leading, spacing: 12) {
                                Picker(cm("Type", "Art"), selection: $kind) {
                                    if entry.amount < 0 {
                                        Text(cm("Expense", "Ausgabe")).tag(Movement.purchase)
                                    } else {
                                        Text(cm("Income", "Einnahme")).tag(Movement.income)
                                        Text(cm("Refund", "Erstattung")).tag(Movement.refund)
                                    }
                                    Text(cm("Transfer", "Umbuchung")).tag(Movement.transfer)
                                }
                                Picker(cm("Category", "Kategorie"), selection: $category) {
                                    ForEach(Cluster.allCases) { Text($0.localized).tag($0) }
                                }
                            }.cloudSurface()
                            Button(cm("Save classification", "Einordnung sichern")) {
                                var doc = s.document
                                do {
                                    try doc.notebook.portfolio.resolve(entry.id, as: kind, category: category)
                                    save(doc)
                                } catch { notice = CumulusIssue.invalid.text }
                            }.cloudPrimary().controlSize(.large)
                            if entry.id.contains(":m-") {
                                Button(cm("Delete manual entry", "Manuelle Buchung löschen"), role: .destructive) {
                                    confirm = true
                                }
                            }
                        } else {
                            Text(
                                s.isDemo
                                    ? cm("Sample data · read only", "Beispieldaten · nur lesbar")
                                    : cm("Original statement entry", "Ursprüngliche Auszugsbuchung"))
                        }
                        if let notice { Text(notice).foregroundStyle(skin.signal) }
                    }.padding(22).frame(maxWidth: .infinity, alignment: .leading)
                }
            }.toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(cm("Close", "Schließen")) { dismiss() } }
            }
        }.onAppear {
            category = entry.category
            kind = entry.kind == .review ? (entry.amount < 0 ? .purchase : .income) : entry.kind
        }.confirmationDialog(
            cm("Remove this entry?", "Buchung löschen?"), isPresented: $confirm, titleVisibility: .visible
        ) {
            Button(cm("Delete", "Löschen"), role: .destructive) {
                var doc = s.document
                do {
                    try doc.removeEntry(entry.id)
                    save(doc)
                } catch { notice = CumulusIssue.invalid.text }
            }
        }
    }
    private func save(_ input: CumulusDocument) {
        var doc = input
        doc.updated = Date()
        Task { if await model.replace(with: doc) { dismiss() } else { notice = model.issue?.text } }
    }
}

struct PhoneLinkedReport: View {
    @StateObject private var session = PhoneSession()
    @Environment(\.scenePhase) private var phase
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if session.phase == .loaded {
                let data = session.report.data
                let plan = data.plan(session.report.goal)
                Text(cm("Read-only Mac report", "Schreibgeschützter Mac-Bericht")).font(.headline)
                AirNumber(text: KonturLanguage.amount(plan.planned, unit: data.currency, full: false))
                ForEach(data.categories) { category in
                    HStack {
                        Text(category.category.localized)
                        Spacer()
                        Text(KonturLanguage.amount(category.recent, unit: data.currency))
                    }
                }
                Button(cm("Refresh", "Aktualisieren")) { session.refresh() }
                Button(cm("Lock", "Sperren")) { session.close() }
            } else {
                Text(
                    cm(
                        "For the earlier, read-only Mac connection. Use Sync for a full workspace.",
                        "Für die ältere, schreibgeschützte Mac-Verbindung. Nutze Sync für den vollständigen Bereich."
                    )
                ).font(.subheadline)
                LinkView(model: session).frame(minHeight: 495)
            }
            if session.busy { ProgressView() }
            if let problem = session.error { Text(konturText(problem)).font(.footnote) }
        }.task { session.connect() }.onDisappear { session.close() }.onChange(of: phase) { _, p in
            if p == .background { session.background() }
        }
    }
}
