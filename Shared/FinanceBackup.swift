import Foundation

/// A local snapshot for entry shortcuts. Callers supply newest transactions first.
struct MerchantHistory {
    private var categories: [EntryKind: [String: Set<String>]] = [:]
    private var recent: [EntryKind: [String]] = [:]
    private var rules: [[String: Any]] = []
    private var backup: FinanceBackup?

    static func key(_ merchant: String) -> String {
        merchant.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    static func canGroup(_ key: String) -> Bool {
        !key.isEmpty && key != "correction" && key != "apple pay"
    }

    init(entries: [LedgerEntry] = [], backup: FinanceBackup? = nil) {
        self.backup = backup
        rules = backup?.state["rules"] as? [[String: Any]] ?? []
        for entry in entries where entry.splits?.isEmpty != false {
            let key = Self.key(entry.merchant)
            guard Self.canGroup(key) else { continue }
            if categories[entry.kind]?[key] == nil {
                recent[entry.kind, default: []].append(entry.merchant)
                categories[entry.kind, default: [:]][key] = []
            }
            let name = entry.category.trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty && name != "Uncategorized" && name != entry.kind.title {
                categories[entry.kind, default: [:]][key, default: []].insert(name)
            }
        }
    }

    // UI suggestions only. Never apply these defaults during import or Shortcut capture.
    private static let examples = [
        ("Carrefour", "Groceries"), ("Lidl", "Groceries"), ("Monoprix", "Groceries"),
        ("Spotify", "Subscriptions"), ("Netflix", "Subscriptions"), ("Disney+", "Subscriptions"),
        ("McDonald's", "Restaurants"), ("Burger King", "Restaurants"), ("SNCF", "Public transport")
    ]

    func matches(_ input: String, kind: EntryKind) -> [String] {
        let query = Self.key(input)
        let previous = recent[kind] ?? []
        let matching = previous.filter { query.isEmpty || (Self.key($0) != query && $0.localizedCaseInsensitiveContains(query)) }
        if !matching.isEmpty { return Array(matching.prefix(5)) }
        let seen = Set(previous.map(Self.key))
        let examples = kind == .expense ? Self.examples.map { $0.0 }.filter { !seen.contains(Self.key($0)) } : []
        return Array(examples.lazy.filter {
            query.isEmpty || (Self.key($0) != query && $0.localizedCaseInsensitiveContains(query))
        }.prefix(5))
    }

    func suggestion(for merchant: String, kind: EntryKind) -> String? {
        let key = Self.key(merchant)
        guard !key.isEmpty else { return nil }
        if kind == .expense, let backup {
            let rule = FinanceBackup.matchingRule(for: key, rules: rules)
            if let id = rule["category"] as? String {
                let name = backup.categoryName(id)
                return name == "Uncategorized" ? nil : name
            }
        }
        if let names = categories[kind]?[key], !names.isEmpty {
            return names.count == 1 ? names.first : nil
        }
        guard kind == .expense else { return nil }
        return Self.examples.first { Self.key($0.0) == key }?.1
    }
}

/// Stores the PWA document without dropping state keys that have no native editor yet.
struct FinanceBackup {
    static let format = "FinanceDashboardV3"
    var state: [String: Any]
    var csv: String?

    init(data: Data) throws {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw BudgetError.invalidCSV("Invalid Finance backup.")
        }
        let candidate = object["format"] as? String == Self.format
            ? object["state"] as? [String: Any]
            : object
        guard let candidate, String(describing: candidate["version"] ?? "") == "3",
              candidate["categories"] is [[String: Any]], candidate["allocations"] is [[String: Any]] else {
            throw BudgetError.invalidCSV("Expected a Finance PWA version 3 backup.")
        }
        state = candidate
        csv = object["csv"] as? String
    }

    init() {
        state = [
            "version": 3, "income": 0, "purchaseSign": 1,
            "allocations": [["id": "daily", "name": "Everyday spending", "amount": 0]],
            "categories": [[String: Any]](), "manual": [[String: Any]](),
            "overrides": [String: Any](), "settings": [String: Any]()
        ]
        csv = ""
    }

    mutating func saveAccount(_ account: AccountBook.Account) throws {
        guard state["accounts"] == nil || state["accounts"] is [[String: Any]] else {
            throw BudgetError.invalidCSV("Could not read the existing accounts. Your data is unchanged.")
        }
        var rows = state["accounts"] as? [[String: Any]] ?? []
        let index = rows.firstIndex { $0["id"] as? String == account.id }
        var row = index.map { rows[$0] } ?? ["id": account.id]
        row["name"] = account.name
        row["nativeType"] = account.type
        row["nativeHidden"] = account.hidden
        row["nativeDescription"] = account.detail
        row["opening"] = Double(account.opening) / 100
        row["start"] = account.start
        if let index { rows[index] = row } else { rows.append(row) }
        state["accounts"] = rows
    }

    var purchaseSign: Int { Self.number(state["purchaseSign"]) == -1 ? -1 : 1 }

    func encoded() throws -> Data {
        var envelope: [String: Any] = [
            "format": Self.format, "savedAt": ISO8601DateFormatter().string(from: Date()), "state": state
        ]
        if let csv { envelope["csv"] = csv }
        return try JSONSerialization.data(withJSONObject: envelope, options: [.prettyPrinted, .sortedKeys])
    }

    var tripFilters: [[String: String]] {
        let rows = settings()["trips"] ?? state["trips"]
        return (rows as? [[String: Any]] ?? []).map { $0.compactMapValues { $0 as? String } }
    }

    private func settings() -> [String: Any] { state["settings"] as? [String: Any] ?? [:] }
    var periodStart: Int { min(31, max(1, (settings()["budgetStartDay"] as? NSNumber)?.intValue ?? 1)) }
    var theme: String { settings()["theme"] as? String ?? "cream" }

    static func number(_ value: Any?) -> Double? {
        let number = (value as? NSNumber)?.doubleValue ?? (value as? String).flatMap(Double.init)
        guard let number, number.isFinite, abs(number) <= 1_000_000_000 else { return nil }
        return number
    }

    func walletRows() throws -> [CSVImport.WalletRow] {
        try CSVImport.walletRows(csv ?? "", allowClassified: true).rows
    }

    func categoryName(_ key: String) -> String {
        if key.isEmpty { return "Uncategorized" }
        return (state["categories"] as? [[String: Any]])?.first { $0["id"] as? String == key }?["name"] as? String ?? key
    }

    static func matchingRule(for merchant: String, rules: [[String: Any]]) -> [String: Any] {
        let normalized = merchant.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        return rules.first {
            guard let pattern = $0["pattern"] as? String, !pattern.isEmpty else { return false }
            return normalized.contains(pattern.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current))
        } ?? [:]
    }

    func walletLedger(_ rows: [CSVImport.WalletRow], includeLegacyIDs: Bool = false) -> [CSVImport.WalletEntry] {
        let overrides = state["overrides"] as? [String: [String: Any]] ?? [:]
        let rules = state["rules"] as? [[String: Any]] ?? []
        let raw = CSVImport.walletEntries(rows, purchaseSign: purchaseSign, includeLegacyIDs: includeLegacyIDs)
        var result: [CSVImport.WalletEntry] = []
        for (row, source) in zip(rows, raw) {
            let edits = overrides[row.pwaID] ?? [:]
            var entry = source.entry
            let sign = Double(purchaseSign)
            if let merchant = edits["merchant"] as? String { entry.merchant = merchant }
            if let amount = Self.number(edits["amount"]) {
                entry.cents = Int64(floor(amount * sign * 100 + 0.5))
            }
            if let date = edits["date"] as? String, let converted = CSVImport.walletDate(date) { entry.date = converted }
            let rule = Self.matchingRule(for: entry.merchant, rules: rules)
            let category = edits["category"] as? String ?? rule["category"] as? String ?? ""
            entry.category = categoryName(category)
            applyDetails(edits, to: &entry)
            entry.subcategory = edits["sub"] as? String ?? rule["sub"] as? String
            entry.included = edits["include"] as? Bool ?? rule["include"] as? Bool
            entry.kind = ((edits["nativeKind"] ?? edits["type"]) as? String).flatMap(EntryKind.init(rawValue:)) ?? .expense
            if overrides[row.pwaID] == nil, entry.merchant.lowercased() == "correction", entry.cents < 0 {
                let prefix = row.rawDate.prefix(10)
                let precedingRows = rows.prefix(result.count).suffix(12)
                if let match = zip(precedingRows, result.suffix(12)).reversed().first(where: {
                    $0.0.rawDate.prefix(10) == prefix && $0.1.entry.cents == -entry.cents
                }) {
                    entry.category = match.1.entry.category
                    entry.kind = match.1.entry.kind
                    entry.subcategory = match.1.entry.subcategory
                    entry.included = match.1.entry.included
                }
            }
            result.append(.init(entry: entry, legacyID: source.legacyID, excluded: edits["type"] as? String == "ignore"))
        }
        return result
    }

    func manualLedger() -> [LedgerEntry] {
        let manual = state["manual"] as? [[String: Any]] ?? []
        let overrides = state["overrides"] as? [String: [String: Any]] ?? [:]
        return manual.compactMap { record in
            guard let id = record["id"] as? String else { return nil }
            let row = record.merging(overrides[id] ?? [:]) { _, edit in edit }
            guard let day = row["date"] as? String, let date = CSVImport.walletDate(day),
                  let merchant = row["merchant"] as? String, let amount = Self.number(row["amount"]) else { return nil }
            let occurrence = row["scheduleOccurrence"] as? String
            let kind = ((row["nativeKind"] ?? row["type"]) as? String).flatMap(EntryKind.init(rawValue:)) ?? .expense
            let nativeID = Self.manualID(id, occurrence: occurrence)
            var entry = LedgerEntry(id: nativeID, date: date,
                               merchant: merchant, cents: Int64(floor(amount * 100 + 0.5)),
                               category: categoryName(row["category"] as? String ?? ""), kind: kind,
                               source: occurrence == nil ? "pwa" : "recurring")
            applyDetails(row, to: &entry)
            return entry
        }
    }

    static func manualID(_ id: String, occurrence: String?) -> String {
        if id.hasPrefix("native:") { return String(id.dropFirst("native:".count)) }
        if let occurrence { return "pwa-recurring:" + occurrence }
        return "pwa:" + id
    }

    private func applyDetails(_ row: [String: Any], to entry: inout LedgerEntry) {
        entry.notes = row["notes"] as? String
        if let card = row["card"] as? String { entry.card = card }
        entry.account = row["account"] as? String
        entry.subcategory = row["sub"] as? String
        entry.included = row["include"] as? Bool
        entry.splits = (row["splits"] as? [[String: Any]])?.compactMap { split in
            guard let amount = Self.number(split["amount"]) else { return nil }
            return ExpenseSplit(category: categoryName(split["category"] as? String ?? ""),
                                subcategory: split["sub"] as? String ?? "", cents: Int64(floor(amount * 100 + 0.5)))
        }
    }

    static func csvText(_ rows: [CSVImport.WalletRow]) -> String {
        "Date,Merchant,Amount,Card\n" + rows.map {
            [$0.rawDate, $0.merchant, String($0.amount), $0.card].map(Self.csvCell).joined(separator: ",")
        }.joined(separator: "\n")
    }

    static func csvCell(_ field: String) -> String {
        "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    static func dateKey(_ date: Date, calendar: Calendar = Calendar(identifier: .gregorian)) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}

extension FinanceBackup {
    mutating func appendWalletRows(_ rows: [CSVImport.WalletRow]) throws {
        let existing = try walletRows()
        var overrides = state["overrides"] as? [String: [String: Any]] ?? [:]
        let originalOverrides = overrides
        overrides = overrides.filter { !$0.key.hasPrefix("csv-") }
        for (index, row) in existing.enumerated() { overrides["csv-\(index)"] = originalOverrides[row.pwaID] }
        state["overrides"] = overrides
        csv = Self.csvText(existing + rows)
    }

    func exporting(entries: [LedgerEntry], exclusions: Set<String>, startDay: Int, theme: String) throws -> FinanceBackup {
        var copy = self
        // Preserve the source document's sign so unchanged override amounts keep their meaning.
        let wallet = try walletRows()
        let raw = walletLedger(wallet, includeLegacyIDs: entries.contains { $0.id.hasPrefix("csv:") } || exclusions.contains { $0.hasPrefix("csv:") })
        let byID = Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0) })
        var used = Set<String>()
        var overrides = state["overrides"] as? [String: [String: Any]] ?? [:]
        var categories = state["categories"] as? [[String: Any]] ?? []
        func category(_ name: String) -> String {
            if name.isEmpty || name == "Uncategorized" { return "" }
            if let id = categories.first(where: { $0["name"] as? String == name })?["id"] as? String { return id }
            let id = "native-" + name
            categories.append(["id": id, "name": name, "limit": 0])
            return id
        }
        func fields(_ entry: LedgerEntry, sign: Int = 1) -> [String: Any] {
            [
                "date": Self.dateKey(entry.date), "merchant": entry.merchant,
                "amount": Double(entry.cents) * Double(sign) / 100,
                "category": category(entry.category), "notes": entry.notes ?? "",
                "card": entry.card ?? "", "account": entry.account ?? "",
                "sub": entry.subcategory ?? "", "include": entry.included ?? true,
                "type": entry.kind == .income ? "income" : "expense",
                "nativeKind": entry.kind.rawValue,
                "splits": (entry.splits ?? []).map { split in [
                    "category": category(split.category), "sub": split.subcategory,
                    "amount": Double(split.cents) / 100
                ] as [String: Any] }
            ]
        }
        for (row, original) in zip(wallet, raw) {
            let ids = [original.entry.id] + [original.legacyID].compactMap { $0 }
            if ids.contains(where: exclusions.contains) {
                var edit = overrides[row.pwaID] ?? [:]
                edit["include"] = false
                edit["type"] = "ignore"
                edit["splits"] = [[String: Any]]()
                overrides[row.pwaID] = edit
            } else if let current = ids.compactMap({ byID[$0] }).first {
                used.insert(current.id)
                if current != original.entry {
                    var update = fields(current, sign: purchaseSign)
                    if Calendar.current.isDate(current.date, inSameDayAs: original.entry.date) { update["date"] = nil }
                    if current.category == original.entry.category { update["category"] = nil }
                    if current.cents == original.entry.cents { update["amount"] = nil }
                    if current.merchant == original.entry.merchant { update["merchant"] = nil }
                    if current.kind == original.entry.kind { update["type"] = nil; update["nativeKind"] = nil }
                    if current.included == original.entry.included { update["include"] = nil }
                    if current.notes == original.entry.notes { update["notes"] = nil }
                    if current.card == nil || current.card == original.entry.card { update["card"] = nil }
                    if current.account == original.entry.account { update["account"] = nil }
                    if current.subcategory == original.entry.subcategory { update["sub"] = nil }
                    if current.splits == original.entry.splits { update["splits"] = nil }
                    overrides[row.pwaID] = (overrides[row.pwaID] ?? [:]).merging(update) { _, new in new }
                }
            }
        }
        let manuals = manualLedger()
        let originals = state["manual"] as? [[String: Any]] ?? []
        let validByID = Dictionary(manuals.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var manual: [[String: Any]] = []
        for row in originals {
            guard let id = row["id"] as? String else { manual.append(row); continue }
            let nativeID = Self.manualID(id, occurrence: row["scheduleOccurrence"] as? String)
            guard let original = validByID[nativeID] else { manual.append(row); continue }
            guard let current = byID[nativeID] else { overrides[id] = nil; continue }
            used.insert(nativeID)
            if current != original { overrides[id] = (overrides[id] ?? [:]).merging(fields(current)) { _, new in new } }
            manual.append(row)
        }
        for entry in entries where !used.contains(entry.id) {
            var row = fields(entry)
            row["id"] = "native:" + entry.id
            if entry.id.hasPrefix("pwa-recurring:") {
                row["scheduleOccurrence"] = String(entry.id.dropFirst("pwa-recurring:".count))
            }
            manual.append(row)
        }
        var settings = state["settings"] as? [String: Any] ?? [:]
        settings["budgetStartDay"] = startDay
        settings["theme"] = theme
        copy.state["settings"] = settings
        copy.state["categories"] = categories
        copy.state["overrides"] = overrides
        copy.state["manual"] = manual
        copy.state["nativeExcludedIDs"] = exclusions.sorted()
        return copy
    }

    func ledgerCSV(_ entries: [LedgerEntry]) -> Data {
        let header = "Date,Merchant,Amount,Card,Type,Category,Subcategory,Include,Account,Notes"
        let categories = state["categories"] as? [[String: Any]] ?? []
        let rows = entries.map { entry -> String in
            let category = categories.first { $0["name"] as? String == entry.category }?["id"] as? String
            let amount = NSDecimalNumber(decimal: Decimal(entry.cents) / 100).stringValue
            let fields = [
                Self.dateKey(entry.date), entry.merchant, amount, entry.card ?? "", entry.kind.rawValue,
                category ?? (entry.category == "Uncategorized" ? "" : entry.category), entry.subcategory ?? "",
                String(entry.included ?? true), entry.account ?? "", entry.notes ?? ""
            ]
            return fields.map(Self.csvCell).joined(separator: ",")
        }
        return Data(([header] + rows).joined(separator: "\r\n").utf8)
    }
}

extension FinanceBackup {
    func workspacePreferences() -> WorkspacePreferences {
        var preferences = WorkspacePreferences()
        let plans = state["monthly"] as? [String: [String: Any]] ?? [:]
        let settings = state["settings"] as? [String: Any] ?? [:]
        let salary = (settings["salaryDay"] as? NSNumber)?.intValue ?? 0
        preferences.salaryDay = (1...31).contains(salary) ? salary : nil
        func cents(_ value: Any?) -> Int64 { Int64(floor(max(0, Self.number(value) ?? 0) * 100 + 0.5)) }
        func targets(_ field: String, id: String, fallback: Int64) -> [String: Int64] {
            plans.mapValues { plan in
                let items = plan[field] as? [String: Any]
                guard let value = items?[id] else { return fallback }
                return cents(value)
            }
        }

        preferences.baseIncome = cents(state["income"])
        preferences.income = plans.mapValues { cents($0["income"]) }
        var items: [WorkspacePlanItem] = []
        for row in state["categories"] as? [[String: Any]] ?? [] {
            guard let id = row["id"] as? String, let name = row["name"] as? String else { continue }
            let base = cents(row["limit"])
            items.append(.init(id: "c:" + id, name: name, category: name, base: base, targets: targets("limits", id: id, fallback: base)))
        }
        for row in state["allocations"] as? [[String: Any]] ?? [] {
            guard let id = row["id"] as? String, let name = row["name"] as? String else { continue }
            let base = cents(row["amount"])
            let item = WorkspacePlanItem(id: "a:" + id, name: name, category: nil, base: base, targets: targets("allocations", id: id, fallback: base))
            if id == "daily" { preferences.allowance = item } else { items.append(item) }
        }
        let colors = ["#997410", "#189c90", "#1767ac", "#bf654e", "#8970d9", "#458f63", "#9a628d", "#687b91"]
        func purpose(_ name: String) -> EntryKind {
            let text = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            if ["invest", "pension", "etf", "bourse"].contains(where: { text.contains($0) }) { return .investment }
            if ["sav", "emergency", "epargne", "reserve"].contains(where: { text.contains($0) }) { return .savings }
            return .expense
        }
        let byID = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var claimed = Set<String>()
        var groups = Set<String>()
        for config in settings["budgetGroups"] as? [[String: Any]] ?? [] {
            guard let id = config["id"] as? String, groups.insert(id).inserted,
                  let name = config["name"] as? String, let members = config["members"] as? [String] else { continue }
            let claimedItems = members.compactMap { byID[$0] }.filter { claimed.insert($0.id).inserted }
            let kind = (config["purpose"] as? String).flatMap(EntryKind.init(rawValue:)) ?? purpose(name)
            let color = (config["color"] as? String).flatMap { colors.firstIndex(of: $0) } ?? 7
            preferences.groups.append(.init(name: name, kind: kind, categories: claimedItems.compactMap(\.category),
                                            colorIndex: color, items: claimedItems, financeID: id, icon: config["icon"] as? String))
        }
        for item in items where claimed.insert(item.id).inserted {
            preferences.groups.append(.init(name: item.name, kind: purpose(item.name), categories: [item.category].compactMap { $0 },
                                            colorIndex: preferences.groups.count % colors.count, items: [item]))
        }
        return preferences
    }
}

struct BackupSchedule {
    let id: String
    let name: String
    let cents: Int64
    let category: String
    let kind: EntryKind
    let day: Int
    let pattern: SchedulePattern
}

extension FinanceBackup {
    mutating func exportSchedules(_ schedules: [BackupSchedule], salaryDay: Int?) {
        let originals = state["recurring"] as? [[String: Any]] ?? []
        var categories = state["categories"] as? [[String: Any]] ?? []
        state["recurring"] = schedules.map { item -> [String: Any] in
            var row = originals.first { $0["id"] as? String == item.id } ?? [:]
            for key in ["start", "end", "weekdays", "months", "yearMonth"] { row[key] = nil }
            row.merge(item.pattern.pwaFields) { _, updated in updated }
            row["id"] = item.id
            row["name"] = item.name
            row["amount"] = Double(item.cents) / 100
            row["type"] = item.kind == .income ? "income" : "expense"
            row["nativeKind"] = item.kind.rawValue
            row["day"] = item.day
            if item.category == "Uncategorized" || item.category.isEmpty { row["category"] = "" }
            else if let category = categories.first(where: { $0["name"] as? String == item.category }) {
                row["category"] = category["id"]
            } else {
                let id = "native-" + item.category
                categories.append(["id": id, "name": item.category, "limit": 0])
                row["category"] = id
            }
            return row
        }
        state["categories"] = categories
        var settings = state["settings"] as? [String: Any] ?? [:]
        settings["salaryDay"] = salaryDay ?? 0
        state["settings"] = settings
    }
}

enum PlanningMath {
    static func loan(principal: Double, annualPercent: Double, months: Int) -> (payment: Double, interest: Double)? {
        guard months > 0 else { return nil }
        let balance = max(0, principal)
        let rate = max(0, annualPercent) / 1200
        let payment = rate == 0 ? balance / Double(months) : balance * rate / -expm1(-Double(months) * log1p(rate))
        return (payment, max(0, payment * Double(months) - balance))
    }

    static func purchasingPower(_ values: [Double], inflation: Double) -> [Double] {
        values.enumerated().map { year, value in
            value / pow(1 + max(0, inflation) / 100, Double(year))
        }
    }

    static func projection(initial: Double, monthly: Double, annualPercent: Double, years: Int) -> [Double] {
        let factor = pow(1 + annualPercent / 100, 1.0 / 12)
        var value = initial
        var points = [value]
        guard years > 0 else { return points }
        for month in 1...(years * 12) {
            value = value * factor + monthly
            if month % 12 == 0 { points.append(value) }
        }
        return points
    }
}

extension FinanceBackup {
    func projectionStartingCapital() -> Double {
        let accounts = state["accounts"] as? [[String: Any]] ?? []
        let transfers = state["transfers"] as? [[String: Any]] ?? []
        let today = Self.dateKey(Date())
        let wallet = (try? walletRows()) ?? []
        let overrides = state["overrides"] as? [String: [String: Any]] ?? [:]
        let effective = zip(wallet, walletLedger(wallet)).map { row, value in
            (account: overrides[row.pwaID]?["account"] as? String ?? "", entry: value.entry, excluded: value.excluded)
        }
        let manual = state["manual"] as? [[String: Any]] ?? []
        let manualAccounts = Dictionary(manual.compactMap { row -> (String, String)? in
            guard let id = row["id"] as? String else { return nil }
            let account = overrides[id]?["account"] as? String ?? row["account"] as? String ?? ""
            return (Self.manualID(id, occurrence: row["scheduleOccurrence"] as? String), account)
        }, uniquingKeysWith: { first, _ in first })
        let all = effective + manualLedger().map { (account: manualAccounts[$0.id] ?? "", entry: $0, excluded: false) }
        return accounts.reduce(0) { total, account in
            guard let id = account["id"] as? String else { return total }
            let start = account["start"] as? String ?? "9999-99"
            let opening = Self.number(account["opening"]) ?? 0
            let delta = all.filter {
                let date = Self.dateKey($0.entry.date)
                return !$0.excluded && $0.account == id && date <= today && String(date.prefix(7)) >= start
            }.reduce(0.0) {
                let amount = Double($1.entry.cents) / 100
                switch $1.entry.kind {
                case .income: return $0 + amount
                case .expense: return $0 - amount
                default: return $0
                }
            }
            let moved = transfers.reduce(0.0) { sum, transfer in
                guard let day = transfer["date"] as? String, day <= today,
                      String(day.prefix(7)) >= start, let amount = Self.number(transfer["amount"]) else { return sum }
                return sum + (transfer["to"] as? String == id ? amount : 0) - (transfer["from"] as? String == id ? amount : 0)
            }
            return total + opening + delta + moved
        }
    }
}

extension FinanceBackup {
    mutating func exportWorkspace(_ preferences: WorkspacePreferences) {
        let palette = ["#997410", "#189c90", "#1767ac", "#bf654e", "#8970d9", "#458f63", "#9a628d", "#687b91"]
        var categories = state["categories"] as? [[String: Any]] ?? []
        var allocations = state["allocations"] as? [[String: Any]] ?? []
        var settings = state["settings"] as? [String: Any] ?? [:]
        var monthlyKeys = Set(preferences.income.keys)
        var groups: [[String: Any]] = []
        var plannedItems: [[WorkspacePlanItem]] = []
        var adjustments: [String] = []

        func put(_ record: [String: Any], _ id: String, in rows: inout [[String: Any]]) {
            if let index = rows.firstIndex(where: { $0["id"] as? String == id }) {
                rows[index].merge(record) { _, value in value }
            } else { rows.append(record) }
        }

        for group in preferences.groups {
            let id = group.financeID ?? group.id.uuidString
            let fallbackCategories = group.categories.map { name -> WorkspacePlanItem in
                let id = categories.first { $0["name"] as? String == name }?["id"] as? String ?? "native-" + name
                return .init(id: "c:" + id, name: name, category: name, base: 0, targets: [:])
            }
            let items = group.items ?? fallbackCategories
            let adjustment = "native-target-" + id
            let members = items.map(\.id) + (items.contains { $0.id == "a:" + adjustment } ? [] : ["a:" + adjustment])
            let color = palette[abs(group.colorIndex % palette.count)]
            groups.append(["id": id, "name": group.name, "icon": group.icon ?? "grid",
                           "color": color, "purpose": group.kind.rawValue, "members": members])
            adjustments.append(adjustment)
            monthlyKeys.formUnion(group.targets.keys)
            plannedItems.append(items)
            for item in items {
                let key = String(item.id.dropFirst(2))
                monthlyKeys.formUnion(item.targets.keys)
                if item.category != nil {
                    put(["id": key, "name": item.name, "limit": Double(item.base) / 100], key, in: &categories)
                } else {
                    put(["id": key, "name": item.name, "amount": Double(item.base) / 100], key, in: &allocations)
                }
            }
            if !items.contains(where: { $0.id == "a:" + adjustment }) {
                put(["id": adjustment, "name": group.name + " target", "amount": 0], adjustment, in: &allocations)
            }
        }
        if let allowance = preferences.allowance {
            monthlyKeys.formUnion(allowance.targets.keys)
            put(["id": "daily", "name": allowance.name, "amount": Double(allowance.base) / 100], "daily", in: &allocations)
        }

        var prior = state["monthly"] as? [String: [String: Any]] ?? [:]
        for key in monthlyKeys.sorted() {
            let parts = key.split(separator: "-").compactMap { Int($0) }
            guard parts.count == 2, (1...9999).contains(parts[0]), (1...12).contains(parts[1]) else { continue }
            let month = String(format: "%04d-%02d", parts[0], parts[1])
            var row = prior[month] ?? [:]
            var limits = row["limits"] as? [String: Any] ?? [:]
            var fixed = row["allocations"] as? [String: Any] ?? [:]
            row["income"] = Double(preferences.plannedIncome(key)) / 100
            for (index, group) in preferences.groups.enumerated() {
                var remaining = group.target(key)
                for item in plannedItems[index] {
                    let used = min(remaining, item.target(key))
                    remaining -= used
                    let id = String(item.id.dropFirst(2))
                    if item.category != nil { limits[id] = Double(used) / 100 }
                    else { fixed[id] = Double(used) / 100 }
                }
                let adjustment = adjustments[index]
                let assignedAdjustment = Self.number(fixed[adjustment]) ?? 0
                fixed[adjustment] = (plannedItems[index].contains { $0.id == "a:" + adjustment } ? assignedAdjustment : 0) + Double(remaining) / 100
            }
            if let allowance = preferences.allowance { fixed["daily"] = Double(allowance.target(key)) / 100 }
            row["limits"] = limits
            row["allocations"] = fixed
            prior[month] = row
        }
        settings["salaryDay"] = preferences.salaryDay ?? 0
        settings["budgetGroups"] = groups
        state["settings"] = settings
        state["monthly"] = prior
        state["income"] = Double(preferences.baseIncome ?? 0) / 100
        state["categories"] = categories
        state["allocations"] = allocations
    }
}

struct AccountBook {
    struct Account: Identifiable {
        let id: String
        let name: String
        let type: String
        let opening: Int64
        let start: String
        var hidden = false
        var detail = ""
        var cash: Bool { type == "Everyday" || type == "Credit" }
    }

    struct Transfer: Identifiable {
        let id: String
        let date: Date
        let route: String
        let from: String
        let to: String
        let cents: Int64
    }
    let accounts: [Account]
    private(set) var transfers: [Transfer] = []
    private var movements: [String: [String: Int64]] = [:]

    init(state: [String: Any] = [:], entries: [LedgerEntry] = []) {
        var seen = Set<String>()
        func cents(_ value: Any?) -> Int64? {
            guard let number = FinanceBackup.number(value) else { return nil }
            return Int64(exactly: (number * 100).rounded())
        }
        let records = state["accounts"] as? [[String: Any]] ?? []
        accounts = records.compactMap { row in
            guard let id = row["id"] as? String, !id.isEmpty, seen.insert(id).inserted else { return nil }
            return Account(id: id, name: row["name"] as? String ?? "Account",
                           type: row["nativeType"] as? String ?? "Everyday",
                           opening: cents(row["opening"]) ?? 0,
                           start: row["start"] as? String ?? "0001-01",
                           hidden: row["nativeHidden"] as? Bool ?? false,
                           detail: row["nativeDescription"] as? String ?? "")
        }
        let starts = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0.start) })
        func eligible(_ id: String, _ day: String) -> Bool {
            guard let start = starts[id] else { return false }
            return String(day.prefix(7)) >= start
        }
        for entry in entries where entry.kind == .income || entry.kind == .expense {
            guard let id = entry.account else { continue }
            let day = FinanceBackup.dateKey(entry.date)
            if eligible(id, day) {
                movements[id, default: [:]][day, default: 0] += entry.kind == .income ? entry.cents : -entry.cents
            }
        }
        let names = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0.name) })
        for row in state["transfers"] as? [[String: Any]] ?? [] {
            guard let from = row["from"] as? String, let to = row["to"] as? String,
                  let day = row["date"] as? String, let value = cents(row["amount"]) else { continue }
            if let date = CSVImport.walletDate(day) {
                let route = (names[from] ?? "Unknown") + " → " + (names[to] ?? "Unknown")
                transfers.append(Transfer(id: row["id"] as? String ?? "legacy-\(transfers.count)",
                                          date: date, route: route, from: from, to: to, cents: value))
            }
            if eligible(from, day) { movements[from, default: [:]][day, default: 0] -= value }
            if eligible(to, day) { movements[to, default: [:]][day, default: 0] += value }
        }
    }

    func balance(_ account: Account, through day: String) -> Int64 {
        guard day >= account.start else { return 0 }
        return (movements[account.id] ?? [:]).reduce(account.opening) { sum, event in
            sum + (event.key <= day ? event.value : 0)
        }
    }

    func total(on date: Date = Date(), cashOnly: Bool = false) -> Int64 {
        let day = FinanceBackup.dateKey(date)
        return accounts.reduce(0) { sum, account in
            sum + (cashOnly && !account.cash ? 0 : balance(account, through: day))
        }
    }

    // A live account balance is the starting point. Overdue items remain in
    // Activity for confirmation until they become actual account movements.
    func cashForecast(period: WorkspacePeriod, pending: [WorkspaceOccurrence],
                      today: Date = Date()) -> [(date: Date, cents: Int64)] {
        let calendar = period.calendar
        let first = calendar.startOfDay(for: today)
        var changes: [Date: Int64] = [:]
        for item in pending where item.date >= first && period.contains(item.date) {
            let day = calendar.startOfDay(for: item.date)
            changes[day, default: 0] += item.kind == .income ? item.cents : -item.cents
        }
        var projected: Int64 = 0
        return period.days.map { day in
            projected += changes[day, default: 0]
            return (day, total(on: day, cashOnly: true) + projected)
        }
    }

    func history(since start: Date, through end: Date = Date()) -> [(date: Date, cents: Int64)] {
        let first = FinanceBackup.dateKey(start)
        let last = FinanceBackup.dateKey(end)
        if first >= last { return [(end, total(on: end))] }
        var changes: [String: Int64] = [first: total(on: start), last: 0]
        for account in accounts {
            let opening = account.start + "-01"
            if opening > first && opening <= last { changes[opening, default: 0] += account.opening }
            for (day, value) in movements[account.id] ?? [:] where day > first && day <= last {
                changes[day, default: 0] += value
            }
        }
        var balance: Int64 = 0
        return changes.keys.sorted().compactMap { day in
            guard let date = CSVImport.walletDate(day) else { return nil }
            balance += changes[day] ?? 0
            return (date, balance)
        }
    }
}
