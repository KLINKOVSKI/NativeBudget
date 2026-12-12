import Foundation
import SwiftData
import WidgetKit

@Model final class StoredEntry {
    @Attribute(.unique) var id: String
    var date: Date
    var merchant: String
    var cents: Int64
    var category: String
    var kindRaw: String
    var source: String
    init(_ entry: LedgerEntry) {
        id = entry.id; date = entry.date; merchant = entry.merchant; cents = entry.cents; category = entry.category; kindRaw = entry.kind.rawValue; source = entry.source
    }
    var value: LedgerEntry { LedgerEntry(id: id, date: date, merchant: merchant, cents: cents, category: category, kind: EntryKind(rawValue: kindRaw) ?? .expense, source: source) }
}
@Model final class RecurringRule {
    var id: UUID = UUID()
    var name: String
    var cents: Int64
    var category: String
    var kindRaw: String
    var day: Int
    init(name: String, cents: Int64, category: String, kind: EntryKind, day: Int) {
        self.name = name; self.cents = cents; self.category = category; self.kindRaw = kind.rawValue; self.day = day
    }
}
@Model final class MonthlyPlan {
    @Attribute(.unique) var monthKey: String
    var expenseLimit: Int64
    init(monthKey: String, expenseLimit: Int64) { self.monthKey = monthKey; self.expenseLimit = expenseLimit }
    static func key(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.year, .month], from: date)
        return "\(parts.year ?? 0)-\(parts.month ?? 0)"
    }
}
@Model final class IgnoredCSVEntry {
    @Attribute(.unique) var id: String
    init(id: String) { self.id = id }
}
enum BudgetStore {
    static let group = "group.org.example.nativebudget"
    static func container(requireShared: Bool = false) throws -> ModelContainer {
        let files = FileManager.default
        let directory: URL
        if let shared = files.containerURL(forSecurityApplicationGroupIdentifier: group) {
            directory = shared
        } else {
            guard !requireShared else { throw BudgetError.noSharedContainer }
            // Sideloaded builds without an App Group use the app's private sandbox.
            directory = try files.url(for: .applicationSupportDirectory,
                                      in: .userDomainMask,
                                      appropriateFor: nil,
                                      create: true)
        }
        let schema = Schema([StoredEntry.self, RecurringRule.self, MonthlyPlan.self, IgnoredCSVEntry.self])
        let config = ModelConfiguration(schema: schema, url: directory.appendingPathComponent("Budget.store"), cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: [config])
    }
    @MainActor static func importCSV(_ text: String, into context: ModelContext) throws -> Int {
        let incoming = try CSVImport.parse(text)
        var ids = Set(try context.fetch(FetchDescriptor<StoredEntry>()).map(\.id)); ids.formUnion(try context.fetch(FetchDescriptor<IgnoredCSVEntry>()).map(\.id)); var added = 0
        for entry in incoming where ids.insert(entry.id).inserted { context.insert(StoredEntry(entry)); added += 1 }
        do { try context.save() } catch { context.rollback(); throw error }
        if added > 0 { WidgetCenter.shared.reloadAllTimelines() }; return added
    }
    @MainActor static func add(_ entry: LedgerEntry, into context: ModelContext) throws {
        context.insert(StoredEntry(entry)); do { try context.save() } catch { context.rollback(); throw error }
        WidgetCenter.shared.reloadAllTimelines()
    }
    @MainActor static func post(_ rule: RecurringRule, month: Date, into context: ModelContext) throws {
        let cal = Calendar.current; let parts = cal.dateComponents([.year, .month], from: month)
        guard let start = cal.date(from: parts), let range = cal.range(of: .day, in: .month, for: start), let date = cal.date(byAdding: .day, value: min(rule.day, range.count)-1, to: start) else { return }
        let id = "recurring:\(rule.id):\(parts.year ?? 0)-\(parts.month ?? 0)"
        let existing = try context.fetch(FetchDescriptor<StoredEntry>(predicate: #Predicate { $0.id == id }))
        guard existing.isEmpty else { return }
        try add(LedgerEntry(id: id, date: date, merchant: rule.name, cents: rule.cents, category: rule.category, kind: EntryKind(rawValue: rule.kindRaw) ?? .expense, source: "recurring"), into: context)
    }
}
