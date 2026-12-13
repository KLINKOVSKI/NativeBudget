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
            UserDefaults.standard.register(defaults: ["workspacePreferences.v1": try JSONEncoder().encode(sample)])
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
