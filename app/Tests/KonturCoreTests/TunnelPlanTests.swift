#if os(macOS)
    import Foundation
    import XCTest

    @testable import KonturCore

    final class TunnelPlanTests: XCTestCase {
        func testReadinessOnlyUsesLoopback() {
            XCTAssertEqual(TunnelPlan.readiness("http://127.0.0.1:23456\n")?.absoluteString, "http://127.0.0.1:23456/readyz")
            for invalid in ["http://127.0.0.1:0", "http://127.0.0.1:70000", "http://127.0.0.1:65535/path",
                            "http://localhost:9000", "http://example.invalid:8000", "http://127.0.0.1:4321?other"] {
                XCTAssertNil(TunnelPlan.readiness(invalid))
            }
        }

        func testPersonalRelayAndSampleHaveDisjointEntrypoints() {
            let path = URL(fileURLWithPath: "/tmp/example-health-file")
            for personal in [false, true] {
                let args = TunnelPlan.arguments(id: "fixture", health: path, personal: personal)
                XCTAssertEqual(args.filter { $0.hasPrefix("command=") },
                               ["command=./Kontur \(personal ? "--chatgpt-personal" : "--agent-demo"),channel=main"])
                XCTAssertTrue(args.contains("file:/dev/stdin"))
                XCTAssertTrue(args.contains("127.0.0.1:0"))
                XCTAssertTrue(args.contains("--admin-ui.enabled=false"))
                XCTAssertTrue(args.contains("https://api.openai.com"))
                XCTAssertFalse(args.contains("env:CONTROL_PLANE_API_KEY"))
            }
        }

        func testNoArbitraryExecutableOrMalformedCredential() throws {
            let id = "tunnel_" + String(repeating: "x", count: 32)
            let key = String(repeating: "x", count: 36)
            XCTAssertTrue(TunnelPlan.accepts(id: id, credential: key))
            for bad in ["", "abc", key + "\n", "admin-" + key, "a b" + key] {
                XCTAssertFalse(TunnelPlan.accepts(id: id, credential: bad))
            }
            for bad in ["", id + "/", "http://example.invalid", id + " ", id + "\n"] {
                XCTAssertFalse(TunnelPlan.accepts(id: bad, credential: key))
            }
            let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
            defer { try? FileManager.default.removeItem(at: root) }
            let wrong = root.appendingPathComponent("tunnel-client")
            try Data("fixture".utf8).write(to: wrong)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: wrong.path)
            XCTAssertThrowsError(try TunnelPlan.checkedHelper(wrong))
        }
    }
#endif
