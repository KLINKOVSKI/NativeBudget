import Foundation

@main struct NativeBudgetAudit {
    static func main() throws {
        let backup = try FinanceBackup(data: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
        func day(_ value: String) -> Date { CSVImport.walletDate(value, calendar: calendar)! }

        let wallet = backup.walletLedger(try backup.walletRows()).map(\.entry)
        let entries = wallet + backup.manualLedger()
        let ids = Set(entries.map(\.id))
        let rules = backup.state["recurring"] as! [[String: Any]]
        precondition(wallet.count == 5 && Set(wallet.map(\.id)).count == 5)
        precondition(wallet.filter { $0.cents == 3450 }.count == 2 && wallet.contains { $0.cents == -950 })
        func data(_ month: String) -> (WorkspacePeriod, [LedgerEntry], [WorkspaceOccurrence]) {
            let period = WorkspacePeriod(month: day(month), startDay: backup.periodStart, calendar: calendar)
            let ledger = entries.filter { period.contains($0.date) }
            let pending = period.days.flatMap { date in
                rules.compactMap { row -> WorkspaceOccurrence? in
                    let id = "pwa-recurring:" + (row["id"] as! String) + "/" + FinanceBackup.dateKey(date, calendar: calendar)
                    guard !ids.contains(id), SchedulePattern(pwa: row).occurs(on: date, day: row["day"] as? Int ?? 1, calendar: calendar) else { return nil }
                    let kind = EntryKind(rawValue: (row["nativeKind"] ?? row["type"]) as! String)!
                    return WorkspaceOccurrence(id: id, date: date, name: row["name"] as! String,
                        category: backup.categoryName(row["category"] as! String), kind: kind,
                        cents: Int64((FinanceBackup.number(row["amount"])! * 100).rounded()))
                }
            }
            return (period, ledger, pending)
        }
        let (period, ledger, pending) = data("2026-12-01")
        let prefs = backup.workspacePreferences()
        let totals = WorkspaceTotals(entries: ledger, pending: pending, groups: prefs.groups,
                                     income: 0, key: "2026-12", allowance: prefs.allowance?.target("2026-12"))
        precondition(period.start == day("2026-12-10") && period.end == day("2027-01-10"))
        precondition(ledger.count == 8 && pending.count == 8)
        precondition(totals.net == 129130 && totals.upcoming == 83900 && totals.upcomingIncome == 40000)
        precondition(totals.net + totals.upcomingIncome - totals.upcoming == 85230)
        precondition(MonthSummary(entries: ledger, period: period).remaining == totals.net)
        precondition(!pending.contains { $0.name == "Demo gym" || $0.name == "Demo paused subscription" })
        let next = data("2027-01-01")
        let nextTotals = WorkspaceTotals(entries: next.1, pending: next.2, groups: prefs.groups, income: 0, key: "2027-01")
        precondition(nextTotals.net + nextTotals.upcomingIncome - nextTotals.upcoming == -72500)
        precondition(PlanningMath.loan(principal: 1200, annualPercent: 0, months: 12)?.payment == 100)
        precondition(PlanningMath.projection(initial: 0, monthly: 60, annualPercent: 0, years: 1).last == 720)
        precondition(backup.projectionStartingCapital() == 2000)
        print("AUDIT PASS: demo backup, wallet CSV refunds and repeated purchases, custom period, recurring dates and posted occurrence, totals, widget summary, loan and projection")

        var chile = Calendar(identifier: .gregorian)
        chile.timeZone = TimeZone(identifier: "America/Santiago")!
        let september = CSVImport.walletDate("2026-09-01", calendar: chile)!
        let drift = WorkspacePeriod(month: september, startDay: 1, calendar: chile).days.filter { $0 != chile.startOfDay(for: $0) }
        precondition(!drift.isEmpty)
        print("AUDIT REPRODUCED: \(drift.count) September 2026 days differ from their Calendar.startOfDay key in America/Santiago")

        var malformed = FinanceBackup()
        malformed.state["manual"] = [["id":"split-audit","merchant":"Audit split","date":"2026-12-12",
            "type":"expense","amount":100,"splits":[["category":"One","amount":10]]]]
        let split = malformed.manualLedger()
        let splitBudget = WorkspaceTotals(entries: split, pending: [], groups: [], income: 0, key: "2026-12")
        precondition(split.first?.cents == 10000 && splitBudget.actualExpenses == 1000)
        print("AUDIT REPRODUCED: imported split of 10 EUR on a 100 EUR expense counts as 10 EUR in Budget")

        var excluded = LedgerEntry(merchant: "Off allowance", cents: 5000, category: "Everyday", kind: .expense)
        let includedTotal = WorkspaceTotals(entries: [excluded], pending: [], groups: [], income: 0, key: "2026-12", allowance: 20000)
        excluded.included = false
        let excludedTotal = WorkspaceTotals(entries: [excluded], pending: [], groups: [], income: 0, key: "2026-12", allowance: 20000)
        precondition(excludedTotal.remaining == includedTotal.remaining && excludedTotal.rows.map(\.actual) == includedTotal.rows.map(\.actual))
        print("AUDIT REPRODUCED: toggling everyday allowance inclusion has no effect on WorkspaceTotals")
    }
}
