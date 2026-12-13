import SwiftUI
import SwiftData

@main struct BudgetApp: App {
    private let result = Result {
        let container = try BudgetStore.container()
        #if targetEnvironment(simulator)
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
