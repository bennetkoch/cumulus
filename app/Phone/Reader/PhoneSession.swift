import KonturCore
import Security
import SwiftUI

/// One explicitly paired project. The keychain contains a decryption key,
/// project configuration and a revision floor, never a Supabase session.
private enum LinkStore {
    static var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "local.kontur.reader.v1",
            kSecAttrAccount as String: "paired", kSecAttrSynchronizable as String: false,
        ]
    }
    static func load() throws -> DeviceLink? {
        var find = query
        find[kSecReturnData as String] = true
        find[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(find as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data else { throw CloudIssue.snapshot }
        return try JSONDecoder().decode(DeviceLink.self, from: data)
    }
    static func save(_ link: DeviceLink, new: Bool) throws {
        let change: [String: Any] = [
            kSecValueData as String: try JSONEncoder().encode(link),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        if new {
            guard SecItemAdd(query.merging(change) { $1 } as CFDictionary, nil) == errSecSuccess else {
                throw CloudIssue.snapshot
            }
        } else {
            guard SecItemUpdate(query as CFDictionary, change as CFDictionary) == errSecSuccess else {
                throw CloudIssue.snapshot
            }
        }
    }
    static func delete() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard [errSecSuccess, errSecItemNotFound].contains(status) else { throw CloudIssue.snapshot }
    }
}

@MainActor final class PhoneSession: ObservableObject {
    enum Phase { case demo, link, email, code, loaded }
    @Published var phase = Phase.demo
    @Published var pairing: Pairing?
    @Published var offer: Pairing.Offer?
    @Published var error: String?
    @Published var email = ""
    @Published var otp = ""
    @Published var busy = false
    @Published private(set) var report = Checkpoint(data: Rollup(.demo()), goal: Goal())
    @Published private(set) var version = 0
    private var link: DeviceLink?
    private var grant: CloudSession?
    private var task: Task<Void, Never>?
    private var expiry: Task<Void, Never>?
    private var expires: ContinuousClock.Instant?
    func connect() {
        error = nil
        do {
            link = try LinkStore.load()
            if link == nil { startPairing() } else { phase = .email }
        } catch { self.error = cm("The keychain could not be opened.","Auf den Schlüsselbund konnte nicht zugegriffen werden.") }
    }
    func startPairing() {
        pairing = Pairing()
        offer = nil
        phase = .link
        expires = ContinuousClock.now.advanced(by: .seconds(300))
    }
    func receive(_ packet: String) {
        error = nil
        offer = nil
        do { offer = try pairing?.open(packet) } catch let issue as PairingIssue { error = issue.rawValue } catch {
            self.error = PairingIssue.reply.rawValue
        }
    }
    func confirm() {
        guard let offer, let expires, .now < expires else {
            error = PairingIssue.timeout.rawValue
            return
        }
        do {
            try LinkStore.save(offer.link, new: true)
            link = offer.link
            self.offer = nil
            pairing = nil
            phase = .email
            error = nil
        } catch { self.error = cm("The link could not be saved.","Kopplung konnte nicht gespeichert werden.") }
    }
    func forget() {
        do {
            try LinkStore.delete()
            close()
        } catch { self.error = cm("The link could not be removed.","Die Kopplung konnte nicht entfernt werden.") }
    }
    func run(_ action: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        error = nil
        task = Task {
            defer {
                busy = false
                task = nil
            }
            do { try await action() } catch is CancellationError { return } catch let issue as CloudIssue {
                self.error = issue.rawValue
            } catch let issue as PairingIssue { self.error = issue.rawValue } catch {
                self.error = cm("Unable to read the report. Check your connection and the saved version on your Mac.","Bericht nicht lesbar. Prüfe deine Verbindung und den gesicherten Stand am Mac.")
            }
        }
    }
    func send() {
        run { [self] in
            guard let link else { throw PairingIssue.request }
            try await link.project.sendCode(to: email)
            try Task.checkCancellation()
            phase = .code
        }
    }
    func verify() {
        run { [self] in
            guard let link else { throw PairingIssue.request }
            let input = otp
            otp = ""
            let session = try await link.project.verify(input, email: email)
            if Task.isCancelled {
                try? await session.end()
                return
            }
            grant = session
            email = ""
            expiry = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(900)) } catch { return }
                self?.close()
            }
            do { try await read() } catch {
                close()
                throw error
            }
        }
    }
    func refresh() { run { [self] in try await read() } }
    private func read() async throws {
        guard var linked = link, let grant else { throw CloudIssue.owner }
        let latest = try await linked.read(grant)
        try Task.checkCancellation()
        try LinkStore.save(linked, new: false)
        guard let snapshot = latest.snapshot else {
            close()
            throw CloudIssue.snapshot
        }
        link = linked
        version = latest.revision
        report = snapshot
        phase = .loaded
    }
    func close() {
        task?.cancel()
        expiry?.cancel()
        if let grant { Task { try? await grant.end() } }
        grant = nil
        phase = .demo
        report = Checkpoint(data: Rollup(.demo()), goal: Goal())
        version = 0
        error = nil
        email = ""
        otp = ""
        link = nil
        pairing = nil
        offer = nil
    }
    func background() {
        if phase == .loaded || grant != nil { close() }
        otp = ""
    }
}
