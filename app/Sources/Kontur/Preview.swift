#if DEBUG
    import AppKit
    import CryptoKit
    import SwiftUI
    import KonturCore

    /// Synthetic content in an unattached window. Does not read the screen.
    @MainActor enum Preview {
        static func shared(to directory:URL)throws{
            let input=try Data(contentsOf:URL(fileURLWithPath:"examples/workspace.json"))
            guard let raw=try JSONDecoder().decode(SharedAPI.Response.self,from:input).report,let now=SharedReport.timestamp(raw.generated)
                else{throw SharedIssue.input}
            let report=try SharedReport(raw,now:now)
            let m=Workspace(companion:false,book:SharedReport.emptyBook())
            let session=SharedSession(model:m,profile:nil)
            let rect=NSRect(x:0,y:0,width:1170,height:850)
            let window=NSWindow(contentRect:rect,styleMask:[.borderless],backing:.buffered,defer:false)
            window.isReleasedWhenClosed=false
            func draw<V:View>(_ v:V,_ name:String,_ w:CGFloat=1170,_ h:CGFloat=850,_ look:Look = .standard) throws {
                let view=NSHostingView(rootView:v.konturAppearance(look).frame(width:w,height:h))
                window.setContentSize(NSSize(width:w,height:h))
                window.contentView=view
                view.frame=NSRect(x:0,y:0,width:w,height:h)
                view.layoutSubtreeIfNeeded()
                RunLoop.main.run(until:Date(timeIntervalSinceNow:0.13))
                view.layoutSubtreeIfNeeded()
                guard let bitmap=view.bitmapImageRepForCachingDisplay(in:view.bounds) else{throw SharedIssue.input}
                view.cacheDisplay(in:view.bounds,to:bitmap)
                try bitmap.representation(using:.png,properties:[:])?.write(to:directory.appendingPathComponent(name+".png"))
            }
            let copy=try CumulusDocument.importing(report)
            guard copy.notebook.portfolio.count==report.body.entries.count else {throw SharedIssue.input}
            let sample=Workspace(companion:false,device:try .preview(copy))
            try draw(PersonalAgentWindow(access:PersonalConsent()),"agent-locked",615,635)
            for i in [0,1,3,6,7,8] {
                try draw(MacDevices(sample:sample,tab:i),"devices-\(i)",915,580)
            }
            let onboarding=Workspace(companion:false,device:try .preview(nil))
            try draw(MacDevices(sample:onboarding,tab:0),"devices-welcome",915,580)
            let view=SharedWindow(s:session,model:m)
            session.issue=nil
            try draw(view,"locked")
            session.install(report)
            let controls=try JSONDecoder().decode(AgentControl.self,from:Data(contentsOf:URL(fileURLWithPath:"examples/controls.json"))).checked(against:report)
            session.access=controls
            session.library=try JSONDecoder().decode(ReceiptLibrary.self,from:Data(contentsOf:URL(fileURLWithPath:"examples/documents.json"))).checked(against:report)
            for page in SharedPage.allCases{
                session.select(page)
                try draw(view, String(describing:page))
            }
            session.select(.agents)
            try draw(view,"agents-compact",935,620)
            for section in [AccessSection.sources,.health,.rules,.history,.tools]{
                session.accessSection=section
                try draw(view,"agent-"+section.id)
            }
            let configure=AccessSheet(center:controls,mode:.profile(controls.profiles.first))
            try draw(AgentSheet(request:configure).environmentObject(session).environmentObject(m),"agent-configure",620,580)
            session.page = .home
            try draw(view,"compact",935,620)
            var light=Look.standard
            light.mode = .light
            try draw(view,"light",1150,840,light)
            let sections:[SheetKind]=[.appearance,.label("alltag"),.transaction(raw.entries[0].id),.budget(0,"Groceries"),.goal(0),.brief,
                .inventory(.account),.inventory(.balance("bar")),.inventory(.entry),.inventory(.asset(nil)),
                .inventory(.statement),.inventory(.export(raw.entries)),.receipt(.create(nil)),.receipt(.details("9911000000000001"))]
            for (i,item) in sections.enumerated(){
                let sheet=SharedSheet(kind:item,version:raw.version)
                try draw(SharedEditor(report:report,request:sheet).environmentObject(session).environmentObject(m),"form-\(i)",559,590)
            }
            session.active=false
            try draw(view,"hidden")
            session.lock()
            guard session.report==nil,m.book.rows.isEmpty,!m.active,m.book.origin == .workspace else{throw SharedIssue.inconsistent}
            window.contentView=nil
        }
        static func render(to directory: URL, galleryOnly: Bool = false) {
            let m = Workspace(companion: false, book: .agentExample)
            let frame = NSRect(x: 0, y: 0, width: 1170, height: 930)
            let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: .aqua)
            window.isReleasedWhenClosed = false
            func render<V: View>(_ v: V, _ name: String, _ look: Look = .standard) {
                let view = NSHostingView(rootView: v.konturAppearance(look))
                window.contentView = view
                view.frame = NSRect(origin: .zero, size: view.fittingSize)
                window.setContentSize(view.frame.size)
                view.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.06))
                view.layoutSubtreeIfNeeded()
                guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { exit(1) }
                view.cacheDisplay(in: view.bounds, to: bitmap)
                do {
                    try bitmap.representation(using: .png, properties: [:])?.write(
                        to: directory.appendingPathComponent("page-\(name).png"))
                } catch { exit(1) }
            }
            if galleryOnly {
                for topic in GuideTopic.allCases {
                    render(CumulusGuide(topic, routes: GuideRoute.allCases) { _ in }, "guide-" + topic.rawValue)
                }
                // The captures use exactly the same fictional period as the API tour.
                for (i, page) in SectionID.allCases.enumerated() where [0, 1, 3, 5].contains(i) {
                    m.section = page
                    render(WindowView(model: m).frame(width: frame.width, height: frame.height), String(i))
                }
                m.section = .progress
                render(WindowView(model: m).frame(width: 1170, height: 790), "month")
                for page in [SectionID.plan, .agents, .lab, .progress, .monthly] {
                    m.section = page
                    render(WindowView(model: m).frame(width: 1030, height: 680), "compact-" + String(describing:page))
                }
                return
            }
            guard let handoff = try? exampleHandoff() else { exit(1) }
            for i in 0...2 {
                render(
                    ComparisonView(fictional: handoff, pane: i, visible: i > 0).frame(width: 950, height: 760),
                    "handoff-\(i)")
            }
            render(
                ComparisonView(fictional: handoff, pane: 1, visible: true).frame(width: 780, height: 590),
                "handoff-small")
            for (i, page) in SectionID.allCases.enumerated() {
                m.section = page
                render(WindowView(model: m).frame(width: frame.width, height: frame.height), String(i))
            }
            m.section = .plan
            render(WindowView(model: m).frame(width: 1030, height: 680), "small")
            for panel in [
                Panel.target, .priorities, .details, .access, .method, .formats, .alternatives, .connect, .brief,
                .appearance,
            ] {
                render(Panels(panel: panel).environmentObject(m), panel.rawValue)
            }
            render(WindowView(model: m).frame(width: 1170, height: 790), "light", Look.presets[2].look)
            render(WindowView(model: m).frame(width: 1170, height: 790), "ocean", Look.presets[1].look)
            m.section = .lab
            m.showCombination = true
            render(WindowView(model: m).frame(width: 1170, height: 790), "routine")
            m.pin()
            m.demoFollowUp()
            render(WindowView(model: m).frame(width: 1170, height: 790), "month")
            let testRows =
                "id,date,amount,currency,merchant,kind\n"
                + (1...6).map { "v-\($0),2025-0\($0)-09,-20\($0).10,EUR,Café,purchase" }.joined(separator: "\n")
                + "\nextra,2025-06-18,20,EUR,Park,review"
            if let book = try? Importer.parse(Data(testRows.utf8)) {
                let local = Workspace(companion: false, book: book)
                let sample = (1...8).map { "one-\($0),2025-05-0\($0),-\(8+$0),EUR,Bistro,purchase" }.joined(
                    separator: "\n")
                if let fresh = try? Importer.parse(Data(("id,date,amount,currency,merchant,kind\n" + sample).utf8)) {
                    let guide = Workspace(companion: false, book: fresh)
                    guide.section = .spending
                    render(WindowView(model: guide).frame(width: 1030, height: 680), "quick")
                }
                try? Journal.encodeLocal(Notebook(.demo()), asOf: "2026-12-01")
                    .write(to: directory.appendingPathComponent("demo-journal.json"))
                local.section = .sources
                local.stage(book)
                render(WindowView(model: local).frame(width: 1030, height: 680), "add")
                local.acceptImport(local.portfolio.accounts[0].id, name: "")
                if let other = try? Importer.parse(
                    Data(
                        testRows.replacingOccurrences(of: "-20", with: "-22").replacingOccurrences(
                            of: "extra", with: "more"
                        ).utf8))
                {
                    local.stage(other)
                    local.acceptImport(nil, name: "Ausgaben")
                }
                render(WindowView(model: local).frame(width: 1030, height: 680), "accounts")
                local.section = .plan
                render(WindowView(model: local).frame(width: 1030, height: 680), "real")
                for panel in [Panel.accounts, .review, .storage, .cloud, .bank, .takeout] {
                    render(Panels(panel: panel).environmentObject(local), panel.rawValue)
                }
            }
            let agent = Workspace(companion: true)
            agent.propose(agent.share.grant!.id, Goal(target: 11000, protect: [.travel, .sport, .shopping]))
            render(Panels(panel: .proposal).environmentObject(agent), "proposal")
            window.close()
        }

        static func exampleHandoff() throws -> Handoff {
            let rows: [[String: Any]] = [-1200, -700, -2300, -1400, -1600, 200].enumerated().map { i, value in
                [
                    "account": "Beispiel", "date": "2026-06-03", "unit": "EUR", "amount": value,
                    "key": String(repeating: String(i), count: 64), "status": "booked",
                    "kind": value < 0 ? "purchase" : "refund", "category": "Cafés",
                ]
            }
            let snapshot: [String: Any] = [
                "version": 1, "expectedAccounts": 1, "expectedLinked": 1, "expectedRows": rows.count,
                "consents": 1, "warnings": 0, "stamp": "2026-06-05T10:00:00Z", "observed": "2026-06-05",
                "accounts": [["alias": "Beispiel", "unit": "EUR", "linked": true]], "rows": rows,
                "periods": [
                    [
                        "unit": "EUR", "month": "2026-06", "booked": 6, "income": 0, "spending": 7000,
                        "categories": ["Cafés": 7000],
                    ]
                ],
            ]
            return try Handoff(JSONSerialization.data(withJSONObject: snapshot))
        }
        static func webExample() throws -> Data {
            let book = Book.demo(ending: "2026-11")
            let rollup = Rollup(book)
            let portfolio = Portfolio(book)
            let items = rollup.categories.map { bucket -> [String: Any] in
                [
                    "key": bucket.id, "label": bucket.category.title, "net": bucket.net, "gross": bucket.gross,
                    "purchases": bucket.purchases, "eligible": bucket.canPlan, "hint": bucket.category.note,
                ]
            }.sorted { ($0["key"] as! String) < ($1["key"] as! String) }
            let options = Routine.example.options.map { row -> [String: Any] in
                ["key": row.id, "cost": row.cost, "max": row.maximum]
            }
            var tests = [[String: Any]]()
            for target in stride(from: 5000, through: 32000, by: 1000) {
                for pace in Pace.allCases {
                    let goal = Goal(target: target, pace: pace)
                    let plan = rollup.plan(goal)
                    let run = rollup.optimize(.example, goal: goal)!
                    let decision = try Commitment(portfolio, currency: "EUR", goal: goal)
                    let result = try decision.progress(portfolio, preview: true)
                    tests.append([
                        "difference": result.difference!, "target": target, "pace": pace.level,
                        "planned": plan.planned, "replay": plan.replay,
                        "ids": plan.steps.map(\.id), "minimum": run.trainingMinimum, "net": run.net,
                        "count": run.count,
                    ])
                }
            }
            let later = Dictionary(
                uniqueKeysWithValues: Commitment.fictionalMonth.map { ($0.key.rawValue, $0.value) })
            let example: [String: Any] = [
                "followUp": later, "categories": items, "options": options, "months": rollup.months,
                "counts": rollup.counts,
            ]
            return try JSONSerialization.data(
                withJSONObject: ["example": example, "tests": tests], options: [.sortedKeys])
        }
        static func verify() throws {
            // Drop an export containing fictional transactions into a clean session.
            let root = FileManager.default.temporaryDirectory.appendingPathComponent(
                UUID().uuidString, isDirectory: true)
            defer { try? FileManager.default.removeItem(at: root) }
            let key = SymmetricKey(size: .bits256)
            let vault = Vault(directory: root) { _ in key }
            let window = Workspace(companion: true, vault: vault)
            func finish() {
                let deadline = Date(timeIntervalSinceNow: 15)
                while window.loading && Date() < deadline {
                    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
                }
                precondition(!window.loading && window.error == nil)
            }
            let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".csv")
            defer { try? FileManager.default.removeItem(at: file) }
            let body =
                "id,date,amount,currency,merchant,kind,category\n"
                + (1...6).map {
                    "ref-\($0),2025-0\($0)-14,-35\($0).20,EUR,Local Marker,purchase,shopping"
                }.joined(separator: "\n")
            try body.write(to: file, atomically: true, encoding: .utf8)
            let server = Transport(window.share)
            var preview: (UUID, Goal)?
            server.onPreview = { id, goal in preview = (id, goal) }
            func send(_ method: String, _ params: Payload) throws -> Payload {
                let msg: Payload = ["jsonrpc": "2.0", "id": 41, "method": method, "params": params]
                return try JSONSerialization.jsonObject(
                    with: server.respond(JSONSerialization.data(withJSONObject: msg))!) as! Payload
            }
            func call() throws -> Payload {
                let a: Payload = ["target_minor": 8400, "protect": ["coffee"]]
                let result =
                    try send("tools/call", ["name": "simulate_savings", "arguments": a])["result"] as! Payload
                return result
            }
            _ = try send("initialize", ["protocolVersion": "2025-11-25"])
            var result = try call()
            precondition((result["structuredContent"] as! Payload)["source"] as? String == "fictional_demo")
            window.load(file)
            let deadline = Date(timeIntervalSinceNow: 15)
            while window.loading && Date() < deadline { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02)) }
            precondition(
                !window.loading && !window.book.isDemo && window.book.rows.count == 6 && window.data.canCompare)
            result = try call()
            precondition(result["isError"] as? Bool == true && !window.active)
            precondition(!window.canExport)
            window.grant(tools: ["recurring_costs"], minutes: 5)
            precondition(window.active && (window.expiry?.timeIntervalSinceNow ?? 999) <= 300)
            result = try call()
            precondition(result["isError"] as? Bool == true && window.share.recentReads.last?.allowed == false)
            window.revoke()
            precondition(window.share.recentReads.isEmpty)
            window.grant()
            result = try call()
            let text = String(decoding: try JSONSerialization.data(withJSONObject: result), as: UTF8.self)
            precondition(text.contains("local_import") && !text.contains("Local Marker") && !text.contains("ref-"))
            window.propose(preview!.0, preview!.1)
            precondition(window.proposal?.protect == [.travel, .sport, .coffee] && window.goal.target == 15000)
            window.update(window.proposal!)
            precondition(window.goal.target == 8400 && window.proposal == nil && !window.active)
            window.grant()
            window.correct("local marker", to: .travel)
            precondition(!window.active && window.plan.steps.isEmpty)
            window.undo()
            precondition(!window.plan.steps.isEmpty && !window.hasUndo)
            window.grant()
            window.revoke()
            result = try call()
            precondition(result["isError"] as? Bool == true)
            let first = window.portfolio.accounts[0].id
            window.grant()
            window.load(file)
            finish()
            precondition(window.pendingBook != nil && !window.active)
            window.acceptImport(first, name: "")
            precondition(window.data.duplicates == 6 && window.book.rows.count == 6)
            let other = try Importer.parse(Data(body.replacingOccurrences(of: "-35", with: "-36").utf8))
            window.stage(other)
            window.acceptImport(nil, name: "Local Wallet")
            precondition(window.book.rows.count == 12 && window.data.accountCount == 2)
            window.pin()
            precondition(window.followUp?.state == .waiting)
            window.saveLocal()
            finish()
            precondition(!window.dirty && window.version != nil)
            window.showDemo()
            precondition(window.book.isDemo && window.goal == Goal())
            window.restoreLocal()
            finish()
            precondition(!window.active && window.followUp?.state == .waiting && window.data.accountCount == 2)
            window.grant()
            let progress = try send("tools/call", ["name": "plan_progress", "arguments": Payload()])
            let output = String(decoding: try JSONSerialization.data(withJSONObject: progress), as: UTF8.self)
            precondition(
                output.contains("waiting") && !output.contains("Local Wallet") && !output.contains(first.uuidString))
            window.selectScope("EUR", first)
            precondition(!window.active && window.followUp == nil && window.data.accountCount == 1)
            window.showDemo()
            window.pin()
            window.demoFollowUp()
            precondition(window.followUp?.state == .example)
            print(
                "Workspace OK. Demo, file, denial, grant, proposal, manual accept, auto-revoke, correction, undo, revoke, reset, merge, accounts, decision, encrypted reopen, scope, progress."
            )
        }
    }
#endif
