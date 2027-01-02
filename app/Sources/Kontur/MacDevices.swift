import AppKit
import KonturCore
import SwiftUI

struct MacDeviceButton: View {
    @ObservedObject var model: Workspace
    var withTitle = false
    var body: some View {
        let name = cm("Devices and sync", "Geräte und Sync")
        Action(withTitle ? name : "", "icloud", withTitle ? .outline : .normal) { model.openDevices() }
            .help(name).accessibilityLabel(name).accessibilityIdentifier("devices-center")
            .disabled(model.loading || model.pendingBook != nil || model.companion)
    }
}

struct OwnerDevices: View {
    @ObservedObject var session: SharedSession
    @ObservedObject var parent: Workspace
    var body: some View {
        MacDevices(parent: parent, owner: session)
    }
}

private enum DevicePage: Int, CaseIterable {
    case journal = 0, agents = 8, plan = 1, month = 2, spending = 3, recurring = 4, connection = 6, files = 7
    var title: String {
        switch self {
        case .journal: cm("Ledger", "Buchungen")
        case .plan: "Boards"
        case .month: cm("Month", "Monat")
        case .spending: cm("Spending", "Ausgaben")
        case .recurring: cm("Fixed costs", "Fixkosten")
        case .connection: cm("Sync", "Sync")
        case .files: cm("Data", "Daten")
        case .agents: cm("Agents", "Agenten")
        }
    }
}

struct MacDevices: View {
    @ObservedObject var parent: Workspace
    @ObservedObject var device: CumulusController
    @Environment(\.konturPalette) private var skin
    @Environment(\.dismiss) private var dismiss
    @StateObject private var mirror = Workspace(companion: false, book: SharedReport.emptyBook())
    @State private var page: DevicePage = .journal
    @State private var mirrored: UUID?
    @State private var busy = false
    @State private var hidden = false
    @State private var lastActivity = Date()
    @State private var importNow = false
    @State private var updateReview: CumulusDocument.ReportChanges?
    @State private var includeDetails = false
    @State private var reviewedDetails = false
    private var hasDetails: Bool { device.document?.reportDetails != nil }
    @State private var checkedSource: String?
    @State private var checkedInput: UUID?
    @State private var confirmationVersion: UUID?
    @State private var choice = 0
    @State private var copyRevision: SharedReport.Revision?
    @State private var status: String?
    @StateObject private var bank = BankWindow()
    @State private var followReview = false
    @State private var followPaused = false
    @State private var followedVersion: UUID?
    @State private var followedRevision: SharedReport.Revision?
    @State private var followNote: String?
    private let owner: SharedSession?
    init(parent: Workspace, owner: SharedSession? = nil) {
        self.parent = parent
        self.owner = owner
        device = parent.device
        if parent.preferredSync { _page = State(initialValue: .connection) }
        else if parent.preferredDevicePage == .sources { _page = State(initialValue: .files) }
    }
    #if DEBUG
        init(sample: Workspace, tab: Int) throws {
            parent = sample
            device = sample.device
            owner = nil
            let preview = Workspace(companion: false, book: SharedReport.emptyBook())
            preview.isMirror = true
            if let doc = sample.device.document { try preview.reflect(doc) }
            _mirrored = State(initialValue: sample.device.version)
            _mirror = StateObject(wrappedValue: preview)
            _page = State(initialValue: DevicePage(rawValue: tab) ?? .journal)
        }
    #endif
    private var sourceAvailable: Bool {
        if let owner { return owner.allowed && !owner.hidden && !owner.companion }
        return !parent.book.isDemo && !parent.companion && parent.pendingBook == nil && !parent.loading
    }
    private var locked: Bool { device.starting || device.locked }
    var body: some View {
        ZStack {
            skin.desktopCanvas.ignoresSafeArea()
            VStack(spacing: 0) {
                header
                Rule()
                if device.starting {
                    Spacer()
                    ProgressView()
                    Spacer()
                } else if device.locked {
                    Spacer()
                    VStack(spacing: 18) {
                        ContourMark().frame(width: 80, height: 80)
                        Text(cm("Your workspace is locked.", "Dein Bereich ist gesperrt.")).font(.title2.bold())
                        Action(cm("Unlock", "Entsperren"), "lock.open", .solid) { Task { await device.unlock() } }
                            .disabled(device.working)
                        if let issue = device.issue { Text(issue.text).foregroundStyle(skin.signal) }
                    }
                    Spacer()
                } else {
                    TunnelIndicator().padding(.horizontal, 16)
                    workspace
                }
            }
            .opacity(hidden ? 0 : 1).accessibilityHidden(hidden).allowsHitTesting(!hidden)
            if hidden { PrivacyPlate() }
        }
        .frame(width: 915, height: 580)
        .font(.system(size: 14)).environment(\.locale, KonturLanguage.locale)
        .environmentObject(mirror)
        .task {
            mirror.isMirror = true
            await device.prepare()
            reflect()
        }
        .task {
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(90)) } catch { return }
                guard !hidden, !locked, !busy, !bank.busy, mirror.panel == nil,
                      !importNow, !followReview, !mirror.active, !TunnelSession.shared.personal,
                      [.plan, .month, .spending, .recurring].contains(page) else { continue }
                await device.refreshVisibleWorkspace()
            }
        }
        .task {
            while !Task.isCancelled {
                bank.tick(device) { bankVisible && mirror.panel == nil && !importNow && !followReview }
                do { try await Task.sleep(for: .seconds(15)) } catch { return }
            }
        }
        .task {
            guard owner != nil else { return }
            while !Task.isCancelled {
                await refreshReport()
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
            }
        }
        .onChange(of: device.version) { _, _ in if !busy { reflect() } }
        .onReceive(DistributedNotificationCenter.default().publisher(for: Notification.Name("app.cumulus.personal.dashboard"))) { _ in
            guard !busy, !locked else { return }
            Task { await device.refreshAgentBoards() }
        }
        .onChange(of: device.followsReport) { _, enabled in if !enabled { clearFollowStatus() } }
        .onChange(of: device.locked) { _, value in
            if value {
                if TunnelSession.shared.personal { TunnelSession.shared.stop() }
                reset()
            } else { reflect() }
        }
        .onDisappear {
            bank.stop()
            if TunnelSession.shared.personal { TunnelSession.shared.stop() }
        }
        .onChange(of: device.bankDestination) { _, _ in bank.stop() }
        .onChange(of: mirror.editingRevision) { _, _ in commitMirror() }
        .onChange(of: mirror.section) { _, section in
            switch section {
            case .plan: page = .plan
            case .spending: page = .spending
            case .monthly: page = .recurring
            case .agents: page = .agents
            case .progress: page = .month
            case .lab: page = .plan
            case .sources: page = .files
            }
        }
        .onChange(of: page) { _, _ in
            lastActivity = Date()
            status = nil
        }
        .sheet(item: $mirror.panel, onDismiss: { mirror.finishPanel() }) { panel in
            switch panel {
            case .bank:
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(cm("Your bank", "Deine Bank")).font(.title2.bold())
                        Spacer()
                        Button(cm("Close", "Schließen")) { mirror.panel = nil }
                            .keyboardShortcut(.cancelAction).disabled(device.working)
                    }
                    ScrollView {
                        BankPanel(delivery: BankDelivery(device: device, window: bank, available: {
                            bankVisible && mirror.panel == .bank
                        }, finish: { added in
                            mirror.panel = nil
                            page = .journal
                            status = cm("Import complete · \(added) new entries", "Übernahme abgeschlossen · \(added) neue Buchungen")
                        })).padding(.horizontal, 4)
                    }
                }
                .padding(26).frame(width: 625, height: 525)
                .environmentObject(mirror).konturAppearance()
                .interactiveDismissDisabled(device.working)
                .opacity(hidden || locked ? 0 : 1).accessibilityHidden(hidden || locked)
                .overlay { if hidden || locked { PrivacyPlate() } }
            case .target, .priorities, .details, .method, .alternatives, .accounts, .review, .confirm, .brief:
                Panels(panel: panel).environmentObject(mirror).konturAppearance()
                    .overlay { if hidden || locked { PrivacyPlate() } }
            default:
                Button(cm("Back to workspace", "Zurück zum Bereich")) { mirror.panel = nil }.padding(26)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willResignActiveNotification)) { _ in
            hidden = true
            lastActivity = Date()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if hidden && Date().timeIntervalSince(lastActivity) > 300 {
                device.lock()
                reset()
            }
            hidden = false
            if mirror.panel == nil && !busy { Task { await device.foreground() } }
        }
        .alert(cm("Follow this report?", "Diesem Bericht folgen?"), isPresented: $followReview) {
            Button(cm("Cancel", "Abbrechen"), role: .cancel) {}
            Button(cm("Enable", "Aktivieren")) {
                Task { await refreshReport(enable: true) }
            }
        } message: { Text(followExplanation) }
        .alert(cm("Review transfer", "Übernahme prüfen"), isPresented: $importNow) {
            Button(cm("Cancel", "Abbrechen"), role: .cancel) {}
            if updateReview != nil {
                Button(cm("Update local copy", "Lokale Kopie aktualisieren")) { copyOpen() }
            } else if device.document == nil {
                Button(cm("Save local copy", "Lokal übernehmen")) { copyOpen() }
            } else {
                Button(cm("Copy and replace", "Kopieren und ersetzen"), role: .destructive) { copyOpen() }
            }
        } message: {
            if let changes = updateReview, changes.detailsChanged {
                Text(cm("Update report details and entries locally. This preserves dashboards and notes. Automatic sync pauses. Only versions with report details can open this copy.",
                        "Berichtsdetails und Buchungen lokal aktualisieren. Dashboards und Notizen bleiben erhalten. Der Abgleich pausiert. Nur Versionen mit Berichtsdetails können die Kopie öffnen."))
            } else if let changes = updateReview {
                Text(cm("\(changes.added) new entries, \(changes.settled) pending entries resolved. Keep account labels, corrections and dashboards. Automatic sync will pause. Check the result before syncing.",
                        "\(changes.added) neue Buchungen, \(changes.settled) Vormerkungen geklärt. Namen, Korrekturen und Dashboards bleiben erhalten. Der automatische Abgleich pausiert. Prüfe das Ergebnis vor dem Abgleich."))
            } else if device.document == nil && reviewedDetails {
                Text(cm("Save the report with balances, categories, plans, assets and receipt counts on this Mac. Sync remains off. Older versions cannot open the copy.",
                        "Bericht mit Kontoständen, Kategorien, Planung, Vermögen und Beleganzahlen auf diesem Mac speichern. Der Abgleich bleibt aus. Ältere Versionen können die Kopie nicht öffnen."))
            } else if device.document == nil {
                Text(cm("Creates a local copy. The source and its connections stay unchanged. Sync will be off.",
                        "Erstellt eine lokale Kopie. Die Quelle und ihre Verbindungen bleiben unverändert. Der automatische Abgleich bleibt aus."))
            } else {
                Text(cm("This replaces the personal ledger, dashboards and their history. Make a backup first. Automatic sync will be paused. Your original stays unchanged.",
                        "Das ersetzt die persönlichen Buchungen sowie die Dashboards mit ihrem Verlauf. Sichere sie vorher. Der automatische Abgleich wird pausiert. Das Original bleibt unverändert."))
            }
        }
        .interactiveDismissDisabled(device.working || busy)
    }
    private var helpTopic: GuideTopic {
        switch page {
        case .agents: .agent
        case .connection: .server
        case .files: owner == nil ? .start : .existing
        case .plan, .month, .spending, .recurring: .progress
        case .journal: device.document == nil ? .start : .progress
        }
    }
    private var header: some View {
        HStack(spacing: 12) {
            ContourMark().frame(width: 32, height: 32)
            if !locked, device.document != nil {
                Picker(cm("View", "Ansicht"), selection: $page) {
                    ForEach(DevicePage.allCases, id: \.rawValue) { p in Text(p.title).tag(p) }
                }.labelsHidden().pickerStyle(.segmented)
            } else {
                Text(cm("Devices and sync", "Geräte und Sync")).font(.title3.weight(.semibold))
                Spacer()
                KonturLanguageSwitch()
            }
            if busy || device.working {
                ProgressView().controlSize(.small)
            } else if !locked && device.version != nil {
                if device.connected {
                    Action("", device.dirty ? "icloud.and.arrow.up" : "arrow.triangle.2.circlepath", .light) {
                        Task { await device.sync() }
                    }
                    .help(cm("Sync now", "Jetzt abgleichen")).accessibilityLabel(cm("Sync now", "Jetzt abgleichen"))
                }
                Action("", "lock", .light) { device.lock() }.help(cm("Lock", "Sperren")).accessibilityLabel(
                    cm("Lock", "Sperren"))
            }
            if !locked && (page != .connection || device.connected) {
                CumulusGuideButton(helpTopic, routes: device.document == nil
                    ? [.sync, .files] : [.sync, .files, .agents, .boards, .month]) { route in
                    guard !hidden, !busy, !device.working, !locked else { return }
                    switch route {
                    case .sync: page = .connection
                    case .files: page = .files
                    case .agents where device.document != nil: page = .agents
                    case .boards where device.document != nil: page = .plan
                    case .month where device.document != nil: page = .month
                    default: break
                    }
                }.disabled(device.working || busy)
            }
            Action("", "xmark", .light) { dismiss() }.keyboardShortcut(.cancelAction)
                .disabled(device.working || busy).accessibilityLabel(cm("Close", "Schließen"))
        }.padding(.horizontal, 20).frame(height: 62)
    }
    private var workspace: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 17) {
                if let issue = device.issue, page != .connection {
                    HStack {
                        Text(issue.text).foregroundStyle(skin.signal)
                        Spacer()
                        Button(cm("Details", "Details")) { page = .connection }
                        Button(cm("Dismiss", "Ausblenden")) { device.dismissIssue() }
                    }
                }
                if let status { Text(status).foregroundStyle(skin.quiet) }
                if let end = bank.end {
                    HStack {
                        Label(cm("Bank refresh until", "Bankabruf bis"), systemImage: "clock.arrow.circlepath")
                        Text(end, style: .time)
                        if let message = bank.message { Text(message).foregroundStyle(skin.quiet) }
                        Spacer()
                        Button(cm("Stop", "Beenden")) { bank.stop() }.accessibilityIdentifier("bank-stop")
                    }.font(.subheadline).frame(maxWidth: 655)
                } else if let message = bank.message { Text(message).foregroundStyle(skin.signal) }
                if device.followsReport && (followPaused || page == .files || page == .plan) {
                    followStatus
                }
                if device.document == nil {
                    if page == .connection || page == .files {
                        Button {
                            page = .journal
                        } label: {
                            Label(cm("Back", "Zurück"), systemImage: "arrow.left")
                        }
                    } else {
                        if sourceAvailable { source }
                        HStack(spacing: 18) {
                            VStack(alignment: .leading, spacing: 14) {
                                Text(cm("Your plans on Mac and iPhone.", "Deine Pläne auf Mac und iPhone."))
                                    .font(.system(size: 34, weight: .semibold)).tracking(-1.4)
                                Text(
                                    cm(
                                        "Choose a workspace for your agent’s dashboards. Start offline or open the encrypted copy from your server. You decide what to share.",
                                        "Wähle einen Bereich für die Dashboards deines Agenten. Starte offline oder öffne die verschlüsselte Kopie von deinem Server. Du entscheidest, was du teilst."
                                    )
                                ).foregroundStyle(skin.quiet).lineSpacing(3)
                                HStack {
                                    Action(cm("Connect workspace", "Bereich verbinden"), "icloud", .solid) {
                                        page = .connection
                                    }
                                    Action(
                                        cm("Import or restore", "Importieren oder wiederherstellen"),
                                        "tray.and.arrow.down", .outline
                                    ) { page = .files }
                                }
                            }
                            HomeCards().frame(width: 235, height: 188)
                        }
                        DeviceNewAccount(device: device).cloudSurface()
                    }
                }
                Group {
                    switch page {
                    case .connection:
                        CumulusConnection(model: device, suggestedServer: owner?.profile?.suggestedServer()).frame(maxWidth: 615)
                    case .files: files
                    case .agents:
                        if let doc = device.document, mirrored == device.version {
                            personalAgent(doc)
                                .disabled(busy || device.working)
                        }
                    default:
                        if let doc = device.document, mirrored == device.version, !mirror.book.isDemo {
                            if page != .journal {
                                HStack {
                                    ScopeMenu()
                                    Spacer()
                                    Action(cm("Ask agent", "Agent fragen"), "sparkles", .outline) {
                                        page = .agents
                                    }
                                    if mirror.hasUndo {
                                        Action(cm("Undo", "Rückgängig"), "arrow.uturn.backward", .outline) {
                                            mirror.undo()
                                        }
                                    }
                                }
                            }
                            contents(doc).disabled(busy || device.working)
                        }
                    }
                }
            }.padding(.horizontal, 31).padding(.vertical, 22).frame(maxWidth: .infinity, alignment: .leading)
        }.id(page)
    }
    @ViewBuilder private func contents(_ doc: CumulusDocument) -> some View {
        switch page {
        case .journal: DeviceEntries(device: device, ledger: mirror, doc: doc)
        case .plan:
            BoardLibrary(surface: mirror.deviceSurface(device, doc)) { page = .agents }
                .frame(maxWidth: 790, alignment: .leading)
        case .month: MonthView()
        case .spending: SpendingView()
        case .recurring: RecurringView()
        default: EmptyView()
        }
    }
    @ViewBuilder private func personalAgent(_ doc: CumulusDocument) -> some View {
        VStack(alignment: .leading, spacing: 19) {
            PersonalAgentSetup(mirror: mirror)
            Rule()
            MacExchange(surface: mirror.deviceSurface(device, doc)) { page = .plan }
                .id(device.version)
        }.frame(maxWidth: 704, alignment: .leading)
    }
    private var canUseBank: Bool {
        guard owner == nil, !parent.companion, !device.followsReport,
              [.offline, .active].contains(device.step) else { return false }
        return !(device.document?.notebook.portfolio.accounts.contains(where: {
            $0.linked && $0.book.origin == .workspace
        }) ?? false)
    }
    private var bankVisible: Bool {
        canUseBank && !locked && !hidden && !busy && !mirror.active && !TunnelSession.shared.personal
    }

    private var files: some View {
        VStack(alignment: .leading, spacing: 16) {
            if canUseBank && !bank.active {
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Label(cm("Personal bank access", "Persönlicher Bankzugang"), systemImage: "building.columns")
                            .font(.headline)
                        Spacer()
                        CumulusGuideButton(.bank)
                    }
                    Text(cm("Use your own Enable Banking application for personal accounts. Check your eligibility first. Review each new account before adding it here.",
                        "Verwende deine eigene Enable-Banking-Anwendung für private Konten. Prüfe vorher die Bedingungen. Du siehst jedes neue Konto vor der Übernahme."))
                        .font(.subheadline).foregroundStyle(skin.quiet)
                    Action(cm("Connect bank", "Bank verbinden"), "arrow.down.circle", .solid) {
                        mirror.revoke()
                        mirror.panel = .bank
                    }.disabled(!bankVisible || device.working || bank.busy)
                    .accessibilityIdentifier("bank-direct")
                }.cloudSurface()
            }
            if sourceAvailable { source }
            if let details = device.document?.reportDetails {
                ReportDetailsView(details)
                if !device.connected {
                    Action(cm("Set up encrypted sync", "Verschlüsselten Abgleich einrichten"), "lock.icloud", .solid) {
                        page = .connection
                    }
                }
            }
            if device.document != nil {
                Picker(cm("Transfer", "Übertragen"), selection: $choice) {
                    Text(cm("Backup & export", "Sicherung & Export")).tag(0)
                    Text(cm("Import & restore", "Import & Wiederherstellung")).tag(1)
                    Text(cm("New account", "Neues Konto")).tag(2)
                }.pickerStyle(.segmented)
            }
            if choice == 2, device.document != nil {
                DeviceNewAccount(device: device).cloudSurface()
            } else {
                CumulusFiles(model: device, export: choice == 0 && device.document != nil).id(choice)
            }
        }.frame(maxWidth: 655)
    }
    private var source: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(
                owner != nil
                    ? cm("From your open private report", "Aus deinem offenen Privatbericht")
                    : cm("From the current Mac window", "Aus dem aktuellen Mac-Fenster"),
                systemImage: "macbook.and.iphone"
            ).font(.headline)
            Text(
                owner != nil
                    ? cm(
                        "Copy the report locally. Review later entries from this same Mac profile without replacing existing dashboards. Bank access, attachments and permissions stay in the original system.",
                        "Übernimm den Bericht lokal. Neue Buchungen aus demselben Mac-Profil lassen sich prüfen, ohne Dashboards zu ersetzen. Zugänge, Belege und Freigaben bleiben im Ursprungssystem."
                    )
                    : cm(
                        "Copy all accounts, entries and saved dashboards. Your Mac vault stays separate.",
                        "Alle Konten, Buchungen und gespeicherten Dashboards kopieren. Der Mac-Tresor bleibt getrennt.")
            )
            .font(.subheadline).foregroundStyle(skin.quiet)
            if let owner, let report = owner.report {
                Text(cm("\(report.body.accounts.count) accounts · \(report.body.entries.count) entries · \(report.body.plan.goals.count) goals · \(report.body.plan.budgets.count) budgets",
                        "\(report.body.accounts.count) Konten · \(report.body.entries.count) Buchungen · \(report.body.plan.goals.count) Ziele · \(report.body.plan.budgets.count) Budgets"))
                    .font(.subheadline.monospacedDigit())
                if !hasDetails {
                    Toggle(cm("Include plans, balances and original categories",
                              "Planung, Kontostände und Originalkategorien übernehmen"), isOn: $includeDetails)
                        .accessibilityIdentifier("import-report-details")
                    if includeDetails {
                        Text(cm("Also includes assets, recurring items and receipt counts. Use a version that supports report details on every device. Older versions cannot open this workspace.",
                                "Enthält auch Vermögen, wiederkehrende Posten und Beleganzahlen. Alle Geräte brauchen eine Version mit Berichtsdetails. Ältere Versionen können diesen Bereich nicht öffnen."))
                            .font(.footnote).foregroundStyle(skin.quiet)
                    }
                }
            }
            if owner != nil && device.document != nil {
                Action(cm("Check report changes", "Änderungen prüfen"), "arrow.triangle.2.circlepath", .solid) {
                    reviewTransfer(updating: true)
                }.disabled(device.working || busy)
                if !device.followsReport {
                    Button {
                        confirmationVersion = device.version
                        copyRevision = owner?.report?.revision
                        followReview = true
                    } label: {
                        Label(cm("Automatically update boards from this report", "Boards automatisch aus diesem Bericht aktualisieren"),
                              systemImage: "arrow.triangle.2.circlepath.icloud")
                    }
                    .accessibilityIdentifier("report-follow-enable")
                    .disabled(device.working || busy || ![.active, .offline].contains(device.step))
                    Text(followExplanation).font(.footnote).foregroundStyle(skin.quiet)
                }
                DisclosureGroup(cm("Replace the entire copy", "Gesamte Kopie ersetzen")) {
                    Text(cm("Replacing removes existing dashboards in this workspace. Make a backup before continuing.",
                            "Beim Ersetzen gehen die bisherigen Dashboards in diesem Bereich verloren. Erstelle vorher eine Sicherung."))
                        .font(.subheadline)
                    reviewButton
                }
            } else { reviewButton }
        }.cloudSurface()
    }
    private var followExplanation: String {
        let start = (hasDetails ? cm("Changes to plans, balances, assets, categories and receipt counts are included. ",
            "Änderungen an Planung, Kontoständen, Vermögen, Kategorien und Beleganzahlen werden übernommen. ") : "") + cm(
            "While both views are unlocked on this Mac, add matching entries and recalculate goals. Conflicts stop the update. Bank permissions stay with your server.",
            "Sind beide Ansichten auf diesem Mac entsperrt, übernimmt Cumulus passende Buchungen und berechnet Ziele neu. Bei Konflikten stoppt die Übernahme. Bankfreigaben bleiben auf deinem Server.")
        if device.automatic, let endpoint = device.endpoint {
            return start + cm(" Encrypted changes will sync to \(endpoint.host).",
                              " Verschlüsselte Änderungen werden mit \(endpoint.host) abgeglichen.")
        }
        return start + cm(" Changes stay on this Mac until you sync.", " Änderungen bleiben bis zum Abgleich auf diesem Mac.")
    }

    private var followStatus: some View {
        HStack(spacing: 10) {
            Image(systemName: followPaused ? "exclamationmark.triangle" : "arrow.triangle.2.circlepath")
                .foregroundStyle(followPaused ? skin.signal : skin.accent)
            Text(followPaused
                 ? cm("Update paused. Review the report under Data.", "Übernahme pausiert. Prüfe den Bericht unter Daten.")
                 : (owner == nil || !sourceAvailable
                    ? cm("Waiting for your unlocked report.", "Wartet auf deinen entsperrten Bericht.")
                    : followNote ?? cm("Following your report", "Automatische Übernahme aktiv")))
                .font(.subheadline)
            Spacer()
            Button(cm("Stop", "Beenden")) {
                Task {
                    await device.stopFollowingReport()
                    if !device.followsReport { clearFollowStatus() }
                }
            }.disabled(device.working || busy)
            .accessibilityIdentifier("report-follow-stop")
        }.frame(maxWidth: 655, alignment: .leading)
    }

    private func clearFollowStatus() {
        followedRevision = nil
        followedVersion = nil
        followNote = nil
        followReview = false
        followPaused = false
    }

    private func refreshReport(enable: Bool = false) async {
        guard enable || (device.followsReport && !followPaused && !followReview),
              !locked, !hidden, !busy, !device.working, !importNow, !mirror.loading,
              mirror.panel == nil, !mirror.active, !TunnelSession.shared.personal,
              let version = device.version, version == mirrored, let owner, sourceAvailable,
              owner.validateTime(), let report = owner.report, let profile = owner.profile?.fingerprint,
              [.offline, .active].contains(device.step) else { return }
        if enable {
            guard confirmationVersion == version, copyRevision == report.revision else {
                device.report(CumulusIssue.stale)
                return
            }
        } else if followedVersion == version && followedRevision == report.revision { return }
        let changes = await device.followReport(report, profile: profile, expected: version, enable: enable) {
            !hidden && !locked && !Task.isCancelled && owner.allowed && !owner.hidden &&
                owner.report?.revision == report.revision && owner.validateTime()
        }
        guard !locked, !Task.isCancelled else { return }
        guard let changes else {
            if enable { status = cm("Review new entries first. Confirm the same accounts before enabling updates.",
                                    "Prüfe zuerst neue Buchungen. Bestätige dieselben Konten vor dem Aktivieren.") }
            else { followPaused = true }
            return
        }
        status = nil
        followedVersion = device.version
        followedRevision = report.revision
        if !changes.isEmpty {
            let count = changes.added + changes.settled
            followNote = cm("Report updated · \(count) entries · goals recalculated",
                            "Bericht aktualisiert · \(count) Buchungen · Ziele neu berechnet")
        }
    }

    private var reviewButton: some View {
        Action(cm("Review transfer", "Übernahme prüfen"), "arrow.down.doc", .outline) {
            reviewTransfer(updating: false)
        }.disabled(device.working || busy)
    }
    private func reviewTransfer(updating: Bool) {
        guard sourceAvailable, !device.locked, !device.working else { return }
        status = nil
        updateReview = nil
        reviewedDetails = owner != nil && (hasDetails || includeDetails)
        confirmationVersion = device.version
        copyRevision = owner?.report?.revision
        checkedSource = owner?.report?.body.generated
        checkedInput = parent.boardRevision
        if updating {
            guard let owner, owner.validateTime(), let report = owner.report,
                  let fingerprint = owner.profile?.fingerprint, let doc = device.document else {
                device.report(CumulusIssue.expired)
                return
            }
            do {
                let changes = try doc.updating(from: report, profile: fingerprint, includeDetails: reviewedDetails).changes
                guard !changes.isEmpty else {
                    status = cm("This copy is up to date.", "Diese Kopie ist aktuell.")
                    return
                }
                updateReview = changes
            } catch {
                status = cm("Nothing changed. Check for an older copy, a different profile or account, or conflicting entries. Save a backup before replacing anything.",
                            "Nichts geändert. Prüfe, ob die Kopie älter ist, das Profil oder die Konten abweichen oder Buchungen in Konflikt stehen. Sichere deinen Stand vor einem Austausch.")
                return
            }
        }
        importNow = true
    }
    private func copyOpen() {
        guard sourceAvailable, !device.locked, device.version == confirmationVersion else {
            device.report(CumulusIssue.stale)
            return
        }
        do {
            let doc: CumulusDocument
            if let owner {
                guard owner.validateTime(), let report = owner.report, report.revision == copyRevision,
                      report.body.generated == checkedSource, let fingerprint = owner.profile?.fingerprint else {
                    throw CumulusIssue.expired
                }
                if let expected = updateReview {
                    guard let prior = device.document else { throw CumulusIssue.stale }
                    let result = try prior.updating(from: report, profile: fingerprint, includeDetails: reviewedDetails)
                    guard result.changes == expected, !expected.isEmpty else { throw CumulusIssue.stale }
                    doc = result.document
                } else {
                    doc = try .importing(report, profile: fingerprint, includeDetails: reviewedDetails)
                }
            } else {
                guard checkedInput == parent.boardRevision, updateReview == nil else { throw CumulusIssue.stale }
                doc = try CumulusDocument(parent.notebook).validated()
            }
            Task {
                guard await device.acceptLocalCopy(doc, expected: confirmationVersion) else { return }
                page = doc.reportDetails != nil ? .files :
                    (parent.preferredDevicePage == .agents ? .agents : (doc.notebook.boards.isEmpty ? .journal : .plan))
                status = cm(
                    "Local copy saved. Review it before turning on sync.",
                    "Lokale Kopie gespeichert. Prüfe sie vor dem Aktivieren des Abgleichs.")
            }
        } catch { device.report(error) }
    }
    private func reset() {
        bank.stop()
        clearFollowStatus()
        mirrored = nil
        mirror.panel = nil
        mirror.revoke()
        mirror.displayShared(SharedReport.emptyBook())
        mirror.dismissError()
        status = nil
        copyRevision = nil
        checkedSource = nil
        checkedInput = nil
        updateReview = nil
        importNow = false
        page = .journal
        choice = 0
    }
    private func reflect() {
        guard !locked, let doc = device.document else {
            if mirrored != nil { reset() }
            return
        }
        do {
            let first = mirrored == nil
            try mirror.reflect(doc)
            mirrored = device.version
            if first {
                if parent.preferredSync { page = .connection; return }
                switch parent.preferredDevicePage {
                case .sources: page = .files
                case .agents: page = .agents
                case .lab: page = .plan
                case .progress: page = .month
                default: page = doc.notebook.boards.isEmpty ? .journal : .plan
                }
            }
        } catch { device.report(error) }
    }
    private func commitMirror() {
        guard !busy, !locked, mirrored == device.version, var doc = device.document else {
            reflect()
            return
        }
        doc.notebook = mirror.notebook
        doc.updated = Date()
        busy = true
        Task {
            if await device.replace(with: doc) { mirrored = device.version } else { reflect() }
            busy = false
        }
    }
}
