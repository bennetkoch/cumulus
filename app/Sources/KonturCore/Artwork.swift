import SwiftUI

/// Optical family shared by the desktop dashboard, the phone and the theme editor.
/// Decorative geometry has no connection to transaction amounts.
public struct KonturArtwork: View {
    public enum Shape: Sendable { case folio, orbit, papers, stack }
    let motif: Shape
    @Environment(\.konturPalette) private var palette
    public init(_ shape: Shape = .folio) { self.motif = shape }
    public var body: some View {
        let large = motif == .folio
        let swatches = palette.spectrum
        let depth = palette.depth
        Canvas { context, size in
            let width: CGFloat = large ? 428 : 100
            let height: CGFloat = large ? 344 : 100
            let zoom = min(size.width / width, size.height / height)
            context.translateBy(x: (size.width - width * zoom) / 2, y: (size.height - height * zoom) / 2)
            context.scaleBy(x: zoom, y: zoom)
            let bias = [0.0, 0.23, 0.39, 0.55, 0.78, 1.0]
            let gradient = Gradient(stops: zip(swatches, bias).map { Gradient.Stop(color: $0.0, location: $0.1) })
            let n = large ? 33 : 18
            for i in 0..<n {
                let t = Double(i) / Double(n - 1)
                var path = Path()
                var transform = CGAffineTransform.identity
                switch motif {
                case .folio:
                    let a = t * 110
                    path.move(to: CGPoint(x: 37, y: 135))
                    path.addCurve(
                        to: CGPoint(x: 348, y: 54 + a * 0.18), control1: CGPoint(x: 140, y: 170),
                        control2: CGPoint(x: 239, y: 2 + a * 0.33))
                    path.addQuadCurve(
                        to: CGPoint(x: 355, y: 61 + a * 0.18), control: CGPoint(x: 353, y: 56 + a * 0.18))
                    path.addLine(to: CGPoint(x: 392, y: 135))
                    path.addQuadCurve(to: CGPoint(x: 387, y: 141), control: CGPoint(x: 396, y: 144))
                    path.addCurve(
                        to: CGPoint(x: 74, y: 220), control1: CGPoint(x: 275, y: 107 - a * 0.3),
                        control2: CGPoint(x: 178, y: 260 - a * 0.35))
                    path.addQuadCurve(to: CGPoint(x: 67, y: 213), control: CGPoint(x: 69, y: 218))
                    path.addLine(to: CGPoint(x: 31, y: 142))
                    path.addQuadCurve(to: CGPoint(x: 37, y: 135), control: CGPoint(x: 26, y: 132))
                    path.closeSubpath()
                    let y = 211 - 132 * t + 9 * sin(.pi * t)
                    transform = CGAffineTransform(translationX: 214, y: y)
                        .rotated(by: (22 * t - 11) * .pi / 180).translatedBy(x: -214, y: -136)
                case .orbit:
                    let r = 11 + t * 8
                    path.addEllipse(in: CGRect(x: -39, y: -r, width: 78, height: r * 2))
                    transform = CGAffineTransform(translationX: 50, y: 50).rotated(by: (123 * t - 66) * .pi / 180)
                case .papers:
                    path.addRoundedRect(
                        in: CGRect(x: -25, y: -24, width: 50, height: 57), cornerSize: CGSize(width: 8, height: 8))
                    transform = CGAffineTransform(translationX: 40 + 20 * t, y: 56 - 18 * t).rotated(
                        by: (41 * t - 23) * .pi / 180)
                case .stack:
                    let r = 28 + 10 * sin(.pi * t)
                    path.addEllipse(in: CGRect(x: -r, y: -17, width: 2 * r, height: 34))
                    transform = CGAffineTransform(translationX: 50, y: 50).rotated(by: -19 * .pi / 180)
                        .translatedBy(x: 0, y: 44 * t - 22)
                }
                context.opacity = large ? 0.72 + 0.27 * abs(2 * t - 1) : 0.98
                context.stroke(
                    path.applying(transform),
                    with: .linearGradient(
                        gradient, startPoint: CGPoint(x: width * 0.06, y: height * 0.8),
                        endPoint: CGPoint(x: width * 0.94, y: height * 0.21)),
                    style: StrokeStyle(lineWidth: large ? 1.52 : 1.96, lineCap: .round, lineJoin: .round))
            }
        }
        .drawingGroup()
        .shadow(
            color: .black.opacity(depth * (palette.dark ? 0.48 : 0.17)), radius: depth * (large ? 15 : 5), x: 0,
            y: depth * (large ? 10 : 4)
        )
        .accessibilityHidden(true).allowsHitTesting(false)
    }
}
extension ResolvedLook {
    public var familiar: Bool {
        [Look.standard, Look.spectrum].contains { sample in
            choice.accent == sample.accent && choice.counter == sample.counter && choice.backdrop == sample.backdrop
        }
    }
    public var action: Color { accent }
    public var actionText: Color { onFill }
    public var spectrum: [Color] {
        if familiar {
            return [0x3439ff, 0x50e9ff, 0xc6bfff, 0x8846ff, 0xff358f, 0xff9a48].map { Color(rgb: $0) }
        }
        return [
            Color(rgb: choice.backdrop), Color(rgb: choice.accent), accent, counter, Color(rgb: choice.counter),
            Color(rgb: Look.blend(choice.counter, choice.accent, 0.38)),
        ]
    }
}
