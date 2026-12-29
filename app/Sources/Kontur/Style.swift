import AppKit
import CoreText
import KonturCore
import SwiftUI

/// Same bundled sky as the public site. No network requests, generated
/// gradients or particle animations during scrolling. The background is
/// removed for higher contrast and reduced transparency.
@MainActor enum KonturSkyResource {
    static let image: NSImage? = {
        if let path = Bundle.main.url(forResource: "KonturSky", withExtension: "webp") {
            return NSImage(contentsOf: path)
        }
        #if DEBUG
        return NSImage(contentsOfFile: "packaging/KonturSky.webp")
        #else
        return nil
        #endif
    }()
}

private struct KonturSkySurface: View {
    let look: ResolvedLook
    let quiet: Bool
    var body: some View {
        ZStack {
            look.canvas
            if !look.choice.contrast && look.depth > 0 {
                let strength = min(1, look.depth / 0.72)
                if let artwork = KonturSkyResource.image {
                    Image(nsImage: artwork)
                        .resizable()
                        .interpolation(.high)
                        .saturation(look.dark ? 0.82 : 1)
                        .opacity(strength * (quiet ? 0.24 : 1) * (look.dark ? 0.12 : 0.64))
                        .mask(LinearGradient(stops: [
                            .init(color: .black, location: 0),
                            .init(color: .black.opacity(0.92), location: 0.31),
                            .init(color: .black.opacity(0.48), location: 0.59),
                            .init(color: .black.opacity(0.12), location: 0.94)
                        ], startPoint: .top, endPoint: .bottom))
                } else {
                    LinearGradient(colors: [Color(rgb: 0x98d4ff), Color(rgb: 0xd9e7ff), Color(rgb: 0xffebdf), look.canvas],
                                   startPoint: .top, endPoint: .bottom)
                        .opacity(strength * (quiet ? 0.2 : 1) * (look.dark ? 0.10 : 0.78))
                }
                if !look.familiar {
                    LinearGradient(colors: [Color(rgb: look.choice.backdrop).opacity(strength * 0.11), .clear],
                                   startPoint: .top, endPoint: .center)
                }
            }
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension ResolvedLook {
    @MainActor var desktopCanvas: some View { KonturSkySurface(look: self, quiet: false) }
    @MainActor var sheetCanvas: some View { KonturSkySurface(look: self, quiet: true) }
    var accentShadow: Color { (dark ? Color.black : accent).opacity(depth * (dark ? 0.33 : 0.23)) }
    var actionFill: LinearGradient {
        LinearGradient(colors: [Color.white.opacity(choice.contrast ? 0 : depth * 0.11), .clear, Color.black.opacity(depth * 0.055)],
                       startPoint: .top, endPoint: .bottom)
    }
}

extension Color {
    init(_ hex: Int) {
        self.init(
            .sRGB, red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255,
            blue: Double(hex & 255) / 255, opacity: 1)
    }
}

extension Cluster {
    func tint(_ skin: ResolvedLook) -> Color {
        switch self {
        case .home: Color(0x1F5549)
        case .bills: Color(0x83A59F)
        case .groceries: Color(0x98CE7E)
        case .transit: Color(0xADC6D4)
        case .takeaway: skin.accent
        case .dining: skin.counter
        case .shopping: Color(rgb: 0xff98b6)
        case .coffee: Color(0xD2AA80)
        case .sport: Color(0x8CD6D1)
        case .digital: Color(0xA3B6FF)
        case .taxi: Color(0xF2DB78)
        case .travel: Color(0xF0A8BD)
        case .other: Color(0xD7D9D8)
        }
    }
    var note: String {
        switch self {
        case .takeaway: konturText("Bestellungen bündeln oder selbst kochen")
        case .shopping: konturText("Wunschliste mit Wartezeit nutzen")
        case .dining: konturText("Restaurantbesuche vorab planen")
        case .taxi: konturText("Einzelne Fahrten durch die Bahn ersetzen")
        case .coffee: konturText("Einige Kaffees zu Hause machen")
        case .sport: konturText("Einzeltickets und Tarife vergleichen")
        case .travel: konturText("Reisedaten flexibel vergleichen")
        default: konturText("Ausgaben ansehen")
        }
    }
}

struct Glyph: View {
    @Environment(\.konturPalette) private var skin
    let group: Cluster
    var size: CGFloat = 35
    var body: some View {
        Image(systemName: group.symbol)
            .font(.system(size: size * 0.43, weight: .medium))
            .foregroundStyle(skin.text)
            .frame(width: size, height: size)
            .background(group.tint(skin).opacity(skin.choice.contrast ? 0.09 : 0.17), in: Circle())
    }
}

struct Rule: View {
    @Environment(\.konturPalette) private var skin
    var body: some View { Rectangle().fill(skin.edge).frame(height: 1).accessibilityHidden(true) }
}
struct Eyebrow: View {
    @Environment(\.konturPalette) private var skin
    let value: String
    init(_ text: String) { value = text }
    var body: some View {
        Text(value.uppercased()).font(.system(size: 10, weight: .semibold)).tracking(1.05).foregroundStyle(
            skin.quiet)
    }
}

/// These are text glyphs. The formatted value, accessibility, selection and
/// localized decimal separators stay exactly the same as in a system font.
@MainActor private enum CumulusFigures {
    static let name: String? = {
        let bundled = Bundle.main.url(forResource: "CumulusFigures", withExtension: "ttf")
        #if DEBUG
        let source: URL? = bundled ?? URL(fileURLWithPath: "packaging/CumulusFigures.ttf")
        #else
        let source = bundled
        #endif
        guard let url = source,
              CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil),
              NSFont(name: "CumulusFigures-Regular", size: 40) != nil else { return nil }
        return "CumulusFigures-Regular"
    }()
}

private struct FigureStyle: ViewModifier {
    @Environment(\.konturPalette) private var skin
    @Environment(\.colorSchemeContrast) private var contrast
    let size: CGFloat
    let weight: Font.Weight

    func body(content: Content) -> some View {
        if !skin.choice.contrast, contrast != .increased, let family = CumulusFigures.name {
            content.font(.custom(family, fixedSize: size)).tracking(0)
        } else {
            content.font(.system(size: size, weight: weight)).monospacedDigit().tracking(-size * 0.025)
        }
    }
}

extension View {
    func card(_ fill: Color? = nil, stroke: Bool = true, r: CGFloat = 18) -> some View {
        konturTile(fill, radius: r, raised: r >= 14, border: stroke)
    }
    func pageTitle() -> some View {
        font(.system(size: 30, weight: .semibold)).tracking(-1.1).modifier(BodyTint())
    }
    func subheading() -> some View {
        font(.system(size: 18, weight: .semibold)).tracking(-0.4).modifier(BodyTint())
    }
    func muted(_ size: CGFloat = 13) -> some View {
        font(.system(size: size)).modifier(BodyTint(quiet: true))
    }
    @ViewBuilder
    func numeric(_ size: CGFloat = 14, _ weight: Font.Weight = .medium) -> some View {
        if size >= 20 {
            modifier(FigureStyle(size: size, weight: weight))
        } else {
            standardNumber(size, weight)
        }
    }
    func standardNumber(_ size: CGFloat, _ weight: Font.Weight = .medium) -> some View {
        font(.system(size: size, weight: weight)).monospacedDigit().tracking(-size * 0.025)
    }
}
enum ButtonMode { case normal, solid, light, outline }
struct Action: View {
    @Environment(\.konturPalette) private var skin
    let title: String
    let symbol: String?
    let mode: ButtonMode
    let action: () -> Void
    @State private var over = false
    @Environment(\.isEnabled) private var enabled
    init(_ title: String, _ symbol: String? = nil, _ mode: ButtonMode = .normal, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.mode = mode
        self.action = action
    }
    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if let symbol { Image(systemName: symbol).font(.system(size: 12, weight: .medium)) }
                if !title.isEmpty { Text(title).font(.system(size: 13, weight: .medium)).lineLimit(1) }
            }
            .foregroundStyle(mode == .solid ? skin.actionText : skin.text)
            .padding(.horizontal, title.isEmpty ? 0 : 13)
            .frame(minWidth: 33, minHeight: 33)
            .background(background, in: Capsule()).shadow(
                color: mode == .solid ? skin.accentShadow : .clear, radius: 7 * skin.depth,
                y: 4 * skin.depth
            )
            .overlay {
                if mode == .solid {
                    Capsule().strokeBorder(Color.white.opacity(skin.depth * 0.26), lineWidth: 1)
                } else if mode == .outline {
                    RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(skin.edge, lineWidth: 1)
                }
            }
            .contentShape(Capsule())
            .opacity(enabled ? 1 : 0.48)
        }.buttonStyle(.plain).onHover { over = $0 }
    }
    var background: Color {
        switch mode {
        case .solid: skin.action.opacity(over ? 0.92 : 1)
        case .light: over ? skin.edge : skin.tile
        case .normal: over ? skin.tile : .clear
        case .outline: over ? skin.control : skin.tile.opacity(skin.choice.contrast ? 1 : 0.76)
        }
    }
}
struct TapRow<Content: View>: View {
    @Environment(\.konturPalette) private var skin
    let select: () -> Void
    @ViewBuilder var content: () -> Content
    @State private var over = false
    var body: some View {
        Button(action: select) { content().contentShape(Rectangle()) }.buttonStyle(.plain)
            .background { if over { RoundedRectangle(cornerRadius: 10).fill(skin.tile).padding(.horizontal, -8) } }
            .onHover { over = $0 }
    }
}
struct StatusPill: View {
    @Environment(\.konturPalette) private var skin
    let text: String
    var symbol: String? = nil
    var color: Color? = nil
    var body: some View {
        HStack(spacing: 5) {
            if let symbol { Image(systemName: symbol).font(.system(size: 10, weight: .semibold)) }
            Text(text).font(.system(size: 12, weight: .medium))
        }.padding(.vertical, 5).padding(.horizontal, 9).foregroundStyle(color ?? skin.accent).background(
            (color ?? skin.accent).opacity(0.075), in: Capsule())
    }
}
struct Blurb: View {
    @Environment(\.konturPalette) private var skin
    let title: String
    let copy: String
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.system(size: 15, weight: .semibold))
            Text(copy).muted(13).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct BodyTint: ViewModifier {
    @Environment(\.konturPalette) var skin
    var quiet = false
    func body(content: Content) -> some View { content.foregroundStyle(quiet ? skin.quiet : skin.text) }
}

/// Three original, bundled cloud assets. Drawing them never depends on
/// connectivity, a bank balance or a client's identity.
@MainActor struct HorizonGlyph: View {
    private let kind: KonturArtwork.Shape
    @Environment(\.konturPalette) private var skin
    init(_ kind: KonturArtwork.Shape) { self.kind = kind }
    private var key: String {
        switch kind {
        case .orbit: "cirrus"
        case .papers: "stratus"
        case .stack, .folio: "nimbus"
        }
    }
    private static let pictures: [String: NSImage] = {
        var result: [String: NSImage] = [:]
        for key in ["cirrus", "stratus", "nimbus"] {
            if let file = Bundle.main.url(forResource: "cloud-" + key, withExtension: "webp") {
                result[key] = NSImage(contentsOf: file)
            }
            #if DEBUG
            if result[key] == nil { result[key] = NSImage(contentsOfFile: "packaging/cloud-" + key + ".webp") }
            #endif
        }
        return result
    }()
    var body: some View {
        Group {
            if let image = Self.pictures[key], !skin.choice.contrast {
                Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
                    .saturation(0.74)
                    .shadow(color: Color(rgb: skin.dark ? 0x000000 : 0x33435c).opacity(skin.depth * 0.31),
                            radius: 3.8 * skin.depth, y: 2.85 * skin.depth)
            } else {
                Image(systemName: kind == .orbit ? "wind" : kind == .papers ? "cloud.fog.fill" : "cloud.rain.fill")
                    .resizable().scaledToFit().foregroundStyle(skin.accent).padding(5)
            }
        }.accessibilityHidden(true).allowsHitTesting(false)
    }
}
