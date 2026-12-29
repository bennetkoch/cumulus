import AppKit
import KonturCore
import SwiftUI

@MainActor final class ComparisonWindow: NSObject, NSApplicationDelegate {
    private let report: Handoff
    private var window: NSWindow?
    init(_ report: Handoff) { self.report = report }
    func applicationDidFinishLaunching(_ note: Notification) {
        let w = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 958, height: 730),
            styleMask: [.resizable, .fullSizeContentView, .titled, .closable, .miniaturizable], backing: .buffered,
            defer: false)
        w.title = konturText("Cumulus · Leseansicht")
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.isMovableByWindowBackground = true
        w.isRestorable = false
        w.isReleasedWhenClosed = false
        w.minSize = NSSize(width: 780, height: 590)
        w.contentView = NSHostingView(rootView: ComparisonView(report).ignoresSafeArea().konturAppearance())
        let menu = NSMenu()
        let app = NSMenu()
        let root = menu.addItem(withTitle: "Cumulus", action: nil, keyEquivalent: "")
        menu.setSubmenu(app, for: root)
        app.addItem(withTitle: konturText("Schließen"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        NSApp.mainMenu = menu
        window = w
        w.center()
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 900) { NSApp.terminate(nil) }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    static func run(_ report: Handoff) {
        let app = NSApplication.shared
        let delegate = ComparisonWindow(report)
        app.setActivationPolicy(.regular)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
struct ComparisonView: View {
    @Environment(\.konturPalette) private var skin
    let report: Handoff
    @State private var unit: String
    @State private var focus = ""
    @State private var show = false
    @State private var pane = 0
    init(_ report: Handoff) {
        self.report = report
        _unit = State(initialValue: report.periods.first?.unit ?? report.units.first ?? "")
    }
    #if DEBUG
        init(fictional report: Handoff, pane: Int, visible: Bool) {
            self.init(report)
            _show = State(initialValue: visible)
            _pane = State(initialValue: pane)
        }
    #endif
    private var periods: [Handoff.Period] { report.periods.filter { $0.unit == unit } }
    private var current: Handoff.Period? { periods.first(where: { $0.month == focus }) ?? periods.first }
    private var stamp: String {
        let f = ISO8601DateFormatter()
        guard let d = f.date(from: report.stamp) else { return report.observed }
        return d.formatted(
            .dateTime.day().month(.abbreviated).year().hour().minute().locale(KonturLanguage.locale))
    }
    private func money(_ value: Int) -> String {
        guard show else { return "••••" }
        return (Decimal(value) / 100).formatted(.currency(code: unit).locale(KonturLanguage.locale))
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                ContourMark().frame(width: 38, height: 38)
                Text("Cumulus").subheading()
                Spacer()
                Label(konturText("Leseansicht · ") + stamp, systemImage: "lock").font(.system(size: 13)).foregroundStyle(
                    skin.quiet)
                Action(show ? konturText("Ausblenden") : konturText("Beträge zeigen"), show ? "eye.slash" : "eye", .outline) { show.toggle() }
                Action(konturText("Schließen"), "xmark", .light) { NSApp.terminate(nil) }
            }.padding(.horizontal, 30).padding(.top, 26).padding(.bottom, 15)
            Rule()
            ScrollView {
                VStack(alignment: .leading, spacing: 17) {
                    let s = report.summary
                    HStack {
                        VStack(alignment: .leading, spacing: 11) {
                            Text(konturText("Bestehendes Hauptbuch")).muted(15)
                            Text((KonturLanguage.english ? "\(s.rows) transactions" : "\(s.rows) Buchungen")).numeric(43)
                            Text((KonturLanguage.english ? "\(s.booked) posted  ·  \(s.review) to review  ·  \(s.pending) pending" : "\(s.booked) gebucht  ·  \(s.review) zu prüfen  ·  \(s.pending) vorgemerkt")).font(
                                .system(size: 15))
                            Text(
                                "\(s.periods) " + (s.periods == 1 ? konturText("Monatssumme") : konturText("Monatssummen"))
                                    + konturText(" nach Währung und Kategorie abgeglichen.")
                            ).muted(13)
                            Text(konturText("Der Vergleich mit dem Hauptbuch belegt keine lückenlose Bankhistorie.")).muted(13)
                        }
                        Spacer()
                        HomeCards().frame(width: 230, height: 180)
                    }
                    Rule()
                    HStack(spacing: 16) {
                        Picker(konturText("Auswertung"), selection: $pane) {
                            Text(konturText("Ausgaben")).tag(0)
                            Text(konturText("Was wäre, wenn?")).tag(1)
                            Text(konturText("Konten")).tag(2)
                        }.labelsHidden().pickerStyle(.segmented).frame(width: 325)
                        Spacer()
                        if pane != 2 {
                            if let current, pane == 0 {
                                Picker(konturText("Monat"), selection: Binding(get: { current.month }, set: { focus = $0 })) {
                                    ForEach(periods) { item in Text(item.month).tag(item.month) }
                                }.frame(width: 175)
                            }
                            Picker(konturText("Währung"), selection: $unit) {
                                ForEach(report.units, id: \.self) { Text($0).tag($0) }
                            }.labelsHidden().frame(width: 90)
                        }
                    }
                    if pane == 1 {
                        if show {
                            ObservedTrialView(list: report.experiments.filter { $0.unit == unit }, money: money).id(
                                unit)
                        } else {
                            HStack(spacing: 17) {
                                HorizonGlyph(.papers).frame(width: 55, height: 55)
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(konturText("Einzelne Käufe ersetzen")).subheading()
                                    Text(konturText("Blende die Beträge ein, um mit den erfassten Ausgaben zu rechnen.")).muted()
                                }
                                Spacer()
                                Action(konturText("Beträge zeigen"), "eye", .solid) { show = true }
                            }.padding(22).card()
                        }
                    } else if pane == 2 {
                        Text(
                            (KonturLanguage.english ? "\(s.accounts) entries · \(s.linked) bank-connected · \(s.consents) authorizations · \(s.withActivity) with transactions" : "\(s.accounts) Einträge · \(s.linked) mit Bankzugang · \(s.consents) Freigaben · \(s.withActivity) mit Buchungen")
                        ).subheading()
                        ForEach(Array(report.accounts.enumerated()), id: \.element.id) { i, a in
                            HStack {
                                Text(verbatim: show ? a.alias : (KonturLanguage.english ? "Entry \(i+1)" : "Eintrag \(i+1)"))
                                Spacer()
                                Text(a.linked ? konturText("Bankzugang") : konturText("Weitere Quelle")).muted()
                                Text(a.unit).frame(width: 54)
                                Text(a.count > 0 ? (KonturLanguage.english ? "\(a.count) transactions" : "\(a.count) Buchungen") : konturText("Ohne Buchungen")).frame(
                                    width: 148, alignment: .trailing)
                            }
                            Rule()
                        }
                    } else if let current {
                        HStack(alignment: .top, spacing: 22) {
                            VStack(alignment: .leading, spacing: 14) {
                                Text(konturText("Nettoausgaben")).subheading()
                                Text(money(current.spending)).numeric(35)
                                Rule()
                                Text(konturText("Gebuchte Einnahmen")).muted()
                                Text(money(current.income)).numeric(19)
                                Text(
                                    konturText("Käufe abzüglich Erstattungen. Umbuchungen, Kredite und ungeklärte Zeilen bleiben separat.")
                                ).muted().fixedSize(horizontal: false, vertical: true)
                            }.padding(21).frame(width: 282, alignment: .leading).card()
                            VStack(alignment: .leading, spacing: 12) {
                                Text(konturText("Kategorien im Hauptbuch")).subheading()
                                if current.categories.isEmpty { Text(konturText("Keine ausgewerteten Ausgaben.")).muted() }
                                let ordered = current.categories.keys.sorted {
                                    (current.categories[$0] ?? 0) > (current.categories[$1] ?? 0)
                                }
                                ForEach(Array(ordered.enumerated()), id: \.element) { i, key in
                                    HStack {
                                        Text(verbatim: show ? key : (KonturLanguage.english ? "Category \(i+1)" : "Kategorie \(i+1)")).lineLimit(2)
                                        Spacer()
                                        Text(money(current.categories[key] ?? 0)).numeric()
                                    }
                                    Rule()
                                }
                            }.frame(maxWidth: .infinity)
                        }
                    } else {
                        Text(konturText("Keine Monatssummen in dieser Währung.")).muted()
                    }
                    if s.warnings > 0 {
                        Label(
                            (KonturLanguage.english ? "\(s.warnings) source notes. Check the status in your existing web app." : "\(s.warnings) Quellhinweise. Bitte den Status in der bisherigen Web-App prüfen."),
                            systemImage: "exclamationmark.triangle"
                        )
                        .font(.system(size: 13)).foregroundStyle(skin.signal)
                    }
                    Text(
                        konturText("Einmalige Ansicht · keine gespeicherte Kopie · keine Agentenfreigabe · schließt nach 15 Minuten.")
                    ).muted(12)
                }.padding(.horizontal, 36).padding(.bottom, 26)
            }
        }.background { skin.desktopCanvas }.foregroundStyle(skin.text)
            .environment(\.locale, KonturLanguage.locale)
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
                show = false
            }
    }
}

private struct ObservedTrialView: View {
    let list: [Handoff.Experiment]
    let money: (Int) -> String
    @Environment(\.konturPalette) private var skin
    @State private var selected = ""
    @State private var quantity = 2
    @State private var price = 0
    private var experiment: Handoff.Experiment? { list.first { $0.id == selected } ?? list.first }
    var body: some View {
        if let group = experiment {
            HStack(alignment: .top, spacing: 28) {
                VStack(alignment: .leading, spacing: 16) {
                    Text(konturText("Käufe ersetzen")).subheading()
                    Picker(
                        konturText("Bereich"),
                        selection: Binding(
                            get: { group.id },
                            set: {
                                selected = $0
                                quantity = 2
                                price = 0
                            })
                    ) {
                        ForEach(list) { item in
                            Text(verbatim: item.name).tag(item.id)
                        }
                    }.frame(maxWidth: .infinity)
                    Text(
                        (group.from == group.until ? group.from : group.from + konturText(" bis ") + group.until)
                            + (KonturLanguage.english ? " · \(group.purchases) purchases" : " · \(group.purchases) Käufe")
                    ).muted()
                    Text(konturText("Netto nach Erstattungen  ") + money(group.net)).font(.system(size: 15, weight: .medium))
                    Rule()
                    Stepper(value: $quantity, in: 2...group.maximum) {
                        Text((KonturLanguage.english ? "Replace \(quantity) purchases" : "\(quantity) Käufe ersetzen"))
                    }
                    Stepper(value: $price, in: 0...100_000, step: 50) {
                        Text(konturText("Ersatz pro Kauf  ") + money(price))
                    }
                    Text(
                        konturText("Ein Rechenbeispiel über alle hier erfassten Monate. Nur Kategorien mit mindestens vier gebuchten Käufen und positiven Nettoausgaben sind auswählbar.")
                    ).muted(12).fixedSize(horizontal: false, vertical: true)
                }.frame(maxWidth: .infinity, alignment: .leading)
                if let amount = group.effect(replacing: quantity, costEach: price) {
                    VStack(alignment: .leading, spacing: 13) {
                        HorizonGlyph(.papers).frame(width: 42, height: 42)
                        Text(konturText("Veränderung im Zeitraum")).muted(14)
                        Text(money(amount.lowerBound) + konturText(" bis ") + money(amount.upperBound))
                            .numeric(23).fixedSize(
                                horizontal: false, vertical: true)
                        Text(
                            konturText("Nach ") + money(quantity * price) + konturText(" Ersatzkosten. Negative Werte bedeuten Mehrausgaben.")
                        ).muted(13).fixedSize(horizontal: false, vertical: true)
                        Rule()
                        Text(
                            konturText("Die Spanne reicht von den günstigsten bis zu den teuersten Käufen. Bei unklarer Zuordnung mindern Erstattungen die Untergrenze. Keine Hochrechnung.")
                        ).muted(12).fixedSize(horizontal: false, vertical: true)
                    }.padding(22).frame(width: 314, alignment: .leading).card()
                }
            }
        } else {
            Text(
                konturText("Für diese Währung fehlen Bereiche mit mindestens vier gebuchten Käufen und positiven Nettoausgaben.")
            ).muted()
        }
    }
}
