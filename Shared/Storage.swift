import Foundation
import SwiftData
import WidgetKit
import Security

@Model final class StoredEntry {
    @Attribute(.unique) var id: String
    var date: Date
    var merchant: String
    var cents: Int64
    var category: String
    var kindRaw: String
    var source: String
    var notes: String?
    var card: String?
    var account: String?
    var subcategory: String?
    var splitData: Data?
    var included: Bool?
    init(_ entry: LedgerEntry) {
        id = entry.id
        date = entry.date
        merchant = entry.merchant
        cents = entry.cents
        category = entry.category
        kindRaw = entry.kind.rawValue
        source = entry.source
        notes = entry.notes
        card = entry.card
        account = entry.account
        subcategory = entry.subcategory
        included = entry.included
        if let splits = entry.splits { splitData = try? JSONEncoder().encode(splits) }
    }

    var value: LedgerEntry {
        var entry = LedgerEntry(id: id, date: date, merchant: merchant, cents: cents, category: category,
                                kind: EntryKind(rawValue: kindRaw) ?? .expense, source: source)
        entry.notes = notes
        entry.card = card
        entry.account = account
        entry.subcategory = subcategory
        entry.included = included
        entry.splits = splitData.flatMap { try? JSONDecoder().decode([ExpenseSplit].self, from: $0) }
        return entry
    }

    func apply(_ entry: LedgerEntry) throws {
        let data = try entry.splits.map { try JSONEncoder().encode($0) }
        date = entry.date
        merchant = entry.merchant
        cents = entry.cents
        category = entry.category
        kindRaw = entry.kind.rawValue
        notes = entry.notes
        card = entry.card
        account = entry.account
        subcategory = entry.subcategory
        included = entry.included
        splitData = data
    }

}
@Model final class RecurringRule {
    var id: UUID = UUID()
    var name: String
    var cents: Int64
    var category: String
    var kindRaw: String
    var day: Int
    var patternData: Data?
    var financeID: String?
    var pattern: SchedulePattern { patternData.flatMap { try? JSONDecoder().decode(SchedulePattern.self, from: $0) } ?? SchedulePattern() }

    func occurrence(on date: Date, calendar: Calendar) -> WorkspaceOccurrence? {
        guard cents > 0, pattern.occurs(on: date, day: day, calendar: calendar) else { return nil }
        let stamp = FinanceBackup.dateKey(date, calendar: calendar)
        let identifier: String
        if let financeID { identifier = "pwa-recurring:\(financeID)/\(stamp)" }
        else if pattern.frequency == .monthly {
            let parts = calendar.dateComponents([.year, .month], from: date)
            identifier = "recurring:\(id):\(parts.year ?? 0)-\(parts.month ?? 0)"
        } else { identifier = "recurring:\(id):\(stamp)" }
        return .init(id: identifier, date: date, name: name, category: category,
                     kind: EntryKind(rawValue: kindRaw) ?? .expense, cents: cents)
    }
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
@Model final class StoredFinanceBackup {
    var document: Data
    init(document: Data) { self.document = document }
}

enum WidgetBridge {
    private struct Snapshot: Codable {
        let id: UUID
        let reports: [WidgetReport]
    }

    static var directory: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: BudgetStore.group)
    }

    private static func query(_ name: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "org.example.nativebudget.widget.v1",
         kSecAttrAccount as String: name]
    }

    private static func read(_ name: String) -> Data? {
        if let directory { return try? Data(contentsOf: directory.appendingPathComponent(name)) }
        var request = query(name)
        request[kSecReturnData as String] = true
        var value: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &value) == errSecSuccess else { return nil }
        return value as? Data
    }

    private static func write(_ data: Data, to name: String) throws {
        if let directory {
            try data.write(to: directory.appendingPathComponent(name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            return
        }
        // Use the first access group authorized by the final signature. No team ID in the IPA.
        var request = query(name)
        let attributes: [String: Any] = [kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        var result = SecItemUpdate(request as CFDictionary, attributes as CFDictionary)
        if result == errSecItemNotFound {
            request.merge(attributes) { _, new in new }
            result = SecItemAdd(request as CFDictionary, nil)
        }
        guard result == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(result)) }
    }

    private static var snapshot: Snapshot? {
        read("overview-v1").flatMap { try? JSONDecoder().decode(Snapshot.self, from: $0) }
    }

    static func publish(_ reports: [WidgetReport], force: Bool) throws {
        guard force || snapshot?.reports != reports else { return }
        let next = Snapshot(id: UUID(), reports: reports)
        try write(JSONEncoder().encode(next), to: "overview-v1")
        WidgetCenter.shared.reloadTimelines(ofKind: "BudgetOverview")
    }

    static func timeline(at now: Date) -> [WidgetReport] {
        guard let value = snapshot, value.reports.contains(where: { $0.contains(now) }) else { return [] }
        let receipt = Data(value.id.uuidString.utf8)
        if read("receipt-v1") != receipt { try? write(receipt, to: "receipt-v1") }
        return value.reports.filter { $0.end > now }
    }

    static var status: String {
        let storage = directory == nil ? "Private device storage." : "Shared App Group storage."
        if UserDefaults.standard.bool(forKey: "widgetPublishFailed") {
            return storage + " Could not update totals. Unlock your phone and try again."
        }
        if let value = snapshot, value.reports.contains(where: { $0.contains(Date()) }),
           read("receipt-v1") == Data(value.id.uuidString.utf8) {
            return storage + " Widget confirmed receipt of the latest totals."
        }
        return storage + " Waiting for the widget to read totals. If signing prevents sharing, the widget still opens Tracking."
    }
}

enum BudgetStore {
    static let group = "group.org.example.nativebudget"
    @MainActor static func occurrences(in window: WorkspacePeriod, entries: [StoredEntry], rules: [RecurringRule], preferences: WorkspacePreferences) -> [WorkspaceOccurrence] {
        let cal = Calendar.current
        let ids = Set(entries.map(\.id))
        let key = MonthlyPlan.key(window.start)
        let income = preferences.plannedIncome(key)
        let salaryDay = preferences.salaryDay
        return window.days.flatMap { date in
            var list = rules.compactMap { $0.occurrence(on: date, calendar: cal) }
            if let salaryDay, income > 0, SchedulePattern().occurs(on: date, day: salaryDay, calendar: cal) {
                let id = "pwa-recurring:salary/" + FinanceBackup.dateKey(date)
                list.append(.init(id: id, date: date, name: "Salary (planned)", category: "Income", kind: .income, cents: income))
            }
            return list.filter { !ids.contains($0.id) }
        }
    }

    @MainActor static func widgetOptions(_ totals: WorkspaceTotals, preferences: WorkspacePreferences,
                                         key: String, entries: [StoredEntry]) -> [WorkspaceRow] {
        var rows = WidgetSpending.options(totals, groups: preferences.groups, key: key)
        // Keep unbudgeted categories selectable even in months with no purchases.
        var ids = Set(rows.map(\.id))
        for entry in entries where entry.kindRaw == EntryKind.expense.rawValue {
            for part in entry.value.expenseContributions {
                let name = part.category.isEmpty ? "Uncategorized" : part.category
                let id = "expense:" + name.lowercased()
                guard ids.insert(id).inserted,
                      !preferences.groups.contains(where: { $0.matches(.expense, part.category) }) else { continue }
                rows.append(.init(id: id, name: name, kind: .expense, colorIndex: 7,
                                  planned: 0, actual: 0, upcoming: 0, groupID: nil))
            }
        }
        return rows
    }

    // Saves and preference changes publish immediately. A foreground transition
    // only needs to initialise this process, retry a failure or roll the period.
    @MainActor private static var publishedPeriod: WorkspacePeriod?

    @MainActor static func refreshWidgetOnActivation(_ context: ModelContext) {
        let defaults = UserDefaults.standard
        let active = WorkspacePeriod.active(at: Date(), startDay: defaults.integer(forKey: "workspaceStartDay"))
        if let publishedPeriod, publishedPeriod.start == active.start, publishedPeriod.end == active.end,
           !defaults.bool(forKey: "widgetPublishFailed") { return }
        refreshWidget(context)
    }

    @MainActor static func refreshWidget(_ context: ModelContext, force: Bool = false) {
        #if targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-ChartPreview") { return }
        #endif
        let defaults = UserDefaults.standard
        do {
            let startDay = defaults.integer(forKey: "workspaceStartDay")
            let preferences = try defaults.data(forKey: "workspacePreferences.v1").map {
                try JSONDecoder().decode(WorkspacePreferences.self, from: $0)
            } ?? WorkspacePreferences()
            let current = WorkspacePeriod.active(at: Date(), startDay: startDay)
            let next = WorkspacePeriod(month: current.end, startDay: startDay)
            let entries = try context.fetch(FetchDescriptor<StoredEntry>())
            let rules = try context.fetch(FetchDescriptor<RecurringRule>())
            let choices = WidgetPreferences.load()
            let theme = defaults.string(forKey: "workspaceTheme") ?? "Cream"
            let shared = WidgetBridge.directory != nil
            let reports = [current, next].map { period in
                let ledger = entries.filter { period.contains($0.date) }.map(\.value)
                let key = MonthlyPlan.key(period.start)
                let pending = occurrences(in: period, entries: entries, rules: rules, preferences: preferences)
                let totals = WorkspaceTotals(entries: ledger, pending: pending, groups: preferences.groups,
                    income: preferences.plannedIncome(key), key: key, allowance: preferences.allowance?.target(key))
                return WidgetReport(period: period, totals: totals,
                    categories: shared ? MonthSummary(entries: ledger, period: period).categories : [],
                    options: widgetOptions(totals, preferences: preferences, key: key, entries: entries),
                    choices: choices, theme: theme)
            }
            try WidgetBridge.publish(reports, force: force)
            publishedPeriod = current
            defaults.set(false, forKey: "widgetPublishFailed")
        } catch {
            defaults.set(true, forKey: "widgetPublishFailed")
        }
    }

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
        let schema = Schema([StoredEntry.self, RecurringRule.self, MonthlyPlan.self, IgnoredCSVEntry.self, StoredFinanceBackup.self])
        let config = ModelConfiguration(schema: schema, url: directory.appendingPathComponent("Budget.store"), cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: [config])
    }
    @MainActor private static func backupRecord(_ context: ModelContext) throws -> StoredFinanceBackup? {
        try context.fetch(FetchDescriptor<StoredFinanceBackup>()).first
    }

    @MainActor static func currentBackup(_ context: ModelContext) throws -> FinanceBackup {
        guard let record = try backupRecord(context) else { return FinanceBackup() }
        return try FinanceBackup(data: record.document)
    }

    @MainActor static func merchantHistory(_ context: ModelContext) throws -> MerchantHistory {
        let request = FetchDescriptor<StoredEntry>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        return try MerchantHistory(entries: context.fetch(request).map(\.value), backup: currentBackup(context))
    }

    @MainActor private static func storeBackup(_ document: FinanceBackup, into context: ModelContext) throws {
        let data = try document.encoded()
        if let record = try backupRecord(context) { record.document = data }
        else { context.insert(StoredFinanceBackup(document: data)) }
    }

    @MainActor static func updateBackup(into context: ModelContext, _ update: (inout FinanceBackup) throws -> Void) throws {
        var backup = try currentBackup(context)
        try update(&backup)
        do { try storeBackup(backup, into: context); try context.save() }
        catch { context.rollback(); throw error }
    }

    @MainActor private static func ledgerIDs(_ context: ModelContext) throws -> Set<String> {
        var ids = Set(try context.fetch(FetchDescriptor<StoredEntry>()).map(\.id))
        ids.formUnion(try context.fetch(FetchDescriptor<IgnoredCSVEntry>()).map(\.id))
        return ids
    }

    @MainActor static func importCSV(_ parsed: CSVImport.WalletImport, purchaseSign: Int, into context: ModelContext) throws -> ImportSummary {
        var ids = try ledgerIDs(context)
        var document = try currentBackup(context)
        if (document.csv ?? "").isEmpty { document.state["purchaseSign"] = purchaseSign }
        let existing = try document.walletRows()
        let recordedIDs = Set(CSVImport.walletEntries(existing, includeLegacyIDs: false).map { $0.entry.id })
        let incoming = CSVImport.walletEntries(parsed.rows, includeLegacyIDs: ids.contains { $0.hasPrefix("csv:") })
        let newCSVRows = zip(parsed.rows, incoming).filter { !recordedIDs.contains($0.1.entry.id) }.map { $0.0 }
        do {
            if !newCSVRows.isEmpty { try document.appendWalletRows(newCSVRows) }
            let projected = document.walletLedger(try document.walletRows())
            var projectedByID: [String: CSVImport.WalletEntry] = [:]
            for row in projected { projectedByID[row.entry.id] = row }
            var added = 0
            for row in incoming {
                guard !recordedIDs.contains(row.entry.id),
                      row.legacyID.map({ !ids.contains($0) }) ?? true,
                      ids.insert(row.entry.id).inserted,
                      let item = projectedByID[row.entry.id] else { continue }
                context.insert(StoredEntry(item.entry))
                added += 1
            }
            if !newCSVRows.isEmpty { try storeBackup(document, into: context); try context.save() }
            if added > 0 { BudgetStore.refreshWidget(context) }
            return ImportSummary(added: added, duplicates: incoming.count - added, skipped: parsed.skipped, repaired: parsed.repaired)
        } catch { context.rollback(); throw error }
    }

    @MainActor static func restoreBackup(_ backup: FinanceBackup, into context: ModelContext) throws -> FinanceBackup {
        let previous = try currentBackup(context)
        var restored = backup
        if restored.csv == nil { restored.csv = previous.csv }
        let rows = try restored.walletRows()
        var ids = try ledgerIDs(context)
        do {
            for id in restored.state["nativeExcludedIDs"] as? [String] ?? [] where ids.insert(id).inserted {
                context.insert(IgnoredCSVEntry(id: id))
            }
            for row in restored.walletLedger(rows, includeLegacyIDs: ids.contains { $0.hasPrefix("csv:") }) {
                guard row.legacyID.map({ !ids.contains($0) }) ?? true, ids.insert(row.entry.id).inserted else { continue }
                if row.excluded { context.insert(IgnoredCSVEntry(id: row.entry.id)) }
                else { context.insert(StoredEntry(row.entry)) }
            }
            for entry in restored.manualLedger() where ids.insert(entry.id).inserted {
                context.insert(StoredEntry(entry))
            }
            var scheduleIDs = Set(try context.fetch(FetchDescriptor<RecurringRule>()).compactMap(\.financeID))
            for row in restored.state["recurring"] as? [[String: Any]] ?? [] {
                guard let id = row["id"] as? String, let name = row["name"] as? String,
                      let amount = FinanceBackup.number(row["amount"]), amount >= 0,
                      scheduleIDs.insert(id).inserted else { continue }
                let kind = ((row["nativeKind"] ?? row["type"]) as? String).flatMap(EntryKind.init(rawValue:)) ?? .expense
                let rule = RecurringRule(name: name, cents: Int64(floor(amount * 100 + 0.5)),
                                         category: restored.categoryName(row["category"] as? String ?? ""),
                                         kind: kind, day: (row["day"] as? NSNumber)?.intValue ?? 1)
                rule.financeID = id
                rule.patternData = try JSONEncoder().encode(SchedulePattern(pwa: row))
                context.insert(rule)
            }
            try storeBackup(restored, into: context)
            try context.save()
            BudgetStore.refreshWidget(context)
            return restored
        } catch { context.rollback(); throw error }
    }

    @MainActor static func applyMerchantRules(into context: ModelContext, _ update: (inout FinanceBackup) -> Void) throws {
        var document = try currentBackup(context)
        let rows = try document.walletRows()
        let stored = try context.fetch(FetchDescriptor<StoredEntry>()).filter { $0.source == "csv" }
        let byID = Dictionary(uniqueKeysWithValues: stored.map { ($0.id, $0) })
        let includeLegacy = stored.contains { $0.id.hasPrefix("csv:") }
        let previous = document.walletLedger(rows, includeLegacyIDs: includeLegacy)
        update(&document)
        let updated = document.walletLedger(rows)
        do {
            for (oldRow, newRow) in zip(previous, updated) {
                let old = oldRow.entry
                let new = newRow.entry
                guard let entry = byID[old.id] ?? oldRow.legacyID.flatMap({ byID[$0] }) else { continue }
                if entry.category == old.category { entry.category = new.category }
                if entry.subcategory == old.subcategory { entry.subcategory = new.subcategory }
                if entry.included == old.included { entry.included = new.included }
            }
            try storeBackup(document, into: context)
            try context.save()
            BudgetStore.refreshWidget(context)
        } catch { context.rollback(); throw error }
    }

    @MainActor static func setPurchaseSign(_ sign: Int, into context: ModelContext) throws {
        var document = try currentBackup(context)
        guard document.purchaseSign != sign else { return }
        let rows = try document.walletRows()
        let stored = try context.fetch(FetchDescriptor<StoredEntry>()).filter { $0.source == "csv" }
        let includeLegacy = stored.contains { $0.id.hasPrefix("csv:") }
        let previous = document.walletLedger(rows, includeLegacyIDs: includeLegacy)
        document.state["purchaseSign"] = sign
        let updated = document.walletLedger(rows)
        let byID = Dictionary(uniqueKeysWithValues: stored.map { ($0.id, $0) })
        do {
            for (oldRow, newRow) in zip(previous, updated) {
                let old = oldRow.entry
                let new = newRow.entry
                guard let entry = byID[old.id] ?? oldRow.legacyID.flatMap({ byID[$0] }) else { continue }
                guard entry.kindRaw == EntryKind.expense.rawValue else { continue }
                var value = entry.value
                value.reverseExpenseDirection()
                if entry.cents == old.cents { value.cents = new.cents }
                try entry.apply(value)
                if entry.category == old.category { entry.category = new.category }
                if entry.kindRaw == old.kind.rawValue { entry.kindRaw = new.kind.rawValue }
                if entry.subcategory == old.subcategory { entry.subcategory = new.subcategory }
                if entry.included == old.included { entry.included = new.included }
            }
            try storeBackup(document, into: context)
            try context.save()
            BudgetStore.refreshWidget(context)
        } catch { context.rollback(); throw error }
    }

    @MainActor static func resetWalletEntry(_ entry: StoredEntry, into context: ModelContext) throws {
        var document = try currentBackup(context)
        let rows = try document.walletRows()
        let raw = CSVImport.walletEntries(rows, includeLegacyIDs: entry.id.hasPrefix("csv:"))
        guard let index = raw.firstIndex(where: { $0.entry.id == entry.id || $0.legacyID == entry.id }) else {
            throw BudgetError.invalidCSV("Choose the original Budget.csv to restore this payment's source values.")
        }
        var overrides = document.state["overrides"] as? [String: [String: Any]] ?? [:]
        overrides[rows[index].pwaID] = nil
        document.state["overrides"] = overrides
        do {
            let restored = document.walletLedger(rows)[index].entry
            try entry.apply(restored)
            try storeBackup(document, into: context)
            try context.save()
            BudgetStore.refreshWidget(context)
        } catch { context.rollback(); throw error }
    }

    struct ImportSummary {
        let added: Int
        let duplicates: Int
        let skipped: Int
        let repaired: Int

        var message: String {
            "\(added) added · \(duplicates) already imported or excluded · \(skipped) skipped · \(repaired) repaired"
        }
    }
    @MainActor static func add(_ entry: LedgerEntry, into context: ModelContext) throws {
        context.insert(StoredEntry(entry)); do { try context.save() } catch { context.rollback(); throw error }
        BudgetStore.refreshWidget(context)
    }
    @MainActor static func post(_ item: WorkspaceOccurrence, postedOn: Date, account: String? = nil, into context: ModelContext) throws {
        let id = item.id
        let existing = try context.fetch(FetchDescriptor<StoredEntry>(predicate: #Predicate { $0.id == id }))
        guard existing.isEmpty else { return }
        var entry = LedgerEntry(id: id, date: postedOn, merchant: item.name, cents: item.cents,
                            category: item.category, kind: item.kind, source: "recurring")
        entry.account = account
        try add(entry, into: context)
    }
}
