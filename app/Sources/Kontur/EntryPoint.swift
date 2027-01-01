import AppKit
import KonturCore
import SwiftUI

@main enum EntryPoint {
    @MainActor static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        KonturLanguage.shared.configure()
        if args.first=="--agent" {
            guard args.count==2,isatty(STDIN_FILENO)==0,let identity=try? ReaderIdentity.open(args[1]) else{exit(64)}
            identity.serve()
            return
        }
        if args.first=="--prepare-workspace" && args.count==3 {
            do {
                let target=try WorkspaceTarget(project:args[1],web:args[2])
                let value=try DeviceProfile.prepare(target:target)
                try DeviceProfile.open().checkBinding()
                // The verification key is public. Never emit the protected representation.
                FileHandle.standardOutput.write(Data((value+"\n").utf8))
            }catch{exit(65)}
            return
        }
        if args==["--check-device"] {
            do{
                let profile=try DeviceProfile.open()
                try profile.checkBinding()
                FileHandle.standardOutput.write(Data(profile.fingerprint.utf8))
            }catch{exit(65)}
            return
        }
        if args==["--check-workspace"] {
            guard isatty(STDIN_FILENO)==0 else{exit(64)}
            do{
                var data=Data()
                while let part=try FileHandle.standardInput.read(upToCount:65536),!part.isEmpty {
                    data.append(part)
                    guard data.count<=Importer.limit else{exit(65)}
                }
                guard let raw=try JSONDecoder().decode(SharedAPI.Response.self,from:data).report else{exit(65)}
                let report=try SharedReport(raw)
                for unit in report.units {
                    let book=report.analysis(unit)
                    let snapshot=Snapshot(book)
                    guard !snapshot.data.demo && book.origin == .workspace else{exit(65)}
                }
                FileHandle.standardOutput.write(try JSONEncoder().encode(report.verified.summary))
            }catch{exit(65)}
            return
        }
        if args == ["--check-handoff"] || args == ["--review-handoff"] {
            guard isatty(STDIN_FILENO) == 0 else { exit(64) }
            do {
                let input = try Handoff.read(.standardInput)
                if args.first == "--check-handoff" {
                    let data = try JSONEncoder().encode(input.summary)
                    FileHandle.standardOutput.write(data)
                } else {
                    ComparisonWindow.run(input)
                }
            } catch { exit(65) }
            return
        }
        if args == ["--personal"] || args == ["--chatgpt-personal"] {
            guard isatty(STDIN_FILENO) == 0 else {exit(64)}
            let app = NSApplication.shared
            let host = PersonalAgentHost(relayed: args == ["--chatgpt-personal"])
            app.setActivationPolicy(.accessory)
            app.delegate = host
            withExtendedLifetime(host) {app.run()}
            return
        }
        if args == ["--agent-demo"] {
            let share = AgentShare()
            do { try share.allowDashboardExample() } catch { exit(65) }
            Transport(share, dashboards: true).serve()
            return
        }
        if args == ["--mcp"] {
            let share = AgentShare()
            share.allow(Rollup(.agentExample), goal: Goal())
            Transport(share).serve()
            return
        }
        #if DEBUG
            if args.first=="--preview-workspace",args.count==2{
                NSApplication.shared.setActivationPolicy(.prohibited)
                do{try Preview.shared(to:URL(fileURLWithPath:args[1],isDirectory:true))}catch{exit(65)}
                return
            }
            if args == ["--example-for-web"] {
                do { FileHandle.standardOutput.write(try Preview.webExample()) } catch { exit(65) }
                return
            }
            if args == ["--verify-flow"] {
                NSApplication.shared.setActivationPolicy(.prohibited)
                do { try Preview.verify() } catch { exit(1) }
                return
            }
            if args.first == "--preview" || args.first == "--preview-gallery", args.count == 2 {
                let app = NSApplication.shared
                app.setActivationPolicy(.prohibited)
                Preview.render(to: URL(fileURLWithPath: args[1], isDirectory: true), galleryOnly: args.first == "--preview-gallery")
                return
            }
        #endif
        guard args.isEmpty || args == ["--companion"] || args.allSatisfy({ $0.hasPrefix("-psn_") }) else { exit(64) }
        let app = NSApplication.shared
        let delegate = Host(companion: args == ["--companion"])
        app.delegate = delegate
        app.setActivationPolicy(delegate.m.companion ? .accessory : .regular)
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor final class Host: NSObject, NSApplicationDelegate {
    let m: Workspace
    var window: NSWindow?
    var item: NSStatusItem?
    let connected:SharedSession?
    init(companion: Bool) {
        if DeviceProfile.isPresent {
            let base=Workspace(companion:companion,book:SharedReport.emptyBook())
            m=base
            connected=SharedSession(model:base,profile:try? DeviceProfile.open())
        }else{
            m = Workspace(companion: companion)
            connected=nil
        }
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        setMenu()
        NotificationCenter.default.addObserver(self, selector: #selector(refreshLanguage), name: KonturLanguage.didChange, object: nil)
        let visible = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1250, height: 840)
        let size = NSSize(
            width: min(1170, max(1030, visible.width - 54)),
            height: min(930, max(680, visible.height - 52)))
        let w = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.fullSizeContentView, .titled, .resizable, .closable, .miniaturizable],
            backing: .buffered, defer: false)
        w.title = m.companion ? "Cumulus · Agent" : "Cumulus"
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.isMovableByWindowBackground = true
        w.isReleasedWhenClosed = false
        w.isRestorable = false
        if let connected {
            w.minSize=NSSize(width:935,height:620)
            w.contentView=NSHostingView(rootView:SharedWindow(s:connected,model:m).ignoresSafeArea().konturAppearance())
            NotificationCenter.default.addObserver(self,selector:#selector(minimize),name:NSWindow.didMiniaturizeNotification,object:w)
            NotificationCenter.default.addObserver(self,selector:#selector(closing),name:NSWindow.willCloseNotification,object:w)
            NotificationCenter.default.addObserver(self,selector:#selector(restored),name:NSWindow.didDeminiaturizeNotification,object:w)

        } else {
            w.minSize = NSSize(width: 1030, height: 680)
            w.contentView = NSHostingView(rootView: WindowView(model: m).ignoresSafeArea().konturAppearance())
        }
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(secure),name:NSWorkspace.willSleepNotification,object:nil)
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(secure),name:NSWorkspace.sessionDidResignActiveNotification,object:nil)
        DistributedNotificationCenter.default().addObserver(self,selector:#selector(secure),name:.init("com.apple.screenIsLocked"),object:nil)
        w.center()
        window = w
        if m.companion {
            let share = m.share
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let server = Transport(share)
                server.onPreview = { [weak self] id, goal in
                    DispatchQueue.main.async { self?.m.propose(id, goal) }
                }
                server.onTrial = { [weak self] id, habit in
                    DispatchQueue.main.async { self?.m.suggest(id, habit) }
                }
                server.onRoutine = { [weak self] id, value in
                    DispatchQueue.main.async { self?.m.recommend(id, value) }
                }
                server.serve()
                DispatchQueue.main.async { NSApp.terminate(nil) }
            }
            let control = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            control.button?.image = NSImage(systemSymbolName: "cloud.fill", accessibilityDescription: konturText("Cumulus öffnen"))
            control.button?.title = " Cumulus"
            control.button?.imagePosition = .imageLeading
            control.button?.toolTip = konturText("Cumulus · Lokale Agentensitzung öffnen")
            control.button?.target = self
            control.button?.action = #selector(showCompanion)
            item = control
        } else {
            w.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }
    func applicationDidBecomeActive(_ note: Notification) {connected?.visibility(true)}
    func applicationWillResignActive(_ note: Notification) {connected?.visibility(false)}
    @objc func secure(_ note:Notification){ m.secureDevices(); connected?.lock() }
    @objc func minimize(_ note:Notification){ connected?.visibility(false) }
    @objc func restored(_ note:Notification){ connected?.visibility(NSApp.isActive) }
    @objc func closing(_ note:Notification){ if m.companion {connected?.lock()} }
    @objc func refreshCloud(){connected?.fetch(force:true)}
    @objc func lockCloud(){connected?.lock()}
    @objc func openWeb(){connected?.openWeb()}
    @objc func devices(){if window?.attachedSheet == nil {m.openDevices()}}
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { !m.companion }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if m.companion {
            m.revoke()
            return .terminateNow
        }
        guard !m.loading && !m.device.working && connected?.saving != true else { return .terminateCancel }
        guard m.dirty else { return .terminateNow }
        window?.makeKeyAndOrderFront(nil)
        let alert = NSAlert()
        alert.messageText = konturText("Änderungen vor dem Beenden sichern?")
        alert.informativeText = konturText("Dieser Stand ist bislang nur in dieser Sitzung geöffnet.")
        alert.addButton(withTitle: konturText("Zurück zum Speichern"))
        alert.addButton(withTitle: konturText("Ohne Speichern beenden"))
        if alert.runModal() == .alertSecondButtonReturn { return .terminateNow }
        if m.panel == nil { m.panel = .storage }
        return .terminateCancel
    }
    func applicationWillTerminate(_ notification: Notification) {
        connected?.lock()
        m.revoke()
        if let item { NSStatusBar.system.removeStatusItem(item) }
    }
    func applicationShouldSaveApplicationState(_ app: NSApplication) -> Bool { false }
    func applicationShouldRestoreApplicationState(_ app: NSApplication) -> Bool { false }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        window?.makeKeyAndOrderFront(nil)
        return true
    }
    @objc func showCompanion() {
        m.checkExpiry()
        if m.proposal != nil || m.suggestion != nil || m.offeredRoutine != nil { m.section = .agents }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    @objc func saveWorkspace() { if !m.book.isDemo && m.panel == nil { m.panel = .storage } }
    @objc func openFile() { if m.panel == nil { m.chooseFile() } }
    @objc func appearance() {
        if let connected { if connected.sheet==nil{connected.edit(.appearance)};return }
        if m.panel == nil { m.panel = .appearance }
    }
    @objc func explain() { if m.panel == nil { m.panel = .method } }
    @objc private func refreshLanguage() {
        setMenu()
        if m.companion { item?.button?.toolTip = konturText("Cumulus · Lokale Agentensitzung öffnen") }
    }
    func setMenu() {
        let menu = NSMenu()
        func group(_ name: String) -> NSMenu {
            let item = NSMenuItem()
            menu.addItem(item)
            let sub = NSMenu(title: name)
            item.submenu = sub
            return sub
        }
        let app = group("Cumulus")
        app.addItem(
            withTitle: konturText("Über Cumulus"), action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
            keyEquivalent: "")
        app.addItem(NSMenuItem.separator())
        app.addItem(withTitle: konturText("Einstellungen …"), action: #selector(appearance), keyEquivalent: ",").target = self
        app.addItem(NSMenuItem.separator())
        app.addItem(withTitle: konturText("Cumulus ausblenden"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: konturText("Cumulus beenden"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let file = group(konturText("Ablage"))
        if connected != nil {
            file.addItem(withTitle:konturText("Im Web öffnen"),action:#selector(openWeb),keyEquivalent:"o").target=self
            file.addItem(withTitle:konturText("Jetzt abgleichen"),action:#selector(refreshCloud),keyEquivalent:"r").target=self
            file.addItem(withTitle:konturText("Sperren"),action:#selector(lockCloud),keyEquivalent:"l").target=self
        } else {
            file.addItem(withTitle: konturText("Auszug öffnen …"), action: #selector(openFile), keyEquivalent: "o").target = self
            file.addItem(withTitle: konturText("Stand speichern …"), action: #selector(saveWorkspace), keyEquivalent: "s").target = self
        }
        if !m.companion {
            file.addItem(withTitle:cm("Devices and sync…","Geräte und Sync …"),action:#selector(devices),keyEquivalent:"y").target=self
        }
        file.addItem(withTitle: konturText("Schließen"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let edit = group(konturText("Bearbeiten"))
        for (title, selector, key) in [
            (konturText("Rückgängig"), "undo:", "z"), (konturText("Ausschneiden"), "cut:", "x"), (konturText("Kopieren"), "copy:", "c"),
            (konturText("Einsetzen"), "paste:", "v"), (konturText("Alles auswählen"), "selectAll:", "a"),
        ] {
            edit.addItem(withTitle: title, action: Selector(selector), keyEquivalent: key)
        }
        let window = group(konturText("Fenster"))
        window.addItem(
            withTitle: konturText("Minimieren"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        window.addItem(withTitle: konturText("Zoomen"), action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        NSApp.windowsMenu = window
        if connected == nil {
            group(konturText("Hilfe")).addItem(withTitle: konturText("Wie rechnet Cumulus?"), action: #selector(explain), keyEquivalent: "?").target = self
        } else { group(konturText("Hilfe")).addItem(withTitle:konturText("Finanzübersicht im Web"),action:#selector(openWeb),keyEquivalent:"").target=self }
        NSApp.mainMenu = menu
    }
}
