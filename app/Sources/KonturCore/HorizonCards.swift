import SwiftUI

/// Native macOS and iOS card illustration. The logo comes from the same
/// bundled resource as the navigation mark. Never draw actual card details.
public struct HorizonCards: View {
    private let artwork: Image?
    private let brand: Image?
    public init(artwork: Image?, brand: Image?) {
        self.artwork = artwork
        self.brand = brand
    }

    @Environment(\.konturPalette) private var skin

    public var body: some View {
        Canvas { context, size in
            let scale = min(size.width / 428, size.height / 344)
            context.translateBy(x: (size.width - 428 * scale) / 2, y: (size.height - 344 * scale) / 2)
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: 0, y: 9)
            Self.draw(in: context, artwork: artwork, brand: brand)
        }
        .shadow(color: .black.opacity(skin.depth * (skin.dark ? 0.48 : 0.17)),
                radius: skin.depth * 15, y: skin.depth * 10)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private static func gradient(_ colors: [(CGFloat, Int)], width: CGFloat = 310, height: CGFloat = 187)
        -> GraphicsContext.Shading {
        let stops = colors.map { Gradient.Stop(color: Color(rgb: $0.1), location: $0.0) }
        return .linearGradient(Gradient(stops: stops), startPoint: .zero, endPoint: CGPoint(x: width, y: height))
    }

    private static func draw(in context: GraphicsContext, artwork: Image?, brand: Image?) {
        let layers: [(CGAffineTransform, GraphicsContext.Shading)] = [
            (CGAffineTransform(a: 0.99, b: -0.035, c: 0.15, d: 0.91, tx: 46, ty: 128),
             gradient([(0,0x27173d),(0.31,0x6f5cea),(0.6,0xa587fa),(0.77,0xfc9fba),(0.92,0xffc88b),(1,0xf27f70)])),
            (CGAffineTransform(a: 0.965, b: -0.215, c: 0.37, d: 0.82, tx: 29, ty: 131),
             gradient([(0,0x783cc4),(0.28,0x8386ff),(0.55,0x3726ba),(0.78,0x7584fe),(0.9,0xa9deff),(1,0x7e87ed)])),
            (CGAffineTransform(a: 0.90, b: -0.37, c: 0.57, d: 0.73, tx: 19, ty: 130),
             gradient([(0,0x72beff),(0.42,0xc1e1ff),(0.75,0xe9e7fb),(1,0xfff4e4)], width: 0))
        ]
        let spectrum = gradient([(0,0x575aff),(0.22,0x6aeaff),(0.41,0xd1ebff),(0.59,0xa1a3ff),
                                 (0.74,0xc58bff),(0.9,0xff89b4),(1,0xffcca4)], height: 52)
        let shine = Gradient(stops: [
            .init(color: .white.opacity(0.12), location: 0), .init(color: .white.opacity(0.93), location: 0.16),
            .init(color: .white.opacity(0.06), location: 0.33), .init(color: .white.opacity(0.04), location: 0.71),
            .init(color: .white.opacity(0.83), location: 0.9), .init(color: .white.opacity(0.08), location: 1)
        ])
        let edge = GraphicsContext.Shading.linearGradient(shine, startPoint: .zero, endPoint: CGPoint(x: 310, y: 0))
        let metal: [(CGFloat, Int)] = [(0,0x95bffc),(0.17,0xf9fbff),(0.31,0x899bc6),(0.47,0xe4ecff),
                                       (0.66,0xfff6ec),(0.82,0x95b4e0),(1,0xecddff)]
        let panel = Path(roundedRect: CGRect(x: 0, y: 0, width: 310, height: 187), cornerRadius: 18)
        for (index, layer) in layers.enumerated() {
            var card = context
            card.concatenate(layer.0)
            card.fill(panel.offsetBy(dx: 0, dy: 6), with: .color(Color(rgb: 0x080921).opacity(0.46)))
            card.fill(panel.offsetBy(dx: 0, dy: 3), with: index == 2 ? spectrum : layer.1)
            card.fill(panel.offsetBy(dx: 0, dy: 2), with: layer.1)
            card.stroke(panel.offsetBy(dx: 0, dy: 2), with: edge, lineWidth: 1)
            card.fill(panel, with: layer.1)
            if index < 2 {
                let shade = Gradient(stops: [
                    .init(color: Color(rgb: 0x08092b).opacity(0.88), location: 0.39),
                    .init(color: Color(rgb: 0x0e101b).opacity(0.26), location: 0.75),
                    .init(color: .clear, location: 1)
                ])
                card.fill(panel, with: .linearGradient(shade, startPoint: .zero, endPoint: CGPoint(x: 118, y: 187)))
                card.stroke(panel, with: edge, lineWidth: 1.6)
                continue
            }
            // A cool sky at the top melts into the warm paper tint of the
            // Cumulus cover. The wordmark and cloud are printed above it.
            var sky = card
            sky.clip(to: panel)
            if let artwork {
                sky.opacity = 0.51
                sky.draw(artwork, in: CGRect(x: 0, y: 0, width: 310, height: 187))
                sky.opacity = 1
            }
            let mist = Gradient(stops: [
                .init(color: Color(rgb: 0x8ef6ff).opacity(0.52), location: 0),
                .init(color: .white.opacity(0.20), location: 0.55),
                .init(color: .clear, location: 1)
            ])
            sky.fill(panel, with: .radialGradient(mist, center: CGPoint(x: 74, y: 93),
                                                  startRadius: 0, endRadius: 172))
            let reflection = Gradient(stops: [
                .init(color: .white.opacity(0.12), location: 0),
                .init(color: .clear, location: 0.42),
                .init(color: .white.opacity(0.08), location: 0.82),
                .init(color: .clear, location: 1)
            ])
            sky.fill(panel, with: .linearGradient(reflection, startPoint: .zero, endPoint: CGPoint(x: 290, y: 90)))
            var border = card
            border.opacity = 0.72
            border.stroke(panel, with: gradient(metal), lineWidth: 1.2)
            border.opacity = 0.46
            border.stroke(Path(roundedRect: CGRect(x: 2, y: 2, width: 306, height: 183), cornerRadius: 16),
                          with: edge, lineWidth: 0.75)
            details(in: card, metal: metal, brand: brand)
        }
    }

    private static func details(in card: GraphicsContext, metal: [(CGFloat, Int)], brand: Image?) {
        let title = card.resolve(
            Text(verbatim: "Cumulus")
                .font(.system(size: 24, weight: .semibold))
                .tracking(-1.2)
                .foregroundColor(Color(rgb: 0x0f1b2a))
        )
        let titleSize = title.measure(in: CGSize(width: 310, height: 90))
        if titleSize.width > 0 {
            var label = card
            label.translateBy(x: 23, y: 29)
            label.scaleBy(x: 98 / titleSize.width, y: 1)
            label.draw(title, at: .zero, anchor: .leading)
        }
        if let brand {
            var cloud = card
            cloud.addFilter(.shadow(color: Color(rgb: 0x354986).opacity(0.22), radius: 6, x: 0, y: 5))
            cloud.draw(brand, in: CGRect(x: 126, y: 13, width: 164, height: 164))
        }

        var chip = card
        chip.translateBy(x: 26, y: 100)
        chip.scaleBy(x: 0.87, y: 0.87)
        let plate = Path(roundedRect: CGRect(x: 0, y: 0, width: 42, height: 32), cornerRadius: 6)
        chip.fill(plate, with: gradient(metal, width: 42, height: 32))
        chip.stroke(plate, with: .color(Color(rgb: 0x4e69a1).opacity(0.78)), lineWidth: 1.2)
        var seams = Path()
        let segments: [[(CGFloat, CGFloat)]] = [
            [(14,0),(14,6),(10,10),(0,10)], [(0,22),(10,22),(14,26),(14,32)],
            [(28,32),(28,26),(32,22),(42,22)], [(42,10),(32,10),(28,6),(28,0)],
            [(0,16),(10,16)], [(32,16),(42,16)], [(14,6),(28,6)], [(14,26),(28,26)],
            [(10,10),(10,22)], [(32,10),(32,22)]
        ]
        for segment in segments { seams.addLines(segment.map { CGPoint(x: $0.0, y: $0.1) }) }
        chip.stroke(seams, with: .color(Color(rgb: 0x383f65).opacity(0.86)), lineWidth: 0.9)
        var waves = Path()
        for i in 0..<4 {
            let x = CGFloat(69 + i*4), r = CGFloat(3 + i*3)
            waves.move(to: CGPoint(x: x, y: 114 - r))
            waves.addQuadCurve(to: CGPoint(x: x, y: 114 + r), control: CGPoint(x: x + 2*r/3, y: 114))
        }
        card.stroke(waves, with: .color(Color(rgb: 0x415676)), style: StrokeStyle(lineWidth: 1.85, lineCap: .round))
    }
}
