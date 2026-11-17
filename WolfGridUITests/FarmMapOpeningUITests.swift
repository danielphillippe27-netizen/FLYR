import XCTest
import CoreLocation

/// Opening checks plus an explicitly selected session walkthrough with cleanup.
final class FarmMapOpeningUITests: XCTestCase {
    @MainActor
    func testInspectSessionReadiness() {
        let app = XCUIApplication()
        app.launchEnvironment["WOLFGRID_OPENING_TEST"] = "1"
        app.launch()
        _ = app.buttons["More"].firstMatch.waitForExistence(timeout: 30)
        print("SESSION_READINESS_UI\n" + app.debugDescription)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Session readiness"
        shot.lifetime = .keepAlways
        add(shot)
    }

    override func tearDown() async throws {
        await MainActor.run { XCUIDevice.shared.location = nil }
    }

    @MainActor
    func testBowmanvilleSessionInteraction() throws {
        XCUIDevice.shared.location = XCUILocation(location: CLLocation(latitude: 43.93526076, longitude: -78.684040457))
        defer { XCUIDevice.shared.location = nil }
        try openFarm(expectedNetwork: "online", sessionInteraction: true)
    }

    @MainActor
    func testBowmanvilleOnlineOpening() throws { try openFarm(expectedNetwork: "online") }

    @MainActor
    func testLakelandsOnlineOpening() throws { try openFarm(expectedNetwork: "online", campaign: true) }

    @MainActor
    func testLakelandsOfflineOpening() throws { try offlineOpening(campaign: true) }

    @MainActor
    func testBowmanvilleOfflineOpening() throws { try offlineOpening(campaign: false) }

    @MainActor
    private func offlineOpening(campaign: Bool) throws {
        // Verify the development signature online before the cold offline launch.
        let verifiedApp = XCUIApplication()
        verifiedApp.launchEnvironment["WOLFGRID_OPENING_TEST"] = "1"
        verifiedApp.launchEnvironment["WOLFGRID_OPENING_MIN_NUMBERS"] = "100"
        verifiedApp.launch()
        try require(verifiedApp.buttons["More"].firstMatch.waitForExistence(timeout: 30),
            "Signed-in navigation was unavailable before changing connectivity.")
        verifiedApp.terminate()
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        settings.launch()
        settingsRoot(settings)
        let airplane = settings.switches["Airplane Mode"]
        XCTAssertTrue(airplane.waitForExistence(timeout: 10))
        let originalAirplane = switchIsOn(airplane)
        let originalWiFi = setWiFi(settings, enabled: false)
        if !originalAirplane { tapSwitch(airplane) }
        // iOS can remember Wi-Fi as enabled in airplane mode. Disable it
        // after the airplane transition as well, so this is truly offline.
        _ = setWiFi(settings, enabled: false)
        defer {
            settings.activate()
            settingsRoot(settings)
            if (switchIsOn(settings.switches["Airplane Mode"])) != originalAirplane {
                tapSwitch(settings.switches["Airplane Mode"])
            }
            _ = setWiFi(settings, enabled: originalWiFi, returnToRoot: false)
            XCUIApplication().activate()
        }
        XCTAssertTrue(switchIsOn(settings.switches["Airplane Mode"]))
        try openFarm(expectedNetwork: "offline", campaign: campaign)
    }

    @MainActor
    func testRestorePhoneConnectivity() {
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        settings.launch()
        settingsRoot(settings)
        let airplane = settings.switches["Airplane Mode"]
        if switchIsOn(airplane) { tapSwitch(airplane) }
        _ = setWiFi(settings, enabled: true, returnToRoot: false)
        XCUIApplication().activate()
    }

    private enum OpeningFailure: Error { case unavailable(String) }
    private func require(_ condition: Bool, _ message: @autoclosure () -> String) throws {
        if !condition { throw OpeningFailure.unavailable(message()) }
    }

    @MainActor
    private func tapSwitch(_ toggle: XCUIElement) {
        // Settings exposes the whole row as the switch on recent iOS.
        // Tap the actual control at the trailing edge of that row.
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
    }

    @MainActor
    private func switchIsOn(_ toggle: XCUIElement) -> Bool {
        let value = String(describing: toggle.value ?? "nil").lowercased()
        print("RADIO_SWITCH label=\(toggle.label) value=\(value)")
        return ["1", "true", "on"].contains(value)
    }

    @MainActor
    private func settingsRoot(_ settings: XCUIApplication) {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let banner = springboard.descendants(matching: .any).matching(identifier: "NotificationShortLookView").firstMatch
        if banner.exists { banner.swipeUp() }
        if springboard.alerts.buttons["Cancel"].firstMatch.exists {
            springboard.alerts.buttons["Cancel"].firstMatch.tap()
        }
        if settings.alerts.buttons["Cancel"].firstMatch.exists {
            settings.alerts.buttons["Cancel"].firstMatch.tap()
        }
        for _ in 0..<8 {
            if settings.switches["Airplane Mode"].exists { return }
            let back = settings.navigationBars.buttons.element(boundBy: 0)
            guard back.exists else { return }
            back.tap()
        }
    }

    @MainActor
    private func setWiFi(_ settings: XCUIApplication, enabled: Bool, returnToRoot: Bool = true) -> Bool {
        settingsRoot(settings)
        settings.staticTexts["Wi-Fi"].firstMatch.tap()
        let toggle = settings.switches["Wi-Fi"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        let original = switchIsOn(toggle)
        if original != enabled { tapSwitch(toggle) }
        XCTAssertEqual(switchIsOn(toggle), enabled, "Wi-Fi switch did not reach requested state")
        // Reconnecting can deliver notification banners over the Back button.
        // Recovery callers can leave this page and reactivate the app directly.
        if returnToRoot { settingsRoot(settings) }
        return original
    }

    @MainActor
    private func openFarm(expectedNetwork: String, campaign: Bool = false, sessionInteraction: Bool = false) throws {
        continueAfterFailure = true
        addUIInterruptionMonitor(withDescription: "Dismiss notification banners during opening checks") { interruption in
            guard interruption.identifier == "NotificationShortLookView" else { return false }
            interruption.swipeUp()
            return true
        }
        let minimumNumberLabels = campaign ? 20 : 100
        let app = XCUIApplication()
        app.launchEnvironment["WOLFGRID_OPENING_TEST"] = "1"
        app.launchEnvironment["WOLFGRID_OPENING_MIN_NUMBERS"] = String(minimumNumberLabels)
        app.launch()
        let more = app.buttons["More"].firstMatch
        try require(more.waitForExistence(timeout: 30), "Use an already signed-in device.")
        let detailSeconds: Double
        let started: TimeInterval
        if campaign {
            let home = app.buttons["Home"].firstMatch
            if home.exists { home.tap() }
            let campaigns = app.buttons["Campaigns"].firstMatch
            for _ in 0..<7 {
                if campaigns.exists && campaigns.isHittable { break }
                app.swipeUp()
            }
            try require(campaigns.waitForExistence(timeout: 15), app.debugDescription)
            campaigns.tap()
            let row = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[cd] %@", "lakeland")).firstMatch
            for _ in 0..<8 {
                if row.exists && row.isHittable { break }
                app.swipeUp()
            }
            try require(row.waitForExistence(timeout: 20), app.debugDescription)
            let detailStarted = ProcessInfo.processInfo.systemUptime
            row.tap()
            let area = app.staticTexts["Campaign Area"].firstMatch
            for _ in 0..<5 {
                if area.exists && area.isHittable { break }
                app.swipeUp()
            }
            try require(area.waitForExistence(timeout: 20), app.debugDescription)
            detailSeconds = ProcessInfo.processInfo.systemUptime - detailStarted
            started = ProcessInfo.processInfo.systemUptime
            area.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .withOffset(CGVector(dx: 100, dy: 100)).tap()
        } else {
            // Home has another More-labelled control; target the observed tab-bar position.
            let tabs = app.buttons.matching(NSPredicate(format: "label == %@", "More"))
            let ready = NSPredicate { _, _ in tabs.allElementsBoundByIndex.contains { $0.isHittable && $0.frame.minY > 700 } }
            try require(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: ready, object: nil)], timeout: 30) == .completed, app.debugDescription)
            tabs.allElementsBoundByIndex.last(where: { $0.isHittable && $0.frame.minY > 700 })?.tap()
            let farmLink = app.buttons["Farm"].firstMatch
            for _ in 0..<5 {
                if farmLink.exists && farmLink.isHittable { break }
                app.swipeUp()
            }
            try require(farmLink.waitForExistence(timeout: 15), app.debugDescription)
            farmLink.tap()
            let farm = app.staticTexts["Bowmanville Farm"].firstMatch
            try require(farm.waitForExistence(timeout: 30), app.debugDescription)
            let detailStarted = ProcessInfo.processInfo.systemUptime
            farm.tap()
            let open = app.buttons["Open farm area map"].firstMatch
            try require(open.waitForExistence(timeout: 30), app.debugDescription)
            detailSeconds = ProcessInfo.processInfo.systemUptime - detailStarted
            started = ProcessInfo.processInfo.systemUptime
            open.tap()
        }
        let status = app.descendants(matching: .any).matching(identifier: "campaign.map.status").firstMatch
        try require(status.waitForExistence(timeout: 30), app.debugDescription)
        try require(NSPredicate(format: "value == %@", "ready-\(expectedNetwork)")
            .evaluate(with: status) || XCTWaiter.wait(for: [XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "value == %@", "ready-\(expectedNetwork)"), object: status)], timeout: 60) == .completed,
            "Expected rendered buildings in \(expectedNetwork) mode; status=\(String(describing: status.value))")
        let numbers = app.descendants(matching: .any).matching(identifier: "campaign.map.address-number-count").firstMatch
        let hasNumbers = NSPredicate { _, _ in Int(numbers.value as? String ?? "0") ?? 0 >= minimumNumberLabels }
        try require((numbers.exists || numbers.waitForExistence(timeout: 10)) &&
            (hasNumbers.evaluate(with: numbers) || XCTWaiter.wait(for: [
                XCTNSPredicateExpectation(predicate: hasNumbers, object: numbers)
            ], timeout: 15) == .completed), "No rendered house-number labels in \(expectedNetwork) mode")
        print("FARM_LABELS network=\(expectedNetwork) rendered=\(numbers.value ?? "nil")")
        let automationSeconds = ProcessInfo.processInfo.systemUptime - started
        let nativeTime = app.descendants(matching: .any).matching(identifier: "campaign.map.opening-ms").firstMatch
        let measured = NSPredicate { _, _ in (Int(nativeTime.value as? String ?? "-1") ?? -1) >= 0 }
        try require(nativeTime.waitForExistence(timeout: 5) &&
            (measured.evaluate(with: nativeTime) || XCTWaiter.wait(for: [
                XCTNSPredicateExpectation(predicate: measured, object: nativeTime)
            ], timeout: 10) == .completed), "Missing in-app tap-to-render measurement")
        let seconds = Double(Int(nativeTime.value as? String ?? "-1") ?? -1) / 1000
        let mapName = campaign ? "lakeland" : "Bowmanville"
        let result = "FARM_OPEN map=\(mapName) network=\(expectedNetwork) detail_seconds=\(detailSeconds) map_seconds=\(seconds) automation_seconds=\(automationSeconds)"
        print(result)
        XCTAssertLessThan(seconds, 5, "Farm opening with rendered numbers must be usable in under five seconds")
        let attachment = XCTAttachment(string: result)
        attachment.name = "\(mapName) \(expectedNetwork) opening"
        attachment.lifetime = .keepAlways
        add(attachment)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "\(mapName) ready \(expectedNetwork)"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        if sessionInteraction {
            try exerciseSession(app)
            return
        }
        // Check fresh map tiles beyond the opening viewport while the radios
        // remain in the requested state. These gestures do not edit the farm.
        for sample in 1...3 {
            app.coordinate(withNormalizedOffset: CGVector(dx: campaign ? 0.6 : 0.72, dy: 0.4))
                .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: campaign ? 0.45 : 0.3, dy: 0.4)))
            try require(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: hasNumbers, object: numbers)], timeout: 15) == .completed,
                "No rendered house numbers after pan \(sample) in \(expectedNetwork) mode")
            print("FARM_LABELS network=\(expectedNetwork) pan=\(sample) rendered=\(numbers.value ?? "nil")")
            let moved = XCTAttachment(screenshot: app.screenshot())
            moved.name = "\(mapName) \(expectedNetwork) pan \(sample)"
            moved.lifetime = .keepAlways
            add(moved)
        }
    }
    @MainActor
    private func exerciseSession(_ app: XCUIApplication) throws {
        continueAfterFailure = true
        let start = app.buttons["Start"].firstMatch
        try require(start.waitForExistence(timeout: 10), "No Start control; do not disturb an existing session.\n" + app.debugDescription)
        XCUIDevice.shared.location = XCUILocation(location: CLLocation(latitude: 43.93526076, longitude: -78.684040457))
        let started = ProcessInfo.processInfo.systemUptime
        start.tap()
        let gps = app.alerts.buttons["Start with GPS Off"]
        if gps.waitForExistence(timeout: 2) { gps.tap() }
        let end = app.buttons["End"].firstMatch
        try require(end.waitForExistence(timeout: 40), "Session did not activate.\n" + app.debugDescription)
        let elapsed = ProcessInfo.processInfo.systemUptime - started
        print("SESSION_PHONE start_automation_seconds=\(elapsed)")
        // Only finish the session created by this test. Never record home outcomes.
        defer {
            let cancel = app.buttons["Cancel"].firstMatch
            if cancel.exists && cancel.isHittable { cancel.tap() }
            let close = app.buttons["Close address card"].firstMatch
            if close.exists { close.tap() }
            if let visibleEnd = app.buttons.matching(identifier: "End").allElementsBoundByIndex.first(where: { $0.isHittable }) {
                visibleEnd.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)).tap()
                let confirm = app.alerts["Are you sure?"].buttons["End"]
                if confirm.waitForExistence(timeout: 5) { confirm.tap() }
                let summary = app.buttons["Close"].firstMatch
                if summary.waitForExistence(timeout: 20) { summary.tap() }
                print("SESSION_PHONE cleanup_ui\n" + app.debugDescription)
            }
        }
        let notNow = app.alerts.buttons["Not Now"]
        if notNow.exists { notNow.tap() }
        for sample in 1...3 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.42))
                .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.42)))
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.42))
                .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.42)))
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "Active session pan \(sample)"
            shot.lifetime = .keepAlways
            add(shot)
        }
        var selected = false
        for point in [CGVector(dx: 0.5, dy: 0.45), CGVector(dx: 0.4, dy: 0.4),
                      CGVector(dx: 0.6, dy: 0.5), CGVector(dx: 0.3, dy: 0.55)] {
            let tapStarted = ProcessInfo.processInfo.systemUptime
            app.coordinate(withNormalizedOffset: point).tap()
            let quick = app.buttons["Edit address"].firstMatch
            let close = app.buttons["Close address card"].firstMatch
            let selection = NSPredicate { _, _ in quick.exists || close.exists }
            if XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: selection, object: nil)], timeout: 4) == .completed {
                print("SESSION_PHONE house_selection_automation_seconds=\(ProcessInfo.processInfo.systemUptime - tapStarted)")
                if quick.exists && !close.exists {
                    // The map backdrop opens the detail card without saving an outcome.
                    app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.5)).tap()
                }
                selected = close.waitForExistence(timeout: 10)
                let shot = XCTAttachment(screenshot: app.screenshot())
                shot.name = "Active session house card"
                shot.lifetime = .keepAlways
                add(shot)
                if selected { close.tap() }
                break
            }
            let cancel = app.buttons["Cancel"].firstMatch
            if cancel.exists && cancel.isHittable { cancel.tap() }
            if app.sheets.count > 0 || app.alerts.count > 0 { break }
        }
        print("SESSION_PHONE interaction_ui\n" + app.debugDescription)
        try require(selected, "No house card was verified; inspect screenshots rather than reporting a false pass.")
    }

}
