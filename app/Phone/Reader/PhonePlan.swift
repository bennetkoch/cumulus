import KonturCore
import SwiftUI

struct PlanPhone: View {
    @EnvironmentObject var flow: PhoneFlow
    @EnvironmentObject var model: CumulusController
    @Environment(\.konturPalette) private var skin
    @State private var target = ""
    @State private var editing = false
    let s: MobileSnapshot
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Picker(cm("Plan view", "Planansicht"), selection: $flow.showScenarios) {
                Text(cm("Monthly limits", "Monatslimits")).tag(false)
                Text(cm("What if?", "Was wäre, wenn?")).tag(true)
            }.pickerStyle(.segmented)
            if flow.showScenarios {
                scenario
            } else {
                VStack(alignment: .leading, spacing: 7) {
                    Text(cm("Monthly goal", "Monatsziel")).foregroundStyle(skin.quiet).font(
                        .subheadline.weight(.medium))
                    HStack {
                        AirNumber(text: s.amount(s.goal.target), size: 60)
                        Spacer()
                        Button {
                            target = KonturLanguage.decimal(s.goal.target)
                            editing = true
                        } label: {
                            Image(systemName: "pencil").frame(width: 44, height: 44).background(
                                .white.opacity(0.6), in: Circle())
                        }
                        .accessibilityLabel(cm("Edit goal", "Ziel ändern")).accessibilityIdentifier("edit-goal")
                    }
                    if s.plan.observed {
                        Text(
                            cm("Plan ", "Plan ") + s.amount(s.plan.planned) + " · "
                                + cm(
                                    "Reached in \(s.plan.hits) of 3 months",
                                    "In \(s.plan.hits) von 3 Monaten erreicht")
                        )
                        .font(.subheadline)
                    }
                }
                VStack(alignment: .leading, spacing: 14) {
                    SectionTitle(cm("Choose a pace", "Intensität"))
                    Picker(
                        cm("Pace", "Intensität"),
                        selection: Binding(
                            get: { s.goal.pace },
                            set: { pace in
                                var goal = s.goal
                                goal.pace = pace
                                save(goal)
                            })
                    ) {
                        ForEach(Pace.allCases) { pace in Text(pace.displayTitle).tag(pace) }
                    }.pickerStyle(.segmented)
                    if s.plan.observed { GoalSteps(s: s) } else { history }
                }.cloudSurface()
                if s.plan.observed {
                    Replay(s: s, months: s.plan.replay)
                }
                priorities
                if s.plan.observed && !s.plan.steps.isEmpty {
                    Button(cm("Save this plan", "Plan festhalten")) {
                        var doc = s.document
                        do {
                            try doc.notebook.pin()
                            doc.updated = Date()
                            Task { _ = await flow.change(doc, model) }
                        } catch {
                            flow.issue = cm(
                                "This plan is already saved or needs another complete month.",
                                "Dieser Plan ist schon gesichert oder braucht einen weiteren vollständigen Monat.")
                        }
                    }.cloudPrimary().controlSize(.large)
                }
                ForEach(s.notebook.matching) { item in
                    Label(
                        MobileSnapshot.date(item.month, full: true) + " · " + s.amount(item.goal.target),
                        systemImage: "pin.fill"
                    ).font(.subheadline)
                }
                if !s.book.recurring().isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionTitle(cm("Recurring costs", "Fixkosten"))
                        ForEach(s.book.recurring()) { item in
                            HStack {
                                Text(item.merchant).lineLimit(2)
                                Spacer()
                                Text(s.amount(item.current, full: true)).fontWeight(.semibold)
                            }
                        }
                        Text(
                            cm(
                                "Based on recurring payments. Check your contracts for actual terms.",
                                "Anhand wiederkehrender Zahlungen erkannt. Prüfe die tatsächlichen Vertragsbedingungen."
                            )
                        ).font(.footnote).foregroundStyle(skin.quiet)
                    }.cloudSurface()
                }
            }
        }.disabled(model.working)
            .alert(cm("Monthly goal", "Monatsziel"), isPresented: $editing) {
                TextField(s.currency, text: $target).keyboardType(.decimalPad)
                Button(cm("Save", "Speichern")) {
                    guard let value = Goal.cents(target) else {
                        flow.issue = cm(
                            "Choose a goal between 1 and 50,000.", "Wähle ein Ziel zwischen 1 und 50.000.")
                        return
                    }
                    var goal = s.goal
                    goal.target = value
                    save(goal)
                }
                Button(cm("Cancel", "Abbrechen"), role: .cancel) {}
            }
    }
    private var priorities: some View {
        DisclosureGroup {
            ForEach(Cluster.allCases.filter(\.adjustable)) { item in
                Toggle(
                    item.localized,
                    isOn: Binding(
                        get: { s.goal.protect.contains(item) },
                        set: { value in
                            var g = s.goal
                            if value { g.protect.insert(item) } else { g.protect.remove(item) }
                            save(g)
                        })
                ).frame(minHeight: 44)
            }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text(cm("Keep these untouched", "Unverändert lassen")).font(.headline)
                let names = s.goal.protect.sorted { $0.id < $1.id }.map(\.localized)
                Text(names.isEmpty ? cm("No exclusions", "Keine Ausnahmen") : names.joined(separator: " · ")).font(
                    .subheadline
                ).foregroundStyle(skin.quiet)
            }
        }.cloudSurface()
    }
    private var history: some View {
        Text(
            cm(
                "Plans need six complete months in the selected accounts. You can still set a goal and add entries.",
                "Pläne brauchen sechs vollständige Monate für die gewählten Konten. Du kannst schon ein Ziel festlegen und Buchungen erfassen."
            )
        )
        .foregroundStyle(skin.quiet).font(.subheadline)
    }
    private func save(_ goal: Goal) {
        var doc = s.document
        doc.notebook.goal = goal
        doc.updated = Date()
        Task { _ = await flow.change(doc, model) }
    }
    private var scenario: some View {
        let habit = flow.draftHabit
        let result = s.data.trial(habit, for: s.goal)
        return VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                Text(cm("Average monthly difference", "Monatliche Differenz im Schnitt")).font(
                    .subheadline.weight(.medium)
                ).foregroundStyle(skin.quiet)
                if let result {
                    AirNumber(text: s.amount(result.average, full: true), size: 59)
                    Text(cm("Across the last three complete months", "Für die letzten drei vollen Monate")).font(
                        .footnote)
                } else {
                    Text("—").font(.largeTitle)
                }
            }
            VStack(alignment: .leading, spacing: 13) {
                SectionTitle(cm("Change one habit", "Eine Gewohnheit ändern"))
                Picker(
                    cm("Category", "Kategorie"),
                    selection: Binding(
                        get: { habit.category },
                        set: { value in
                            flow.draftHabit = Habit(
                                category: value, keep: habit.keep, replacement: habit.replacement)
                        })
                ) { ForEach(Habit.types, id: \.self) { Text($0.localized).tag($0) } }.pickerStyle(.menu)
                Divider()
                Stepper(
                    value: Binding(
                        get: { flow.draftHabit.keep },
                        set: { n in
                            let old = flow.draftHabit
                            flow.draftHabit = Habit(category: old.category, keep: n, replacement: old.replacement)
                        }), in: 0...50
                ) { Text(cm("Keep \(habit.keep) per month", "\(habit.keep) Mal im Monat")) }
                Divider()
                Stepper(
                    value: Binding(
                        get: { flow.draftHabit.replacement },
                        set: { cost in
                            let old = flow.draftHabit
                            flow.draftHabit = Habit(category: old.category, keep: old.keep, replacement: cost)
                        }), in: 0...20_000, step: 50
                ) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(cm("Alternative cost", "Ersatzkosten")).font(.footnote)
                        Text(s.amount(habit.replacement, full: true)).font(.headline)
                    }
                }
            }.cloudSurface()
            if let result {
                Replay(s: s, months: result.months.map(\.effect))
                Button(cm("Ask an agent about this", "Agenten dazu fragen")) {
                    flow.agentPrompt = 2
                    flow.navigate(.agent)
                }.cloudPrimary().controlSize(.large)
            } else if !s.data.canCompare {
                history
            } else {
                Text(
                    cm(
                        "Choose a category with recent spending that isn’t protected by your goal.",
                        "Wähle eine Kategorie mit aktuellen Ausgaben, die nicht im Ziel geschützt ist.")
                ).foregroundStyle(skin.quiet)
            }
        }
    }
}
private struct Replay: View {
    @Environment(\.konturPalette) private var skin
    let s: MobileSnapshot
    let months: [Int]
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            SectionTitle(cm("How it would have gone", "So wäre es gelaufen"))
            let peak = max(s.goal.target, months.map(abs).max() ?? 1)
            ForEach(0..<3, id: \.self) { i in
                HStack(spacing: 12) {
                    Text(MobileSnapshot.date(s.data.months[i + 3])).font(.subheadline).frame(
                        width: 39, alignment: .leading)
                    LightMeter(fraction: Double(abs(months[i])) / Double(peak))
                    Text(s.amount(months[i], full: true)).font(.subheadline.weight(.medium)).monospacedDigit()
                        .frame(minWidth: 76, alignment: .trailing)
                }.accessibilityElement(children: .combine)
            }
            Text(
                cm(
                    "A simulation using your entries. Actual savings may differ.",
                    "Simulation anhand deiner Buchungen. Die tatsächliche Ersparnis kann abweichen.")
            ).font(.footnote).foregroundStyle(skin.quiet)
        }.cloudSurface()
    }
}
struct AgentPhone: View {
    @Environment(\.dynamicTypeSize) private var type
    @EnvironmentObject private var flow: PhoneFlow
    @Environment(\.konturPalette) private var skin
    @State private var copied = false
    @State private var expanded = false
    let s: MobileSnapshot
    private var prompts: [String] {
        [
            cm("Where could I save?", "Wo kann ich sparen?"), cm("What changed?", "Was hat sich verändert?"),
            cm("Would this habit help?", "Was bringt meine Änderung?"),
        ]
    }
    private var message: String {
        let topic: ChatBrief.Topic =
            flow.agentPrompt == 2 ? .habit(flow.draftHabit) : flow.agentPrompt == 1 ? .drivers : .plan
        return ChatBrief(s.data, goal: s.goal, topic: topic).text
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 19) {
            HStack {
                VStack(alignment: .leading, spacing: 7) {
                    Text(cm("Your plan in chat", "Dein Plan im Chat")).font(.title2.weight(.semibold)).tracking(
                        -0.65)
                    Text(
                        cm(
                            "One question, with only the context you choose.",
                            "Eine Frage mit genau dem Kontext, den du auswählst.")
                    ).font(.subheadline).foregroundStyle(skin.quiet)
                }
                if !type.isAccessibilitySize {
                    Spacer()
                    PhoneCloud(name: "cirrus").frame(width: 87, height: 62)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                ForEach(0..<3, id: \.self) { i in
                    Button {
                        flow.agentPrompt = i
                        copied = false
                        expanded = false
                    } label: {
                        HStack(spacing: 12) {
                            if type < .accessibility3 {
                                PhoneCloud(name: ["cirrus", "stratus", "nimbus"][i]).frame(width: 41, height: 33)
                            }
                            Text(prompts[i]).font(.subheadline.weight(.medium)).multilineTextAlignment(.leading)
                            Spacer()
                            Image(systemName: i == flow.agentPrompt ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(i == flow.agentPrompt ? skin.accent : skin.quiet)
                        }.frame(minHeight: 45).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(i == flow.agentPrompt ? .isSelected : [])
                    if i != 2 { Divider() }
                }
            }.cloudSurface()
            VStack(alignment: .leading, spacing: 11) {
                SectionTitle(cm("Preview", "Vorschau"))
                if expanded {
                    Text(message).font(.subheadline).lineSpacing(3).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true).privacySensitive()
                } else {
                    let excerpt = Array(message.components(separatedBy: "\n\n").prefix(2))
                    ForEach(excerpt.indices, id: \.self) { index in
                        Text(excerpt[index]).font(.subheadline).lineSpacing(3).fixedSize(
                            horizontal: false, vertical: true
                        )
                        .privacySensitive()
                    }
                }
                Button {
                    expanded.toggle()
                } label: {
                    Text(expanded ? cm("Show less", "Weniger") : cm("Review full text", "Ganzen Text prüfen"))
                        .font(.subheadline.weight(.semibold)).frame(minHeight: 44).contentShape(Rectangle())
                }.buttonStyle(.plain)
                if expanded {
                    Button {
                        LocalPasteboard.copy(message)
                        copied = true
                    } label: {
                        Label(
                            copied
                                ? cm("Copied for 60 seconds", "Für 60 Sekunden kopiert")
                                : cm("Copy question", "Frage kopieren"),
                            systemImage: copied ? "checkmark" : "doc.on.doc")
                    }.cloudPrimary().controlSize(.large)
                }
            }.cloudSurface()
                .onChange(of: message) { _, _ in
                    expanded = false
                    copied = false
                }
            Label(
                cm(
                    "No account names or merchants. You choose where to paste it. The receiving assistant may retain the text.",
                    "Keine Kontonamen oder Händler. Du wählst, wo du den Text einfügst. Der Empfänger kann ihn speichern."
                ), systemImage: "lock.shield"
            )
            .font(.footnote).foregroundStyle(skin.quiet)
            DisclosureGroup("MCP · Mac") {
                Text(
                    cm(
                        "Connect an MCP client on your Mac to grant temporary access to selected summary tools. The phone prepares a question locally and sends nothing to an AI provider.",
                        "Auf dem Mac kannst du einem MCP-Client ausgewählte Summenwerkzeuge auf Zeit freigeben. Das iPhone bereitet die Frage lokal vor und sendet nichts an einen KI-Anbieter."
                    )
                )
                .font(.subheadline).padding(.vertical, 8)
                Link(
                    cm("Read the API guide", "API-Anleitung"),
                    destination: CumulusPage.agentAPI.url)
            }
        }
    }
}
