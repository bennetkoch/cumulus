import Foundation

/// Small portable preference, deliberately independent of accounts, chat and cloud.
public struct Look: Equatable, Sendable {
    public enum Mode: String, CaseIterable, Sendable {
        case dark, light, system
        public var title: String {
            switch self {
            case .dark: "Dunkel"
            case .light: "Hell"
            case .system: "System"
            }
        }
    }
    public var mode: Mode
    public var accent: Int
    public var counter: Int
    public var backdrop: Int
    public var depth: Int
    public var contrast: Bool
    public static let standard = Look(
        mode: .light, accent: 0x2056dc, counter: 0x7455b7, backdrop: 0x76baff, depth: 72, contrast: false)
    public static let spectrum = Look(
        mode: .dark, accent: 0x9fc6fe, counter: 0xb5a1ff, backdrop: 0x1d3450, depth: 72, contrast: false)
    public static let presets: [(name: String, look: Look)] = [
        ("Horizont", standard),
        (
            "Ozean",
            Look(mode: .dark, accent: 0x93daff, counter: 0x80eddb, backdrop: 0x065bff, depth: 96, contrast: false)
        ),
        (
            "Moos",
            Look(mode: .light, accent: 0x47bc8a, counter: 0xd1f88f, backdrop: 0x106249, depth: 51, contrast: false)
        ),
        (
            "Graphit",
            Look(mode: .dark, accent: 0xf2f2f7, counter: 0x9cacf7, backdrop: 0x434961, depth: 32, contrast: true)
        ),
        ("Spektrum", spectrum),
    ]
    private init(mode: Mode, accent: Int, counter: Int, backdrop: Int, depth: Int, contrast: Bool) {
        self.mode = mode
        self.accent = accent
        self.counter = counter
        self.backdrop = backdrop
        self.depth = depth
        self.contrast = contrast
    }
    public var code: String {
        [
            "KT1", mode.rawValue, Self.hex(accent), Self.hex(counter), Self.hex(backdrop), String(depth),
            contrast ? "1" : "0",
        ].joined(separator: "-")
    }
    public static func hex(_ v: Int) -> String { String(format: "%06X", v & 0xffffff) }
    public init?(code: String) {
        guard (30...54).contains(code.utf8.count) else { return nil }
        let p = code.split(separator: "-", omittingEmptySubsequences: false)
        guard p.count == 7, p[0] == "KT1", let mode = Mode(rawValue: String(p[1])),
            let accent = Int(p[2], radix: 16), let counter = Int(p[3], radix: 16),
            let backdrop = Int(p[4], radix: 16),
            let depth = Int(p[5]), (0...100).contains(depth)
        else { return nil }
        self.init(
            mode: mode, accent: accent, counter: counter, backdrop: backdrop, depth: depth, contrast: p[6] == "1")
        guard self.code == code else { return nil }
    }
    public static func blend(_ start: Int, _ end: Int, _ fraction: Double) -> Int {
        let amount = min(1, max(0, fraction))
        func channel(_ shift: Int) -> Int {
            let a = Double((start >> shift) & 255)
            let b = Double((end >> shift) & 255)
            return Int((a + (b - a) * amount).rounded()) << shift
        }
        return channel(16) | channel(8) | channel(0)
    }
    public static func ratio(_ a: Int, _ b: Int) -> Double {
        func brightness(_ rgb: Int) -> Double {
            func linear(_ shift: Int) -> Double {
                let n = Double((rgb >> shift) & 255) / 255
                return n <= 0.04045 ? n / 12.92 : pow((n + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear(16) + 0.7152 * linear(8) + 0.0722 * linear(0)
        }
        let x = brightness(a) + 0.05
        let y = brightness(b) + 0.05
        return max(x, y) / min(x, y)
    }
    public static func legible(_ source: Int, on background: Int, minimum: Double = 4.5) -> Int {
        if ratio(source, background) >= minimum { return source }
        let target = ratio(0, background) > ratio(0xffffff, background) ? 0 : 0xffffff
        var lo = 0.0
        var hi = 1.0
        for _ in 0..<12 {
            let middle = (hi + lo) / 2
            if ratio(blend(source, target, middle), background) >= minimum { hi = middle } else { lo = middle }
        }
        return blend(source, target, hi)
    }
}

/// Resolve text separately from paint. The user's three original colors survive
/// round-trips and are adapted only when drawn on a particular surface.
public struct ResolvedLook: Sendable, Equatable {
    public let choice: Look
    public let dark: Bool
    public let paper: Int, surface: Int, raised: Int, hero: Int, ink: Int, muted: Int, brand: Int, secondary: Int
    public let heroInk = 0x141c2c
    public let heroAccent: Int, heroSecondary: Int, heroMuted: Int, heroWarning: Int, warning: Int, onAccent: Int
    public let depth: Double
    public init(
        _ original: Look, systemDark: Bool = true, highContrast: Bool = false, reduceTransparency: Bool = false
    ) {
        var choice = original
        choice.contrast = choice.contrast || highContrast
        self.choice = choice
        let dark = choice.mode == .dark || (choice.mode == .system && systemDark)
        self.dark = dark
        let power = Double(min(100, max(0, choice.depth))) / 100
        depth = reduceTransparency ? 0 : power
        let strong = choice.contrast
        paper = dark ? (strong ? 0x000000 : 0x090e16) : (strong ? 0xffffff : 0xf9fafc)
        let tint = choice.backdrop
        surface = Look.blend(dark ? 0x111a27 : 0xffffff, tint, strong ? 0 : 0.026 * depth)
        raised = Look.blend(dark ? 0x202b3b : 0xe9eef6, tint, strong ? 0 : 0.060 * depth)
        // Summary cards use a light surface even when the surrounding canvas is dark.
        hero = strong ? 0xffffff : Look.blend(0xf8fbff, tint, 0.055 * depth)
        ink = dark ? 0xf9fafc : 0x141c2c
        let goal = strong ? 7.0 : 4.7
        muted = Look.legible(dark ? 0xc0c9da : 0x405068, on: raised, minimum: goal)
        brand = Look.legible(choice.accent, on: raised, minimum: goal)
        secondary = Look.legible(choice.counter, on: raised, minimum: goal)
        heroMuted = Look.legible(0x405068, on: hero, minimum: goal)
        heroWarning = Look.legible(0x974218, on: hero, minimum: goal)
        heroAccent = Look.legible(choice.accent, on: hero, minimum: goal)
        heroSecondary = Look.legible(choice.counter, on: hero, minimum: goal)
        warning = Look.legible(dark ? 0xfcc58b : 0x974218, on: raised, minimum: goal)
        onAccent = Look.ratio(0, brand) >= Look.ratio(0xffffff, brand) ? 0 : 0xffffff
    }
}
