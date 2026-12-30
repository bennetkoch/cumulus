import Foundation
import XCTest

@testable import KonturCore

final class CumulusSetupTests: XCTestCase {
    private let origin = "https://sync.example.invalid:8443"
    private let key = "sb_publishable_" + String(repeating: "a", count: 32)

    func testCanonicalBytesMatchCLIAndOnlyCarryPublicSettings() throws {
        let endpoint = try SyncEndpoint(url: origin, publishable: key)
        let settings = try ServerSettingsFile(sharing: endpoint)
        let bytes = try settings.content
        let expected = "{\"format\":\"cumulus.setup.v1\",\"origin\":\"\(origin)\",\"publishable\":\"\(key)\"}\n"
        XCTAssertEqual(bytes, Data(expected.utf8))
        XCTAssertEqual(try ServerSettingsFile(reading: bytes).endpoint, endpoint)
        XCTAssertEqual(try ServerSettingsFile(reading: bytes.dropLast()).endpoint, endpoint)
        let record = try XCTUnwrap(try JSONSerialization.jsonObject(with: bytes) as? [String: String])
        XCTAssertEqual(Set(record.keys), ["format", "origin", "publishable"])
        XCTAssertEqual(try ServerSettingsFile(reading: bytes).endpoint.mode, .selfHosted)
    }

    func testMissingOrAmbiguousSettingsFailClosed() throws {
        let endpoint = try SyncEndpoint(url: origin, publishable: key)
        let bytes = try ServerSettingsFile(sharing: endpoint).content
        let body = String(decoding: bytes, as: UTF8.self)
        for candidate in [
            "", "{", "{}", "[]", body + body, body + String(repeating: " ", count: 1025),
            body.replacingOccurrences(of: "v1", with: "v9"),
            body.replacingOccurrences(of: "{", with: "{\"origin\":\"https://other.invalid\","),
            body.replacingOccurrences(of: "{", with: "{\"session\":null,"),
            body.replacingOccurrences(of: "https://", with: "http://"),
            body.replacingOccurrences(of: origin, with: "http://127.0.0.1:8080"),
            body.replacingOccurrences(of: origin, with: "https://example.invalid:8443/auth"),
            body.replacingOccurrences(of: origin, with: "https://host@sync.example.invalid:8443"),
            body.replacingOccurrences(of: origin, with: "https://sync.example.invalid#other"),
            body.replacingOccurrences(of: origin, with: "https://sync.example.invalid?auth"),
            body.replacingOccurrences(of: key, with: "sb_secret_" + "example"),
            body.replacingOccurrences(of: key, with: key + ".test.test"),
            body.replacingOccurrences(of: origin, with: String(repeating: "a", count: 20)),
        ] {
            XCTAssertThrowsError(try ServerSettingsFile(reading: Data(candidate.utf8)))
        }
    }

    func testManagedAndLegacyCredentialsStayOutOfFiles() throws {
        let managed = try SyncEndpoint(url: origin, publishable: key, mode: .managed)
        XCTAssertThrowsError(try ServerSettingsFile(sharing: managed))
        let role = Data("{\"role\":\"anon\"}".utf8).base64EncodedString()
            .replacingOccurrences(of: "=", with: "")
        for prefix in ["example", key] {
            let legacy = try SyncEndpoint(url: origin, publishable: prefix + "." + role + ".example")
            XCTAssertThrowsError(try ServerSettingsFile(sharing: legacy))
        }
        #if DEBUG
            let local = try SyncEndpoint(url: "http://127.0.0.1:8080", publishable: key)
            XCTAssertThrowsError(try ServerSettingsFile(sharing: local))
        #endif
    }

    func testReviewAndReadBlockOtherDestinationsUntilDismissed() throws {
        let file = URL(fileURLWithPath: "/sample.json")
        let settings = try ServerSettingsFile(sharing: SyncEndpoint(url: origin, publishable: key))
        var stage = ServerSettingsStage.idle
        XCTAssertFalse(stage.active)
        stage = .reading(file)
        XCTAssertTrue(stage.active)
        XCTAssertEqual(stage.file, file)
        stage = .review(settings)
        XCTAssertTrue(stage.active)
        XCTAssertNil(stage.file)
        stage = .idle
        XCTAssertNil(stage.file)
        XCTAssertFalse(stage.active)
    }

    func testReadsOnlySmallLocalFiles() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let target = dir.appendingPathComponent("Setup.json")
        let alias = dir.appendingPathComponent("Alias.json")
        let endpoint = try SyncEndpoint(url: origin, publishable: key)
        let bytes = try ServerSettingsFile(sharing: endpoint).content
        try bytes.write(to: target)
        XCTAssertEqual(try ServerSettingsFile.read(from: target).endpoint, endpoint)
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: target)
        XCTAssertThrowsError(try ServerSettingsFile.read(from: alias))
        XCTAssertThrowsError(try ServerSettingsFile.read(from: dir))
        XCTAssertThrowsError(try ServerSettingsFile.read(from: XCTUnwrap(URL(string: origin))))
        try Data(repeating: 65, count: 1025).write(to: target)
        XCTAssertThrowsError(try ServerSettingsFile.read(from: target))
    }

    func testNativeLinksKeepTheSelectedLanguageAndDoNotIncludeUserData() {
        let root = "https://bennetkoch.github.io/kontur-mac/"
        let paths: [(CumulusPage, String)] = [
            (.setup, "setup/"), (.privacy, "privacy/"), (.support, "support/"), (.agentAPI, "#api")
        ]
        for (page, component) in paths {
            XCTAssertEqual(page.localized(.en).absoluteString, root + component)
            XCTAssertEqual(page.localized(.de).absoluteString, root + "de/" + component)
        }
    }
}
