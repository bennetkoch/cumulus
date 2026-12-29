import CoreText
import KonturCore
import SwiftUI
import UIKit

/// App resources only. No downloads or font installation outside the app process.
@MainActor private enum PhoneArt {
    static let figures: String? = {
        guard let url = Bundle.main.url(forResource: "CumulusFigures", withExtension: "ttf"),
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil),
            UIFont(name: "CumulusFigures-Regular", size: 40) != nil
        else { return nil }
        return "CumulusFigures-Regular"
    }()

    static let sky = load("KonturSky")
    static let clouds = Dictionary(
        uniqueKeysWithValues: ["cumulus", "cirrus", "stratus", "nimbus"].compactMap { key in
            load("cloud-" + key).map { (key, $0) }
        })

    private static func load(_ key: String) -> UIImage? {
        guard let url = Bundle.main.url(forResource: key, withExtension: "webp") else { return nil }
        return UIImage(contentsOfFile: url.path)
    }
}

private struct PhoneFigures: ViewModifier {
    @Environment(\.konturPalette) private var skin
    @Environment(\.colorSchemeContrast) private var contrast
    private let size: CGFloat
    @ScaledMetric private var accessibleSize: CGFloat
    let weight: Font.Weight
    init(size: CGFloat, weight: Font.Weight) {
        self.size = size
        self._accessibleSize = ScaledMetric(wrappedValue: size, relativeTo: .title)
        self.weight = weight
    }
    func body(content: Content) -> some View {
        if !skin.choice.contrast, contrast != .increased, let family = PhoneArt.figures {
            content.font(.custom(family, size: size, relativeTo: .title)).tracking(0)
        } else {
            content.font(.system(size: accessibleSize, weight: weight)).monospacedDigit()
        }
    }
}

extension View {
    func cloudAmount(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> some View {
        modifier(PhoneFigures(size: size, weight: weight))
    }
}

struct PhoneCloud: View {
    @Environment(\.konturPalette) private var skin
    @Environment(\.colorSchemeContrast) private var contrast
    let name: String

    private var symbol: String {
        switch name {
        case "cirrus": "wind"
        case "stratus": "cloud.fog.fill"
        case "nimbus": "cloud.rain.fill"
        default: "cloud.fill"
        }
    }

    var body: some View {
        Group {
            if let image = PhoneArt.clouds[name], !skin.choice.contrast, contrast != .increased {
                Image(uiImage: image).resizable().interpolation(.high).scaledToFit()
                    .saturation(name == "cumulus" ? 1 : 0.74)
                    .shadow(
                        color: (name == "cumulus" ? Color.black : Color(rgb: 0x33435c))
                            .opacity((name == "cumulus" ? 0.13 : 0.24) * skin.depth),
                        radius: skin.depth * (name == "cumulus" ? 2 : 2.5),
                        y: skin.depth * (name == "cumulus" ? 1 : 2.2))
            } else {
                Image(systemName: symbol).resizable().scaledToFit().padding(3).foregroundStyle(skin.text)
            }
        }.accessibilityHidden(true).allowsHitTesting(false)
    }
}

struct PhoneSky: View {
    @Environment(\.konturPalette) private var skin
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduce
    var body: some View {
        skin.canvas.overlay {
            if let sky = PhoneArt.sky, !reduce, !skin.choice.contrast, contrast != .increased, skin.depth > 0 {
                Image(uiImage: sky).resizable().interpolation(.high)
                    .opacity(min(1, skin.depth / 0.72) * (skin.dark ? 0.12 : 0.64))
                    .mask(
                        LinearGradient(
                            colors: [.black, .black.opacity(0.83), .clear], startPoint: .top, endPoint: .bottom))
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct PhoneCards: View {
    var body: some View {
        HorizonCards(
            artwork: PhoneArt.sky.map { Image(uiImage: $0).interpolation(.high) },
            brand: PhoneArt.clouds["cumulus"].map { Image(uiImage: $0).interpolation(.high) }
        )
    }
}
