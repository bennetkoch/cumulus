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
    @State private var confirmationVersion: UUID?
    @State private var choice = 0
    @State private var copyRevision: SharedReport.Revision?
    @State private var status: String?
    private let owner: SharedSession?
    init(parent: Workspace, owner: SharedSession? = nil) {
        self.parent = parent
        self.owner = owner
        device = parent.device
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
        .onChange(of: device.version) { _, _ in if !busy { reflect() } }
        .onReceive(DistributedNotificationCenter.default().publisher(for: Notification.Name("app.cumulus.personal.dashboard"))) { _ in
            guard !busy, !locked else { return }
            Task { await device.refreshAgentBoards() }
        }
        .onChange(of: device.locked) { _, value in if value { reset() } else { reflect() } }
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
        .alert(cm("Copy into this workspace?", "In diesen Bereich kopieren?"), isPresented: $importNow) {
            Button(cm("Cancel", "Abbrechen"), role: .cancel) {}
            Button(cm("Copy and replace", "Kopieren und ersetzen"), role: .destructive) { copyOpen() }
        } message: {
            Text(
                cm(
                    "This replaces the personal ledger and any plan in it. Make a backup first. Automatic sync will be paused. Your original stays unchanged.",
                    "Das ersetzt die persönlichen Buchungen und den zugehörigen Plan. Sichere sie vorher. Der automatische Abgleich wird pausiert. Das Original bleibt unverändert."
                ))
        }
        .interactiveDismissDisabled(device.working || busy)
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
                if device.document == nil {
                    if page == .connection || page == .files {
                        Button {
                            page = .journal
                        } label: {
                            Label(cm("Back", "Zurück"), systemImage: "arrow.left")
                        }
                    } else {
                        HStack(spacing: 18) {
                            VStack(alignment: .leading, spacing: 14) {
                                Text(cm("One ledger for Mac and iPhone.", "Ein Buch für Mac und iPhone."))
                                    .font(.system(size: 34, weight: .semibold)).tracking(-1.4)
                                Text(
                                    cm(
                                        "Start offline. Add your own server whenever you like. Your recovery key stays on your devices.",
                                        "Starte offline und verbinde später deinen Server. Dein Wiederherstellungsschlüssel bleibt auf deinen Geräten."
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
                        if sourceAvailable { source }
                        DeviceNewAccount(device: device).cloudSurface()
                    }
                }
                Group {
                    switch page {
                    case .connection:
                        CumulusConnection(model: device).frame(maxWidth: 615)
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
    private var files: some View {
        VStack(alignment: .leading, spacing: 16) {
            if sourceAvailable { source }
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
                        "Copy accounts and transactions once. Connections, logins, attachments and agent permissions stay in the original system.",
                        "Konten und Buchungen einmalig kopieren. Verbindungen, Anmeldungen, Belege und Agentenrechte bleiben im Ursprungssystem."
                    )
                    : cm(
                        "Copy all accounts, entries and saved plans. Your Mac vault stays separate.",
                        "Alle Konten, Buchungen und gespeicherten Pläne kopieren. Der Mac-Tresor bleibt getrennt.")
            )
            .font(.subheadline).foregroundStyle(skin.quiet)
            Action(cm("Review transfer", "Übernahme prüfen"), "arrow.down.doc", .outline) {
                confirmationVersion = device.version
                copyRevision = owner?.report?.revision
                importNow = true
            }.disabled(device.working)
        }.cloudSurface()
    }
    private func copyOpen() {
        guard sourceAvailable, !device.locked, device.version == confirmationVersion else {
            device.report(CumulusIssue.stale)
            return
        }
        do {
            let doc: CumulusDocument
            if let owner {
                guard owner.validateTime(), let report = owner.report, report.revision == copyRevision else {
                    throw CumulusIssue.expired
                }
                doc = try .importing(report)
            } else {
                doc = try CumulusDocument(parent.notebook).validated()
            }
            Task {
                guard await device.acceptLocalCopy(doc, expected: confirmationVersion) else { return }
                page = parent.preferredDevicePage == .agents ? .agents : .journal
                status = cm(
                    "Local copy saved. Review it before turning on sync.",
                    "Lokale Kopie gespeichert. Prüfe sie vor dem Aktivieren des Abgleichs.")
            }
        } catch { device.report(error) }
    }
    private func reset() {
        mirrored = nil
        mirror.panel = nil
        mirror.revoke()
        mirror.displayShared(SharedReport.emptyBook())
        mirror.dismissError()
        status = nil
        copyRevision = nil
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
                switch parent.preferredDevicePage {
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
