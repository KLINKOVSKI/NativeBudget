import Foundation

@main struct CoreTests {
    // All fixture transactions, merchants, dates and amounts are synthetic.
    static func testCategoryEdits() throws {
        let key = "2026-7"
        let shared = WorkspaceGroup(name: "Housing", kind: .expense, categories: ["Mortgage", "Building charges"],
                                    colorIndex: 1, targets: ["2026-6": 166000, "2026-10": 181000])
        let first = shared.allocating(157000, to: "Mortgage", key: key)
        precondition(first.target(key) == 166000 && first.target("2026-6") == 166000)
        let filled = first.allocating(9000, to: "Building charges", key: key)
        let changed = filled.allocating(161025, to: "Mortgage", key: key)
        precondition(changed.target(key) == 170025 && changed.target("2026-8") == 170025)
        precondition(changed.target("2026-10") == 181000)
        let rows = changed.categoryProgress(key: key, entries: [], pending: [])
        precondition(rows.map(\.allocated) == [161025, 9000])
        precondition(changed.allocating(0, to: "Mortgage", key: key).target(key) == 9000)
        precondition(changed.allocating(-1, to: "Mortgage", key: key) == changed)
        let single = WorkspaceGroup(name: "Food", kind: .expense, categories: ["Food"], colorIndex: 0,
                                    targets: ["2026-07": 40000])
        let reduced = single.allocating(35000, to: "Food", key: key)
        precondition(reduced.target("2026-07") == 35000 && reduced.target("2026-8") == 35000)
        var prefs = WorkspacePreferences()
        prefs.groups = [changed, reduced]
        let data = try JSONEncoder().encode(prefs)
        let saved = try JSONDecoder().decode(WorkspacePreferences.self, from: data)
        precondition(saved.groups == prefs.groups)
        var backup = FinanceBackup()
        backup.exportWorkspace(saved)
        let reopened = try FinanceBackup(data: backup.encoded()).workspacePreferences()
        let food = reopened.groups.first { $0.name == "Food" }!
        precondition(food.categoryProgress(key: key, entries: [], pending: []).first?.allocated == 35000)
        precondition(food.allocating(32000, to: "Food", key: key).target(key) == 32000)
        let housing = reopened.groups.first { $0.name == "Housing" }!
        precondition(housing.target(key) == 170025)
        let edited = housing.allocating(9500, to: "Building charges", key: key)
        precondition(edited.target(key) == 170525 && edited.target("2026-8") == 170525)
        let totals = WorkspaceTotals(entries: [], pending: [], groups: [edited], income: 0, key: key)
        let options = WidgetSpending.options(totals, groups: [edited], key: key)
        precondition(totals.spendingLimit == 170525 && options.first?.planned == 170525)
        print("PASS: direct allocation edits, shared budgets, monthly inheritance, backup and widget limits")
    }

    static func testHousingDetail() {
        let key = "2026-12"
        var housing = WorkspaceGroup(name: "Housing", kind: .expense,
            categories: ["Mortgage", "Building charges"], colorIndex: 0, items: [
                .init(id: "m", name: "Mortgage", category: "Mortgage", base: 140000, targets: ["2026-11": 157000]),
                .init(id: "b", name: "Building charges", category: "Building charges", base: 9000, targets: [:])
            ])
        let due = WorkspaceOccurrence(id: "m1", date: Date(), name: "Mortgage", category: "Mortgage", kind: .expense, cents: 157000)
        var payment = LedgerEntry(id: "m1", merchant: "Bank", cents: 157000, category: "mortgage", kind: .expense, source: "recurring")
        let unpaid = housing.categoryProgress(key: key, entries: [], pending: [due])
        precondition(unpaid[0].spent == 0 && unpaid[0].allocated == 157000 && unpaid[1].allocated == 9000)
        precondition(unpaid[0].displayAmount == Money.format(0) + " / " + Money.format(157000))
        let paid = housing.categoryProgress(key: key, entries: [payment], pending: [])
        precondition(paid[0].spent == 157000 && paid[0].allocated == 157000)
        housing.items = nil
        housing.targets[key] = 166000
        let fallback = housing.categoryProgress(key: key, entries: [], pending: [due])
        precondition(fallback[0].allocated == 157000 && fallback[1].allocated == nil)
        precondition(housing.categoryProgress(key: key, entries: [payment], pending: [])[0].allocated == 157000)
        payment.source = "manual"
        payment.splits = [.init(category: "Building charges", subcategory: "", cents: 4000),
                          .init(category: "Food", subcategory: "", cents: 153000)]
        let refund = LedgerEntry(merchant: "Refund", cents: -500, category: "Building charges", kind: .expense)
        let split = housing.categoryProgress(key: key, entries: [payment, refund], pending: [])
        precondition(split[1].spent == 3500 && split[0].spent == 0)
        housing.categories = ["Mortgage"]
        precondition(housing.categoryProgress(key: key, entries: [], pending: [])[0].allocated == 166000)
        print("PASS: Housing category allocations, unpaid and paid commitments, group limits, splits and refunds")
    }

    static func testWidgetChoices() throws {
        let names = ["Food", "Dining", "Travel", "Fun", "Shopping", "Health", "Gifts", "Mortgage"]
        let limits: [Int64] = [35000, 10000, 15000, 10000, 15000, 10000, 5000, 157000]
        let amounts: [Int64] = [21000, 12000, 9000, 8000, 5000, 4000, 3000, 157000]
        let groups = names.indices.map { i in
            WorkspaceGroup(name: names[i], kind: .expense, categories: [names[i]], colorIndex: i,
                           targets: ["2026-6": limits[i]])
        }
        var ledger = names.indices.map { i in
            LedgerEntry(merchant: "Private merchant", cents: amounts[i], category: names[i], kind: .expense)
        }
        ledger.append(LedgerEntry(merchant: "Income", cents: 370000, category: "Pay", kind: .income))
        let due = WorkspaceOccurrence(id: "future", date: Date(), name: "Pending", category: "Food", kind: .expense, cents: 50000)
        let totals = WorkspaceTotals(entries: ledger, pending: [due], groups: groups, income: 370000, key: "2026-7")
        let options = WidgetSpending.options(totals, groups: groups, key: "2026-7")
        let ids = options.map(\.id)
        let wide = WidgetChoices(shown: Array(ids.prefix(4)), excluded: [ids[7]])
        let small = WidgetChoices(shown: [ids[2], ids[0]], excluded: [ids[1]])
        let report = WidgetReport(period: .init(month: Date(), startDay: 1), totals: totals, options: options,
                                  choices: .init(small: small, wide: wide), theme: "Dark")
        precondition(report.wide.total.spent == 62000 && report.wide.total.limit == 100000)
        precondition(report.wide.rows.map(\.name) == ["Food", "Dining", "Travel", "Fun", "Other"])
        precondition(report.wide.rows.last?.spent == 12000 && report.wide.rows.last?.limit == 30000)
        precondition(report.wide.rows[1].ratio == 1.2 && report.wide.rows[0].ratio == 0.6)
        precondition(report.small.rows.map(\.name) == ["Travel", "Food", "Other"])
        precondition(report.small.total.spent == 207000 && report.small.total.limit == 247000)
        let data = try JSONEncoder().encode(report)
        let decoded = try JSONDecoder().decode(WidgetReport.self, from: data)
        precondition(decoded == report && decoded.theme == "Dark")
        precondition(!String(decoding: data, as: UTF8.self).contains("Private merchant"))
        print("PASS: independent widget choices, limits, exclusions, Other, private summary and theme")
    }

    static func testSpendingPlan() {
        let groceries = WorkspaceGroup(name: "Groceries", kind: .expense, categories: ["Groceries"],
                                       colorIndex: 1, targets: ["2026-11": 35000])
        let item = WorkspaceOccurrence(id: "daily", date: Date(), name: "Test", category: "Groceries",
                                       kind: .expense, cents: 1129)
        let saving = WorkspaceOccurrence(id: "save", date: Date(), name: "Reserve", category: "Savings",
                                         kind: .savings, cents: 5000)
        let expense = LedgerEntry(merchant: "Example", cents: 2000, category: "Groceries", kind: .expense)
        let refund = LedgerEntry(merchant: "Example", cents: -500, category: "Groceries", kind: .expense)
        let posted = LedgerEntry(id: item.id, merchant: item.name, cents: item.cents, category: item.category,
                                 kind: .expense, source: "recurring")
        let before = WorkspaceTotals(entries: [expense, refund], pending: [item, saving], groups: [groceries],
                                     income: 100000, key: "2026-12")
        let after = WorkspaceTotals(entries: [expense, refund, posted], pending: [saving], groups: [groceries],
                                    income: 120000, key: "2026-12")
        precondition(before.spendingLimit == 35000 && before.spendingLeft == 32371)
        precondition(after.spendingLeft == before.spendingLeft && after.scheduledExpenses == 0)
        precondition(after.plannedExpenses == 35000 && after.actualExpenses == 2629)
        let cal = Calendar(identifier: .gregorian)
        let march = cal.date(from: DateComponents(year: 2028, month: 3, day: 12))!
        let period = WorkspacePeriod.active(at: march, startDay: 31, calendar: cal)
        precondition(cal.component(.day, from: period.start) == 29 && period.contains(march))
        let report = WidgetReport(period: period, totals: before)
        let encoded = try! JSONEncoder().encode(report)
        let decoded = try! JSONDecoder().decode(WidgetReport.self, from: encoded)
        precondition(decoded == report && decoded.contains(period.start) && !decoded.contains(period.end))
        precondition(decoded.left == 32371 && decoded.spent == 1500 && decoded.due == 1129)
        precondition(decoded.income == 0 && !String(decoding: encoded, as: UTF8.self).contains("Groceries"))
        print("PASS: private widget totals, refunds and budget rollover")
        let rest = WorkspaceGroup(name: "Other", kind: .expense, categories: ["Bills"],
                                  colorIndex: 2, targets: ["2026-12": 193214])
        let due = WorkspaceOccurrence(id: "bills", date: Date(), name: "Bills", category: "Bills",
                                      kind: .expense, cents: 24923)
        let sample = WorkspaceTotals(entries: [expense, posted], pending: [due], groups: [groceries, rest],
                                     income: 370000, key: "2026-12")
        precondition(sample.spendingLeft == 200162 && sample.unallocated == 141786)
        let empty = WorkspaceTotals(entries: [], pending: [], groups: [], income: 0, key: "2026-12")
        precondition(empty.spendingLeft == 0)
        let unplanned = WorkspaceTotals(entries: [expense], pending: [saving], groups: [], income: 100000, key: "2026-12")
        precondition(unplanned.spendingLeft == 93000)
        let fresh = MerchantHistory()
        precondition(fresh.suggestion(for: " Carrefour ", kind: .expense) == "Groceries")
        precondition(fresh.suggestion(for: "Spotify", kind: .income) == nil)
        precondition(fresh.matches("netf", kind: .expense) == ["Netflix"])
        let custom = LedgerEntry(merchant: "Carrefour", cents: 500, category: "Travel", kind: .expense)
        precondition(MerchantHistory(entries: [custom]).suggestion(for: "carrefour", kind: .expense) == "Travel")
        let selected = CategoryCatalog.sections(for: .expense, groups: [], current: "Groceries")
        precondition(selected.first?.categories == ["Groceries"])
        precondition(selected.flatMap(\.categories).filter { $0 == "Groceries" }.count == 1)
    }

    static func testAccounts() {
        let state: [String: Any] = [
            "accounts": [["id": "cash", "start": "2026-01", "opening": 100],
                         ["id": "fund", "start": "2026-01", "opening": 0, "nativeType": "Savings"]],
            "transfers": [["from": "cash", "to": "fund", "amount": 50, "date": "2026-01-05"]]
        ]
        let day = CSVImport.walletDate("2026-01-05")!
        var purchase = LedgerEntry(date: day, merchant: "Shop", cents: 3500, category: "Food", kind: .expense)
        let unassigned = purchase
        purchase.account = "cash"
        purchase.splits = [ExpenseSplit(category: "Food", subcategory: "", cents: 3000),
                           ExpenseSplit(category: "Other", subcategory: "", cents: 500)]
        precondition(purchase.amount(in: "Food") == 3000 && purchase.amount(in: "Rent") == nil)
        var salary = LedgerEntry(date: day, merchant: "Salary", cents: 370000, category: "Work", kind: .income)
        salary.account = "cash"
        var refund = purchase
        refund.reverseExpenseDirection()
        var future = salary
        future.date = CSVImport.walletDate("2026-02-01")!
        let book = AccountBook(state: state, entries: [purchase, salary, refund, future, unassigned])
        precondition(book.total(on: day) == 380000 && book.total(on: day, cashOnly: true) == 375000)
        precondition(book.transfers.count == 1 && book.transfers.first?.cents == 5000)
        let history = book.history(since: CSVImport.walletDate("2025-12-31")!, through: day)
        precondition(history.map { $0.cents } == [0, 10000, 380000])
        precondition((try? Money.transactionCents("0", kind: .expense, refund: false)) == nil)
    }

    static func testSavingMultipleAccounts() throws {
        var backup = FinanceBackup()
        let first = AccountBook.Account(id: UUID().uuidString, name: "Checking", type: "Everyday",
                                        opening: 12345, start: "2026-01")
        let second = AccountBook.Account(id: UUID().uuidString, name: "Reserve", type: "Savings",
                                         opening: 5000, start: "2026-01", hidden: true, detail: "Emergency fund")
        try backup.saveAccount(first)
        backup = try FinanceBackup(data: backup.encoded())
        try backup.saveAccount(second)
        backup = try FinanceBackup(data: backup.encoded())
        let book = AccountBook(state: backup.state)
        let day = CSVImport.walletDate("2026-02-01")!
        precondition(book.accounts.map(\.id) == [first.id, second.id])
        precondition(book.accounts.last?.hidden == true && book.accounts.last?.detail == "Emergency fund")
        precondition(book.total(on: day) == 17345 && book.total(on: day, cashOnly: true) == 12345)
        try backup.saveAccount(.init(id: second.id, name: first.name, type: "Everyday", opening: 99, start: second.start))
        let edited = AccountBook(state: try FinanceBackup(data: backup.encoded()).state)
        precondition(edited.accounts.map(\.opening) == [12345, 99])
        precondition(edited.total(on: day, cashOnly: true) == 12444)
    }

    static func testLiveCashForecast() {
        func day(_ n: Int) -> Date { CSVImport.walletDate("2026-12-\(n)")! }
        let book = AccountBook(state: ["accounts": [["id": "cash", "opening": 88.71, "start": "2026-12"]]])
        let period = WorkspacePeriod(month: day(13), startDay: 1)
        var pending = (10...31).map { index in
            WorkspaceOccurrence(id: "daily-\(index)", date: day(index), name: "Shop",
                                category: "Groceries", kind: .expense, cents: 1129)
        }
        pending.append(.init(id: "salary", date: day(27), name: "Salary", category: "Income",
                             kind: .income, cents: 370000))
        let points = book.cashForecast(period: period, pending: pending, today: day(13))
        precondition(points[11].cents == 8871 && points[12].cents == 7742)
        precondition(points.first { $0.cents < 0 }?.cents == -161)
        precondition(points.first { $0.cents < 0 }.map { FinanceBackup.dateKey($0.date) } == "2026-12-20")
        precondition(points.last?.cents == 357420)
    }

    static func testChartGeometry() {
        let tracking = BudgetWheel(amounts: [25, 25, 25, 25], showIcons: false)
        precondition(tracking.hit(x: 0, y: -60) == .sector(0))
        precondition(tracking.hit(x: 75, y: 1) == .sector(1))
        precondition(tracking.hit(x: -1, y: 105) == .sector(2))
        precondition(tracking.hit(x: -99, y: -1) == .sector(3))
        precondition(tracking.hit(x: 0, y: 51) == .center)
        precondition(tracking.hit(x: 0, y: 107) == nil)
        let wheel = BudgetWheel(amounts: [1, 1, 998], showIcons: true)
        precondition(wheel.hit(x: 0.8, y: -82) == .sector(1))
        precondition(wheel.hit(x: -5, y: -122) == .sector(0))
        precondition(wheel.hit(x: -0.01, y: -80) == .sector(2))
        precondition(BudgetWheel(amounts: [], showIcons: true).hit(x: 0, y: 80) == nil)

        let entries = [
            LedgerEntry(merchant: "Rent", cents: 99900, category: "Housing", kind: .expense),
            LedgerEntry(merchant: "Book", cents: 100, category: "Culture", kind: .expense),
            LedgerEntry(merchant: "Refund", cents: -500, category: "Travel", kind: .expense),
            LedgerEntry(merchant: "Fund", cents: 5000, category: "Reserve", kind: .savings)
        ]
        func flow(_ income: Int64) -> MoneyFlow {
            MoneyFlow(summary: WorkspaceTotals(entries: entries, pending: [], groups: [],
                                              income: income, key: "2026-12"), tracking: true)
        }
        let short = flow(100000)
        precondition(short.gap == 4500 && short.credits == 500 && short.total == 105000)
        let surplus = flow(120000)
        precondition(surplus.gap == 0 && surplus.destinations.last?.amount == 15500)
        let bands = surplus.bands(span: 160, minimumRow: 52)
        precondition(abs(bands.reduce(CGFloat.zero) { $0 + $1.thickness } - 160) < 0.001)
        precondition(abs(bands[0].thickness / bands[1].thickness - 999) < 0.001)
        for (left, right) in zip(bands, bands.dropFirst()) {
            precondition(left.sourceY + left.thickness <= right.sourceY + 0.001)
            precondition(left.branchY + left.thickness <= right.branchY + 0.001)
            precondition(left.targetY + left.thickness <= right.targetY + 0.001)
            precondition(right.rowHeight >= 52)
        }
        print("PASS: wheel taps, Sankey proportions, layout spacing, credits and funding gaps")
    }

    static func testLedgerScope() {
        let group = WorkspaceGroup(name: "Daily", kind: .expense, categories: ["Food"], colorIndex: 0)
        var mixed = LedgerEntry(date: CSVImport.walletDate("2026-12-13")!, merchant: "Shop",
                                cents: 3000, category: "Mixed", kind: .expense)
        mixed.splits = [ExpenseSplit(category: "Food", subcategory: "", cents: 1200),
                        ExpenseSplit(category: "Books", subcategory: "", cents: 1800)]
        let scope = LedgerScope(groupID: group.id.uuidString)
        precondition(scope.filtered(mixed, groups: [group])?.cents == 1200)
        precondition(LedgerScope(groupID: group.id.uuidString, category: "Books").filtered(mixed, groups: [group]) == nil)
        let trip = [["start": "2026-12-12", "end": "2026-12-13", "tag": "ski"]]
        var backup = FinanceBackup()
        backup.state["settings"] = ["trips": trip]
        precondition(backup.tripFilters == trip)
        precondition(!LedgerScope(tripsOnly: true).includesTrip(mixed, trips: backup.tripFilters))
        mixed.notes = "Ski trip"
        precondition(LedgerScope(tripsOnly: true).includesTrip(mixed, trips: trip))
        let december = WorkspacePeriod(month: mixed.date, startDay: 1)
        precondition(LedgerScope.elapsedDays(from: december.start, until: december.end,
                                             today: mixed.date, calendar: december.calendar) == 13)
        precondition(LedgerScope.elapsedDays(from: december.start, until: december.end,
                                             today: december.end, calendar: december.calendar) == 31)
        let cal = december.calendar
        let year = cal.dateInterval(of: .year, for: mixed.date)!
        let march = cal.date(byAdding: .month, value: 2, to: year.start)!
        precondition(LedgerScope.elapsedMonths(from: year.start, until: year.end, today: march, calendar: cal) == 3)
        precondition(LedgerScope.elapsedMonths(from: year.start, until: year.end, today: year.end, calendar: cal) == 12)
        precondition(LedgerScope.elapsedMonths(from: march, until: year.end, today: year.start, calendar: cal) == 10)
        print("PASS: split groups, trip filters, daily and monthly average periods")
    }

    static func main() throws {
        testChartGeometry()
        testLedgerScope()
        testLiveCashForecast()
        try testSavingMultipleAccounts()
        let earlySalary = LedgerEntry(id: "pwa-recurring:salary/2027-01-01",
                                      date: CSVImport.walletDate("2026-12-30")!,
                                      merchant: "Salary", cents: 370000, category: "Income",
                                      kind: .income, source: "recurring")
        let earlyBackup = try FinanceBackup().exporting(entries: [earlySalary], exclusions: [], startDay: 1, theme: "Cream")
        let restoredSalary = try FinanceBackup(data: earlyBackup.encoded()).manualLedger()
        precondition(restoredSalary.count == 1 && restoredSalary[0].id == earlySalary.id)
        precondition(FinanceBackup.dateKey(restoredSalary[0].date) == "2026-12-30")
        print("PASS: early payment keeps the scheduled occurrence ID across a year boundary")
        testAccounts()
        testSpendingPlan()
        try testWidgetChoices()
        testHousingDetail()
        try testCategoryEdits()
        let german = Locale(identifier: "de_DE")
        let french = Locale(identifier: "fr_FR")
        let english = Locale(identifier: "en_US")
        precondition(Money.currency(1570, locale: german).contains("1 570,00"))
        precondition(Money.currency(Decimal(-123456789) / 100, locale: english) == "-€1 234 567.89")
        precondition(Money.compact(157000, locale: french) == "1 570")
        precondition(Money.compact(99999, locale: german) == "999,99")
        precondition(Money.compact(100000, locale: english) == "1 000")
        precondition(Money.compact(123456789, locale: french) == "1 234 567,89")
        let parsedAmount = try Money.cents(Money.currency(Decimal(157025) / 100, locale: german))
        precondition(parsedAmount == 157025)
        print("PASS: plain space thousands grouping, localized decimals and compact widget amounts")
        try testTrackingDirection()
        testMerchantHistory()
        let csv = "date;merchant;amount;category;type;currency\n2020-12-01;Example income;1000;Income;income;EUR\n2020-12-02;\"Shop; A\";24,50;Groceries;expense;EUR\n2020-12-02;\"Shop; A\";24,50;Groceries;expense;EUR\n2020-12-03;Example savings;100;Savings;savings;EUR\n2020-11-30;Other;99;Other;expense;EUR"
        let entries = try CSVImport.parse(csv)
        precondition(entries.count == 5)
        precondition(Set(entries.map(\.id)).count == 5)
        let again = try CSVImport.parse(csv)
        precondition(entries.map(\.id) == again.map(\.id))
        let month = entries[0].date
        let contribution = LedgerEntry(date: month, merchant: "Example investment", cents: 10000, category: "Investment", kind: .investment)
        let withInvestment = MonthSummary(entries: entries + [contribution], month: month)
        precondition(withInvestment.investments == 10000 && withInvestment.setAside == 20000 && withInvestment.remaining == 75100)
        let summary = MonthSummary(entries: entries, month: month)
        precondition(summary.income == 100000 && summary.expenses == 4900 && summary.savings == 10000 && summary.remaining == 85100)
        precondition(summary.categories.first?.name == "Groceries")
        let quoted = try CSVImport.parse("date,merchant,amount\r\n2020-12-10,\"Cafe \"\"A\"\", test\",-1.23\r\n")
        precondition(quoted.first?.merchant == "Cafe \"A\", test" && quoted.first?.cents == 123)
        let extended = try CSVImport.parse(csv + "\n2020-12-10;Cafe;3;Food;expense;EUR")
        precondition(Array(extended.prefix(5)).map(\.id) == entries.map(\.id))
        let cents = try Money.positive("24,50"); precondition(cents == 2450)
        for invalid in ["1.234", "-3", "0", "NaN", "1,2.3"] { do { _ = try Money.positive(invalid); fatalError("Accepted \(invalid)") } catch {} }
        do { _ = try CSVImport.parse("date,merchant,amount,currency\n2020-12-10,Shop,5,USD"); fatalError("Accepted USD") } catch {}
        let legacy = try CSVImport.parse("Date,Merchant,Amount,Card\n\"09/12/2020, 12:01\",Example Shop,25.00,Example Card\n10/12/2020, 08:15,Bakery,3,50,Example Card\n\"10/12/2020, 09:00\",\"Cafe, Central\",4.25,Example Card\n")
        precondition(legacy.map(\.cents) == [2500,350,425])
        precondition(legacy[2].merchant == "Cafe, Central")
        let tsv = try CSVImport.parse("Date\tMerchant\tAmount\tCard\n2020-12-10\tShop\t5\tExample Card")
        precondition(tsv.first?.cents == 500)
        let formats = "Date;Merchant;Amount;Card\n10-12-2020 8:15 AM;Shop;1.234,56 EUR;Card\n10.12.2020, 14:30;Shop;1 234,56 €;Card\n2020/12/10 at 12:00;Shop;1,234.56;Card\n2020-12-10;Shop;0;Card"
        let formatted = try CSVImport.parse(formats)
        precondition(formatted.map(\.cents) == [123456,123456,123456,0])
        let decoded = try CSVImport.decode(formats.data(using: .utf16)!)
        precondition(decoded == formats)
        let noHeader = try CSVImport.parse("2020-12-10,Shop,5,Card")
        precondition(noHeader.count == 1 && noHeader[0].cents == 500)
        do { _ = try CSVImport.parse("Date,Merchant,Amount,Card\n2020-12-10,Shop,bad,Card"); fatalError("Accepted invalid amount") }
        catch { precondition(error.localizedDescription == "Invalid EUR amount at row 2.") }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let january = calendar.date(from: DateComponents(year: 2024, month: 1, day: 1))!
        let window = WorkspacePeriod(month: january, startDay: 31, calendar: calendar)
        precondition(calendar.component(.day, from: window.start) == 31)
        precondition(calendar.component(.day, from: window.end) == 29)
        precondition(window.days.count == 29 && !window.contains(window.end))
        let group = WorkspaceGroup(name: "Example group", kind: .expense, categories: ["Food"], colorIndex: 1, targets: ["2024-1": 15000])
        let savings = WorkspaceGroup(name: "Reserve", kind: .savings, categories: ["Reserve"], colorIndex: 5, targets: ["2024-1": 10000])
        let recorded = LedgerEntry(date: january, merchant: "Example purchase", cents: 2000, category: "Food", kind: .expense)
        let scheduled = WorkspaceOccurrence(id: "example", date: january, name: "Example scheduled", category: "Food", kind: .expense, cents: 16000)
        let initial = WorkspaceTotals(entries: [recorded], pending: [scheduled], groups: [group, savings], income: 100000, key: "2024-1")
        precondition(initial.plannedExpenses == 16000 && initial.plannedSavings == 10000 && initial.unallocated == 74000 && initial.remaining == 82000)
        let posted = LedgerEntry(id: "example", date: january, merchant: "Example scheduled", cents: 16000, category: "Food", kind: .expense, source: "recurring")
        let settled = WorkspaceTotals(entries: [recorded, posted], pending: [], groups: [group, savings], income: 100000, key: "2024-1")
        precondition(settled.plannedExpenses == initial.plannedExpenses && settled.remaining == initial.remaining && settled.upcoming == 0)
        let uncategorized = LedgerEntry(date: january, merchant: "Example other", cents: 500, category: "Other", kind: .expense)
        let more = WorkspaceTotals(entries: [recorded, posted, uncategorized], pending: [], groups: [group, savings], income: 100000, key: "2024-1")
        precondition(more.actualExpenses == 18500 && more.rows.count == 3)
        try walletCompatibility()
        testCategoryCatalog()
        try financeBackupCompatibility()
        testSchedulePatterns(calendar)
        let loan = PlanningMath.loan(principal: 1_200, annualPercent: 0, months: 12)
        precondition(loan?.payment == 100 && loan?.interest == 0)
        let amortized = PlanningMath.loan(principal: 100_000, annualPercent: 4, months: 240)!
        precondition(abs(amortized.payment - 605.9803) < 0.0001)
        let projection = PlanningMath.projection(initial: 100, monthly: 50, annualPercent: 0, years: 2)
        precondition(projection == [100, 700, 1300])
        precondition(PlanningMath.purchasingPower(projection, inflation: 0) == projection)
        let real = PlanningMath.purchasingPower([100, 105, 110.25], inflation: 5)
        precondition(real.allSatisfy { abs($0 - 100) < 0.001 })
        print("PASS: zero-rate and fixed-rate loans, annual investment projection")
        print("PASS: custom period boundaries, group allocation, scheduled commitments and settlement reconciliation")
        print("PASS: grouped currency, narrow spaces, date variants, UTF-16, headerless CSV and field diagnostics")
        print("PASS: CSV quoting, stable identifiers, repeated identical purchases, append detection, monthly totals, decimal precision, invalid input and currency rejection")
    }
    static func walletCompatibility() throws {
        let csv = "\u{feff}Date,What,Cost,Wallet\r\n" +
            "bad,row\r\n" +
            "09/12/2026, 12:01,Example Shop,25,50,Example Card\r\n" +
            "09/12/2026 à midi,Correction,-25.50,Example Card\r\n" +
            "31/02/2026,Invalid date,5,Card\r\n" +
            "2026-12-10T23:30:00-03:00,\"Cafe, Central\",EUR 4.255,Card\r\n" +
            "2026-12-10T23:30:00-03:00,\"Cafe, Central\",EUR 4.255,Card"
        let parsed = try CSVImport.walletRows(csv)
        precondition(parsed.rows.map(\.index) == [1, 2, 4, 5])
        precondition(parsed.skipped == 2 && parsed.repaired == 1)
        let entries = CSVImport.walletEntries(parsed.rows)
        precondition(entries.map { $0.entry.cents } == [2550, -2550, 426, 426])
        precondition(Set(entries.map { $0.entry.id }).count == 4)
        precondition(FinanceBackup.dateKey(entries[2].entry.date) == "2026-12-10")
        let reversedSign = CSVImport.walletEntries(parsed.rows, purchaseSign: -1)
        precondition(reversedSign[0].entry.id == entries[0].entry.id && reversedSign[0].entry.cents == -2550)
        let old = try CSVImport.parse("Date,Merchant,Amount,Card\n09/12/2026, 12:01,Example Shop,25,50,Example Card")
        precondition(entries[0].legacyID == old.first?.id)
        let headerless = try CSVImport.walletRows("2026/12/09;Example Merchant;1.234,56 EUR;Card")
        precondition(headerless.rows.first?.rawCents == 123456)
        let appended = "\u{feff}\r\n  \r\n" +
            "09/12/2026, 16:22;Example Bakery;4,50 €;Example Card\r\n" +
            "2026-12-10T09:14:00+01:00;Example Grocer;1 234,56 EUR;Another Card\r\n"
        let shortcut = try CSVImport.walletRows(appended)
        precondition(shortcut.skipped == 0 && shortcut.repaired == 0)
        precondition(shortcut.rows.map(\.rawCents) == [450, 123456])
        precondition(shortcut.rows.map(\.card) == ["Example Card", "Another Card"])
        precondition(CSVImport.walletEntries(shortcut.rows).map { FinanceBackup.dateKey($0.entry.date) } ==
                     ["2026-12-09", "2026-12-10"])
        let tab = try CSVImport.walletRows("Date\tMerchant\tAmount\tCard\n09/12/2026\tExample Merchant\t24,90 EUR\t")
        precondition(tab.rows.first?.card == "" && tab.rows.first?.rawCents == 2490)
        do {
            _ = try CSVImport.walletRows("Date,Merchant,Amount,Type,Category\n2026-12-09,Shop,5,expense,Other")
            fatalError("Accepted a classified export")
        } catch is BudgetError {}
        print("PASS: positional Wallet CSV, repair/skip counts, signed corrections, literal dates, legacy IDs and duplicate counts")
    }

    static func testTrackingDirection() throws {
        let income = LedgerEntry(merchant: "Salary", cents: 100000, category: "Salary", kind: .income)
        func remaining(_ expense: LedgerEntry) -> Int64 {
            WorkspaceTotals(entries: [income, expense], pending: [], groups: [], income: 0, key: "2026-12").remaining
        }
        for amount in ["100", "-100"] {
            let purchase = try Money.transactionCents(amount, kind: .expense, refund: false)
            let refund = try Money.transactionCents(amount, kind: .expense, refund: true)
            precondition(remaining(LedgerEntry(merchant: "Shop", cents: purchase, category: "Food", kind: .expense)) == 90000)
            precondition(remaining(LedgerEntry(merchant: "Shop", cents: refund, category: "Food", kind: .expense)) == 110000)
            let rows = try CSVImport.walletRows("2026-12-12;Shop;\(amount);Card").rows
            let sign = amount.hasPrefix("-") ? -1 : 1
            let payment = CSVImport.walletEntries(rows, purchaseSign: sign)[0].entry
            precondition(remaining(payment) == 90000)
            var reversed = CSVImport.walletEntries(rows, purchaseSign: -sign)[0].entry
            reversed.splits = [.init(category: "Food", subcategory: "", cents: -7000),
                               .init(category: "Home", subcategory: "", cents: -3000)]
            precondition(remaining(reversed) == 110000)
            reversed.reverseExpenseDirection()
            precondition(reversed.id == payment.id && reversed.cents == payment.cents && remaining(reversed) == 90000)
        }
        print("PASS: Tracking purchase and refund directions, both Wallet conventions and split sign reversal")
    }

    static func testMerchantHistory() {
        let coffee = LedgerEntry(merchant: "Café", cents: 350, category: "Coffee", kind: .expense)
        var split = coffee
        split.category = "Mixed"
        split.splits = [.init(category: "Food", subcategory: "", cents: 350)]
        precondition(split.filterCategories == ["Food"])
        var unknown = coffee
        unknown.category = "Uncategorized"
        let history = MerchantHistory(entries: [unknown, split, coffee, coffee])
        precondition(history.suggestion(for: " CAFÉ ", kind: .expense) == "Coffee")
        precondition(history.suggestion(for: "Café", kind: .income) == nil)
        precondition(history.suggestion(for: "Café Express", kind: .expense) == nil)
        precondition(history.matches("Ca", kind: .expense) == ["Café"])
        var conflicting = coffee
        conflicting.category = "Meals"
        precondition(MerchantHistory(entries: [coffee, conflicting]).suggestion(for: "Café", kind: .expense) == nil)
        var backup = FinanceBackup()
        backup.state["categories"] = [["id": "food", "name": "Dining"]]
        backup.state["rules"] = [["pattern": "cafe", "category": "food"]]
        let ruled = MerchantHistory(entries: [coffee], backup: backup)
        precondition(ruled.suggestion(for: "Café", kind: .expense) == "Dining")
        precondition(!MerchantHistory.canGroup("apple pay") && !MerchantHistory.canGroup("correction"))
        print("PASS: merchant suggestions, conflicting categories, split exclusion, rule priority and recent names")
    }

    static func testCategoryCatalog() {
        let fresh = CategoryCatalog.sections(for: .expense, groups: []).flatMap(\.categories)
        precondition(Set(["Groceries", "Restaurants", "Shopping", "Entertainment & other", "Fuel", "Rent"]).isSubset(of: Set(fresh)))
        let group = WorkspaceGroup(name: "Household", kind: .expense,
                                   categories: ["GROCERIES", "Home office"], colorIndex: 0)
        let imported = CategoryCatalog.sections(for: .expense, groups: [group], additional: ["Craft supplies"])
        precondition(imported.first?.name == "Household")
        precondition(imported.flatMap(\.categories).filter { $0.lowercased() == "groceries" } == ["GROCERIES"])
        precondition(imported.flatMap(\.categories).contains("Craft supplies"))
        let bySection = CategoryCatalog.sections(for: .expense, groups: [group], search: "food & dining")
        precondition(bySection.flatMap(\.categories).contains("Groceries"))
        let income = CategoryCatalog.sections(for: .income, groups: [group]).flatMap(\.categories)
        precondition(income.contains("Salary") && !income.contains("Home office") && !income.contains("Rent"))
        print("PASS: built-in category presets, imported names, history, search and transaction types")
    }

    static func financeBackupCompatibility() throws {
        let fixture = """
        {"format":"FinanceDashboardV3","state":{
          "version":3,"income":1000,"purchaseSign":-1,
          "categories":[{"id":"food","name":"Food","limit":30},{"id":"home","name":"Home","limit":70}],
          "allocations":[{"id":"daily","name":"Everyday","amount":400},{"id":"fixed","name":"Fixed","amount":50}],
          "monthly":{"2026-10":{"income":1200,"limits":{"food":40,"home":70},"allocations":{"fixed":50,"daily":400}}},
          "rules":[{"pattern":"bAkErY","category":"food","include":true}],
          "overrides":{"csv-1":{"notes":"trip","amount":-17,"splits":[{"category":"food","amount":10},{"category":"home","amount":7}]},"csv-3":{"type":"ignore","include":false}},
          "manual":[{"id":"hand","date":"2026-12-10","merchant":"Cash","type":"expense","amount":2,"category":"food","notes":"test"}],
          "goals":[{"id":"g","name":"Synthetic goal","balance":10,"target":100}],
          "settings":{"theme":"forest","budgetStartDay":9,"salaryDay":24,
          "budgetGroups":[{"id":"mix","name":"Mix","purpose":"expense","members":["c:food","c:home","a:fixed"]}]}
        }}
        """
        var envelope = try FinanceBackup(data: Data(fixture.utf8))
        envelope.csv = "Date,Merchant,Amount,Card\ninvalid,row\n2026-12-09,Bakery,-25,Card\n2026-12-09,Correction,25,Card\n2026-12-10,Example,-5,Card"
        let initial = envelope.walletLedger(try envelope.walletRows())
        precondition(initial.map { $0.entry.cents } == [1700, -2500, 500])
        precondition(initial[0].entry.notes == "trip" && initial[0].entry.category == "Food" && initial[2].excluded)
        precondition(initial[0].entry.splits?.map(\.cents) == [1000, 700])
        let preferences = envelope.workspacePreferences()
        precondition(preferences.plannedIncome("2026-12") == 120000 && preferences.plannedIncome("2026-9") == 100000)
        precondition(preferences.groups.first?.target("2026-12") == 16000)
        precondition(preferences.groups.first?.planned("2026-12", commitments: ["food": 10000]) == 17000)
        precondition(preferences.allowance?.target("2026-12") == 40000 && preferences.salaryDay == 24)

        let extra = try CSVImport.walletRows("2026-12-11,Example,-9,Card").rows
        try envelope.appendWalletRows(extra)
        let appended = envelope.walletLedger(try envelope.walletRows())
        precondition(appended.map { $0.entry.cents } == [1700, -2500, 500, 900])
        precondition(appended[2].excluded && appended[0].entry.id == initial[0].entry.id)
        var edited = appended[0].entry
        edited.merchant = "Example bakery"
        edited.notes = "edited locally"
        let native = LedgerEntry(id: "example-manual", date: edited.date, merchant: "Example contribution", cents: 1500,
                                 category: "Savings", kind: .savings)
        let source = [edited, appended[1].entry, appended[3].entry, native] + envelope.manualLedger()
        var output = try envelope.exporting(entries: source, exclusions: [appended[2].entry.id], startDay: 9, theme: "forest")
        output.exportWorkspace(preferences)
        let reopenedPreferences = output.workspacePreferences()
        precondition(reopenedPreferences.plannedIncome("2026-12") == 120000)
        precondition(reopenedPreferences.groups.first?.target("2026-12") == 16000)
        let ledger = String(decoding: output.ledgerCSV(source), as: UTF8.self)
        precondition(ledger.hasPrefix("Date,Merchant,Amount,Card,Type,Category,Subcategory,Include,Account,Notes"))
        precondition(ledger.contains("Example bakery") && ledger.contains("Example contribution"))
        let roundTrip = try FinanceBackup(data: output.encoded())
        let reread = roundTrip.walletLedger(try roundTrip.walletRows())
        let manual = roundTrip.manualLedger()
        precondition(reread[0].entry.merchant == edited.merchant && reread[0].entry.notes == edited.notes && reread[0].entry.splits == edited.splits)
        precondition(reread[2].excluded && roundTrip.theme == "forest" && roundTrip.periodStart == 9)
        precondition(manual.contains { $0.id == native.id && $0.kind == .savings && $0.cents == native.cents })
        precondition((roundTrip.state["goals"] as? [[String: Any]])?.first?["name"] as? String == "Synthetic goal")
        print("PASS: PWA envelope, retained unknown state, remapped CSV override gaps, exclusions, edits, splits and inherited budget targets")
    }

    static func testSchedulePatterns(_ calendar: Calendar) {
        func dates(_ pattern: SchedulePattern, year: Int, month: Int, day: Int) -> [Int] {
            let start = calendar.date(from: DateComponents(year: year, month: month, day: 1))!
            return calendar.range(of: .day, in: .month, for: start)!.filter {
                let date = calendar.date(byAdding: .day, value: $0 - 1, to: start)!
                return pattern.occurs(on: date, day: day, calendar: calendar)
            }
        }
        var pattern = SchedulePattern()
        precondition(dates(pattern, year: 2024, month: 2, day: 31) == [29])
        pattern.frequency = .twiceMonthly
        pattern.secondDay = 30
        precondition(dates(pattern, year: 2024, month: 2, day: 31) == [29])
        pattern.frequency = .weekly
        pattern.start = "2024-03-28"
        pattern.every = 2
        pattern.weekdays = [0, 3]
        precondition(dates(pattern, year: 2024, month: 4, day: 1) == [8, 11, 22, 25])
        pattern.frequency = .daily
        pattern.start = "2024-03-31"
        pattern.end = "2024-04-06"
        precondition(dates(pattern, year: 2024, month: 4, day: 1) == [2, 4, 6])
        pattern.frequency = .yearly
        pattern.start = "2024-02-01"
        pattern.end = nil
        pattern.yearMonth = 2
        precondition(dates(pattern, year: 2025, month: 2, day: 29).isEmpty)
        precondition(dates(pattern, year: 2026, month: 2, day: 29) == [28])
        pattern.active = false
        precondition(dates(pattern, year: 2026, month: 2, day: 29).isEmpty)
        print("PASS: daily, weekly, twice-monthly, monthly and yearly occurrence dates, bounds and pause")
    }

}
