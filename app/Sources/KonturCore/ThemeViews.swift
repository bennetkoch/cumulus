import SwiftUI
#if os(macOS)
import AppKit
#endif

private struct PaletteKey: EnvironmentKey {
    static let defaultValue = ResolvedLook(.standard)
}
extension EnvironmentValues {
    public var konturPalette: ResolvedLook {
        get { self[PaletteKey.self] }
        set { self[PaletteKey.self] = newValue }
    }
}

extension Color {
    public init(rgb: Int) {
        self.init(
            .sRGB, red: Double((rgb >> 16) & 255) / 255, green: Double((rgb >> 8) & 255) / 255,
            blue: Double(rgb & 255) / 255)
    }
}
extension ResolvedLook {
    public var text: Color { Color(rgb: ink) }
    public var quiet: Color {
        #if os(iOS)
        return Color(rgb: dark ? muted:Look.blend(muted,ink,0.42))
        #else
        return Color(rgb: muted)
        #endif
    }
    public var canvas: Color { Color(rgb: paper) }
    public var tile: Color { Color(rgb: surface) }
    public var control: Color { Color(rgb: raised) }
    public var accent: Color { Color(rgb: brand) }
    public var counter: Color { Color(rgb: secondary) }
    public var signal: Color { Color(rgb: warning) }
    public var header: Color { Color(rgb: hero) }
    public var headerText: Color { Color(rgb: heroInk) }
    public var headerNote: Color { Color(rgb: heroMuted) }
    public var headerWarning: Color { Color(rgb: heroWarning) }
    public var onHeader: Color { Color(rgb: heroAccent) }
    public var alternate: Color { Color(rgb: heroSecondary) }
    public var onFill: Color { Color(rgb: onAccent) }
    public var edge: Color { text.opacity(choice.contrast ? 0.38 : dark ? 0.14 : 0.12) }
    public var wash: Color { Color(rgb: Look.blend(surface, brand, choice.contrast ? 0.045 : 0.095)) }
    public var vivid: [Color] {
        [
            counter, accent, Color(rgb: Look.blend(brand, secondary, 0.56)), counter, Color(rgb: 0xff629b),
            Color(rgb: 0xffab75),
        ]
    }
}

private enum AppearanceStore {
    static let name = "kontur.display.v1"
    static var defaults: UserDefaults { UserDefaults(suiteName: "local.kontur.display") ?? .standard }
}

private struct ApplyAppearance: ViewModifier {
    @AppStorage(AppearanceStore.name, store: AppearanceStore.defaults) private var value = Look.standard.code
    @Environment(\.colorScheme) private var mode
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduce
    let fixed: Look?
    func body(content: Content) -> some View {
        let look = fixed ?? Look(code: value) ?? .standard
        let p = ResolvedLook(
            look, systemDark: mode == .dark, highContrast: contrast == .increased, reduceTransparency: reduce)
        content.environment(\.konturPalette, p)
            .environment(\.colorScheme, p.dark ? .dark : .light)
            .foregroundStyle(p.text).tint(p.accent)
    }
}

extension View {
    public func konturAppearance(_ fixed: Look? = nil) -> some View { modifier(ApplyAppearance(fixed: fixed)) }
    public func konturTile(_ color: Color? = nil, radius: CGFloat = 18, raised: Bool = true, border: Bool = true)
        -> some View
    {
        background { SurfaceLayer(fill: color, rounding: radius, raised: raised, border: border) }
    }
}

/// Two shadows belong to the shape behind the contents. Labels and controls
/// stay crisp and reduced transparency removes the spread entirely.
private struct SurfaceLayer: View {
    @Environment(\.konturPalette) var t
    let fill: Color?
    let rounding: CGFloat
    let raised: Bool
    let border: Bool
    var body: some View {
        let power = raised ? t.depth : 0
        let shape = RoundedRectangle(cornerRadius: rounding, style: .continuous)
        shape.fill(fill ?? t.tile.opacity(t.choice.contrast || t.depth == 0 ? 1 : (t.dark ? 0.94 : 0.78)))
            .overlay {
                shape.fill(
                    LinearGradient(
                        colors: [
                            .white.opacity(power * (t.dark ? 0.040 : 0.13)), .clear,
                            .black.opacity(power * (t.dark ? 0.08 : 0.01)),
                        ], startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            .overlay {
                if border || power > 0 {
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                .white.opacity((t.dark ? 0.20 : 0.96) * power + (t.choice.contrast ? 0.15 : 0.0)),
                                t.edge.opacity(border ? 0.65 : 0.25), t.edge.opacity(border ? 0.7 : 0.15),
                            ], startPoint: .top, endPoint: .bottom), lineWidth: t.choice.contrast ? 1.5 : 1)
                }
            }
            .shadow(color: Color(rgb: t.dark ? 0x000000 : 0x405a87).opacity(power * (t.dark ? 0.55 : 0.12)), radius: 18 * power, x: 0, y: 12 * power)
            .shadow(color: Color(rgb: t.dark ? 0x000000 : 0x405a87).opacity(power * (t.dark ? 0.43 : 0.07)), radius: 3 * power, x: 0, y: 2 * power)
            .allowsHitTesting(false)
    }
}

public struct KonturBackdrop: View {
    @Environment(\.konturPalette) var t
    public init() {}
    public var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            let color = Color(rgb: t.choice.backdrop)
            let intensity =
                t.depth * t.depth * (t.choice.contrast ? 0.12 : (t.dark ? (t.familiar ? 0.96 : 0.54) : 0.18))
            let frame = Path(CGRect(origin: .zero, size: size))
            context.fill(frame, with: .color(t.canvas))
            guard intensity > 0 else { return }
            context.fill(
                frame,
                with: .radialGradient(
                    Gradient(colors: [color.opacity(intensity), .clear]), center: CGPoint(x: w * 0.84, y: -h * 0.14),
                    startRadius: 0, endRadius: max(w * 0.78, h * 0.86)))
            for i in 0..<3 {
                let r = CGFloat(i)
                var arc = Path()
                arc.move(to: CGPoint(x: -w * 0.1, y: h * (-0.12 + 0.22 * r)))
                arc.addCurve(
                    to: CGPoint(x: w * (1.12 - r * 0.23), y: h * 1.13),
                    control1: CGPoint(x: w * (0.55 - 0.18 * r), y: h * 0.05),
                    control2: CGPoint(x: w * (0.32 - 0.1 * r), y: h * 0.86))
                arc.addLine(to: CGPoint(x: -w * 0.1, y: h * 1.13))
                arc.closeSubpath()
                context.fill(
                    arc,
                    with: .linearGradient(
                        Gradient(colors: [
                            color.opacity(0.13 * intensity), t.accent.opacity(0.035 * intensity), .clear,
                        ]), startPoint: CGPoint(x: 0, y: h * 0.2), endPoint: CGPoint(x: w * 0.76, y: h * 0.96)))
            }
        }.accessibilityHidden(true).allowsHitTesting(false)
    }
}

/// The same cloud appears on the navigation bar and the application tile.
public struct ContourMark: View {
    @Environment(\.konturPalette) var t
    public init() {}
    #if os(macOS)
    public static let cloud: NSImage? = {
        if let file = Bundle.main.url(forResource: "cloud-cumulus", withExtension: "webp") {
            return NSImage(contentsOf: file)
        }
        #if DEBUG
        return NSImage(contentsOfFile: "packaging/cloud-cumulus.webp")
        #else
        return nil
        #endif
    }()
    #endif
    public var body: some View {
        Group {
            #if os(macOS)
            if let image = Self.cloud, !t.choice.contrast {
                Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
                    .shadow(color: Color(rgb: t.dark ? 0x000000 : 0x113e9d).opacity(t.depth * 0.26),
                            radius: t.depth * 1.6, y: t.depth * 1.4)
            } else { silhouette }
            #else
            silhouette
            #endif
        }.aspectRatio(1, contentMode: .fit).accessibilityHidden(true)
    }
    private var silhouette: some View {
        Image(systemName: "cloud.fill").resizable().scaledToFit().foregroundStyle(t.accent)
    }
}

public struct LookEditor: View {
    @AppStorage(AppearanceStore.name, store: AppearanceStore.defaults) private var stored = Look.standard.code
    @Environment(\.konturPalette) private var t
    @State private var incoming = ""
    @State private var warning = false
    @State private var opened = false
    @State private var restored = false
    private var current: Look { Look(code: stored) ?? .standard }
    public init() {}
    private func binding<V>(_ key: WritableKeyPath<Look, V>) -> Binding<V> {
        Binding(
            get: { current[keyPath: key] },
            set: { v in
                var next = current
                next[keyPath: key] = v
                stored = next.code
            })
    }
    public var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 16) {
                ContourMark().frame(width: 42, height: 42)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Cumulus").font(.title2.weight(.semibold)).tracking(-0.7)
                    Text(konturText("Vorschau")).font(.subheadline).foregroundStyle(t.quiet)
                }
                Spacer(minLength: 8)
                HStack(alignment: .bottom, spacing: 5) {
                    ForEach(0..<6, id: \.self) { i in
                        Capsule().fill(i < 3 ? t.counter : t.accent).frame(
                            width: 9, height: [21, 39, 30, 37, 24, 48][i])
                    }
                }.padding(.trailing, 8)
            }.frame(maxWidth: .infinity).padding(17).konturTile().padding(15)
                .background { KonturBackdrop().clipShape(RoundedRectangle(cornerRadius: 22)) }
            Picker(konturText("Darstellung"), selection: binding(\.mode)) {
                ForEach(Look.Mode.allCases, id: \.rawValue) { item in Text(konturText(item.title)).tag(item) }
            }.labelsHidden().pickerStyle(.segmented)
            HStack(spacing: 8) {
                ForEach(Look.presets.indices, id: \.self) { index in
                    let option = Look.presets[index]
                    let on = option.look.code == current.code
                    Button {
                        stored = option.look.code
                    } label: {
                        VStack(spacing: 6) {
                            HStack(spacing: -5) {
                                ForEach([option.look.backdrop, option.look.counter, option.look.accent], id: \.self) {
                                    value in
                                    Circle().fill(Color(rgb: value)).frame(width: 17, height: 17).overlay {
                                        Circle().stroke(t.tile, lineWidth: 1)
                                    }
                                }
                            }
                            Text(konturText(option.name)).font(.system(size: 13, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
                                .lineLimit(1)
                        }.frame(maxWidth: .infinity).padding(.vertical, 11).foregroundStyle(t.text)
                            .background(on ? t.wash : t.tile, in: RoundedRectangle(cornerRadius: 13))
                            .overlay {
                                RoundedRectangle(cornerRadius: 13).strokeBorder(
                                    on ? t.accent : t.edge, lineWidth: on ? 1.6 : 1)
                            }
                    }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            VStack(spacing: 2) {
                Swatch(label: konturText("Akzentfarbe"), rgb: binding(\.accent))
                Divider()
                Swatch(label: konturText("Kontrastfarbe"), rgb: binding(\.counter))
                Divider()
                Swatch(label: konturText("Hintergrund"), rgb: binding(\.backdrop))
                Divider()
                HStack {
                    Text(konturText("Tiefe"))
                    Slider(
                        value: Binding(
                            get: { Double(current.depth) }, set: { binding(\.depth).wrappedValue = Int($0.rounded()) }
                        ), in: 0...100, step: 1
                    )
                    .accessibilityLabel(konturText("Schatten und Hintergrundtiefe"))
                    Text("\(current.depth) %").monospacedDigit().foregroundStyle(t.quiet).frame(
                        minWidth: 51, alignment: .trailing)
                }.frame(minHeight: 43)
                Divider()
                Toggle(konturText("Kontrast erhöhen"), isOn: binding(\.contrast)).toggleStyle(.switch).frame(minHeight: 42)
            }.font(.body).padding(.horizontal, 16).padding(.vertical, 6).konturTile()
            Text(konturText("Textfarben passen sich der Lesbarkeit an. Dein Design bleibt auf diesem Gerät.")).font(.subheadline)
                .foregroundStyle(t.quiet).fixedSize(horizontal: false, vertical: true)
            DisclosureGroup(konturText("Design übertragen"), isExpanded: $opened) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(konturText("Der Code enthält nur die Darstellung. Kopiere ihn in die Einstellungen des anderen Geräts."))
                        .font(.subheadline).foregroundStyle(t.quiet).fixedSize(horizontal: false, vertical: true)
                    Text(current.code).textSelection(.enabled).font(.system(size: 13, design: .monospaced)).fixedSize(
                        horizontal: false, vertical: true)
                    HStack {
                        TextField(konturText("Designcode"), text: $incoming).textFieldStyle(.roundedBorder)
                            .autocorrectionDisabled()
                        Button(konturText("Übernehmen")) {
                            if let next = Look(code: incoming.trimmingCharacters(in: .whitespacesAndNewlines)) {
                                stored = next.code
                                incoming = ""
                                warning = false
                            } else {
                                warning = true
                            }
                        }.disabled(incoming.isEmpty)
                    }
                    if warning { Text(konturText("Ungültiger Designcode.")).foregroundStyle(t.signal) }
                }.padding(.top, 10)
            }
            HStack {
                Button(konturText("Standard wiederherstellen")) {
                    stored = Look.standard.code
                    incoming = ""
                    warning = false
                    restored = true
                }
                .buttonStyle(.plain).foregroundStyle(t.accent)
                .disabled(current == .standard)
                Spacer()
                if restored && current == .standard { Image(systemName: "checkmark").foregroundStyle(t.accent) }
            }.frame(minHeight: 36)
        }.foregroundStyle(t.text).tint(t.accent)
    }
}

private struct Swatch: View {
    let label: String
    @Binding var rgb: Int
    @Environment(\.konturPalette) var t
    @State private var input = ""
    @FocusState private var focused: Bool
    private func parse() {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let code = value.hasPrefix("#") ? String(value.dropFirst()) : value
        if code.utf8.count == 6, code.allSatisfy(\.isHexDigit), let next = Int(code, radix: 16) {
            rgb = next
        }
        input = ""
    }
    var body: some View {
        HStack {
            Text(label)
            Spacer()
            TextField("#" + Look.hex(rgb), text: $input)
                .accessibilityLabel(label + konturText(" als Hexwert"))
                .autocorrectionDisabled()
                .font(.system(size: 14, design: .monospaced))
                .multilineTextAlignment(.trailing)
                .textFieldStyle(.plain).frame(width: 84)
                .focused($focused)
                .onChange(of: focused) { _, v in if !v { parse() } }
                .onSubmit {
                    parse()
                    focused = false
                }
                .overlay(alignment: .trailing) {
                    if !focused && input.isEmpty {
                        Text("#" + Look.hex(rgb)).font(.system(size: 14, design: .monospaced)).foregroundStyle(
                            t.quiet
                        )
                        .frame(width: 84, alignment: .trailing).background(t.tile).allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }
                }
            ColorPicker(
                label,
                selection: Binding(
                    get: { Color(rgb: rgb) },
                    set: { color in
                        let v = color.resolve(in: EnvironmentValues())
                        func byte(_ n: Float) -> Int { Int((255 * max(0, min(1, n))).rounded()) }
                        rgb = (byte(v.red) << 16) | (byte(v.green) << 8) | byte(v.blue)
                        input = ""
                    }), supportsOpacity: false
            ).labelsHidden().frame(width: 45, height: 43)
        }
    }
}
