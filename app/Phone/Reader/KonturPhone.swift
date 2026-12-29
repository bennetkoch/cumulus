import KonturCore
import SwiftUI
import UIKit

struct LegacyPhoneRoot: View {
    @Environment(\.konturPalette) private var skin
    @State private var settings = false
    @StateObject private var model = PhoneSession()
    @Environment(\.scenePhase) private var scene
    var body: some View {
        ZStack {
            PhoneSky().ignoresSafeArea()
            VStack(spacing: 0) {
                HStack(spacing: 9) {
                    PhoneCloud(name: "cumulus").frame(width: 35, height: 35)
                    Text("Cumulus").font(.title2.weight(.bold)).tracking(-0.9)
                    Spacer()
                    if model.phase == .demo || model.phase == .loaded {
                        Button {
                            settings = true
                        } label: {
                            Image(systemName: "gearshape").frame(width: 40, height: 44)
                        }.accessibilityLabel("Design-Einstellungen")
                    }
                    if model.phase == .demo {
                        Button("Verbinden") { model.connect() }.font(.subheadline.weight(.semibold))
                    } else if model.phase == .loaded {
                        Button {
                            model.refresh()
                        } label: {
                            Image(systemName: "arrow.clockwise").frame(width: 40, height: 44)
                        }.accessibilityLabel("Bericht neu laden")
                        Button {
                            model.close()
                        } label: {
                            Image(systemName: "lock").frame(width: 35, height: 44)
                        }.accessibilityLabel("Bericht schließen")
                    } else {
                        Button("Abbrechen") { model.close() }
                    }
                }.frame(minHeight: 48).padding(.horizontal, 22).padding(.vertical, 6)
                if let error = model.error {
                    Text(error).font(.footnote).foregroundStyle(skin.signal).frame(
                        maxWidth: .infinity, alignment: .leading
                    ).padding(.horizontal, 23).padding(.bottom, 10)
                }
                if model.busy { ProgressView().controlSize(.small) }
                if model.phase == .demo || model.phase == .loaded {
                    PhoneReport(report: model.report, revision: model.version).id(model.version)
                } else {
                    LinkView(model: model)
                }
            }.foregroundStyle(skin.text).disabled(model.busy)
            if scene != .active { skin.canvas.ignoresSafeArea() }
        }.tint(skin.accent)
            .onChange(of: scene) { _, now in if now == .background { model.background() } }
            .environment(\.locale, Locale(identifier: "de_DE"))
            .sheet(isPresented: $settings) {
                VStack(spacing: 0) {
                    HStack {
                        Text("Design").font(.title2.bold()).tracking(-0.65)
                        Spacer()
                        Button("Fertig") { settings = false }.fontWeight(.medium)
                    }.padding(.horizontal, 21).padding(.vertical, 18)
                    ScrollView { LookEditor().padding(.horizontal, 20).padding(.bottom, 40) }
                }.background(skin.canvas).foregroundStyle(skin.text).tint(skin.accent)
            }
            #if DEBUG && targetEnvironment(simulator)
                .onAppear { if ProcessInfo.processInfo.arguments.contains("--appearance") { settings = true } }
            #endif
    }
}

struct PhoneReport: View {
    @Environment(\.konturPalette) private var skin
    let report: Checkpoint
    let revision: Int
    @State private var goal: Goal
    @State private var tab = 0
    @State private var showBrief = false
    @State private var editTarget = false
    var activeTopic: ChatBrief.Topic {
        if tab == 2 { return .drivers }
        if tab == 1 {
            if combination { return .routine(selectedRoutine) }
            return .habit(Habit(category: category, keep: count, replacement: substitute))
        }
        return .plan
    }
    var selectedRoutine: Routine {
        Routine(options: alternatives.values.filter { !goal.protect.contains($0.category) }, maximum: swaps)
    }
    @State private var count = 4
    @State private var combination = false
    @State private var swaps = 10
    @State private var alternatives = [Cluster: Substitute]()
    @State private var substitute = 600
    @State private var category = Cluster.takeaway
    init(report: Checkpoint, revision: Int) {
        self.report = report
        self.revision = revision
        _goal = State(initialValue: report.goal)
        if report.data.demo {
            _alternatives = State(
                initialValue: Dictionary(uniqueKeysWithValues: Routine.example.options.map { ($0.category, $0) }))
        }
        #if DEBUG && targetEnvironment(simulator)
            if ProcessInfo.processInfo.arguments.contains("--target") { _editTarget = State(initialValue: true) }
            if ProcessInfo.processInfo.arguments.contains("--brief") {
                _tab = State(initialValue: 1)
                _combination = State(initialValue: true)
                _showBrief = State(initialValue: true)
            }
            if ProcessInfo.processInfo.arguments.contains("--mix") {
                _tab = State(initialValue: 1)
                _combination = State(initialValue: true)
            }
            if ProcessInfo.processInfo.arguments.contains("--habit") { _tab = State(initialValue: 1) }
            if ProcessInfo.processInfo.arguments.contains("--clusters") { _tab = State(initialValue: 2) }
        #endif
    }
    var data: Rollup { report.data }
    func money(_ n: Int) -> String {
        (Decimal(n) / 100).formatted(
            .currency(code: data.currency).precision(.fractionLength(n % 100 == 0 ? 0 : 2)).locale(
                Locale(identifier: "de_DE")))
    }
    func month(_ s: String) -> String {
        guard let i = Int(s.suffix(2)), (1...12).contains(i) else { return s }
        return ["Jan", "Feb", "Mär", "Apr", "Mai", "Jun", "Jul", "Aug", "Sep", "Okt", "Nov", "Dez"][i - 1] + " "
            + s.prefix(4)
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Label(
                        data.demo ? "Beispiel" : "Stand \(revision)",
                        systemImage: data.demo ? "circle.dotted" : "lock")
                    Spacer()
                    Text(month(data.months[0]) + " – " + month(data.months[5]))
                }.font(.caption.weight(.medium)).foregroundStyle(skin.quiet)
                if !data.demo && (data.review > 0 || data.pending > 0 || !data.canCompare) {
                    Label(
                        "Auswertung mit offenen Posten oder fehlenden Monaten", systemImage: "exclamationmark.circle"
                    )
                    .font(.footnote).foregroundStyle(skin.signal)
                }
                switch tab {
                case 1:
                    Picker("Versuch", selection: $combination) {
                        Text("Eine Gewohnheit").tag(false)
                        Text("Kombination").tag(true)
                    }.pickerStyle(.segmented)
                    if combination { mix } else { scenario }
                case 2: clusters
                default: limits
                }
                Button {
                    showBrief = true
                } label: {
                    HStack {
                        Label("Für den Chat vorbereiten", systemImage: "text.bubble")
                        Spacer()
                        Image(systemName: "chevron.right")
                    }.font(.subheadline.weight(.semibold)).padding(16).background(
                        skin.wash, in: RoundedRectangle(cornerRadius: 16))
                }
                VStack(alignment: .leading, spacing: 9) {
                    Text(
                        data.demo
                            ? "Alle Zahlen sind erfunden."
                            : "Letzte gesicherte Auswertung · \(data.accountCount) Konten"
                    ).fontWeight(.medium)
                    Text(
                        "\(data.observedMonths) von 6 Monaten mit Käufen. \(data.review) ungeklärte, \(data.pending) vorgemerkte Buchungen. Lücken sind möglich."
                    )
                    Text(
                        "Änderungen auf diesem Gerät sind Simulationen. Beim Schließen des Berichts werden sie verworfen."
                    )
                }.font(.footnote).foregroundStyle(skin.quiet)
            }.padding(.horizontal, 20).padding(.vertical, 12).padding(.bottom, 36)
        }.id(tab)
            .safeAreaInset(edge: .bottom, spacing: 0) { dock }
            .sheet(isPresented: $editTarget) {
                PhoneGoal(goal: $goal, currency: data.currency)
                    .presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showBrief) {
                PhoneBrief(preview: ChatBrief(data, goal: goal, topic: activeTopic))
            }
    }
    private func shortcut(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                PhoneCloud(name: symbol).frame(width: 46, height: 46)
                Text(title).font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
            }.frame(maxWidth: .infinity).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    private var dock: some View {
        HStack(spacing: 1) {
            tabButton("Start", "house", 0)
            tabButton("Ausgaben", "chart.bar", 2)
            tabButton("Szenarien", "slider.horizontal.3", 1)
            tabButton("Agent", "bubble.left.and.text.bubble.right", 3)
        }.padding(5).frame(maxWidth: 510)
            .konturTile(radius: 37).padding(.horizontal, 14).padding(.bottom, 4)
    }
    private func tabButton(_ title: String, _ icon: String, _ id: Int) -> some View {
        Button {
            if id == 3 { showBrief = true } else { tab = id }
        } label: {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 18, weight: .medium))
                Text(title).font(.caption2.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
            }.frame(maxWidth: .infinity, minHeight: 52).foregroundStyle(tab == id ? skin.text : skin.quiet)
                .background(tab == id ? skin.control : Color.clear, in: Capsule()).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityAddTraits(tab == id ? .isSelected : [])
    }
    private func replay(_ p: Plan) -> some View {
        let top = CGFloat(max(1, goal.target, p.replay.max() ?? 0)) * 1.1
        return VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("Rückblick").font(.headline)
                Spacer()
                Text("\(p.hits) von 3 im Ziel").font(.caption.weight(.medium)).foregroundStyle(skin.accent)
            }
            ForEach(0..<3, id: \.self) { i in
                HStack(spacing: 12) {
                    Text(String(month(data.months[i + 3]).prefix(3))).frame(width: 32, alignment: .leading)
                        .foregroundStyle(skin.quiet)
                    GeometryReader { g in
                        let w = g.size.width
                        ZStack(alignment: .leading) {
                            Capsule().fill(skin.control)
                            Capsule().fill(p.replay[i] >= goal.target ? skin.accent : skin.signal)
                                .frame(width: w * CGFloat(p.replay[i]) / top)
                            Rectangle().fill(skin.text).frame(width: 1.4, height: 15)
                                .offset(x: w * CGFloat(goal.target) / top)
                        }.frame(height: 9)
                    }.frame(height: 9).accessibilityHidden(true)
                    Text(money(p.replay[i])).monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
                        .frame(minWidth: 88, alignment: .trailing)
                }.font(.subheadline)
            }
            HStack {
                Text("Simuliert pro Monat").font(.footnote).foregroundStyle(skin.quiet)
                Spacer()
                Text("Ø " + money(p.average)).font(.subheadline.weight(.semibold))
            }
        }.padding(19).konturTile(radius: 21)
    }
    @ViewBuilder var limits: some View {
        let p = data.plan(goal)
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .center, spacing: 0) {
                VStack(alignment: .leading, spacing: 7) {
                    Text(p.observed ? "Monatliches Sparpotenzial" : "Monatliches Sparziel")
                        .font(.subheadline).foregroundStyle(skin.quiet)
                    Text(money(p.observed ? p.planned : goal.target))
                        .cloudAmount(48, .medium)
                        .lineLimit(1).minimumScaleFactor(0.42)
                    if p.observed {
                        let gap = p.planned - goal.target
                        Text(
                            gap == 0 ? "Genau im Ziel" : money(abs(gap)) + (gap > 0 ? " über Ziel" : " bis zum Ziel")
                        )
                        .font(.subheadline.weight(.medium))
                        Text(
                            "\(p.steps.count) " + (p.steps.count == 1 ? "Bereich" : "Bereiche")
                                + " · bis \(goal.pace.percent) %"
                        )
                        .font(.subheadline).foregroundStyle(skin.quiet)
                    } else {
                        Text("Für einen Plan fehlen noch Monate.").font(.subheadline)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
                PhoneCards().aspectRatio(1.24, contentMode: .fit).frame(
                    minWidth: 100, idealWidth: 149, maxWidth: 175)
            }
            HStack(spacing: 10) {
                Button {
                    editTarget = true
                } label: {
                    HStack {
                        Text("Ziel " + money(goal.target) + " ändern").lineLimit(1).minimumScaleFactor(0.68)
                        Image(systemName: "pencil")
                    }.font(.body.weight(.semibold)).padding(.horizontal, 12)
                        .frame(maxWidth: .infinity, minHeight: 48).foregroundStyle(skin.actionText)
                        .background(skin.action, in: Capsule()).shadow(
                            color: .black.opacity(0.28 * skin.depth), radius: 10 * skin.depth, y: 5 * skin.depth)
                }
                Button {
                    goal.target = max(Goal.allowed.lowerBound, goal.target - 1000)
                } label: {
                    Image(systemName: "minus").frame(width: 46, height: 46).foregroundStyle(skin.text).overlay {
                        Circle().stroke(skin.edge)
                    }
                }.accessibilityLabel("Ziel um zehn senken").disabled(goal.target <= Goal.allowed.lowerBound)
                Button {
                    goal.target = min(Goal.allowed.upperBound, goal.target + 1000)
                } label: {
                    Image(systemName: "plus").frame(width: 46, height: 46).foregroundStyle(skin.text).overlay {
                        Circle().stroke(skin.edge)
                    }
                }.accessibilityLabel("Ziel um zehn erhöhen").disabled(goal.target >= Goal.allowed.upperBound)
            }
            VStack(spacing: 14) {
                Divider()
                HStack(spacing: 0) {
                    shortcut("Agent", "cirrus") { showBrief = true }
                    Divider().frame(height: 54)
                    shortcut("Testen", "stratus") {
                        combination = false
                        tab = 1
                    }
                    Divider().frame(height: 54)
                    shortcut("Kombinieren", "nimbus") {
                        combination = true
                        tab = 1
                    }
                }
                Divider()
            }
        }
        Text("Monatslimits").font(.title3.weight(.semibold)).tracking(-0.6)
        Picker("Intensität", selection: $goal.pace) {
            ForEach(Pace.allCases) { pace in Text(pace.title).tag(pace) }
        }.pickerStyle(.segmented)
        if !p.steps.isEmpty {
            VStack(spacing: 14) {
                ForEach(p.steps) { step in
                    HStack(spacing: 12) {
                        Image(systemName: step.category.symbol).frame(width: 38, height: 38).background(
                            skin.wash, in: Circle())
                        VStack(alignment: .leading, spacing: 4) {
                            Text(step.category.title).font(.body.weight(.medium))
                            Text("Typisch " + money(step.baseline)).font(.caption).foregroundStyle(skin.quiet)
                        }
                        Spacer()
                        Text(money(step.cap)).font(.body.weight(.semibold)).monospacedDigit()
                    }
                    Divider()
                }
            }
            replay(p)
        } else if p.observed {
            Text("Unter diesen Vorgaben gibt es keine passenden Limits.")
        }
        DisclosureGroup("Geschützte Bereiche") {
            ForEach(Cluster.allCases.filter(\.adjustable)) { cluster in
                Toggle(
                    cluster.title,
                    isOn: Binding(
                        get: { goal.protect.contains(cluster) },
                        set: { flag in
                            if flag { goal.protect.insert(cluster) } else { goal.protect.remove(cluster) }
                        })
                ).disabled(report.goal.protect.contains(cluster)).padding(.vertical, 4)
            }
        }.padding(15).konturTile(radius: 17)
        if goal != report.goal { Button("Ziel zurücksetzen") { goal = report.goal } }
    }
    @ViewBuilder var scenario: some View {
        Text("Wie viel bleibt übrig?").font(.title2.weight(.semibold)).tracking(-0.8)
        VStack(alignment: .leading, spacing: 15) {
            Picker("Bereich", selection: $category) {
                ForEach(Habit.types) { cat in Text(cat.title).tag(cat) }
            }.pickerStyle(.menu)
            Stepper("Bis zu \(count) Käufe pro Monat", value: $count, in: 0...100)
            Stepper("Ersatz je Kauf · " + money(substitute), value: $substitute, in: 0...50000, step: 50)
        }.padding(16).konturTile(radius: 17)
        if let trial = data.trial(Habit(category: category, keep: count, replacement: substitute), for: goal) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Rechnerisch pro Monat")
                Text(money(trial.average)).cloudAmount(39, .semibold)
                Text("Nach Ø " + money(trial.additional) + " Ersatzkosten").foregroundStyle(skin.onHeader).font(
                    .subheadline)
            }.frame(maxWidth: .infinity, alignment: .leading).foregroundStyle(skin.headerText).padding(22).konturTile(
                skin.header, radius: 22)
            ForEach(0..<3, id: \.self) { i in
                HStack {
                    Text(month(data.months[i + 3]))
                    Spacer()
                    Text("\(trial.months[i].omitted) weniger").font(.footnote).foregroundStyle(skin.quiet)
                    Text(money(trial.months[i].effect)).fontWeight(.semibold).frame(
                        minWidth: 92, alignment: .trailing)
                }
            }
            Text("Die Rechnung nutzt den durchschnittlichen Kaufbetrag des Monats. Nicht zum Sparplan addieren.")
                .font(.footnote).foregroundStyle(skin.quiet)
        } else {
            Text("Dieser Bereich ist geschützt oder es fehlen Ausgaben für den Vergleich.").font(.subheadline)
        }
    }
    @ViewBuilder var mix: some View {
        let scenario = selectedRoutine
        if let result = data.optimize(scenario, goal: goal) {
            VStack(alignment: .leading, spacing: 10) {
                Text(result.covered ? "Kleinste passende Kombination" : "Beste Annäherung").font(.subheadline)
                Text("Ø " + money(result.average)).cloudAmount(37, .semibold)
                Text("Schwächster Monat " + money(result.weakest)).font(.footnote.weight(.medium)).foregroundStyle(
                    skin.onHeader)
                ForEach(result.changes) { change in
                    HStack {
                        Text("\(change.count) × " + change.substitute.category.title)
                        Spacer()
                        Text("je " + money(change.substitute.cost)).foregroundStyle(skin.onHeader)
                    }.font(.subheadline)
                }
            }.foregroundStyle(skin.headerText).frame(maxWidth: .infinity, alignment: .leading).padding(21).konturTile(
                skin.header, radius: 22)
            Text(
                "Die ersten drei Monate bestimmen die Auswahl. Durchschnitt und schwächster Monat stammen aus den drei Folgemonaten nach Ersatzkosten."
            ).font(.footnote).foregroundStyle(skin.quiet)
        } else {
            Text(
                data.canCompare
                    ? "Wähle mögliche Alternativen und ihre Kosten." : "Für die Kombination fehlen Monate."
            ).font(.subheadline)
        }
        Stepper("Bis zu \(swaps) Änderungen", value: $swaps, in: 1...24)
        ForEach(Habit.types.filter { !goal.protect.contains($0) }) { c in
            VStack(alignment: .leading, spacing: 10) {
                Toggle(
                    c.title,
                    isOn: Binding(
                        get: { alternatives[c] != nil },
                        set: { value in
                            alternatives[c] = value ? Substitute(c, maximum: 2, cost: 0) : nil
                        })
                ).fontWeight(.medium)
                if let choice = alternatives[c] {
                    Stepper(
                        "Bis zu \(choice.maximum) ×",
                        value: Binding(get: { choice.maximum }, set: { alternatives[c]?.maximum = $0 }), in: 1...12)
                    Stepper(
                        "Ersatz je " + money(choice.cost),
                        value: Binding(get: { choice.cost }, set: { alternatives[c]?.cost = $0 }),
                        in: Habit.costRange, step: 50)
                }
            }.padding(14).konturTile(radius: 17)
        }
    }
    @ViewBuilder var clusters: some View {
        Text(data.canCompare ? "Letzte drei Monate" : "Erfasste Ausgaben").font(.title2.weight(.semibold)).tracking(
            -0.7)
        Text(
            data.canCompare
                ? "Monatsdurchschnitt der erfassten Ausgaben je Gruppe. Erstattungen sind abgezogen."
                : "Summe über den erfassten Zeitraum. Für einen Monatsvergleich fehlen Angaben."
        ).foregroundStyle(skin.quiet).font(.subheadline)
        if !data.canCompare, let check = data.quickChecks.first(where: { !goal.protect.contains($0.category) }) {
            VStack(alignment: .leading, spacing: 10) {
                Text("\(check.category.title) · \(check.count) von \(check.purchases) ersetzen").fontWeight(.medium)
                Text(money(check.lower) + " bis " + money(check.upper)).cloudAmount(22)
                Text("Gesamter erfasster Zeitraum, vor Kosten für Alternativen.").font(.footnote)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(18).background(
                skin.wash, in: RoundedRectangle(cornerRadius: 17))
        }
        let maxNet = max(1, data.categories.map { data.canCompare ? $0.recent : $0.total }.max() ?? 1)
        ForEach(data.categories) { c in
            VStack(spacing: 9) {
                HStack {
                    Label(c.category.title, systemImage: c.category.symbol)
                    Spacer()
                    Text(money(data.canCompare ? c.recent : c.total)).fontWeight(.semibold).monospacedDigit()
                }
                GeometryReader { g in
                    Capsule().fill(skin.accent.opacity(0.07)).overlay(alignment: .leading) {
                        Capsule().fill(skin.accent).frame(
                            width: max(0, CGFloat(data.canCompare ? c.recent : c.total) / CGFloat(maxNet))
                                * g.size.width)
                    }
                }.frame(height: 6)
            }
        }
    }
}

private struct PhoneBrief: View {
    @Environment(\.konturPalette) private var skin
    let preview: ChatBrief
    @Environment(\.scenePhase) private var scene
    @Environment(\.dismiss) private var dismiss
    @State private var approved = false
    @State private var copied = false
    var body: some View {
        ZStack {
            skin.canvas.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("Für den Chat").font(.title2.bold()).tracking(-0.8)
                    Spacer()
                    Button("Fertig") { dismiss() }.fontWeight(.semibold)
                }
                ScrollView {
                    Text(preview.text).font(.body).lineSpacing(3).frame(maxWidth: .infinity, alignment: .leading)
                        .padding(17)
                }.konturTile(radius: 18)
                Text(
                    "Nur in die Zwischenablage dieses iPhones, für zwei Minuten. Andere Apps können die Kopie lesen. Ein Chat kann den gesendeten Inhalt behalten."
                ).font(.footnote).foregroundStyle(skin.quiet)
                if !preview.demo {
                    Toggle("Diese Zahlen kopieren", isOn: $approved)
                }
                Button {
                    guard preview.demo || approved else { return }
                    UIPasteboard.general.setItems(
                        [["public.utf8-plain-text": preview.text]],
                        options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(120)])
                    copied = true
                } label: {
                    Label(
                        copied ? "Kopiert" : "Frage mit Zahlen kopieren",
                        systemImage: copied ? "checkmark" : "doc.on.doc"
                    )
                    .font(.body.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 14).foregroundStyle(
                        skin.onFill
                    ).background(skin.accent, in: Capsule())
                }.disabled(!approved && !preview.demo).opacity(preview.demo || approved ? 1 : 0.5)
            }.foregroundStyle(skin.text).padding(22)
            if scene != .active { skin.canvas.ignoresSafeArea() }
        }.onChange(of: scene) { _, v in if v == .background { dismiss() } }
    }
}

private struct PhoneGoal: View {
    @Environment(\.konturPalette) private var skin
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scene
    @Binding var goal: Goal
    let currency: String
    @State private var draft = ""
    @FocusState private var focus: Bool
    var body: some View {
        ZStack {
            skin.canvas.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack {
                        Text("Monatsziel").font(.title2.weight(.semibold)).tracking(-0.65)
                        Spacer()
                        Button("Abbrechen") { dismiss() }.foregroundStyle(skin.accent)
                    }
                    HStack {
                        TextField("Betrag", text: $draft).keyboardType(.decimalPad).focused($focus)
                            .font(.largeTitle.weight(.medium)).monospacedDigit()
                        Text(currency).font(.headline).foregroundStyle(skin.quiet)
                    }.padding(15).konturTile(radius: 16)
                    Text("1 bis 50.000 " + currency + " · ohne Tausenderpunkt").font(.footnote).foregroundStyle(
                        skin.quiet)
                    Button {
                        if let value = Goal.cents(draft) {
                            goal.target = value
                            dismiss()
                        }
                    } label: {
                        Text("Plan berechnen").font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 48).foregroundStyle(skin.actionText)
                            .background(skin.action, in: Capsule())
                    }.disabled(Goal.cents(draft) == nil).opacity(Goal.cents(draft) == nil ? 0.45 : 1)
                }.padding(22).padding(.top, 10).foregroundStyle(skin.text)
            }
            if scene != .active { skin.canvas.ignoresSafeArea() }
        }.onAppear {
            draft = goal.inputValue
            focus = true
        }.onChange(of: scene) { _, v in if v == .background { dismiss() } }
    }
}
