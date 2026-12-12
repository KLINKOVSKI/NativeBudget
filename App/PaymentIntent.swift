import AppIntents
import Foundation
import SwiftData

struct RecordPaymentIntent: AppIntent {
    static var title: LocalizedStringResource = "Record Budget Payment"
    static var description = IntentDescription("Record a EUR payment provided by a personal Shortcuts automation.")
    static var openAppWhenRun = false
    @Parameter(title: "Amount") var amount: String
    @Parameter(title: "Merchant") var merchant: String
    @Parameter(title: "Currency", default: "EUR") var currency: String
    @Parameter(title: "Date") var date: Date?
    @Parameter(title: "Card") var card: String?
    @Parameter(title: "Transaction ID") var transactionID: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Record \(\.$amount) at \(\.$merchant)") {
            \.$currency
            \.$date
            \.$card
            \.$transactionID
        }
    }

    @MainActor func perform() async throws -> some IntentResult {
        guard currency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == "EUR" else {
            throw BudgetError.unsupportedCurrency
        }
        let cents = try CSVImport.importedCents(amount)
        guard cents > 0 else { throw BudgetError.invalidAmount }
        let container = try BudgetStore.container(); let context = ModelContext(container)
        let externalID = transactionID?.trimmingCharacters(in: .whitespacesAndNewlines)
        let id = externalID.flatMap { $0.isEmpty ? nil : "shortcut:\($0)" } ?? UUID().uuidString
        let ignored = try context.fetch(FetchDescriptor<IgnoredCSVEntry>(predicate: #Predicate { $0.id == id }))
        if ignored.isEmpty, try context.fetch(FetchDescriptor<StoredEntry>(predicate: #Predicate { $0.id == id })).isEmpty {
            let name = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
            let prior = try context.fetch(FetchDescriptor<StoredEntry>(sortBy: [SortDescriptor(\.date, order: .reverse)]))
            let fallback = prior.first { $0.merchant.caseInsensitiveCompare(name) == .orderedSame && $0.category != "Uncategorized" && $0.kindRaw == EntryKind.expense.rawValue }?.category ?? "Uncategorized"
            let backup = try BudgetStore.currentBackup(context)
            let rules = backup.state["rules"] as? [[String: Any]] ?? []
            let match = FinanceBackup.matchingRule(for: name, rules: rules)
            let category = (match["category"] as? String).map { backup.categoryName($0) } ?? fallback
            var entry = LedgerEntry(id: id, date: date ?? Date(), merchant: name.isEmpty ? "Apple Pay" : name,
                                    cents: cents, category: category, kind: .expense, source: "shortcut")
            if let card = card?.trimmingCharacters(in: .whitespacesAndNewlines), !card.isEmpty {
                entry.card = card
            }
            entry.subcategory = match["sub"] as? String
            entry.included = match["include"] as? Bool
            try BudgetStore.add(entry, into: context)
        }
        return .result()
    }
}

struct NativeBudgetShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: RecordPaymentIntent(),
            phrases: ["Record a payment in \(.applicationName)"],
            shortTitle: "Record Budget Payment",
            systemImageName: "creditcard"
        )
    }
}
