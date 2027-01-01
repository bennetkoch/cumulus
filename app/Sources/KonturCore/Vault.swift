#if os(macOS)
    import CryptoKit
    import Darwin
    import Foundation
    import Security

    public enum VaultIssue: String, LocalizedError {
        case key = "Schlüsselbund gesperrt oder Zugriff abgelehnt. Der gespeicherte Stand bleibt erhalten."
        case unavailable = "Der lokale Speicher ist gesperrt oder nicht verfügbar."
        case damaged = "Entschlüsselung fehlgeschlagen. Prüfe Schlüsselbund und Dateiversion."
        case stale = "Es gibt bereits einen anderen Stand. Bitte die gespeicherte Sitzung erneut öffnen."
        case empty = "Auf diesem Mac ist noch kein Stand gespeichert."
        case demo = "Nur eigene Konten lassen sich hier speichern."
        public var errorDescription: String? { rawValue }
    }

    /// The macOS login keychain works without provisioning a shared access group.
    /// A new build with an ad-hoc signature may trigger another macOS access prompt.
    public enum DeviceKeys {
        public static func key(_ purpose: String, create: Bool) throws -> SymmetricKey {
            let attributes: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: "app.kontur.local.v1",
                kSecAttrAccount as String: purpose,
                kSecAttrSynchronizable as String: false,
            ]
            var query = attributes
            query[kSecReturnData as String] = true
            query[kSecMatchLimit as String] = kSecMatchLimitOne
            var value: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &value)
            if status == errSecSuccess, let data = value as? Data, data.count == 32 {
                return SymmetricKey(data: data)
            }
            guard status == errSecItemNotFound && create else { throw VaultIssue.key }
            let key = SymmetricKey(size: .bits256)
            var new = attributes
            new[kSecAttrLabel as String] =
                "Kontur · " + (purpose == "notebook" ? "Arbeitsbereich" : "Cloud-Auswertung")
            new[kSecValueData as String] = key.withUnsafeBytes { Data($0) }
            guard SecItemAdd(new as CFDictionary, nil) == errSecSuccess else { throw VaultIssue.key }
            return key
        }
    }

    /// This store has no UI or MCP entry point of its own. Its caller decides when to unlock.
    /// An opaque generation token stops the menu app and the desktop app overwriting each other.
    public actor Vault {
        public typealias Key = @Sendable (Bool) throws -> SymmetricKey
        public struct Loaded: Sendable {
            public let notebook: Notebook
            public let version: UUID
        }
        private struct Record: Codable {
            let version: UUID
            let notebook: Notebook
        }
        private let directory: URL
        private let key: Key
        private var file: URL { directory.appendingPathComponent("workspace.kontur") }
        private static let header = Data("KONTUR01".utf8)
        // A pre-dashboard reader must reject the entire document rather than
        // discard unfamiliar records when it next saves.
        private static let boardHeader = Data("KONTUR02".utf8)
        private static let max = 64_000_000

        public init(directory: URL? = nil, key: @escaping Key = { try DeviceKeys.key("notebook", create: $0) }) {
            self.directory =
                directory
                ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support/Kontur", isDirectory: true)
            self.key = key
        }
        private func locked<T>(_ action: () throws -> T) throws -> T {
            let fm = FileManager.default
            try fm.createDirectory(
                at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            var meta = stat()
            guard lstat(directory.path, &meta) == 0, (meta.st_mode & S_IFMT) == S_IFDIR,
                meta.st_uid == getuid(), (meta.st_mode & 0o077) == 0
            else { throw VaultIssue.unavailable }
            let fd = open(
                directory.appendingPathComponent("workspace.lock").path, O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW,
                0o600)
            guard fd >= 0 else { throw VaultIssue.unavailable }
            defer { close(fd) }
            guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { throw VaultIssue.unavailable }
            return try action()
        }
        private func read() throws -> Loaded? {
            var meta = stat()
            if lstat(file.path, &meta) != 0 {
                guard errno == ENOENT else { throw VaultIssue.unavailable }
                return nil
            }
            guard (meta.st_mode & S_IFMT) == S_IFREG, meta.st_uid == getuid(), meta.st_nlink == 1,
                meta.st_size <= Self.max
            else { throw VaultIssue.damaged }
            let bytes = try Data(contentsOf: file)
            let header = bytes.starts(with: Self.boardHeader) ? Self.boardHeader : Self.header
            guard bytes.starts(with: header) else { throw VaultIssue.damaged }
            let secret = try key(false)
            guard let box = try? AES.GCM.SealedBox(combined: bytes.dropFirst(header.count)),
                let plain = try? AES.GCM.open(box, using: secret, authenticating: header),
                let item = try? JSONDecoder().decode(Record.self, from: plain),
                item.notebook.validBoards, (item.notebook.boardArchive == nil) == (header == Self.header),
                !item.notebook.portfolio.isDemo, (1...24).contains(item.notebook.portfolio.accounts.count),
                (1...12000).contains(item.notebook.portfolio.count),
                Goal.allowed.contains(item.notebook.goal.target),
                !item.notebook.portfolio.selected(item.notebook.currency, account: item.notebook.account).isEmpty
            else { throw VaultIssue.damaged }
            return Loaded(notebook: item.notebook, version: item.version)
        }
        public func load() throws -> Loaded {
            try locked {
                guard let item = try read() else { throw VaultIssue.empty }
                return item
            }
        }
        @discardableResult
        public func save(_ notebook: Notebook, replacing expected: UUID?) throws -> UUID {
            guard !notebook.portfolio.isDemo else { throw VaultIssue.demo }
            guard notebook.validBoards else { throw VaultIssue.damaged }
            let header = notebook.boardArchive == nil ? Self.header : Self.boardHeader
            return try locked {
                let item = try read()
                guard item?.version == expected else { throw VaultIssue.stale }
                let version = UUID()
                let data = try JSONEncoder().encode(Record(version: version, notebook: notebook))
                let secret = try key(item == nil)
                guard data.count <= Self.max - 36, secret.bitCount == 256,
                    let packet = try AES.GCM.seal(data, using: secret, authenticating: header).combined
                else {
                    throw VaultIssue.unavailable
                }
                try (header + packet).write(to: file, options: .atomic)
                _ = chmod(file.path, 0o600)
                return version
            }
        }
        public func delete(expected: UUID) throws {
            try locked {
                guard let item = try read(), item.version == expected else { throw VaultIssue.stale }
                try FileManager.default.removeItem(at: file)
            }
        }
    }

#endif
