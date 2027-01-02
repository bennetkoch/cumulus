import Combine
import Foundation

public func cm(_ en: String, _ de: String) -> String { KonturLanguage.english ? en : de }

extension CumulusIssue {
    public var text: String {
        switch self {
        case .endpoint:
            cm(
                "Use a project reference or HTTPS origin without a path.",
                "Gib eine Projekt-ID oder eine HTTPS-Adresse ohne Pfad ein.")
        case .credential:
            cm(
                "Use the public client key from your project.",
                "Verwende den öffentlichen Client-Schlüssel deines Projekts.")
        case .invalid:
            cm(
                "This file or entry is not valid. Your current data is unchanged.",
                "Diese Datei oder Buchung ist ungültig. Der bisherige Stand bleibt erhalten.")
        case .locked:
            cm(
                "Unlock this device. On iPhone, set a device passcode before saving.",
                "Entsperre das Gerät. Richte vor dem Speichern einen iPhone-Code ein.")
        case .conflict:
            cm(
                "Both copies changed. Review them before continuing.",
                "Beide Kopien wurden geändert. Prüfe sie vor dem Fortfahren.")
        case .stale:
            cm(
                "The saved version changed or is older than expected. Reopen your workspace.",
                "Der gespeicherte Stand hat sich geändert oder ist älter als erwartet. Öffne deinen Bereich erneut."
            )
        case .tooLarge:
            cm("Your workspace exceeds the 6 MB sync limit.", "Der Bereich überschreitet die Sync-Grenze von 6 MB.")
        case .offline:
            cm(
                "Sync unavailable. Your local workspace stays accessible.",
                "Sync ist nicht erreichbar. Dein lokaler Bereich bleibt verfügbar.")
        case .noAccess:
            cm(
                "Check access. For account deletion, sign in again first.",
                "Prüfe deinen Zugang. Melde dich zum Löschen des Kontos erneut an.")
        case .expired: cm("Sign in again to sync.", "Melde dich zum Synchronisieren erneut an.")
        case .wrongKey:
            cm(
                "The recovery key does not match this copy.",
                "Der Wiederherstellungsschlüssel passt nicht zu dieser Kopie.")
        case .noKey:
            cm(
                "Enter the full recovery key that starts with CMK1-.",
                "Gib den vollständigen Schlüssel mit CMK1- ein.")
        case .incompatible:
            cm(
                "This server does not have the expected Cumulus setup.",
                "Dieser Server hat nicht die erwartete Cumulus-Einrichtung.")
        case .account:
            cm("This account belongs to a different workspace.", "Dieses Konto gehört zu einem anderen Bereich.")
        case .noCloud:
            cm(
                "Cloud hosting isn't configured on this build.",
                "Cloud-Hosting ist in diesem Build noch nicht eingerichtet.")
        case .email: cm("Check the email address.", "Prüfe die E-Mail-Adresse.")
        case .code: cm("This code or link is invalid or has expired.", "Dieser Code oder Link ist ungültig oder abgelaufen.")
        case .throttled, .rate:
            cm("Please wait before requesting another code.", "Warte vor der nächsten Code-Anfrage etwas.")
        case .pending: cm("Finish the current action first.", "Schließe die laufende Aktion zuerst ab.")
        case .receipt: cm("The subscription could not be verified.", "Das Abo konnte nicht bestätigt werden.")
        case .unavailable:
            cm(
                "This action could not be completed. Please retry.",
                "Die Aktion konnte nicht abgeschlossen werden. Versuche es erneut.")
        case .backup:
            cm(
                "Choose a valid Cumulus backup and its separate recovery key.",
                "Wähle eine Cumulus-Sicherung und den dazugehörigen separaten Schlüssel.")
        case .empty: cm("Create or import a workspace first.", "Erstelle oder importiere zuerst einen Bereich.")
        case .disconnected: cm("Connect your server first.", "Verbinde zuerst deinen Server.")
        case .cancelled: cm("Cancelled.", "Abgebrochen.")
        }
    }
}

@MainActor public final class CumulusController: ObservableObject {
    public enum CloudStep: Equatable {
        case offline, connected, saveKey, unlockCopy, active, conflict, removed, purchase
    }
    @Published private var state = DeviceWorkspace()
    @Published public private(set) var locked = true
    @Published public private(set) var starting = true
    @Published public private(set) var working = false
    @Published public private(set) var issue: CumulusIssue?
    @Published public private(set) var access: CumulusAccess?
    @Published public private(set) var step: CloudStep = .offline
    @Published public private(set) var version: UUID?
    private var boardRoot: UUID?
    @Published public private(set) var remoteVersion: Int?
    @Published public private(set) var remoteCount: Int?
    private var epoch = UUID()
    private var background: Task<Void, Never>?
    private let disk: CumulusDevice
    private let authorize: @Sendable () async throws -> Void
    public init() {
        disk = CumulusDevice()
        authorize = {
            #if DEBUG && targetEnvironment(simulator)
                // A UI test uses a separate fixture directory and Keychain item.
                // Never substitute authentication for the regular app container.
                if simulationScope != nil { return }
            #endif
            #if os(iOS) && !targetEnvironment(simulator)
                try await CumulusLock.authorize()
            #else
                if CumulusLock.available { try await CumulusLock.authorize() }
            #endif
        }
    }
    init(disk: CumulusDevice, authorize: @escaping @Sendable () async throws -> Void) {
        self.disk = disk
        self.authorize = authorize
    }
    #if DEBUG
        /// Isolated memory-only preview backed by an ephemeral key. It can never
        /// consult the device file or create real credentials.
        public static func preview(_ example: CumulusDocument?) throws -> CumulusController {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            let model = CumulusController(
                disk: CumulusDevice(directory: root, key: { _ in throw CumulusIssue.locked }, eraseKey: {}),
                authorize: { throw CumulusIssue.locked })
            if let example {
                try model.state.change(example)
                model.version = UUID()
            }
            model.starting = false
            model.locked = false
            return model
        }
    #endif
    public var document: CumulusDocument? { state.document }
    public var endpoint: SyncEndpoint? { state.session?.endpoint }
    public var connected: Bool { state.session != nil }
    public var dirty: Bool { state.pending != nil }
    public var automatic: Bool { state.automatic }
    public var followsReport: Bool { state.reportFollow != nil }
    public var revision: Int? { state.cursor?.revision }
    public var syncedAt: Date? { state.syncedAt }
    public var keyToSave: String? { step == .saveKey ? state.recovery : nil }
    public func dismissIssue() { issue = nil }
    public func report(_ error: Error) { issue = error as? CumulusIssue ?? .invalid }
    public func prepare() async {
        guard starting else { return }
        locked = await disk.exists()
        starting = false
    }
    private func check(_ id: UUID) throws {
        guard id == epoch, !Task.isCancelled else { throw CancellationError() }
    }
    @discardableResult private func doWork(allowLocked: Bool = false, _ job: @MainActor (UUID) async throws -> Void)
        async -> Bool
    {
        guard !working, !locked || allowLocked else { return false }
        let id = epoch
        working = true
        issue = nil
        defer { if epoch == id { working = false } }
        do {
            try await job(id)
            try check(id)
            return true
        } catch is CancellationError { return false } catch {
            if epoch == id { report(error) }
            return false
        }
    }
    private func save(_ next: DeviceWorkspace, _ id: UUID) async throws {
        try check(id)
        #if os(iOS) && !targetEnvironment(simulator)
            guard version != nil || CumulusLock.available else { throw CumulusIssue.locked }
        #endif
        let result = try await disk.save(next, expected: version)
        try check(id)
        state = next
        boardRoot = nil
        version = result
    }
    public func unlock() async {
        guard locked else { return }
        let ok = await doWork(allowLocked: true) { id in
            try await authorize()
            try check(id)
            let copy = try await disk.load()
            try check(id)
            state = copy?.data ?? .init()
            boardRoot = copy?.boardRoot
            version = copy?.id
            step = state.hasCloud ? (state.cursor == nil ? .connected : .active) : .offline
            locked = false
        }
        if ok, connected { await sync(inspectOnly: !automatic) }
    }
    #if os(macOS)
    /// A signal is just a hint. Only accept authenticated board-only descendants
    /// of the already unlocked document. Never unlock or select a workspace.
    public func refreshAgentBoards() async {
        guard !working, !starting, !locked, let version, [.offline, .active, .connected].contains(step) else { return }
        let original = boardRoot ?? version
        let id = epoch
        guard let next = try? await disk.load(), next.id != version, next.boardRoot == original,
              !locked, !working, id == epoch, self.version == version,
              next.data.workspace == state.workspace,
              next.data.session?.owner == state.session?.owner else { return }
        state = next.data
        boardRoot = original
        self.version = next.id
        schedule()
    }
    #endif
    public func lock() {
        guard !starting, !locked else { return }
        #if os(macOS)
            DistributedNotificationCenter.default().postNotificationName(
                Notification.Name("app.cumulus.personal.revoked"), object: nil, userInfo: nil,
                deliverImmediately: true)
        #endif
        background?.cancel()
        background = nil
        epoch = UUID()
        locked = version != nil || working
        working = false
        state = DeviceWorkspace()
        access = nil
        version = nil
        boardRoot = nil
        step = .offline
        remoteVersion = nil
        remoteCount = nil
        issue = nil
    }
    @discardableResult public func replace(with doc: CumulusDocument) async -> Bool {
        let ok = await doWork { id in
            guard ![.conflict, .removed, .unlockCopy].contains(step) else { throw CumulusIssue.conflict }
            var next = state
            try next.change(doc)
            try await save(next, id)
        }
        if ok { schedule() }
        return ok
    }
    /// Compare the version the owner actually reviewed, including the selected
    /// accounts. A sync, a lock or another editor invalidates that preview.
    public func changeBoard(_ action: BoardChange, expected: UUID?) async throws {
        guard let expected, version == expected, var doc = document, !doc.isExample,
              !locked, !working, ![.conflict, .removed, .unlockCopy, .saveKey].contains(step)
        else { throw BoardError.conflict }
        doc.notebook = try action.applying(to: doc.notebook)
        doc.updated = Date()
        guard await replace(with: doc) else { throw issue ?? CumulusIssue.stale }
    }
    /// Importing an owner snapshot is an explicit local operation. Never
    /// schedule an upload as a side effect of opening the original report.
    @discardableResult public func acceptLocalCopy(_ doc: CumulusDocument, expected: UUID?) async -> Bool {
        await doWork { id in
            guard version == expected, ![.conflict, .removed, .unlockCopy, .saveKey].contains(step) else {
                throw CumulusIssue.stale
            }
            background?.cancel()
            background = nil
            var next = state
            next.automatic = false
            next.reportFollow = nil
            try next.change(doc)
            try await save(next, id)
        }
    }
    #if os(macOS)
    public var bankDestination: String {
        Importer.digest([state.workspace.uuidString, state.session?.owner.uuidString ?? "",
                         state.session?.endpoint.origin ?? "", automatic ? "sync" : "local"])
    }
    public func acceptBankImport(_ update: PersonalBankImport) async -> Bool {
        guard !starting, !locked, !working, !followsReport, [.active, .offline].contains(step),
              update.expected == version, !Task.isCancelled else { return false }
        if update.added == 0 { return true }
        return await replace(with: update.document)
    }

    public func stopFollowingReport() async {
        await doWork { id in
            var next = state
            next.reportFollow = nil
            try await save(next, id)
        }
    }

    /// Derive the new document from the live version. No bank/network capability
    /// crosses into this path. Disk writes still use the normal revision check.
    public func followReport(_ report: SharedReport, profile: String, expected: UUID,
                             enable: Bool, valid: @MainActor () -> Bool) async -> CumulusDocument.ReportChanges? {
        var result: CumulusDocument.ReportChanges?
        let ok = await doWork { id in
            guard expected == version, [.active, .offline].contains(step),
                  enable != followsReport, valid() else { throw CumulusIssue.stale }
            let input = try CumulusDocument.importing(report, profile: profile,
                includeDetails: state.document?.reportDetails != nil)
            var next = state
            let changes = try next.follow(input, revision: report.revision, enable: enable)
            guard valid() else { throw CumulusIssue.expired }
            try check(id)
            if next.reportFollow != state.reportFollow || !changes.isEmpty { try await save(next, id) }
            result = changes
        }
        if ok, let result, !result.isEmpty { schedule() }
        return ok ? result : nil
    }
    #endif

    private func schedule() {
        guard state.automatic, step == .active else { return }
        background?.cancel()
        background = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            guard !Task.isCancelled, let self, !self.locked else { return }
            await self.sync()
        }
    }
    /// Only observe while a clean, active workspace is visible. Never
    /// turn an unsent local change into a new background push.
    public func refreshVisibleWorkspace() async {
        guard !starting, !locked, !working, automatic, connected, !dirty, step == .active,
              issue == nil, !Task.isCancelled else { return }
        await sync()
    }

    public func foreground() async {
        #if os(macOS)
        await refreshAgentBoards()
        #endif
        if connected, automatic, !locked, !working, step == .active { await sync() }
    }
    public func setAutomatic(_ active: Bool) async {
        let ok = await doWork { id in
            guard state.cursor != nil else { throw CumulusIssue.pending }
            var next = state
            if active != next.automatic { next.reportFollow = nil }
            next.automatic = active
            try await save(next, id)
        }
        if ok { if active { schedule() } else { background?.cancel() } }
    }
    public func connect(to endpoint: SyncEndpoint, address: String, code: String) async -> Bool {
        let ok = await doWork { id in
            if let previous = state.session, previous.endpoint != endpoint { throw CumulusIssue.account }
            let api = CumulusAPI(endpoint)
            let fresh = try await api.verify(address, code: code)
            do {
                try check(id)
                if let previous = state.session, previous.owner != fresh.owner { throw CumulusIssue.account }
                var next = state
                next.session = fresh
                next.reportFollow = nil
                try await save(next, id)
                step = .connected
            } catch {
                try? await api.signOut(fresh)
                throw error
            }
        }
        if ok { await sync(inspectOnly: true) }
        return ok
    }
    private func authenticated(_ id: UUID) async throws -> (CumulusAPI, SyncSession) {
        guard let current = state.session else { throw CumulusIssue.disconnected }
        let api = CumulusAPI(current.endpoint)
        let fresh = try await api.renew(current)
        try check(id)
        if fresh.token != current.token {
            var next = state
            next.session = fresh
            try await save(next, id)
        }
        return (api, fresh)
    }
    private func receive(_ row: SealedWorkspace, using key: RecoveryKey, session: SyncSession, _ id: UUID)
        async throws
    {
        let doc = try row.open(key: key, endpoint: session.endpoint, owner: session.owner, floor: state.cursor)
        var next = state
        next.document = doc
        next.cursor = row.cursor
        next.pending = nil
        next.workspace = row.workspace_id
        if let grant = next.reportFollow, (try? ReportFollow.scope(next)) != grant.scope { next.reportFollow = nil }
        next.savedKey = true
        next.recovery = key.code
        next.syncedAt = Date()
        try await save(next, id)
        remoteVersion = row.revision
        remoteCount = nil
        step = .active
    }
    public func sync(inspectOnly: Bool = false) async {
        await doWork { id in
            let (api, session) = try await authenticated(id)
            let prior = state.cursor
            let (rights, observation) = try await api.observe(session, after: prior)
            try check(id)
            guard state.cursor == prior else { throw CumulusIssue.stale }
            access = rights
            remoteVersion = observation.cursor?.revision
            let action = try state.action(remote: observation.cursor)
            let row = observation.document
            switch action {
            case .waitingForKey: step = .unlockCopy
            case .confirmUpload: step = rights.write ? (state.recovery == nil ? .connected : .saveKey) : .purchase
            case .current: step = .active
            case .conflict:
                if let row, let secret = state.recovery {
                    let other = try row.open(
                        key: RecoveryKey(code: secret), endpoint: session.endpoint, owner: session.owner,
                        floor: state.cursor)
                    remoteCount = other.notebook.portfolio.count
                }
                step = row == nil ? .removed : .conflict
            case .pull, .acknowledge:
                guard let row, let raw = state.recovery else { throw CumulusIssue.noKey }
                if inspectOnly && action != .acknowledge {
                    step = .active
                    return
                }
                try await receive(row, using: RecoveryKey(code: raw), session: session, id)
            case .push:
                guard rights.write else {
                    step = .purchase
                    return
                }
                if inspectOnly {
                    step = .active
                    return
                }
                try await send(api, session: session, id)
            }
        }
    }
    private func send(_ api: CumulusAPI, session: SyncSession, _ id: UUID) async throws {
        guard let doc = state.document, let raw = state.recovery, state.savedKey, let edit = state.pending else {
            throw CumulusIssue.pending
        }
        let key = try RecoveryKey(code: raw)
        let stored = try await api.write(
            doc, key: key, session: session, after: state.cursor, edit: edit, creating: state.workspace)
        try check(id)
        try await receive(stored, using: key, session: session, id)
    }
    public func beginUpload() async {
        await doWork { id in
            guard step == .connected, access?.write == true, state.cursor == nil,
                remoteVersion == nil, state.document != nil
            else { throw CumulusIssue.empty }
            var next = state
            next.recovery = RecoveryKey().code
            next.pending = UUID()
            next.savedKey = false
            try await save(next, id)
            step = .saveKey
        }
    }
    public func keyConfirmed(_ lastSix: String) async {
        let ok = await doWork { id in
            guard step == .saveKey, let code = state.recovery,
                String(code.suffix(6)) == lastSix.trimmingCharacters(in: .whitespacesAndNewlines)
            else { throw CumulusIssue.wrongKey }
            var next = state
            next.savedKey = true
            next.automatic = true
            try await save(next, id)
        }
        if ok { await sync() }
    }
    public func openRemote(code: String) async {
        await doWork { id in
            guard step == .unlockCopy else { throw CumulusIssue.pending }
            let key = try RecoveryKey(code: code)
            let (api, session) = try await authenticated(id)
            guard let row = try await api.read(session), row.revision == remoteVersion else {
                throw CumulusIssue.conflict
            }
            try check(id)
            try await receive(row, using: key, session: session, id)
            var next = state
            next.automatic = true
            try await save(next, id)
        }
    }
    public func resolve(useServer: Bool) async {
        await doWork { id in
            guard step == .conflict, let secret = state.recovery else { throw CumulusIssue.conflict }
            let (api, session) = try await authenticated(id)
            guard let row = try await api.read(session), row.revision == remoteVersion else {
                throw CumulusIssue.conflict
            }
            try check(id)
            let key = try RecoveryKey(code: secret)
            if useServer {
                try await receive(row, using: key, session: session, id)
            } else {
                _ = try row.open(key: key, endpoint: session.endpoint, owner: session.owner, floor: state.cursor)
                guard let doc = state.document else { throw CumulusIssue.empty }
                let accepted = try await api.write(doc, key: key, session: session, after: row.cursor)
                try check(id)
                try await receive(accepted, using: key, session: session, id)
            }
        }
    }
    public func revealKey() async throws -> String {
        let id = epoch
        guard !locked, let value = state.recovery else { throw CumulusIssue.noKey }
        try await authorize()
        try check(id)
        return value
    }
    public func disconnect(localOnly: Bool = false) async {
        await doWork { id in
            if !localOnly {
                let (api, session) = try await authenticated(id)
                try await api.signOut(session)
            }
            var next = state
            next.disconnect()
            try await save(next, id)
            step = .offline
            access = nil
            remoteVersion = nil
            remoteCount = nil
        }
    }
    public func removeServerCopy() async {
        await doWork { id in
            let (api, session) = try await authenticated(id)
            guard let cursor = state.cursor else { throw CumulusIssue.empty }
            try await api.erase(session, matching: cursor)
            var next = state
            next.disconnect()
            next.session = session
            try await save(next, id)
            step = .connected
            remoteVersion = nil
            remoteCount = nil
        }
    }
    public func closeAccount() async {
        await doWork { id in
            let (api, session) = try await authenticated(id)
            try await api.close(session)
            try check(id)
            try await eraseDisk(id)
        }
    }
    private func eraseDisk(_ id: UUID) async throws {
        if let version { try await disk.remove(expected: version) }
        try check(id)
        state = DeviceWorkspace()
        version = nil
        access = nil
        step = .offline
        remoteVersion = nil
        remoteCount = nil
    }
    public func forgetDevice() async {
        await doWork { id in
            if let current = state.session { try? await CumulusAPI(current.endpoint).signOut(current) }
            try check(id)
            try await eraseDisk(id)
        }
    }
    public func recordPurchase(_ jws: String, requireActive: Bool = true) async throws {
        guard !locked, !working else { throw CumulusIssue.locked }
        working = true
        let id = epoch
        defer { if epoch == id { working = false } }
        let (api, session) = try await authenticated(id)
        let rights = try await api.verifyPurchase(jws, using: session)
        try check(id)
        access = rights
        if !requireActive { return }
        guard rights.write else { throw CumulusIssue.receipt }
        step = state.cursor == nil ? (remoteVersion == nil ? .connected : .unlockCopy) : .active
    }
}
