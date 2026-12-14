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

    @MainActor private func tap(_ app: XCUIApplication, _ name: String, x: CGFloat = 0.5) {
        let control = app.buttons[name].firstMatch
        XCTAssertTrue(control.waitForExistence(timeout: 15), "Missing button: " + name)
        if x == 0.5 { control.tap() }
        else { control.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.5)).tap() }
    }

    @MainActor private func check(_ app: XCUIApplication, _ title: String, _ screenshot: String) {
        XCTAssertTrue(app.staticTexts[title].firstMatch.waitForExistence(timeout: 12), "Missing text: " + title)
        capture(screenshot)
    }

    @MainActor func testAccountSelectionAndBack() {
        let app = launch("activity")
        tap(app, "Expense", x: 0.75)
        check(app, "From which account?", "expense")
        tap(app, "Cards")
        capture("cards")
        tap(app, "List")
        tap(app, "account.pick.cash", x: 0.73)
        check(app, "For what amount?", "amount")
        tap(app, "Back")
        check(app, "From which account?", "account-return")
        tap(app, "Close")
        tap(app, "Transfer")
        check(app, "Transfer from?", "transfer")
        tap(app, "account.pick.cash")
        check(app, "For what amount?", "transfer-amount")
        let amount = app.textFields["Transfer amount"].firstMatch
        amount.tap()
        amount.typeText("5")
        tap(app, "Continue")
        check(app, "To which account?", "transfer-destination")
        tap(app, "Add an account")
        check(app, "Account name", "account")
        tap(app, "Checking")
        check(app, "What type of account?", "account-type")
        tap(app, "Continue")
        check(app, "Description", "account-description")
        tap(app, "Skip")
        check(app, "Account balance?", "account-balance")
    }

    @MainActor func testScheduleAndCategory() {
        let app = launch("activity")
        tap(app, "schedule.occurrence")
        check(app, "To confirm", "scheduled-detail")
        tap(app, "Edit recurring schedule")
        check(app, "Edit recurring item", "schedule-edit")
        tap(app, "Continue")
        check(app, "Set the schedule", "schedule-month")
        let first = app.buttons["schedule.day.1"].firstMatch
        let fifth = app.buttons["schedule.day.5"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 12))
        XCTAssertTrue(fifth.waitForExistence(timeout: 12))
        XCTAssertGreaterThanOrEqual(first.frame.minX, app.frame.minX + 8)
        XCTAssertLessThanOrEqual(fifth.frame.maxX, app.frame.maxX - 8)
        tap(app, "Weekly")
        XCTAssertTrue(app.buttons["Weekly"].firstMatch.isSelected)
        capture("schedule-week")
        tap(app, "Back")
        tap(app, "schedule.category")
        check(app, "Choose a category", "schedule-category")
    }

    @MainActor func testBudgetPagesAndCalendar() {
        let app = launch("wheel")
        tap(app, "Budget period")
        check(app, "When my month starts", "period")
        tap(app, "Cancel")
        tap(app, "page.0")
        tap(app, "Year")
        XCTAssertTrue(app.buttons["Previous year"].firstMatch.waitForExistence(timeout: 10))
        capture("year")
        tap(app, "Month")
        tap(app, "calendar.day.5", x: 0.76)
        XCTAssertTrue(app.buttons["Add a transaction"].firstMatch.waitForExistence(timeout: 12))
        capture("calendar")
        tap(app, "Add a transaction")
        XCTAssertTrue(app.buttons["Income"].firstMatch.waitForExistence(timeout: 12))
        capture("day-actions")
        tap(app, "Cancel")
        tap(app, "page.2")
        check(app, "Cash forecast", "forecast")
    }

    @MainActor func testHousingCategoryLimits() {
        let app = launch("housing-detail")
        XCTAssertTrue(app.staticTexts["Spent / allocated"].firstMatch.waitForExistence(timeout: 15))
        let row = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "Mortgage", "570"))
        XCTAssertTrue(row.firstMatch.waitForExistence(timeout: 8))
        capture("housing-limits")
        tap(app, "allocation.Mortgage", x: 0.18)
        tap(app, "Clear amount")
        let field = app.textFields["Allocation in euros"].firstMatch
        field.tap()
        field.typeText("1625")
        capture("allocation-editor")
        tap(app, "Save allocation")
        let updated = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "Mortgage", "625"))
        XCTAssertTrue(updated.firstMatch.waitForExistence(timeout: 12))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "715")).firstMatch.waitForExistence(timeout: 8))
        tap(app, "allocation.Building charges", x: 0.8)
        tap(app, "Clear amount")
        tap(app, "Cancel")
        XCTAssertTrue(app.buttons["allocation.Building charges"].firstMatch.waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["allocation.Building charges"].firstMatch.label.contains("90"))
        capture("housing-edited")
    }

    @MainActor func testWidgetSettings() {
        let app = launch("settings")
        tap(app, "Widgets")
        tap(app, "Small")
        capture("widget-small")
        tap(app, "Move Housing")
        tap(app, "Exclude from total")
        tap(app, "Wide")
        XCTAssertTrue(app.buttons["Move Housing"].firstMatch.waitForExistence(timeout: 8))
        capture("widget-wide")
        tap(app, "Save widgets")
        XCTAssertTrue(app.navigationBars["My NativeBudget"].waitForExistence(timeout: 12))
        tap(app, "Widgets")
        tap(app, "Small")
        XCTAssertTrue(app.staticTexts["shown-3"].firstMatch.waitForExistence(timeout: 8))
    }

    @MainActor func testGoalsWealthAndSettings() {
        let app = launch("activity")
        tap(app, "tab.0")
        XCTAssertTrue(app.buttons["Add a goal"].firstMatch.waitForExistence(timeout: 12))
        capture("goals")
        tap(app, "Loans")
        check(app, "A loan to pay off?", "loans")
        tap(app, "Projection")
        tap(app, "10 years")
        check(app, "WEALTH EVOLUTION", "projection")
        tap(app, "tab.4")
        tap(app, "YTD")
        capture("wealth")
        tap(app, "Settings")
        XCTAssertTrue(app.navigationBars["My NativeBudget"].waitForExistence(timeout: 12))
        capture("settings")
        tap(app, "Backups & export", x: 0.8)
        XCTAssertTrue(app.buttons["Export transaction CSV"].firstMatch.waitForExistence(timeout: 12))
        capture("backup")
        tap(app, "Done")
        XCTAssertTrue(app.buttons["Settings"].firstMatch.waitForExistence(timeout: 12))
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
