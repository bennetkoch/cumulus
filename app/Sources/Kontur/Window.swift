import KonturCore
import SwiftUI

struct WindowView: View {
    @Environment(\.konturPalette) private var skin
    @ObservedObject var model: Workspace
    var body: some View {
        VStack(spacing: 0) {
            PrimaryNavigation().background(skin.canvas.opacity(skin.choice.contrast ? 1 : 0.40))
            Rule()
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    if model.section != .plan {
                        Text(konturText(model.section.rawValue)).pageTitle()
                    } else {
                        Label(
                            model.book.isDemo ? konturText("Beispieldaten") : model.caption,
                            systemImage: model.book.isDemo ? "circle.dotted" : "checkmark.shield"
                        )
                        .font(.system(size: 13, weight: .medium)).foregroundStyle(skin.quiet).lineLimit(1)
                    }
                    Spacer()
                    TunnelIndicator()
                    if model.book.isDemo {
                        if model.section != .plan {
                            StatusPill(text: "Demo", symbol: "circle.dotted", color: skin.quiet)
                        }
                        if model.section == .plan && !model.companion {
                            Action(konturText("Eigene Daten"), "plus", .outline) { model.openDevices() }
                                .accessibilityIdentifier("start-personal-workspace")
                        }
                    }
                    if !model.book.isDemo { ScopeMenu() }
                    if model.section != .sources && model.section != .progress {
                        Label(model.visibleMonths, systemImage: "calendar").labelStyle(.titleAndIcon)
                            .font(.system(size: 13, weight: .medium)).foregroundStyle(skin.quiet)
                    }
                    if !model.companion {
                        MacTour(model: model)
                    } else if model.section == .plan {
                        Action("", "questionmark.circle", .light) { model.section = .agents }
                            .accessibilityLabel(cm("How agents work", "So arbeiten Agenten"))
                    }
                }.padding(.top, model.section == .plan ? 14 : 22).padding(.bottom, model.section == .plan ? 2 : 18)
                    .padding(.horizontal, 40)
                ScrollView {
                    VStack(alignment: .leading, spacing: 21) {
                        if let issue = model.error, model.section != .sources {
                            HStack {
                                Text(issue).foregroundStyle(skin.signal)
                                Spacer()
                                Action("", "xmark", .light) { model.dismissError() }.accessibilityLabel(
                                    konturText("Hinweis schließen"))
                            }
                        }
                        if !model.book.isDemo && model.section != .sources && model.section != .agents {
                            HStack(spacing: 7) {
                                Image(systemName: "doc.text")
                                Text(
                                    (KonturLanguage.english ? "\(model.data.observedMonths) of 6 months with purchases · \(model.data.review) unresolved" : "\(model.data.observedMonths) von 6 Monaten mit Käufen · \(model.data.review) ungeklärt")
                                )
                                Spacer()
                                Button(konturText("Abdeckung ansehen")) { model.section = .sources }.buttonStyle(.plain)
                                    .foregroundStyle(skin.accent)
                            }.muted(12)
                        }
                        switch model.section {
                        case .plan: PlanView()
                        case .spending: SpendingView()
                        case .monthly: RecurringView()
                        case .agents:
                            if model.companion { AgentsView() } else { MacAgentPage() }
                        case .sources: SourcesView()
                        case .lab: MacBoardShelf()
                        case .progress: MonthView()
                        }
                    }
                    .frame(maxWidth: 1220).padding(.horizontal, 40).padding(.bottom, 30).padding(.top, 1).frame(
                        maxWidth: .infinity, alignment: .leading)
                }.id(model.section)
            }
        }
        .background { skin.desktopCanvas }
        .frame(minWidth: 1030, minHeight: 680).disabled(model.loading)
        .sheet(item: $model.panel, onDismiss: { model.finishPanel() }) { panel in
            Panels(panel: panel).environmentObject(model)
        }
        .sheet(isPresented:$model.showDevices,onDismiss:{model.secureDevices()}) {
            MacDevices(parent:model)
                .konturAppearance()
        }
        .environmentObject(model).font(.system(size: 14)).foregroundStyle(skin.text)
        .tint(skin.accent)
        .environment(\.locale, KonturLanguage.locale)
    }
}

/// Only explicit shortcuts navigate. Opening help never changes access.
private struct MacTour: View {
    @ObservedObject var model: Workspace
    var topic: GuideTopic {
        switch model.section {
        case .plan: .start
        case .sources: .bank
        case .agents: .agent
        default: .progress
        }
    }
    var body: some View {
        CumulusGuideButton(topic, prominent: model.section == .plan,
            routes: model.pendingBook == nil ? [.sync, .files, .bankForm, .agents, .boards, .month, .paired] : []) { route in
            guard !model.companion, !model.loading, model.panel == nil,
                  !model.showDevices, model.pendingBook == nil else { return }
            switch route {
            case .sync: model.openDevices(sync: true)
            case .files: model.section = .sources
            case .bankForm: model.openDevices(at: .sources)
            case .paired:
                model.revoke()
                model.section = .sources
                model.panel = .cloud
            case .agents: model.section = .agents
            case .boards: model.section = .lab
            case .month: model.section = .progress
            default: break
            }
        }
    }
}

private struct PrimaryNavigation: View {
    @Environment(\.konturPalette) private var skin
    @EnvironmentObject private var m: Workspace
    private func tabs(compact: Bool) -> some View {
        HStack(spacing: 3) {
            ForEach([SectionID.plan, .agents, .lab, .progress, .spending, .monthly, .sources]) { id in
                NavTab(id: id, selected: m.section == id, compact: compact) { m.section = id }
            }
        }.fixedSize(horizontal: true, vertical: false)
    }
    var body: some View {
        HStack(spacing: 8) {
            Button {
                m.section = .plan
            } label: {
                HStack(spacing: 8) {
                    ContourMark().frame(width: 38, height: 38)
                    Text("Cumulus").font(.system(size: 22, weight: .semibold)).tracking(-0.9)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel(konturText("Cumulus · Start"))
            Spacer(minLength: 2)
            ViewThatFits(in: .horizontal) {
                tabs(compact: false)
                tabs(compact: true)
            }
            Spacer(minLength: 2)
            KonturLanguageSwitch()
            if !m.companion { MacDeviceButton(model:m) }
            if m.hasUndo {
                Button {
                    m.undo()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                }
                .buttonStyle(.plain).help(konturText("Korrektur zurück")).accessibilityLabel(konturText("Korrektur zurück"))
            }
            if m.expiry != nil {
                Action(konturText("Widerrufen"), "lock.open", .outline) { m.revoke() }
                    .help(konturText("Lesefreigabe widerrufen"))
            }
            Button {
                m.dismissError()
                m.panel = .storage
            } label: {
                Image(systemName: m.dirty ? "externaldrive.badge.exclamationmark" : "lock")
                    .foregroundStyle(m.dirty ? skin.signal : skin.quiet).frame(width: 28, height: 34).contentShape(
                        Rectangle())
            }.buttonStyle(.plain).help(
                m.book.isDemo ? konturText("Stand öffnen") : (m.dirty ? konturText("Stand speichern") : konturText("Lokaler Speicher"))
            )
            .accessibilityLabel(m.dirty ? konturText("Stand speichern") : konturText("Lokaler Speicher"))
            Button {
                m.panel = .appearance
            } label: {
                Image(systemName: "gearshape").foregroundStyle(skin.quiet).frame(width: 28, height: 34).contentShape(
                    Rectangle())
            }.buttonStyle(.plain).help(konturText("Einstellungen")).accessibilityLabel(konturText("Einstellungen"))
        }.font(.system(size: 16, weight: .medium)).padding(.leading, 40).padding(.trailing, 20).padding(.top, 23).padding(.bottom, 13)
    }
}
private struct NavTab: View {
    @Environment(\.konturPalette) private var skin
    let id: SectionID
    let selected: Bool
    let compact: Bool
    let action: () -> Void
    @State private var over = false
    private var title: String {
        switch id {
        case .plan: konturText("Start")
        case .progress: konturText("Monat")
        case .sources: konturText("Daten")
        case .lab: "Boards"
        default: konturText(id.rawValue)
        }
    }
    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: id == .plan ? "house" : id.symbol).font(.system(size: 14))
                if !compact || selected {
                    Text(title).font(.system(size: compact ? 12.5 : 13.5, weight: .medium)).lineLimit(1)
                }
            }.padding(.horizontal, 9).frame(height: 38)
                .foregroundStyle(selected || over ? skin.text : skin.quiet)
                .background(
                    selected ? skin.text.opacity(0.09) : (over ? skin.text.opacity(0.04) : .clear), in: Capsule()
                )
                .overlay {
                    if selected { Capsule().strokeBorder(skin.text.opacity(0.06 * skin.depth), lineWidth: 1) }
                }
                .contentShape(Capsule())
        }.buttonStyle(.plain).onHover { over = $0 }.help(title).accessibilityLabel(title).accessibilityAddTraits(
            selected ? .isSelected : [])
    }
}
