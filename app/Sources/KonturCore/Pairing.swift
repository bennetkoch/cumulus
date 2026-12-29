import CryptoKit
import Foundation

/// Interactive device link using Apple CryptoKit's HPKE implementation (RFC 9180).
/// The phone's private key never leaves memory. Check BOTH comparison strings
/// in person. No bearer token, refresh token, email, account or bank key crosses.
public enum PairingIssue: String, LocalizedError {
    case request = "Bitte die aktuelle Anfrage vom iPhone verwenden."
    case reply = "Diese Antwort passt nicht zur aktuellen Anfrage."
    case timeout = "Die Kopplung ist abgelaufen. Starte auf dem iPhone neu."
    case identity = "Melde dich im selben Projekt mit dem bestätigten Eigentümerkonto an."
    public var errorDescription: String? { rawValue }
}

public struct DeviceLink: Codable, Sendable {
    private let reference: String
    private let publishable: String
    private let owner: UUID
    private let key: Data
    public private(set) var revision: Int
    public var project: CloudProject { get throws { try CloudProject(project: reference, publishable: publishable) } }
    fileprivate init(_ grant: CloudSession, key: SymmetricKey, revision: Int) throws {
        guard key.bitCount == 256, revision > 0 else { throw PairingIssue.request }
        _ = try Slot(project: grant.project.reference, owner: grant.owner, revision: revision)
        self.reference = grant.project.reference
        self.publishable = grant.project.publishable
        self.owner = grant.owner
        self.key = key.withUnsafeBytes { Data($0) }
        self.revision = revision
    }
    fileprivate func validate() throws {
        guard key.count == 32, revision > 0 else { throw PairingIssue.reply }
        _ = try project
        _ = try Slot(project: reference, owner: owner, revision: revision)
    }

    /// Only exposes a read of the existing encrypted summary to the phone app.
    public mutating func read(_ session: CloudSession) async throws -> PrivateStore.Reading {
        try validate()
        guard session.owner == owner, session.project.reference == reference,
            session.project.publishable == publishable
        else { throw PairingIssue.identity }
        let store = try session.store(key: SymmetricKey(data: key))
        let report = try await store.read(minimumRevision: revision)
        revision = report.revision
        return report
    }
}

public struct Pairing: Sendable {
    private static let domain = Data("Kontur/phone-link/v1".utf8)
    private static func code(_ data: Data) -> String {
        let bytes = Array(SHA256.hash(data: data).prefix(6))
        return stride(from: 0, to: 6, by: 2).map { String(format: "%02X%02X", bytes[$0], bytes[$0 + 1]) }.joined(
            separator: " ")
    }
    private let start: ContinuousClock.Instant
    private let secret: Curve25519.KeyAgreement.PrivateKey
    public init() {
        start = .now
        secret = .init()
    }
    public var request: String { "K1." + secret.publicKey.rawRepresentation.base64EncodedString() }
    public var fingerprint: String { Self.code(secret.publicKey.rawRepresentation) }
    private static func publicKey(_ request: String) throws -> Curve25519.KeyAgreement.PublicKey {
        let value = request.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.hasPrefix("K1."), value.utf8.count == 47,
            let bytes = Data(base64Encoded: String(value.dropFirst(3))),
            bytes.count == 32, let key = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: bytes)
        else { throw PairingIssue.request }
        return key
    }
    public static func recipient(_ request: String) throws -> String {
        code(try publicKey(request).rawRepresentation)
    }
    public struct Reply: Sendable {
        public let packet: String
        public let fingerprint: String
    }
    public static func seal(for request: String, session: CloudSession, key: SymmetricKey, revision: Int) throws
        -> Reply
    {
        let phone = try publicKey(request)
        let link = try DeviceLink(session, key: key, revision: revision)
        var sender = try HPKE.Sender(recipientKey: phone, ciphersuite: .Curve25519_SHA256_ChachaPoly, info: domain)
        let sealed = try sender.seal(JSONEncoder().encode(link), authenticating: phone.rawRepresentation)
        let packet = sender.encapsulatedKey + sealed
        return Reply(packet: "K2." + packet.base64EncodedString(), fingerprint: code(packet))
    }
    public struct Offer: Sendable {
        public let fingerprint: String
        public let link: DeviceLink
    }
    public func open(_ reply: String) throws -> Offer { try open(reply, now: .now) }
    func open(_ reply: String, now: ContinuousClock.Instant) throws -> Offer {
        guard now >= start, now < start.advanced(by: .seconds(300)) else { throw PairingIssue.timeout }
        let value = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.hasPrefix("K2."), value.utf8.count <= 2048,
            let packet = Data(base64Encoded: String(value.dropFirst(3))), packet.count > 48
        else { throw PairingIssue.reply }
        do {
            var receiver = try HPKE.Recipient(
                privateKey: secret, ciphersuite: .Curve25519_SHA256_ChachaPoly,
                info: Self.domain, encapsulatedKey: Data(packet.prefix(32)))
            let plain = try receiver.open(
                Data(packet.dropFirst(32)), authenticating: secret.publicKey.rawRepresentation)
            let link = try JSONDecoder().decode(DeviceLink.self, from: plain)
            try link.validate()
            return Offer(fingerprint: Self.code(packet), link: link)
        } catch { throw PairingIssue.reply }
    }
}
