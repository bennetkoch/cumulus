import XCTest

extension XCUIApplication {
    /// Wait for the tab bar to finish presenting after a sheet or unlock.
    /// A delivered gesture alone is not evidence that the view changed.
    @MainActor func selectTab(_ name: String, file: StaticString = #filePath, line: UInt = #line) {
        let tab = tabBars.buttons[name]
        guard tab.waitForExistence(timeout: 12),
            tab.wait(for: \.isHittable, toEqual: true, timeout: 12), tab.isEnabled
        else { return XCTFail("Tab unavailable: \(name)", file: file, line: line) }
        guard !tab.isSelected else { return }
        tab.press(forDuration: 0.18)
        if !tab.wait(for: \.isSelected, toEqual: true, timeout: 5), tab.isHittable, !tab.isSelected {
            tab.press(forDuration: 0.18)
        }
        XCTAssertTrue(tab.wait(for: \.isSelected, toEqual: true, timeout: 8),
                      "Tab did not become selected: \(name)", file: file, line: line)
    }
}

/// All persistence is scoped to a fresh simulator-only fixture. No production
/// secrets, bank connectors, real email addresses or external AI calls.
@MainActor final class NativeFlows: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
        #if !targetEnvironment(simulator)
            throw XCTSkip("Run the isolated fixture on an iOS simulator.")
        #endif
    }
    func start(_ language: String = "en", capture: String? = nil, arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += arguments
        app.launchEnvironment["CUMULUS_UI_FIXTURE"] = UUID().uuidString
        app.launchEnvironment["KONTUR_PREVIEW_LANGUAGE"] = language
        app.launchEnvironment["CUMULUS_CAPTURE"] = capture
        app.launch()
        return app
    }
    func tap(_ item: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(item.waitForExistence(timeout: 12), "Control is missing", file: file, line: line)
        XCTAssertTrue(item.isEnabled, "Disabled control", file: file, line: line)
        item.tap()
    }
    func testGuideReturnAndSyncShortcut() {
        let app = start()
        tap(app.buttons["guide-start"])
        tap(app.buttons["guide-related-existing"])
        tap(app.buttons["guide-back"])
        tap(app.buttons["guide-related-server"])
        tap(app.buttons["guide-next"])
        XCTAssertTrue(app.descendants(matching: .any)["guide-link-setup"].firstMatch.waitForExistence(timeout: 8))
        tap(app.buttons["guide-back"])
        tap(app.buttons["guide-open-sync"])
        let url = app.textFields["self-url"]
        XCTAssertTrue(url.waitForExistence(timeout: 12))
        XCTAssertFalse(app.buttons["guide-next"].exists)
        XCTAssertFalse(app.staticTexts["checked-server"].exists)
    }

    func testProjectLinksStayLocalUntilSelected() {
        let app = start(capture: "month")
        tap(app.buttons["cloud-control"])
        let url = app.textFields["self-url"]
        let all = app.descendants(matching: .any)
        XCTAssertFalse(all["project-shortcuts"].firstMatch.exists)
        tap(url)
        let reference = String(repeating: "a", count: 20)
        url.typeText(reference)
        let host = all["project-preview"].firstMatch
        XCTAssertTrue(host.waitForExistence(timeout: 8))
        XCTAssertEqual(host.label, reference + ".supabase.co")
        let header = app.buttons["project-shortcuts"]
        let links = ["project-sql/new", "project-auth/templates", "project-auth/smtp"]
        XCTAssertFalse(all[links[0]].firstMatch.exists)
        tap(header)
        XCTAssertEqual(header.value as? String, "Expanded")
        for id in links {
            XCTAssertTrue(all[id].firstMatch.waitForExistence(timeout: 5), "Missing shortcut: \(id)")
        }
        tap(header)
        XCTAssertEqual(header.value as? String, "Collapsed")
        for id in links { XCTAssertFalse(all[id].firstMatch.exists) }
        XCTAssertFalse(all["checked-server"].firstMatch.exists)
        XCTAssertFalse(app.textFields["sync-email"].exists)
    }

    func testGermanWelcomeAtLargestTextSize() {
        let app = start("de", arguments: [
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"
        ])
        let brand = app.descendants(matching: .any).matching(identifier: "cumulus-brand").firstMatch
        let locale = app.buttons["locale"]
        XCTAssertTrue(brand.waitForExistence(timeout: 15))
        XCTAssertTrue(locale.waitForExistence(timeout: 8))
        // Require enlarged text and one line, with the control on its own row.
        XCTAssertGreaterThan(brand.frame.height, 40)
        XCTAssertLessThan(brand.frame.height, 95)
        XCTAssertLessThanOrEqual(brand.frame.maxY, locale.frame.minY)
        XCTAssertGreaterThanOrEqual(brand.frame.minX, app.frame.minX)
        XCTAssertLessThanOrEqual(brand.frame.maxX, app.frame.maxX)
        XCTAssertEqual(locale.value as? String, "Deutsch")
        tap(locale)
        XCTAssertTrue(app.staticTexts["No account needed for offline use."].waitForExistence(timeout: 8))
        XCTAssertEqual(app.buttons["locale"].value as? String, "English")
    }
    func testEnglishGermanCloudNavigation() {
        let app = start()
        tap(app.buttons["locale"])
        XCTAssertTrue(app.staticTexts["Offline ohne Anmeldung nutzbar."].waitForExistence(timeout: 5))
        tap(app.buttons["explore-demo"])
        tap(app.buttons["cloud-cirrus"])
        XCTAssertTrue(app.staticTexts["Alles beginnt mit einer Frage"].waitForExistence(timeout: 10))
        tap(app.buttons["locale"])
        XCTAssertTrue(app.staticTexts["Start with a question"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["copy-agent-brief"].exists)
        tap(app.buttons["review-agent-brief"])
        XCTAssertTrue(app.buttons["copy-agent-brief"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["copy-agent-brief"].isEnabled)
        tap(app.buttons["close-agent-brief"])
        app.selectTab("Home")
        tap(app.buttons["cloud-stratus"])
        XCTAssertTrue(app.staticTexts["More dinners at home"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["edit-goal"].exists)
        app.selectTab("Home")
        tap(app.buttons["cloud-nimbus"])
        XCTAssertTrue(app.staticTexts["By category"].waitForExistence(timeout: 10))
    }

    func testAgentDashboardPreviewAndSave() {
        let app = start(capture: "agent")
        let preview = app.buttons["board-example"]
        XCTAssertTrue(preview.waitForExistence(timeout: 20))
        if !preview.isHittable { app.swipeUp() }
        tap(preview)
        XCTAssertTrue(app.buttons["save-board"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["More dinners at home"].waitForExistence(timeout: 10))
        tap(app.buttons["save-board"])
        XCTAssertTrue(app.tabBars.buttons["Boards"].wait(for: \.isSelected, toEqual: true, timeout: 12))
        XCTAssertTrue(app.staticTexts["More dinners at home"].waitForExistence(timeout: 10))
        let history = app.descendants(matching: .any).matching(identifier: "board-history").firstMatch
        XCTAssertTrue(history.waitForExistence(timeout: 8))
        if !history.isHittable { app.swipeUp() }
        tap(history)
        XCTAssertTrue(app.staticTexts["October 2026"].firstMatch.waitForExistence(timeout: 8))
        let progress = app.segmentedControls.buttons["Progress"].firstMatch
        XCTAssertTrue(progress.waitForExistence(timeout: 8))
        if !progress.isHittable { app.swipeDown() }
        tap(progress)
        XCTAssertTrue(progress.wait(for: \.isSelected, toEqual: true, timeout: 8))
        XCTAssertFalse(history.exists)
        XCTAssertTrue(app.staticTexts["October 2026"].firstMatch.waitForExistence(timeout: 8))
        app.selectTab("Agents")
        XCTAssertTrue(app.buttons["agent-topic-review"].waitForExistence(timeout: 10))
        tap(app.buttons["agent-topic-review"])
        XCTAssertTrue(app.staticTexts["Savings goals are left out. Include income to review them and request an update."].waitForExistence(timeout: 10))
        let income = app.switches["Include income"].firstMatch
        XCTAssertTrue(income.waitForExistence(timeout: 8))
        if !income.isHittable { app.swipeUp() }
        income.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        XCTAssertTrue(app.switches["Request an update to this dashboard"].firstMatch.waitForExistence(timeout: 10))
        let review = app.buttons["review-agent-brief"]
        if !review.isHittable { app.swipeUp() }
        tap(review)
        XCTAssertTrue(app.buttons["copy-agent-brief"].waitForExistence(timeout: 8))
        tap(app.buttons["close-agent-brief"])
    }
    func testAccessibilityOnMainScreens() throws {
        continueAfterFailure = true
        var app = start()
        func audit() throws {
            // A row can sit behind the floating tab bar. Reveal and recheck
            // that same label separately before allowing the audit to pass.
            var deferred: [String: XCUIElement.ElementType] = [:]
            let bottom = app.tabBars.firstMatch.exists ? app.tabBars.firstMatch.frame.minY : app.frame.maxY
            // Measure color while the layout is still at its original size.
            // The remaining audits temporarily change the device's text size.
            // Synchronous queries and pixel checks inside Apple's callback can
            // exceed the audit timeout. Keep the screen still until every
            // reported element has been checked, then run the remaining audits.
            var flagged = [XCUIElement]()
            try app.performAccessibilityAudit(for: .contrast) { item in
                guard item.auditType == .contrast, let element = item.element else { return false }
                flagged.append(element)
                return true
            }
            for element in flagged {
                let snapshot = try element.snapshot()
                guard !snapshot.label.isEmpty else {
                    XCTFail("Unlabelled element failed Apple's contrast audit")
                    continue
                }
                if snapshot.frame.maxY > bottom - 32 {
                    deferred[snapshot.label] = snapshot.elementType
                } else {
                    XCTAssertTrue(LabelContrast.recheck(element), "Unconfirmed contrast: \(snapshot.label)")
                }
            }
            try app.performAccessibilityAudit(for: .all.subtracting(.contrast))
            if !deferred.isEmpty {
                // XCTest's app.swipeUp() starts in the centre. On the Month
                // screen a horizontal picker can capture that gesture. Drag
                // through the rows, holding at the end to prevent overscroll.
                func revealRows() {
                    let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.38, dy: 0.76))
                    let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.38, dy: 0.45))
                    start.press(forDuration: 0.08, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.35)
                }
                revealRows()
                for (label, kind) in deferred.sorted(by: { $0.key < $1.key }) {
                    let candidate = app.descendants(matching: kind).matching(
                        NSPredicate(format: "label == %@", label))
                    XCTAssertEqual(candidate.count, 1, "Ambiguous label below tab bar")
                    let node = candidate.firstMatch
                    guard node.exists else {
                        XCTFail("Missing row after scrolling")
                        continue
                    }
                    if node.frame.maxY >= bottom - 32 { revealRows() }
                    XCTAssertGreaterThan(node.frame.minY, app.frame.minY)
                    XCTAssertLessThan(node.frame.maxY, bottom)
                    XCTAssertTrue(LabelContrast.recheck(node), "Unconfirmed contrast after scrolling")
                }
                app.swipeDown()
            }
        }
        XCTAssertTrue(app.buttons["explore-demo"].waitForExistence(timeout: 15))
        try audit()
        // The text-size audit mutates the presentation. Start a fresh fixture
        // for the main tabs. Real navigation from welcome is covered above.
        app.terminate()
        app = start(capture: "overview")
        XCTAssertTrue(app.buttons["cloud-cirrus"].waitForExistence(timeout: 24))
        try audit()
        for (page, heading) in [
            ("Month", "By category"), ("Boards", "More dinners at home"),
            ("Agents", "Start with a question"), ("Data", "Sample workspace"),
        ] {
            app.selectTab(page)
            XCTAssertTrue(app.staticTexts[heading].waitForExistence(timeout: 8))
            try audit()
        }
        // Cover the explicit route in Data as well as the header shortcut
        // exercised on Month. The type audit may have scrolled the header
        // out of view, while the connection row is part of this page.
        let manage = app.buttons["Manage connection"]
        XCTAssertTrue(manage.waitForExistence(timeout: 12))
        if !manage.isHittable { app.swipeUp() }
        XCTAssertTrue(manage.isHittable)
        manage.press(forDuration: 0.18)
        guard app.buttons["test-connection"].waitForExistence(timeout: 12) else {
            return XCTFail("Connection settings did not open from Data")
        }
        XCTAssertTrue(app.descendants(matching: .any)["server-guide"].firstMatch.exists)
        XCTAssertTrue(app.buttons["import-setup"].exists)
        XCTAssertEqual(app.textFields["self-url"].label, "Project URL or ID")
        XCTAssertEqual(app.secureTextFields["self-key"].label, "Publishable key")
        XCTAssertFalse(app.buttons["Cumulus Cloud"].exists)
        try audit()
    }
    func testMonthAndConnectionGuard() {
        let app = start("de", capture: "month")
        tap(app.buttons["pick-2026-10"])
        XCTAssertTrue(app.buttons["pick-2026-10"].isSelected)
        tap(app.buttons["cloud-control"])
        XCTAssertTrue(app.buttons["import-setup"].waitForExistence(timeout: 12))
        XCTAssertEqual(app.buttons["import-setup"].label, "Einrichtungsdatei öffnen")
        tap(app.buttons["test-connection"])
        XCTAssertTrue(app.descendants(matching: .any)["sync-warning"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.textFields["sync-email"].exists)
        tap(app.buttons["Fertig"])
        app.selectTab("Daten")
        XCTAssertTrue(app.staticTexts["Beispielbereich"].waitForExistence(timeout: 5))
    }
    func testOfflineEntryLockAndReopen() {
        let app = start()
        tap(app.buttons["new-personal"])
        tap(app.buttons["create-offline"])
        tap(app.buttons["new-entry"])
        let amount = app.textFields["entry-amount"]
        tap(amount)
        amount.typeText("43")
        let label = app.textFields["entry-label"]
        tap(label)
        label.typeText("Paper Store")
        if !app.buttons["save-entry"].isHittable { app.swipeUp() }
        tap(app.buttons["save-entry"])
        XCTAssertTrue(app.staticTexts["Spending after refunds"].waitForExistence(timeout: 8))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["Your workspace is locked."].waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["Paper Store"].exists)
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 12))
        let unlock = app.buttons["Unlock"]
        XCTAssertTrue(unlock.waitForExistence(timeout: 12))
        XCTAssertTrue(unlock.wait(for: \.isHittable, toEqual: true, timeout: 12))
        XCTAssertTrue(unlock.isEnabled)
        unlock.press(forDuration: 0.18)
        XCTAssertTrue(app.buttons["new-entry"].waitForExistence(timeout: 14))
        XCTAssertFalse(app.staticTexts["Your workspace is locked."].exists)
        app.selectTab("Month")
        let merchant = app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS %@", "Paper Store")
        ).firstMatch
        if !merchant.exists { app.swipeUp() }
        XCTAssertTrue(merchant.waitForExistence(timeout: 5))
        app.selectTab("Data")
        let count = app.staticTexts["workspace-count"]
        XCTAssertTrue(count.waitForExistence(timeout: 10))
        XCTAssertEqual(count.label, "1 account · 1 entry")
        tap(app.buttons["Export and backup"])
        tap(app.buttons["Journal"])
        let save = app.buttons["journal-save"]
        XCTAssertTrue(save.waitForExistence(timeout: 6))
        XCTAssertFalse(save.isEnabled)
        tap(app.buttons["journal-account"])
        tap(app.buttons["Personal · EUR"])
        XCTAssertTrue(app.staticTexts["journal-count"].waitForExistence(timeout: 6))
        XCTAssertEqual(app.staticTexts["journal-count"].label, "1 entry · EUR")
        // The menu selection has inserted a new row above this button.
        // Wait for the updated control and test the actual tap target.
        XCTAssertTrue(save.isEnabled && save.isHittable)
        save.press(forDuration: 0.18)
        let warning = app.alerts.firstMatch
        XCTAssertTrue(warning.buttons["Save an unencrypted file"].waitForExistence(timeout: 12))
        tap(warning.buttons["Cancel"])
        let closed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: warning)
        XCTAssertEqual(XCTWaiter.wait(for: [closed], timeout: 8), .completed)
        XCTAssertTrue(save.isEnabled)
        tap(app.buttons["Done"])
        tap(app.buttons["Lock Cumulus"])
        XCTAssertTrue(app.staticTexts["Your workspace is locked."].waitForExistence(timeout: 5))
    }
}
