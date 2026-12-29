import XCTest

@testable import KonturCore

final class AppearanceTests: XCTestCase {
    func testCodeIsPortableAndOnlyContainsAppearance() {
        XCTAssertEqual(Look.standard.code, "KT1-light-2056DC-7455B7-76BAFF-72-0")
        XCTAssertEqual(Look.spectrum.code, "KT1-dark-9FC6FE-B5A1FF-1D3450-72-0")
        for (_, look) in Look.presets {
            XCTAssertEqual(Look(code: look.code), look)
        }
        for invalid in [
            "", Look.standard.code + "\n", "KT1-system-000000-000000-000000-0-2", "KT1-dark-ffaa33-000000-000000-1-1",
            "KT1-dark-000000-000000-000000-101-0", "KT1-light-000000-000000-000000-01-0",
            "KT1-light-000000-000000-000000-01-0;url(x)",
        ] {
            XCTAssertNil(Look(code: invalid))
        }
        for m in Look.Mode.allCases {
            var value = Look.standard
            value.mode = m
            value.depth = 0
            XCTAssertEqual(Look(code: value.code), value)
        }
    }
    func testResolvedContrastAndTransparency() {
        for strong in [true, false] {
            for dark in [true, false] {
                for color in [0, 0x333333, 0x454545, 0x777777, 0xffffff, 0xeeeeee, 0xff4400, 0x22eeee, 0x004cff] {
                    var value = Look.standard
                    value.accent = color
                    value.counter = 0xffffff - color
                    value.mode = .system
                    value.backdrop = color
                    value.depth = 100
                    let p = ResolvedLook(value, systemDark: dark, highContrast: strong)
                    let min = strong ? 7.0 : 4.5
                    XCTAssertEqual(p.dark, dark)
                    for bg in [p.raised, p.surface, p.paper] {
                        for label in [p.ink, p.muted, p.brand, p.secondary, p.warning] {
                            XCTAssertGreaterThanOrEqual(Look.ratio(label, bg), min)
                        }
                    }
                    XCTAssertGreaterThanOrEqual(Look.ratio(0, p.hero), 15)
                    for label in [p.heroInk, p.heroMuted, p.heroWarning, p.heroAccent, p.heroSecondary] {
                        XCTAssertGreaterThanOrEqual(Look.ratio(label, p.hero), min)
                    }
                    XCTAssertGreaterThanOrEqual(Look.ratio(p.brand, p.onAccent), 4.5)
                    XCTAssertEqual(ResolvedLook(value, reduceTransparency: true).depth, 0)
                }
            }
        }
    }
}
