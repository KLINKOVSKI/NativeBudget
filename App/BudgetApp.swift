import SwiftUI
import SwiftData

@main struct BudgetApp: App {
    private let result = Result {
        let container = try BudgetStore.container()
        #if targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-ChartPreview") {
            let key = MonthlyPlan.key(Date())
            var sample = WorkspacePreferences()
            sample.income[key] = 370000
            let values: [(String, Int64)] = [("Housing", 157000), ("Groceries", 35000), ("Transport", 17500),
                                              ("Dining out", 7500), ("Entertainment", 1200), ("Savings", 80000)]
            sample.groups = values.enumerated().map { index, pair in
                WorkspaceGroup(name: pair.0, kind: pair.0 == "Savings" ? .savings : .expense,
                               categories: [pair.0], colorIndex: index, targets: [key: pair.1])
            }
            if ProcessInfo.processInfo.environment["BUDGET_SCREEN"] == "housing-detail" {
                sample.groups[0] = WorkspaceGroup(name: "Housing", kind: .expense,
                    categories: ["Mortgage", "Building charges"], colorIndex: 0, items: [
                        .init(id: "mortgage", name: "Mortgage", category: "Mortgage", base: 157000, targets: [:]),
                        .init(id: "charges", name: "Building charges", category: "Building charges", base: 9000, targets: [:])
                    ])
            }
            sample.salaryDay = 28
            UserDefaults.standard.register(defaults: ["workspacePreferences.v1": try JSONEncoder().encode(sample)])
            let preview = try ModelContainer(for: StoredEntry.self, RecurringRule.self, MonthlyPlan.self,
                                             IgnoredCSVEntry.self, StoredFinanceBackup.self,
                                             configurations: ModelConfiguration(isStoredInMemoryOnly: true))
            let context = ModelContext(preview)
            var backup = FinanceBackup()
            try backup.saveAccount(.init(id: "cash", name: "Cash", type: "Everyday", opening: 10000, start: key))
            backup.state["settings"] = ["trips": [["name": "Weekend", "id": "weekend", "start": key + "-01",
                                                   "end": key + "-28", "budget": 180.0]]]
            backup.state["goals"] = [["id": "sample", "name": "Build an emergency fund", "target": 500.0,
                                       "monthly": 411.0, "nativeNetWorth": true]]
            context.insert(StoredFinanceBackup(document: try backup.encoded()))
            var item = LedgerEntry(date: Date(), merchant: "Groceries", cents: 1129, category: "Groceries", kind: .expense)
            item.account = "cash"
            context.insert(StoredEntry(item))
            context.insert(RecurringRule(name: "Groceries", cents: 1129, category: "Groceries", kind: .expense, day: 3))
            if ProcessInfo.processInfo.environment["BUDGET_SCREEN"] == "stats-paid" {
                let first = Calendar.current.dateInterval(of: .month, for: Date())!.start
                for (day, source, amount) in [(5, "Salary", 370000), (24, "Bonus", 15000)] {
                    let date = Calendar.current.date(byAdding: .day, value: day - 1, to: first)!
                    context.insert(StoredEntry(LedgerEntry(date: date, merchant: source, cents: Int64(amount),
                                                           category: source, kind: .income)))
                }
            }
            try context.save()
            return preview
        }
        if ProcessInfo.processInfo.arguments.contains("-TestPopulatedLaunch") {
            let context = ModelContext(container)
            if try context.fetchCount(FetchDescriptor<RecurringRule>()) == 0,
               try context.fetchCount(FetchDescriptor<StoredEntry>()) == 0 {
                var daily = SchedulePattern()
                daily.frequency = .daily
                for index in 1...14 {
                    let rule = RecurringRule(name: "Daily \(index)", cents: 100, category: "Food", kind: .expense, day: 1)
                    rule.patternData = try JSONEncoder().encode(daily)
                    context.insert(rule)
                }
                for index in 1...400 {
                    let entry = LedgerEntry(date: Date(), merchant: "Receipt \(index)", cents: 100,
                                            category: "Food", kind: .expense, source: "manual")
                    context.insert(StoredEntry(entry))
                }
                try context.save()
            }
        }
        #endif
        return container
    }
    var body: some Scene {
        WindowGroup {
            switch result {
            case .success(let container): RootView().modelContainer(container)
            case .failure(let error): ContentUnavailableView("Storage unavailable", systemImage: "externaldrive.badge.exclamationmark", description: Text(error.localizedDescription))
            }
        }
    }
}
