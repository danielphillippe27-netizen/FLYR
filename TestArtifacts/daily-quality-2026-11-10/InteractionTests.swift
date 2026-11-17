import XCTest

final class InteractionTests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    func testSharedButtonsAndDisabledAction() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--shared"]
        app.launch()
        for (index, title) in ["Primary", "Secondary", "Destructive", "Ghost"].enumerated() {
            let button = app.buttons[title]
            XCTAssertTrue(button.waitForExistence(timeout: 5))
            XCTAssertGreaterThanOrEqual(button.frame.width + 0.01, 44)
            XCTAssertGreaterThanOrEqual(button.frame.height + 0.01, 44)
            button.tap()
            XCTAssertTrue(app.staticTexts["result"].waitForExistence(timeout: 2))
            let expected = NSPredicate(format: "label == %@", "\(title): \(index + 1)")
            expectation(for: expected, evaluatedWith: app.staticTexts["result"])
            waitForExpectations(timeout: 3)
        }
        let disabled = app.buttons["Disabled"]
        XCTAssertFalse(disabled.isEnabled)
        disabled.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertEqual(app.staticTexts["result"].label, "Ghost: 4")
    }

    func testQuickActionsDefault() throws { try checkQuickActions(large: false) }
    func testQuickActionsLargeDark() throws { try checkQuickActions(large: true) }

    private func checkQuickActions(large: Bool) throws {
        let app = XCUIApplication()
        app.launchArguments = large ? ["--large", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] : []
        app.launch()
        for (index, title) in ["Quick Start", "Networking", "Join Session"].enumerated() {
            let button = app.buttons[title]
            XCTAssertTrue(button.waitForExistence(timeout: 5))
            XCTAssertTrue(button.isHittable)
            XCTAssertGreaterThanOrEqual(button.frame.height + 0.01, 44)
            button.tap()
            XCTAssertTrue(app.staticTexts["result"].waitForExistence(timeout: 2))
            let expected = NSPredicate(format: "label == %@", "\(title): \(index + 1)")
            expectation(for: expected, evaluatedWith: app.staticTexts["result"])
            waitForExpectations(timeout: 3)
        }
        try app.performAccessibilityAudit { issue in
            print("AUDIT DETAIL: \(issue.compactDescription) \(String(describing: issue.element))")
            return false
        }
    }
}
