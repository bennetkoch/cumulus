import CryptoKit
import Darwin
import Foundation
import LocalAuthentication
import Security

/// Device-only metadata and tokens stay inside the encrypted device file. Only
/// CumulusDocument ever crosses the device boundary, always via a separate key.
struct DeviceWorkspace: Codable, Sendable {
    var document: CumulusDocument?
    var session: SyncSession?
    var recovery: String?
    var cursor: SyncCursor?
    var workspace = UUID()
    var pending: UUID?
    var automatic = false
    var reportFollow: ReportFollow?
    var savedKey = false
    var syncedAt: Date?
    var hasCloud: Bool { session != nil }
    mutating func disconnect() {
        reportFollow = nil
        session = nil
        cursor = nil
        pending = nil
        automatic = false
        recovery = nil
        workspace = UUID()
        savedKey = false
        syncedAt = nil
    }
    mutating func change(_ doc: CumulusDocument) throws {
        _ = try doc.exportJSON()
        document = doc
        if let current = reportFollow, (try? ReportFollow.scope(self)) != current.scope { reportFollow = nil }
        if hasCloud { pending = UUID() }
    }
    func checked() throws -> Self {
        if let document { _ = try document.validated() }
        if let value = recovery { _ = try RecoveryKey(code: value) }
        if let session {
            guard session.matches(session.endpoint) else { throw CumulusIssue.credential }
            if let cursor {
                guard cursor.workspace == workspace, session.owner == cursor.owner,
                    cursor.revision > 0, recovery != nil, document != nil
                else { throw CumulusIssue.stale }
            }
        } else if cursor != nil || automatic || pending != nil {
            throw CumulusIssue.disconnected
        }
        return self
    }
    enum Action: Equatable { case waitingForKey, confirmUpload, pull, push, acknowledge, current, conflict }
    func action(remote: SyncCursor?) throws -> Action {
        guard let session else { throw CumulusIssue.disconnected }
        if let row = remote {
            guard row.owner == session.owner else { throw CumulusIssue.account }
            if let old = cursor {
                guard old.workspace == row.workspace, row.revision >= old.revision else {
                    throw CumulusIssue.stale
                }
                if old.revision == row.revision {
                    guard old == row else { throw CumulusIssue.stale }
                    return pending == nil ? .current : .push
                }
            }
            // An interrupted request may have committed already. Acknowledgment
            // requires an exact match of the authenticated edit and generation.
            if row.workspace == workspace, row.revision == (cursor?.revision ?? 0) + 1,
                row.edit == pending, recovery != nil
            {
                return .acknowledge
            }
            if cursor == nil { return .waitingForKey }
            if pending != nil { return .conflict }
            return .pull
        }
        if cursor != nil { return .conflict }  // remote erase never causes automatic recreation
        if !savedKey || recovery == nil || document == nil { return .confirmUpload }
        return .push
    }
}

#if DEBUG && targetEnvironment(simulator)
    var simulationScope: String? {
        guard let id = ProcessInfo.processInfo.environment["CUMULUS_UI_FIXTURE"] else { return nil }
        return UUID(uuidString: id)?.uuidString
    }
#endif

enum CumulusDeviceKey {
    static var service: String {
        let base = "app.cumulus.personal.workspace.v1"
        #if DEBUG && targetEnvironment(simulator)
            if let id = simulationScope { return base + "." + id }
        #endif
        return base
    }
    private static var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "device",
            kSecAttrSynchronizable as String: false,
        ]
    }
    static func obtain(create: Bool) throws -> SymmetricKey {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecSuccess, let bytes = result as? Data, bytes.count == 32 {
            return SymmetricKey(data: bytes)
        }
        guard create, status == errSecItemNotFound else { throw CumulusIssue.locked }
        let fresh = SymmetricKey(size: .bits256)
        var item = query
        item[kSecValueData as String] = fresh.withUnsafeBytes { Data($0) }
        item[kSecAttrLabel as String] = "Cumulus · Encrypted workspace"
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw CumulusIssue.locked }
        return fresh
    }
    static func delete() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw CumulusIssue.locked }
    }
}

/// Device storage serializes access across tasks and takes an advisory file lock
/// across processes. A stale window can never overwrite a newer generation.
actor CumulusDevice {
    struct Record: Codable, Sendable {
        let id: UUID
        let data: DeviceWorkspace
        // A run of board-only writes keeps its local root. A normal edit,
        // authentication change or sync creates a new root.
        var boardRoot: UUID? = nil
    }
    typealias Lookup = @Sendable (Bool) throws -> SymmetricKey
    let directory: URL
    #if os(macOS)
    private let notifyOwner: Bool
    #endif
    private let key: Lookup
    private let eraseKey: @Sendable () throws -> Void
    nonisolated private var file: URL { directory.appendingPathComponent("personal.cmdevice") }
    private let magic = Data("CMLOCAL1".utf8)
    private let limit = 8_000_000
    init(
        directory: URL? = nil, key: @escaping Lookup = { try CumulusDeviceKey.obtain(create: $0) },
        eraseKey: @escaping @Sendable () throws -> Void = { try CumulusDeviceKey.delete() }
    ) {
        var root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Cumulus/Workspace", isDirectory: true)
        #if DEBUG && targetEnvironment(simulator)
            if let id = simulationScope { root = root.appendingPathComponent(id, isDirectory: true) }
        #endif
        self.directory = directory ?? root
        #if os(macOS)
        notifyOwner = directory == nil
        #endif
        self.key = key
        self.eraseKey = eraseKey
    }
    nonisolated private func exclusively<T>(_ block: () throws -> T) throws -> T {
        let manager = FileManager.default
        try manager.createDirectory(
            at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let values = try directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values.isDirectory == true, values.isSymbolicLink != true, chmod(directory.path, 0o700) == 0 else {
            throw CumulusIssue.locked
        }
        var root = directory
        var meta = URLResourceValues()
        meta.isExcludedFromBackup = true
        try root.setResourceValues(meta)
        let fd = Darwin.open(
            directory.appendingPathComponent(".writer").path, O_NOFOLLOW | O_CLOEXEC | O_CREAT | O_RDWR, 0o600)
        guard fd >= 0 else { throw CumulusIssue.locked }
        defer { Darwin.close(fd) }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { throw CumulusIssue.conflict }
        defer { _ = flock(fd, LOCK_UN) }
        return try block()
    }
    func exists() -> Bool { FileManager.default.fileExists(atPath: file.path) }
    nonisolated private func read() throws -> Record? {
        let fd = Darwin.open(file.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else {
            if errno == ENOENT { return nil }
            throw CumulusIssue.locked
        }
        let stream = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? stream.close() }
        var statData = stat()
        guard fstat(fd, &statData) == 0, statData.st_mode & S_IFMT == S_IFREG, statData.st_nlink == 1,
            statData.st_size <= limit, let bytes = try stream.read(upToCount: limit + 1), bytes.count <= limit,
            bytes.starts(with: magic)
        else { throw CumulusIssue.invalid }
        let material = try key(false)
        guard
            let clear = try? AES.GCM.open(
                .init(combined: Data(bytes.dropFirst(magic.count))), using: material, authenticating: magic),
            let record = try? JSONDecoder().decode(Record.self, from: clear)
        else { throw CumulusIssue.invalid }
        _ = try record.data.checked()
        return record
    }
    func load() throws -> Record? { try exclusively { try read() } }
    func save(_ state: DeviceWorkspace, expected: UUID?) throws -> UUID {
        try exclusively {
            let old = try read()
            guard old?.id == expected else { throw CumulusIssue.stale }
            let next = Record(id: UUID(), data: try state.checked())
            try writeLocked(next, creating: old == nil)
            return next.id
        }
    }
    // Caller holds the same nonblocking interprocess lock used for every
    // other mutation. Encoding and key access precede the final lease check.
    nonisolated private func writeLocked(_ record: Record, creating: Bool,
                                          permitted: () -> Bool = { true }) throws {
        let clear = try JSONEncoder().encode(record)
        guard clear.count <= limit - 36,
              let bytes = try AES.GCM.seal(clear, using: key(creating), authenticating: magic).combined
        else { throw CumulusIssue.tooLarge }
        guard permitted() else { throw CumulusIssue.stale }
        #if os(iOS)
            try (magic + bytes).write(to: file, options: [.atomic, .completeFileProtection])
        #else
            try (magic + bytes).write(to: file, options: .atomic)
        #endif
        guard chmod(file.path, 0o600) == 0 else { throw CumulusIssue.locked }
    }
    func remove(expected: UUID) throws {
        try exclusively {
            guard try read()?.id == expected else { throw CumulusIssue.stale }
            try FileManager.default.removeItem(at: file)
            try eraseKey()
        }
    }
}

public enum CumulusLock {
    public static var available: Bool {
        var error: NSError?
        return LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: &error)
    }
    public static func authorize() async throws {
        let context = LAContext()
        defer { context.invalidate() }
        let reason =
            KonturLanguage.english
            ? "Unlock your private Cumulus workspace." : "Entsperre deinen privaten Cumulus-Bereich."
        do {
            guard try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) else {
                throw CumulusIssue.locked
            }
        } catch { throw CumulusIssue.locked }
    }
}

#if os(macOS)
    /// Generation changes on every atomic save, even when file length stays equal.
    /// The reader never opens a new version until the user reviews it again.
    struct PersonalFileGeneration: Equatable, Sendable {
        let device: Int32
        let inode: UInt64
        let seconds: Int
        let fraction: Int
        let size: Int64
        init?(_ file: URL) {
            var info = stat()
            guard Darwin.lstat(file.path, &info) == 0,
                info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1,
                info.st_uid == getuid(), info.st_mode & 0o077 == 0
            else { return nil }
            device = info.st_dev
            inode = info.st_ino
            seconds = info.st_ctimespec.tv_sec
            fraction = info.st_ctimespec.tv_nsec
            size = info.st_size
        }
    }

    /// Only this grant may advance its own local generation after a
    /// successful board write. Changes from another writer close the grant.
    private final class BoardDiskLease: @unchecked Sendable {
        private let lock = NSLock()
        private let disk: CumulusDevice
        private let file: URL
        private var generation: PersonalFileGeneration
        private var version: UUID
        init(_ disk: CumulusDevice, _ path: URL, _ initial: PersonalFileGeneration, _ version: UUID) {
            self.disk = disk
            file = path
            generation = initial
            self.version = version
        }
        func current() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            return PersonalFileGeneration(file) == generation
        }
        func publish(_ request: BoardRequest, until end: ContinuousClock.Instant) throws -> AgentBoard {
            lock.lock()
            defer { lock.unlock() }
            let result = try disk.publishBoard(request, expected: version, generation: generation, until: end)
            (version, generation) = (result.1, result.2)
            return result.0
        }
    }

    extension CumulusDevice {
        fileprivate nonisolated func publishBoard(
            _ request: BoardRequest, expected: UUID, generation: PersonalFileGeneration, until end: ContinuousClock.Instant
        ) throws -> (AgentBoard, UUID, PersonalFileGeneration) {
            try exclusively {
                guard ContinuousClock.now < end, PersonalFileGeneration(file) == generation,
                      let old = try read(), old.id == expected, var doc = old.data.document,
                      !doc.isExample else { throw BoardError.closed }
                let board = try doc.notebook.publish(request)
                if old.data.document?.notebook.boards.contains(where: { $0.revision == board.revision }) == true {
                    return (board, expected, generation)
                }
                doc.updated = Date()
                var next = old.data
                try next.change(doc)
                let record = Record(id: UUID(), data: try next.checked(), boardRoot: old.boardRoot ?? old.id)
                try writeLocked(record, creating: false) {
                    ContinuousClock.now < end && PersonalFileGeneration(file) == generation
                }
                guard let updated = PersonalFileGeneration(file) else { throw BoardError.closed }
                return (board, record.id, updated)
            }
        }

        func projection() throws -> PersonalProjection {
            try exclusively {
                let path = file
                guard let generation = PersonalFileGeneration(path),
                    let saved = try read(), let value = saved.data.document, !value.isExample,
                    PersonalFileGeneration(path) == generation
                else { throw CumulusIssue.locked }
                // The encrypted local record may also contain Auth credentials and
                // a recovery key. Only these derived, typed values leave this actor.
                let book = try value.notebook.book
                let data = Rollup(book)
                let latest = value.notebook.matching.first
                let lease = BoardDiskLease(self, path, generation, saved.id)
                let notify = notifyOwner
                let boards = try BoardAccess(notebook: value.notebook) { request, until in
                    let board = try lease.publish(request, until: until)
                    guard notify else { return board }
                    // The notification carries no content, handle or identifiers.
                    DistributedNotificationCenter.default().postNotificationName(
                        Notification.Name("app.cumulus.personal.dashboard"), object: nil, userInfo: nil,
                        deliverImmediately: true)
                    return board
                }
                return PersonalProjection(
                    data: data, goal: value.notebook.goal,
                    progress: try latest?.progress(value.notebook.portfolio, preview: false),
                    boards: boards, boardLeaseCurrent: { lease.current() },
                    isCurrent: { PersonalFileGeneration(path) == generation })
            }
        }
    }

    /// Local human consent only. The MCP wire cannot instantiate or authorize this
    /// surface. No network request, cloud refresh or credential export occurs here.
    public struct PersonalProjection: Sendable {
        let data: Rollup
        let goal: Goal
        let progress: FollowUp?
        let boards: BoardAccess
        let boardLeaseCurrent: @Sendable () -> Bool
        let isCurrent: @Sendable () -> Bool
        private let reviewEnd = ContinuousClock.now.advanced(by: .seconds(120))

        public var accountCount: Int { data.accountCount }
        public var currency: String { data.currency }
        public var period: String { (data.months.first ?? "") + " – " + (data.months.last ?? "") }
        public var observedMonths: Int { data.observedMonths }
        public var dashboardPeriod: String {
            let rows = boards.facts.months
            return (rows.first?.month ?? "") + " – " + (rows.last?.month ?? "")
        }
        public var ready: Bool { !data.demo && ContinuousClock.now < reviewEnd && isCurrent() }

        public static func request() async throws -> Self {
            let disk = CumulusDevice()
            guard await disk.exists() else { throw CumulusIssue.invalid }
            try await CumulusLock.authorize()
            try Task.checkCancellation()
            return try await disk.projection()
        }
        public func allow(_ share: AgentShare, tools: Set<String>, minutes: Int) throws {
            guard ready, [5, 15].contains(minutes), !tools.isEmpty,
                tools.isSubset(of: BoardTools.allNames),
                !tools.contains(BoardTools.publish) || tools.contains(BoardTools.progress)
            else { throw CumulusIssue.stale }
            let end = ContinuousClock.now.advanced(by: .seconds(minutes * 60))
            let grant = share.authorize(
                data, goal: goal, progress: progress, through: end, tools: tools,
                whileCurrent: tools.contains(BoardTools.publish) ? boardLeaseCurrent : isCurrent,
                boards: boards, reviewedBoardMonths: boards.facts.months.map(\.month))
            guard share.grant?.id == grant else { throw CumulusIssue.stale }
        }
    }
#endif
