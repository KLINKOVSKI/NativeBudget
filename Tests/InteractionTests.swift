import XCTest

final class InteractionTests: XCTestCase {
    @MainActor private func launch(_ screen: String) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ChartPreview"]
        app.launchEnvironment["BUDGET_SCREEN"] = screen
        app.launch()
        return app
    }

    @MainActor private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor func testIncomeEmptyAndForecast() {
        let app = launch("stats")
        let income = app.buttons["Income"].firstMatch
        XCTAssertTrue(income.waitForExistence(timeout: 25))
        income.coordinate(withNormalizedOffset: CGVector(dx: 0.91, dy: 0.78)).tap()
        let empty = app.staticTexts["stats.empty"]
        XCTAssertTrue(empty.waitForExistence(timeout: 10))
        XCTAssertEqual(empty.label, "No income this month")
        capture("stats-income")
        let forecast = app.buttons["Cash forecast"].firstMatch
        if !forecast.isHittable { app.swipeUp() }
        XCTAssertTrue(app.buttons["Trips"].exists)
        XCTAssertTrue(app.buttons["Money flow"].exists)
        capture("destinations")
        for name in ["Trips", "Money flow"] {
            let button = app.buttons[name].firstMatch
            button.coordinate(withNormalizedOffset: CGVector(dx: 0.78, dy: 0.5)).tap()
            let sheet = app.navigationBars[name].firstMatch
            XCTAssertTrue(sheet.waitForExistence(timeout: 10))
            sheet.buttons["Done"].firstMatch.tap()
            XCTAssertTrue(sheet.waitForNonExistence(timeout: 10))
        }
        forecast.coordinate(withNormalizedOffset: CGVector(dx: 0.84, dy: 0.5)).tap()
        XCTAssertTrue(app.staticTexts["Cash forecast"].firstMatch.waitForExistence(timeout: 10))
    }

    @MainActor func testIncomeChart() {
        let app = launch("stats-paid")
        let income = app.buttons["Income"].firstMatch
        XCTAssertTrue(income.waitForExistence(timeout: 25))
        income.tap()
        let bonus = app.buttons["stats.detail.Bonus"].firstMatch
        XCTAssertTrue(bonus.waitForExistence(timeout: 10))
        let total = app.staticTexts["stats.total"].firstMatch
        XCTAssertEqual(total.label.filter(\.isNumber), "385000")
        capture("stats-paid")
        let chart = app.descendants(matching: .any)["stats.chart"].firstMatch
        XCTAssertTrue(chart.waitForExistence(timeout: 10))
        let left = chart.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.55))
        left.tap()
        XCTAssertTrue(app.buttons["stats.detail.Salary"].firstMatch.waitForExistence(timeout: 8))
        capture("stats-salary")
        left.press(forDuration: 0.2, thenDragTo: chart.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.55)))
        XCTAssertTrue(bonus.waitForExistence(timeout: 8))
        app.buttons["1Y"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["average / month"].firstMatch.waitForExistence(timeout: 10))
        capture("stats-year")
        app.buttons["1M"].firstMatch.tap()
        app.buttons["Expense"].firstMatch.tap()
        XCTAssertTrue(app.buttons["stats.detail.Groceries"].firstMatch.waitForExistence(timeout: 8))
    }

    @MainActor func testWheelAndTracking() {
        let app = launch("wheel")
        let tracking = app.buttons["Tracking"].firstMatch
        XCTAssertTrue(tracking.waitForExistence(timeout: 25))
        let center = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.464))
        let housing = app.buttons["Housing"].firstMatch
        center.withOffset(CGVector(dx: 74, dy: -13)).tap()
        XCTAssertTrue(housing.isSelected)
        center.tap()
        XCTAssertFalse(housing.isSelected)
        center.withOffset(CGVector(dx: 117, dy: -23)).tap()
        XCTAssertTrue(housing.isSelected)
        capture("wheel-selected")
        tracking.coordinate(withNormalizedOffset: CGVector(dx: 0.87, dy: 0.28)).tap()
        XCTAssertTrue(tracking.isSelected)
        capture("tracking")
    }
}
