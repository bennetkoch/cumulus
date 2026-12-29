import KonturCore
import SwiftUI

/// Both choices remain available before unlocking the shared workspace.
struct KonturLanguageSwitch: View {
    @Environment(\.konturPalette) private var skin

    var body: some View {
        HStack(spacing: 1) {
            ForEach(KonturLanguage.Choice.allCases, id: \.rawValue) { language in
                let active = KonturLanguage.shared.current == language
                let name = language == .en ? "English" : "Deutsch"
                Button {
                    KonturLanguage.shared.select(language)
                } label: {
                    Text(verbatim: language.rawValue.uppercased())
                        .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                        .foregroundStyle(active ? skin.text : skin.quiet)
                        .frame(width: 30, height: 25)
                        .background(active ? skin.control : Color.clear, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(name)
                .accessibilityLabel(name)
                .accessibilityAddTraits(active ? [.isSelected] : [])
            }
        }
        .padding(2)
        .background(skin.tile, in: Capsule())
        .overlay(Capsule().stroke(skin.edge, lineWidth: 1))
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(KonturLanguage.english ? "Language" : "Sprache")
    }
}
