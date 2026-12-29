import Foundation
import Observation
import XCTest
import os
@testable import KonturCore

final class LanguageTests: XCTestCase {
    @MainActor func testHostDefaultsAndPersistence() async throws {
        let suite = "local.kontur.test." + UUID().uuidString
        let preferences = try XCTUnwrap(UserDefaults(suiteName: suite))
        let language = KonturLanguage.shared
        let previous = language.current
        defer {
            language.select(previous, persist: false)
            preferences.removePersistentDomain(forName: suite)
        }
        language.configure(settings: preferences)
        XCTAssertEqual(language.current, .en)
        XCTAssertEqual(konturText("Buchungen"), "Transactions")
        XCTAssertEqual(konturText("Label 42"), "Label 42")
        XCTAssertEqual(KonturLanguage.amount(-123456, unit: "EUR"), "−€1,234.56")
        XCTAssertEqual(KonturLanguage.amount(900, unit: "USD", full: false, signed: true), "+USD\u{a0}9")
        XCTAssertEqual(KonturLanguage.date("2026-05-09"), "9 May 2026")
        let code = Look.standard.code
        let key = Cluster.travel.rawValue
        let changed = OSAllocatedUnfairLock(initialState: 0)
        _ = withObservationTracking { konturText("Start") } onChange: {
            changed.withLock { $0 += 1 }
        }
        language.select(.de, settings: preferences)
        XCTAssertEqual(changed.withLock { $0 }, 1)
        XCTAssertEqual(konturText("Buchungen"), "Buchungen")
        XCTAssertEqual(KonturLanguage.amount(-123456, unit: "EUR"), "−1.234,56\u{a0}€")
        XCTAssertEqual(KonturLanguage.date("2026-05-09"), "09.05.2026")
        XCTAssertEqual(Cluster.travel.rawValue, key)
        XCTAssertEqual(Look.standard.code, code)
        language.select(.en, persist: false)
        language.configure(settings: preferences)
        XCTAssertEqual(language.current, .de)
        language.select(.en, settings: preferences)
        language.select(.de, persist: false)
        language.configure(settings: preferences)
        XCTAssertEqual(language.current, .en)
    }
}
