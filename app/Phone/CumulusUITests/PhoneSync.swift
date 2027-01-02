#if DEBUG && targetEnvironment(simulator) && CUMULUS_PHONE_LAB
import Foundation
import XCTest

/// Opt-in round trip against an ephemeral Mac fixture. No test configuration
/// is linked into the app. The test types into the same controls as a user.
@MainActor final class PhoneSync: XCTestCase {
    private struct Setup: Decodable {
        let address, publishable, recovery: String
        let closeOnPhone: Bool
    }
    private struct Delivery: Decodable { let code: String }
    private let endpoint = "http://127.0.0.1:56286"
    private enum LabError: Error { case unavailable, malformed }

    private func fetch<T: Decodable>(_ part: String, as _: T.Type) async throws -> T {
        guard let ticket = ProcessInfo.processInfo.environment["CUMULUS_PHONE_TICKET"],
            ticket.range(of: #"^[a-f0-9]{64}\z"#, options: .regularExpression) != nil,
            let url = URL(string: endpoint + "/_phone/" + part)
        else { throw LabError.unavailable }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 6
        let client = URLSession(configuration: config)
        defer { client.invalidateAndCancel() }
        var request = URLRequest(url: url)
        request.setValue(ticket, forHTTPHeaderField: "X-Cumulus-Test")
        for _ in 0..<25 {
            let (bytes, response) = try await client.data(for: request)
            guard let reply = response as? HTTPURLResponse, reply.url == url, bytes.count < 1024 else {
                throw LabError.malformed
            }
            if reply.statusCode == 200 { return try JSONDecoder().decode(T.self, from: bytes) }
            if reply.statusCode != 202 { throw LabError.unavailable }
            try await Task.sleep(for: .milliseconds(200))
        }
        throw LabError.unavailable
    }

    func testMacToPhoneAndBack() async throws {
        continueAfterFailure = false
        print("PhoneLab stage fixture")
        let setup = try await fetch("setup", as: Setup.self)
        guard setup.address.range(of: #"^test-[a-f0-9-]{36}@example\.com\z"#, options: .regularExpression) != nil,
            setup.publishable.range(of: #"^sb_publishable_[a-f0-9]{72}\z"#, options: .regularExpression) != nil,
            setup.recovery.range(of: #"^CMK1-[a-zA-Z0-9_-]{43}\z"#, options: .regularExpression) != nil
        else { throw LabError.malformed }

        let app = XCUIApplication()
        app.launchEnvironment["CUMULUS_UI_FIXTURE"] = UUID().uuidString
        app.launchEnvironment["KONTUR_PREVIEW_LANGUAGE"] = "en"
        app.launch()

        func tap(_ el: XCUIElement, line: UInt = #line) throws {
            guard el.waitForExistence(timeout: 24),
                el.wait(for: \.isEnabled, toEqual: true, timeout: 18) else {
                XCTFail("Missing or disabled control", line: line)
                throw LabError.unavailable
            }
            el.tap()
        }
        func enter(_ el: XCUIElement, _ value: String, line: UInt = #line) throws {
            guard el.waitForExistence(timeout: 24) else {
                XCTFail("Missing field", line: line)
                throw LabError.unavailable
            }
            // Wait for the new form to settle after a server check or an
            // email challenge, then type into the focused first responder.
            XCTAssertTrue(el.wait(for: \.isEnabled, toEqual: true, timeout: 18), "Disabled", line: line)
            // Wait out keyboard reflow. On smaller displays the next field
            // can be outside the visible part of the scroll view.
            if !el.wait(for: \.isHittable, toEqual: true, timeout: 4) {
                // Coordinates alone help diagnose simulator clipping without
                // logging the value of the field or a screenshot.
                if el.frame.midY.isFinite, app.frame.height.isFinite {
                    print("PhoneLab field", line, Int(el.frame.midY), Int(app.frame.height))
                }
                if el.frame.midY > app.frame.midY { app.swipeUp() }
                else { app.scrollViews.firstMatch.swipeDown() }
            }
            guard el.wait(for: \.isHittable, toEqual: true, timeout: 12) else {
                XCTFail("Field covered", line: line)
                throw LabError.unavailable
            }
            el.tap()
            el.typeText(value)
        }
        func hasMerchant(_ name: String) -> Bool {
            let item = app.descendants(matching: .any).matching(
                NSPredicate(format: "label CONTAINS %@", name)).firstMatch
            if !item.waitForExistence(timeout: 3) { app.swipeUp() }
            return item.waitForExistence(timeout: 5)
        }

        func checkDashboard(_ amount: String) throws {
            app.selectTab("Boards")
            XCTAssertTrue(app.staticTexts["Keep one limit in sight"].firstMatch.waitForExistence(timeout: 10))
            let progress = app.segmentedControls.buttons["Progress"].firstMatch
            XCTAssertTrue(progress.waitForExistence(timeout: 10))
            if !progress.isSelected { try tap(progress) }
            XCTAssertTrue(app.staticTexts["Limit €50.00"].firstMatch.waitForExistence(timeout: 10))
            let measured = app.descendants(matching: .any).matching(
                NSPredicate(format: "label CONTAINS %@", amount)).firstMatch
            XCTAssertTrue(measured.waitForExistence(timeout: 10))
        }

        print("PhoneLab stage connect")
        try tap(app.buttons["connect-existing"])
        XCTAssertTrue(app.buttons["test-connection"].waitForExistence(timeout: 24))
        // Advance via Next and dismiss the keyboard via Done before the
        // server check. The form must work without a hardware keyboard.
        try enter(app.textFields["self-url"], endpoint + "\n")
        let key = app.secureTextFields["self-key"]
        guard key.wait(for: \.isHittable, toEqual: true, timeout: 15) else { throw LabError.unavailable }
        key.typeText(setup.publishable + "\n")
        try tap(app.buttons["test-connection"])
        guard app.staticTexts["checked-server"].waitForExistence(timeout: 20) else {
            throw LabError.unavailable
        }
        try tap(app.buttons["change-server"])
        XCTAssertTrue(app.textFields["self-url"].waitForExistence(timeout: 12))
        XCTAssertFalse(app.textFields["sync-email"].exists)
        try tap(app.buttons["test-connection"])
        print("PhoneLab stage email")
        let email = app.textFields["sync-email"]
        guard email.waitForExistence(timeout: 20) else { throw LabError.unavailable }
        XCTAssertTrue(email.wait(for: \.isEnabled, toEqual: true, timeout: 20))
        XCTAssertTrue(email.wait(for: \.isHittable, toEqual: true, timeout: 20))
        email.typeText(setup.address + "\n")
        try tap(app.buttons["sync-send-email"])
        let code = try await fetch("code", as: Delivery.self).code
        guard code.range(of: #"^[0-9]{6,10}\z"#, options: .regularExpression) != nil else { throw LabError.malformed }
        let challenge = app.secureTextFields["sync-code"]
        guard challenge.waitForExistence(timeout: 20) else { throw LabError.unavailable }
        XCTAssertTrue(challenge.wait(for: \.isEnabled, toEqual: true, timeout: 20))
        XCTAssertTrue(challenge.wait(for: \.isHittable, toEqual: true, timeout: 20))
        challenge.typeText(code)
        if app.buttons["dismiss-code-keyboard"].isHittable { try tap(app.buttons["dismiss-code-keyboard"]) }
        try tap(app.buttons["Verify and connect"])
        print("PhoneLab stage decrypt")
        XCTAssertTrue(app.staticTexts["Open your workspace"].waitForExistence(timeout: 12))
        try enter(app.secureTextFields.firstMatch, setup.recovery)
        try tap(app.buttons["Open encrypted copy"])
        XCTAssertTrue(app.staticTexts["Revision 1"].waitForExistence(timeout: 12))
        try tap(app.buttons["Done"])
        app.selectTab("Month")
        XCTAssertTrue(hasMerchant("Fictional shop"))
        print("PhoneLab stage agent dashboard received")
        try checkDashboard("€12.75")

        print("PhoneLab stage entry")
        app.selectTab("Home")
        try tap(app.buttons["new-entry"])
        try enter(app.textFields["entry-amount"], "43")
        try enter(app.textFields["entry-label"], "Paper Store")
        if !app.buttons["save-entry"].isHittable { app.swipeUp() }
        try tap(app.buttons["save-entry"])
        XCTAssertTrue(app.staticTexts["Spending after refunds"].waitForExistence(timeout: 10))
        try tap(app.buttons["cloud-control"])
        print("PhoneLab stage upload")
        if !app.staticTexts["Revision 2"].waitForExistence(timeout: 8) {
            try tap(app.buttons["sync-now"])
        }
        XCTAssertTrue(app.staticTexts["Revision 2"].waitForExistence(timeout: 12))
        try tap(app.buttons["Done"])
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["Your workspace is locked."].waitForExistence(timeout: 12))
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 12))
        let unlock = app.buttons["Unlock"]
        XCTAssertTrue(unlock.waitForExistence(timeout: 12))
        XCTAssertTrue(unlock.wait(for: \.isHittable, toEqual: true, timeout: 12))
        XCTAssertTrue(unlock.isEnabled)
        unlock.press(forDuration: 0.18)
        XCTAssertTrue(app.tabBars.buttons["Month"].waitForExistence(timeout: 14))
        XCTAssertFalse(app.staticTexts["Your workspace is locked."].exists)
        app.selectTab("Month")
        XCTAssertTrue(hasMerchant("Paper Store"))
        try checkDashboard("€55.75")
        print("PhoneLab stage saved limit rechecked on device")
        if setup.closeOnPhone {
            // The disposable test host provided this flag. No app build
            // accepts a deletion command or handles the test capability.
            func reveal(_ item: XCUIElement) throws {
                for _ in 0..<4 {
                    if item.wait(for: \.isHittable, toEqual: true, timeout: 2) { return }
                    app.swipeUp()
                }
                guard item.wait(for: \.isHittable, toEqual: true, timeout: 8) else {
                    throw LabError.unavailable
                }
            }
            print("PhoneLab stage relogin")
            app.selectTab("Home")
            try tap(app.buttons["cloud-control"])
            let again = app.buttons["Sign in again"]
            try reveal(again)
            try tap(again)
            try enter(app.textFields["sync-email"], setup.address + "\n")
            try tap(app.buttons["sync-send-email"])
            let nextCode = try await fetch("renew", as: Delivery.self).code
            guard nextCode.range(of: #"^[0-9]{6,10}\z"#, options: .regularExpression) != nil else {
                throw LabError.malformed
            }
            try enter(app.secureTextFields["sync-code"], nextCode)
            let done = app.buttons["dismiss-code-keyboard"]
            if done.isHittable { try tap(done) }
            try tap(app.buttons["Verify and connect"])
            XCTAssertTrue(app.staticTexts["Revision 2"].waitForExistence(timeout: 24))
            print("PhoneLab stage cancel")
            let close = app.buttons["Delete account and data"]
            try reveal(close)
            try tap(close)
            try tap(app.alerts.buttons["Cancel"])
            XCTAssertTrue(close.waitForExistence(timeout: 10))
            try tap(app.buttons["Done"])
            app.selectTab("Month")
            XCTAssertTrue(hasMerchant("Paper Store"))
            print("PhoneLab stage erase")
            app.selectTab("Home")
            try tap(app.buttons["cloud-control"])
            try reveal(close)
            try tap(close)
            try tap(app.alerts.buttons["Confirm"])
            let welcome = app.buttons["connect-existing"]
            XCTAssertTrue(welcome.waitForExistence(timeout: 24))
            app.terminate()
            app.launch()
            XCTAssertTrue(welcome.waitForExistence(timeout: 24))
            XCTAssertFalse(app.buttons["Unlock"].exists)
            XCTAssertFalse(app.tabBars.buttons["Month"].exists)
            print("PhoneLab stage erased")
        }
        app.terminate()
        print("PhoneLab stage complete")
    }
}
#endif
