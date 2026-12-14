import Foundation

public enum EntryKind: String, Codable, CaseIterable, Identifiable {
    case expense, income, savings, investment
    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }
}

public struct ExpenseSplit: Codable, Equatable, Identifiable {
    public var id = UUID()
    public var category: String
    public var subcategory: String
    public var cents: Int64

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.category == rhs.category && lhs.subcategory == rhs.subcategory && lhs.cents == rhs.cents
    }
}

public struct LedgerEntry: Codable, Identifiable, Equatable {
    public var id: String
    public var date: Date
    public var merchant: String
    public var cents: Int64
    public var category: String
    public var kind: EntryKind
    public var source: String
    public var notes: String?
    public var card: String?
    public var account: String?
    public var subcategory: String?
    public var splits: [ExpenseSplit]?
    public var included: Bool?

    var filterCategories: [String] {
        kind == .expense ? expenseContributions.map(\.category) : [category]
    }

    func amount(in filter: String) -> Int64? {
        if filter.isEmpty { return cents }
        guard kind == .expense else { return category == filter ? cents : nil }
        let parts = expenseContributions.filter { $0.category == filter }
        return parts.isEmpty ? nil : parts.reduce(0) { $0 + $1.cents }
    }

    var expenseContributions: [ExpenseSplit] {
        if let splits, !splits.isEmpty { return splits }
        return [.init(category: category, subcategory: subcategory ?? "", cents: cents)]
    }
    mutating func reverseExpenseDirection() {
        guard kind == .expense else { return }
        cents = -cents
        splits = splits?.map { part in
            var reversed = part
            reversed.cents = -part.cents
            return reversed
        }
    }
    public init(id: String = UUID().uuidString, date: Date = Date(), merchant: String, cents: Int64, category: String, kind: EntryKind, source: String = "manual") {
        self.id = id; self.date = date; self.merchant = merchant; self.cents = cents; self.category = category; self.kind = kind; self.source = source
    }
}
public enum BudgetError: LocalizedError {
    case invalidAmount, invalidCSV(String), unsupportedCurrency, noSharedContainer
    public var errorDescription: String? {
        switch self {
        case .invalidAmount: return "Enter a positive amount with at most two decimal places."
        case .invalidCSV(let message): return message
        case .unsupportedCurrency: return "Only EUR amounts are supported in this version."
        case .noSharedContainer: return "The shared App Group is unavailable. Check signing and capabilities."
        }
    }
}
public enum Money {
    static func transactionCents(_ text: String, kind: EntryKind, refund: Bool) throws -> Int64 {
        let value = try cents(text)
        guard value != 0 else { throw BudgetError.invalidAmount }
        guard kind == .expense else {
            guard value > 0 else { throw BudgetError.invalidAmount }
            return value
        }
        return refund ? -abs(value) : abs(value)
    }

    public static func cents(_ text: String) throws -> Int64 {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "€", with: "").replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "\u{00a0}", with: "").replacingOccurrences(of: ",", with: ".")
        guard s.range(of: #"^[+-]?\d+(\.\d{1,2})?$"#, options: .regularExpression) != nil,
              let value = Decimal(string: s, locale: Locale(identifier: "en_US_POSIX")), abs(value) <= 1_000_000_000 else { throw BudgetError.invalidAmount }
        return NSDecimalNumber(decimal: value * 100).int64Value
    }
    public static func positive(_ text: String) throws -> Int64 {
        let n = try cents(text); guard n > 0 else { throw BudgetError.invalidAmount }; return n
    }
    // Group the integer digits only. Keep the locale's currency placement,
    // negative sign and decimal separator, including in four-digit amounts.
    private static func spaced(_ ungrouped: String) -> String {
        guard let start = ungrouped.firstIndex(where: { $0.isNumber }) else { return ungrouped }
        let digits = ungrouped[start...].prefix(while: { $0.isNumber })
        let count = digits.count
        guard count > 3 else { return ungrouped }
        var result = String(ungrouped[..<start])
        var remaining = count
        for digit in digits {
            if remaining < count && remaining.isMultiple(of: 3) { result.append(" ") }
            result.append(digit)
            remaining -= 1
        }
        result += ungrouped[digits.endIndex...]
        return result
    }

    public static func format(_ cents: Int64) -> String {
        currency(Decimal(cents) / 100)
    }

    static func currency(_ euros: Decimal, locale: Locale = .autoupdatingCurrent) -> String {
        spaced(euros.formatted(.currency(code: "EUR").grouping(.never).locale(locale)))
    }

    static func compact(_ cents: Int64, locale: Locale = .autoupdatingCurrent) -> String {
        spaced((Decimal(cents) / 100).formatted(.number.grouping(.never).precision(.fractionLength(0...2)).locale(locale)))
    }
}
public struct CategoryTotal: Identifiable, Equatable, Codable {
    public var name: String; public var cents: Int64
    public var id: String { name }
}
public struct MonthSummary {
    public var income: Int64 = 0, expenses: Int64 = 0, savings: Int64 = 0, investments: Int64 = 0
    public var setAside: Int64 { savings + investments }
    public var remaining: Int64 { income - expenses - setAside }
    public var categories: [CategoryTotal] = []
    public init(entries: [LedgerEntry], month: Date = Date(), calendar: Calendar = .current, period: WorkspacePeriod? = nil) {
        var totals: [String: Int64] = [:]
        for entry in entries where period?.contains(entry.date) ?? calendar.isDate(entry.date, equalTo: month, toGranularity: .month) {
            switch entry.kind {
            case .income: income += entry.cents
            case .savings: savings += entry.cents
            case .investment: investments += entry.cents
            case .expense:
                expenses += entry.cents
                for split in entry.expenseContributions { totals[split.category, default: 0] += split.cents }
            }
        }
        categories = totals.map { CategoryTotal(name: $0.key, cents: $0.value) }.sorted { $0.cents == $1.cents ? $0.name < $1.name : $0.cents > $1.cents }
    }
}

private extension String {
    var trimmedCSVField: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

public enum CSVImport {
    public struct WalletRow {
        public let index: Int
        public let rawDate: String
        public let merchant: String
        public let amount: Double
        public let card: String

        public var pwaID: String { "csv-\(index)" }

        // This is the integer signature used by Finance PWA's cumulative merge.
        public var rawCents: Int64 { Int64(floor(amount * 100 + 0.5)) }
    }

    public struct WalletImport {
        public let rows: [WalletRow]
        public let skipped: Int
        public let repaired: Int
    }

    public struct WalletEntry {
        public let entry: LedgerEntry
        // Keep edits and deletions made by builds using the old date/absolute-amount ID.
        public let legacyID: String?
        public var excluded = false
    }

    /// Parses the original four positional fields and keeps the original row indexes for JSON overrides.
    public static func walletRows(_ text: String, allowClassified: Bool = false) throws -> WalletImport {
        let input = text.hasPrefix("\u{feff}") ? String(text.dropFirst()) : text
        let header = input.split(whereSeparator: \.isNewline)
            .first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? ""
        if !allowClassified,
           header.range(of: #"^\s*"?Date"?[,;\t]"#, options: [.regularExpression, .caseInsensitive]) != nil,
           header.range(of: #"\b(Type|Category|Source|Notes|Transaction ID)\b"#, options: [.regularExpression, .caseInsensitive]) != nil {
            throw BudgetError.invalidCSV("Choose the original Apple Pay Budget.csv. Use a JSON backup to restore classified transactions.")
        }
        let separator: Character = header.contains("\t") ? "\t" : header.contains(";") ? ";" : ","
        var table = try rows(input, separator: separator, tolerateOpenQuote: true)
        if table.first?.first?.trimmedCSVField.lowercased() == "date" { table.removeFirst() }
        var skipped = 0
        var repaired = 0
        var imported: [WalletRow] = []
        for (index, raw) in table.enumerated() {
            guard let row = repairWalletRow(raw, separator: separator) else { skipped += 1; continue }
            if row.count != raw.count { repaired += 1 }
            let merchant = row[1].trimmedCSVField
            guard !merchant.isEmpty, walletDate(row[0]) != nil, let amount = walletAmount(row[2]) else {
                skipped += 1
                continue
            }
            imported.append(.init(index: index, rawDate: row[0].trimmedCSVField, merchant: merchant, amount: amount, card: row[3].trimmedCSVField))
        }
        return .init(rows: imported, skipped: skipped, repaired: repaired)
    }

    public static func walletEntries(_ rows: [WalletRow], purchaseSign: Int = 1, includeLegacyIDs: Bool = true) -> [WalletEntry] {
        var counts: [String: Int] = [:]
        var legacyCounts: [String: Int] = [:]
        var dates: [String: Date] = [:]
        // Build each parser's ID in input order, including genuinely identical purchases.
        return rows.compactMap { row in
            guard let date = dates[row.rawDate] ?? walletDate(row.rawDate) else { return nil }
            dates[row.rawDate] = date
            let signature = framed([row.rawDate, row.merchant, String(row.rawCents), row.card])
            counts[signature, default: 0] += 1
            let id = "wallet:\(signature):\(counts[signature]!)"
            var legacyID: String?
            if includeLegacyIDs, let legacyDate = parseDate(row.rawDate) {
                let base = framed([String(legacyDate.timeIntervalSince1970), row.merchant, String(abs(row.rawCents)), "expense", row.card])
                legacyCounts[base, default: 0] += 1
                legacyID = "csv:\(base):\(legacyCounts[base]!)"
            }
            let cents = Int64(floor(row.amount * Double(purchaseSign == -1 ? -100 : 100) + 0.5))
            var entry = LedgerEntry(id: id, date: date, merchant: row.merchant, cents: cents,
                                    category: "Uncategorized", kind: .expense, source: "csv")
            entry.card = row.card
            return WalletEntry(entry: entry, legacyID: legacyID)
        }
    }

    static func framed(_ fields: [String]) -> String {
        fields.map { "\($0.utf8.count):\($0)" }.joined()
    }

    static func repairWalletRow(_ row: [String], separator: Character) -> [String]? {
        if row.count == 4 { return row }
        guard separator == ",", row.count > 4 else { return nil }
        var fields = row
        if fields[0].range(of: #"^\s*\d{1,2}/\d{1,2}/\d{4}\s*$"#, options: .regularExpression) != nil,
           fields[1].range(of: #"^\s*\d{1,2}:\d{2}"#, options: .regularExpression) != nil {
            fields.replaceSubrange(0...1, with: [fields[0] + "," + fields[1]])
        }
        if fields.count == 4 { return fields }
        let date = fields.removeFirst()
        let card = fields.removeLast()
        var amount = fields.removeLast()
        if fields.count > 1,
           amount.range(of: #"^\s*\d{1,2}\s*€?\s*$"#, options: .regularExpression) != nil,
           fields.last?.range(of: #"^\s*-?\d+\s*$"#, options: .regularExpression) != nil {
            amount = fields.removeLast() + "," + amount
        }
        return [date, fields.joined(separator: ","), amount, card]
    }

    static func walletAmount(_ text: String) -> Double? {
        var number = text.filter { "0123456789,.-".contains($0) }
        if let comma = number.lastIndex(of: ","), let dot = number.lastIndex(of: ".") {
            number = comma > dot ? number.replacingOccurrences(of: ".", with: "") : number.replacingOccurrences(of: ",", with: "")
        }
        if let comma = number.firstIndex(of: ",") { number.replaceSubrange(comma...comma, with: ".") }
        guard let value = Double(number), value.isFinite, abs(value) <= 1_000_000_000 else { return nil }
        return value
    }

    private static let walletDatePatterns = [
        try! NSRegularExpression(pattern: #"^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})"#),
        try! NSRegularExpression(pattern: #"^(\d{1,2})[-/.](\d{1,2})[-/.](\d{4})"#)
    ]

    /// The PWA assigns a day from the literal prefix, regardless of localized time text or offset.
    static func walletDate(_ text: String, calendar: Calendar = Calendar(identifier: .gregorian)) -> Date? {
        for (index, expression) in walletDatePatterns.enumerated() {
            guard let match = expression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { continue }
            let parts = (1...3).compactMap { Range(match.range(at: $0), in: text).flatMap { Int(text[$0]) } }
            guard parts.count == 3 else { return nil }
            let year = parts[index == 0 ? 0 : 2], month = parts[1], day = parts[index == 0 ? 2 : 0]
            guard year >= 100, (1...12).contains(month), (1...31).contains(day),
                  let date = calendar.date(from: DateComponents(year: year, month: month, day: day)) else { return nil }
            let components = calendar.dateComponents([.year, .month, .day], from: date)
            guard components.year == year, components.month == month, components.day == day else { return nil }
            return date
        }
        return nil
    }

    public static func decode(_ data: Data) throws -> String {
        let bytes = Array(data.prefix(4))
        if bytes.starts(with: [0xff, 0xfe]) || bytes.starts(with: [0xfe, 0xff]) {
            if let text = String(data: data, encoding: .utf16) { return text }
        } else if let text = String(data: data, encoding: .utf8), !text.contains("\0") { return text }
        else if bytes.count >= 2 && bytes[1] == 0, let text = String(data: data, encoding: .utf16LittleEndian) { return text }
        else if bytes.count >= 2 && bytes[0] == 0, let text = String(data: data, encoding: .utf16BigEndian) { return text }
        else if let text = String(data: data, encoding: .windowsCP1252), !text.contains("\0") { return text }
        throw BudgetError.invalidCSV("Cannot decode the CSV. Save it as UTF-8 or UTF-16 text.")
    }
    // Accept EUR formatting used by the original CSV without changing manual amount validation.
    static func importedCents(_ text: String) throws -> Int64 {
        var value = text.uppercased().replacingOccurrences(of: "EUR", with: "").replacingOccurrences(of: "€", with: "").replacingOccurrences(of: "−", with: "-")
        value = value.filter { !$0.isWhitespace }
        if value.hasPrefix("(") && value.hasSuffix(")") { value = "-" + value.dropFirst().dropLast() }
        if value.contains(",") && value.contains(".") {
            let decimal = value.lastIndex(of: ",")! > value.lastIndex(of: ".")! ? "," : "."
            let grouping = decimal == "," ? "." : ","
            let escaped = NSRegularExpression.escapedPattern(for: grouping)
            let dec = NSRegularExpression.escapedPattern(for: decimal)
            let pattern = "^[+-]?\\d{1,3}(" + escaped + "\\d{3})+" + dec + "\\d{1,2}$"
            guard value.range(of: pattern, options: .regularExpression) != nil else { throw BudgetError.invalidAmount }
            value = value.replacingOccurrences(of: grouping, with: "").replacingOccurrences(of: decimal, with: ".")
        }
        return try Money.cents(value)
    }

    // Quoted fields, escaped quotes, CRLF, embedded newlines; comma or semicolon delimiter.
    public static func rows(_ input: String, separator: Character, tolerateOpenQuote: Bool = false) throws -> [[String]] {
        let chars = Array(input.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").replacingOccurrences(of: "\u{feff}", with: ""))
        var result: [[String]] = [], row: [String] = [], field = "", quoted = false, i = 0
        while i < chars.count {
            let c = chars[i]
            if c == "\"" {
                if quoted && i + 1 < chars.count && chars[i+1] == "\"" { field.append(c); i += 1 }
                else { quoted.toggle() }
            } else if c == separator && !quoted { row.append(field); field = "" }
            else if c == "\n" && !quoted { row.append(field); if row.contains(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) { result.append(row) }; row = []; field = "" }
            else { field.append(c) }
            i += 1
        }
        guard !quoted || tolerateOpenQuote else { throw BudgetError.invalidCSV("Unclosed quoted CSV field.") }
        row.append(field); if row.contains(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) { result.append(row) }
        return result
    }
    public static func parse(_ text: String) throws -> [LedgerEntry] {
        let candidates = try [rows(text, separator: ","), rows(text, separator: ";"), rows(text, separator: "\t")]
        var table = candidates.max { ($0.first?.count ?? 0) < ($1.first?.count ?? 0) } ?? []
        guard var header = table.first else { return [] }
        var headerless = false
        if let first = header.first, parseDate(first.trimmingCharacters(in: .whitespacesAndNewlines)) != nil, header.count >= 4 {
            header = ["Date", "Merchant", "Amount", "Card"]
            table.insert(header, at: 0)
            headerless = true
        }
        let keys = header.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        func index(_ names: [String]) -> Int? { keys.firstIndex { names.contains($0) } }
        guard let d = index(["date", "timestamp", "transaction date", "datetime"]), let m = index(["merchant", "description", "name", "payee", "commerçant", "libellé"]), let a = index(["amount", "montant", "price", "total"]) else { throw BudgetError.invalidCSV("CSV requires date, merchant/description and amount headers. Check the first row of your CSV.") }
        let c = index(["category", "catégorie", "categorie"]), k = index(["kind", "type"]), currency = index(["currency", "devise"]), externalID = index(["id", "transaction_id", "transaction id"]), card = index(["card"])
        var counts: [String: Int] = [:], seenIDs = Set<String>(), entries: [LedgerEntry] = []
        for (i, original) in table.dropFirst().enumerated() {
            var row = original
            let line = i + (headerless ? 1 : 2)
            // Legacy Apple Pay CSV sometimes leaves the date/merchant/decimal comma unquoted.
            if keys == ["date", "merchant", "amount", "card"], row.count > 4 {
                if row[0].range(of: #"^\s*\d{1,2}/\d{1,2}/\d{4}\s*$"#, options: .regularExpression) != nil,
                   row[1].range(of: #"^\s*\d{1,2}:\d{2}"#, options: .regularExpression) != nil {
                    row.replaceSubrange(0...1, with: [row[0] + "," + row[1]])
                }
                if row.count > 4 {
                    let date = row.removeFirst(), card = row.removeLast()
                    var amount = row.removeLast()
                    if row.count > 1, amount.range(of: #"^\s*\d{1,2}\s*€?\s*$"#, options: .regularExpression) != nil,
                       row.last?.range(of: #"^\s*-?\d+\s*$"#, options: .regularExpression) != nil {
                        amount = row.removeLast() + "," + amount
                    }
                    row = [date, row.joined(separator: ","), amount, card]
                }
            }
            guard row.count == header.count else { throw BudgetError.invalidCSV("Unexpected number of columns at row \(line). Quote fields containing commas.") }
            func cell(_ j: Int?) -> String { guard let j, row.indices.contains(j) else { return "" }; return row[j].trimmingCharacters(in: .whitespacesAndNewlines) }
            let currencyCode = cell(currency).uppercased()
            guard currencyCode.isEmpty || currencyCode == "EUR" || currencyCode == "€" else { throw BudgetError.invalidCSV("Unsupported currency at row \(line). Only EUR is supported.") }
            guard let date = parseDate(cell(d)) else { throw BudgetError.invalidCSV("Invalid date at row \(line).") }
            guard !cell(m).isEmpty else { throw BudgetError.invalidCSV("Missing merchant at row \(line).") }
            let value: Int64
            do { value = try importedCents(cell(a)) } catch { throw BudgetError.invalidCSV("Invalid EUR amount at row \(line).") }
            // A zero-value authorization is harmless and is retained, like the original PWA.
            let kindText = cell(k).lowercased(); let kind: EntryKind
            switch kindText {
            case "income", "revenu", "credit": kind = .income
            case "savings", "saving", "épargne": kind = .savings
            case "investment", "investments", "investissement": kind = .investment
            case "", "expense", "payment", "debit", "dépense": kind = .expense
            default: throw BudgetError.invalidCSV("Unknown entry type at row \(line).")
            }
            // Apple Pay exports often use positive amounts for expenses. Untyped rows are expenses regardless of sign.
            let category = cell(c).isEmpty ? (kind == .expense ? "Uncategorized" : kind.title) : cell(c)
            let base = [String(date.timeIntervalSince1970), cell(m), String(abs(value)), kind.rawValue, cell(card)].map { "\($0.utf8.count):\($0)" }.joined()
            counts[base, default: 0] += 1
            let id = cell(externalID).isEmpty ? "csv:\(base):\(counts[base]!)" : "csv:id:\(cell(externalID))"
            guard seenIDs.insert(id).inserted else { throw BudgetError.invalidCSV("Duplicate transaction ID at row \(line).") }
            entries.append(LedgerEntry(id: id, date: date, merchant: cell(m), cents: abs(value), category: category, kind: kind, source: "csv"))
        }
        return entries
    }
    static func parseDate(_ input: String) -> Date? {
        let text = input.replacingOccurrences(of: "\u{202f}", with: " ").replacingOccurrences(of: "\u{00a0}", with: " ").trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: " at ", with: " ").replacingOccurrences(of: " à ", with: " ")
        let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: text) { return date }
        iso.formatOptions = [.withInternetDateTime]; if let date = iso.date(from: text) { return date }
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.isLenient = false
        for base in ["yyyy-MM-dd", "dd/MM/yyyy", "dd.MM.yyyy", "dd-MM-yyyy", "yyyy/MM/dd", "yyyy.MM.dd"] {
            for suffix in [" HH:mm:ss.SSS", " HH:mm:ss", " HH:mm", ", HH:mm:ss", ", HH:mm", " h:mm:ss a", " h:mm a", ", h:mm:ss a", ", h:mm a", "'T'HH:mm:ss", "'T'HH:mm", ""] {
                f.dateFormat = base + suffix
                if let date = f.date(from: text) { return date }
            }
        }
        return nil
    }
}

// Monthly workspace: independent of SwiftUI and storage.
public struct WorkspaceGroup: Codable, Identifiable, Equatable {
    public var id = UUID()
    public var name: String
    public var kind: EntryKind
    public var categories: [String]
    public var colorIndex: Int
    public var targets: [String: Int64] = [:]
    var items: [WorkspacePlanItem]? = nil
    var financeID: String? = nil
    var icon: String? = nil
    public func target(_ key: String) -> Int64 {
        if let override = WorkspacePreferences.inherited(targets, at: key) { return override }
        return items?.reduce(0) { $0 + $1.target(key) } ?? 0
    }

    func planned(_ key: String, commitments: [String: Int64]) -> Int64 {
        guard let items, WorkspacePreferences.inherited(targets, at: key) == nil else {
            return max(target(key), commitments.values.reduce(0, +))
        }
        let shortfall = items.filter { $0.category != nil }.reduce(Int64(0)) { result, item in
            result + max(0, commitments[item.category?.lowercased() ?? "", default: 0] - item.target(key))
        }
        let fixed = items.filter { $0.category == nil }.reduce(Int64(0)) { $0 + $1.target(key) }
        return target(key) + max(0, shortfall - fixed)
    }

    public func matches(_ kind: EntryKind, _ category: String) -> Bool {
        (self.kind == kind || (items != nil && kind == .expense)) && categories.contains { $0.caseInsensitiveCompare(category) == .orderedSame }
    }
}
struct CategoryProgress: Identifiable {
    let name: String
    let spent: Int64
    let allocated: Int64?
    var id: String { name }

    var displayAmount: String {
        guard let allocated else { return Money.format(spent) }
        return Money.format(spent) + " / " + Money.format(allocated)
    }
}

extension WorkspaceGroup {
    // Backups encode the unassigned part of a native group as a synthetic
    // allocation. It is not another category in a one-category envelope.
    private var groupAdjustmentID: String { "a:native-target-" + (financeID ?? id.uuidString) }

    // A direct edit uses the existing monthly plan model. Preserve unassigned
    // funds in a shared envelope and never allocate its full value twice.
    func allocating(_ cents: Int64, to category: String, key: String) -> WorkspaceGroup {
        guard cents >= 0, categories.contains(where: { $0.caseInsensitiveCompare(category) == .orderedSame })
        else { return self }
        var updated = self
        let parts = key.split(separator: "-").compactMap { Int($0) }
        func write(_ amount: Int64, in values: inout [String: Int64]) {
            // Imported months have padded numbers, native months do not.
            if parts.count == 2 {
                values.removeValue(forKey: String(format: "%04d-%02d", parts[0], parts[1]))
                values.removeValue(forKey: "\(parts[0])-\(parts[1])")
            }
            values[key] = amount
        }
        if items == nil && categories.count == 1 {
            write(cents, in: &updated.targets)
            return updated
        }

        let adjustment = groupAdjustmentID
        var plan = items ?? []
        for name in categories where !plan.contains(where: { $0.category?.caseInsensitiveCompare(name) == .orderedSame }) {
            plan.append(.init(id: "c:native-" + name, name: name, category: name, base: 0, targets: [:]))
        }
        let unassigned = plan.firstIndex { $0.id == adjustment }
        let original = target(key)
        let assigned = plan.filter { $0.id != adjustment }.reduce(Int64(0)) { $0 + $1.target(key) }
        var remaining = cents
        for index in plan.indices where plan[index].category?.caseInsensitiveCompare(category) == .orderedSame {
            write(remaining, in: &plan[index].targets)
            remaining = 0
        }
        let revised = plan.filter { $0.id != adjustment }.reduce(Int64(0)) { $0 + $1.target(key) }
        let single = categories.count == 1 && !plan.contains { $0.category == nil && $0.id != adjustment }
        let total = !single && original > assigned ? max(original, revised) : revised
        if let unassigned { write(total - revised, in: &plan[unassigned].targets) }
        if WorkspacePreferences.inherited(targets, at: key) != nil {
            write(total, in: &updated.targets)
        }
        updated.items = plan
        return updated
    }

    // Detail rows use the same period, signed split amounts and pending IDs as the parent.
    func categoryProgress(key: String, entries: [LedgerEntry], pending: [WorkspaceOccurrence]) -> [CategoryProgress] {
        var posted = [String: Int64]()
        var recurring = [String: Int64]()
        for entry in entries where entry.kind != .income {
            for part in entry.expenseContributions where matches(entry.kind, part.category) {
                let category = part.category.lowercased()
                posted[category, default: 0] += part.cents
                if entry.source == "recurring" { recurring[category, default: 0] += part.cents }
            }
        }
        for item in pending where item.kind != .income && matches(item.kind, item.category) {
            recurring[item.category.lowercased(), default: 0] += item.cents
        }
        let groupLimit = target(key)
        let single = categories.count == 1 && !(items ?? []).contains { $0.category == nil && $0.id != groupAdjustmentID }
        var seen = Set<String>()
        return categories.compactMap { name in
            let category = name.lowercased()
            guard seen.insert(category).inserted else { return nil }
            let limits = (items ?? []).filter { $0.category?.lowercased() == category }
            let individual = limits.reduce(Int64(0)) { $0 + $1.target(key) }
            let budget = single ? groupLimit : individual
            // Once paid, a recurring item moves from pending to posted. Its
            // commitment stays in the denominator unless a limit was set.
            let denominator = budget > 0 ? budget : recurring[category, default: 0]
            return CategoryProgress(name: name, spent: posted[category, default: 0],
                                    allocated: denominator > 0 ? denominator : nil)
        }
    }
}

struct WorkspacePlanItem: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var category: String?
    var base: Int64
    var targets: [String: Int64]

    func target(_ key: String) -> Int64 { WorkspacePreferences.inherited(targets, at: key) ?? base }
}

public struct WorkspacePreferences: Codable {
    public var income: [String: Int64] = [:]
    public var groups: [WorkspaceGroup] = []
    var baseIncome: Int64?
    var allowance: WorkspacePlanItem?
    var salaryDay: Int?

    func plannedIncome(_ key: String) -> Int64 { Self.inherited(income, at: key) ?? baseIncome ?? 0 }

    static func inherited(_ values: [String: Int64], at key: String) -> Int64? {
        if let amount = values[key] { return amount }
        func order(_ key: String) -> Int {
            let parts = key.split(separator: "-").compactMap { Int($0) }
            guard parts.count == 2, (1...9999).contains(parts[0]), (1...12).contains(parts[1]) else { return -1 }
            return parts[0] * 12 + parts[1]
        }
        let period = order(key)
        guard let last = values.keys.filter({ order($0) >= 0 && order($0) <= period })
            .max(by: { order($0) < order($1) }) else { return nil }
        return values[last]
    }
}
public struct WorkspacePeriod {
    public let start: Date
    public let end: Date
    public let calendar: Calendar
    public init(month: Date, startDay: Int, calendar: Calendar = .current) {
        self.calendar = calendar
        let first = calendar.dateInterval(of: .month, for: month)!.start
        let next = calendar.date(byAdding: .month, value: 1, to: first)!
        func anchor(_ d: Date) -> Date {
            let count = calendar.range(of: .day, in: .month, for: d)!.count
            return calendar.date(byAdding: .day, value: max(1, min(startDay, count)) - 1, to: d)!
        }
        start = anchor(first); end = anchor(next)
    }
    static func active(at date: Date, startDay: Int, calendar: Calendar = .current) -> WorkspacePeriod {
        let candidate = WorkspacePeriod(month: date, startDay: startDay, calendar: calendar)
        if candidate.contains(date) { return candidate }
        return WorkspacePeriod(month: calendar.date(byAdding: .month, value: -1, to: date)!,
                               startDay: startDay, calendar: calendar)
    }
    public var days: [Date] {
        var result: [Date] = []; var d = start
        while d < end { result.append(d); d = calendar.date(byAdding: .day, value: 1, to: d)! }
        return result
    }
    public func contains(_ date: Date) -> Bool { date >= start && date < end }
}
struct WidgetChoices: Codable, Equatable {
    var shown: [String] = []
    var excluded: Set<String> = []

    func visible(in rows: [WorkspaceRow]) -> [String] {
        let available = Set(rows.map(\.id)).subtracting(excluded)
        return Array(shown.filter { available.contains($0) }.prefix(4))
    }
}

struct WidgetPreferences: Codable {
    static let key = "budgetWidgetChoices.v1"
    var small: WidgetChoices?
    var wide: WidgetChoices?

    static func load() -> Self {
        guard let data = UserDefaults.standard.data(forKey: key) else { return Self() }
        return (try? JSONDecoder().decode(Self.self, from: data)) ?? Self()
    }
}

struct WidgetSpending: Codable, Equatable {
    struct Row: Codable, Equatable {
        let name: String
        var spent, limit: Int64
        var ratio: Double? { limit > 0 ? Double(spent) / Double(limit) : nil }
    }
    let rows: [Row]
    let total: Row

    static func defaults(_ rows: [WorkspaceRow]) -> WidgetChoices {
        let ranked = rows.filter { $0.planned > 0 || $0.actual != 0 }
            .sorted { $0.actual == $1.actual ? $0.planned > $1.planned : $0.actual > $1.actual }
        return WidgetChoices(shown: Array(ranked.prefix(4).map(\.id)))
    }

    // Match Tracking's group and split assignments, but compare posted spending
    // with the user's target, never an increased forecast or unassigned allowance.
    static func options(_ totals: WorkspaceTotals, groups: [WorkspaceGroup], key: String) -> [WorkspaceRow] {
        totals.rows.filter { $0.kind == .expense && $0.id != "reserve" }.map { row in
            var result = row
            result.planned = groups.first { $0.id == row.groupID }?.target(key) ?? 0
            return result
        }
    }

    init(_ options: [WorkspaceRow], choices: WidgetChoices?) {
        let selection = choices ?? Self.defaults(options)
        let shown = selection.visible(in: options)
        var sum = Row(name: "Total", spent: 0, limit: 0)
        var other = Row(name: "Other", spent: 0, limit: 0)
        var displayed = [Row]()
        for id in shown {
            guard let row = options.first(where: { $0.id == id }) else { continue }
            displayed.append(Row(name: String(row.name.prefix(32)), spent: row.actual, limit: row.planned))
        }
        for row in options where !selection.excluded.contains(row.id) {
            sum.spent += row.actual
            sum.limit += row.planned
            if !shown.contains(row.id) {
                other.spent += row.actual
                other.limit += row.planned
            }
        }
        rows = displayed + [other]
        total = sum
    }
}

struct WidgetReport: Codable, Equatable {
    let start, end: Date
    let left, limit, spent, due, income, saved: Int64
    let categories: [CategoryTotal]
    let small, wide: WidgetSpending
    let theme: String
    init(period: WorkspacePeriod, totals: WorkspaceTotals, categories: [CategoryTotal] = [],
         options: [WorkspaceRow] = [], choices: WidgetPreferences = .init(), theme: String = "Cream") {
        self.theme = theme
        small = WidgetSpending(options, choices: choices.small)
        wide = WidgetSpending(options, choices: choices.wide)
        start = period.start
        end = period.end
        left = totals.spendingLeft
        limit = totals.spendingLimit
        spent = totals.actualExpenses
        due = totals.scheduledExpenses
        income = totals.actualIncome
        saved = totals.actualSavings
        self.categories = Array(categories.prefix(5))
    }
    func contains(_ date: Date) -> Bool { start <= date && date < end }
}

public struct WorkspaceOccurrence: Identifiable {
    public var id: String
    public var date: Date
    public var name: String
    public var category: String
    public var kind: EntryKind
    public var cents: Int64
}
public struct WorkspaceRow: Identifiable {
    public var id: String
    public var name: String
    public var kind: EntryKind
    public var colorIndex: Int
    public var planned: Int64
    public var actual: Int64
    public var upcoming: Int64
    public var groupID: UUID?
}
public struct WorkspaceTotals {
    public let rows: [WorkspaceRow]
    public let plannedIncome: Int64
    public let actualIncome: Int64
    public let upcomingIncome: Int64
    public var plannedExpenses: Int64 { rows.filter { $0.kind == .expense }.reduce(0) { $0 + $1.planned } }
    public var plannedSavings: Int64 { rows.filter { $0.kind != .expense }.reduce(0) { $0 + $1.planned } }
    public var actualExpenses: Int64 { rows.filter { $0.kind == .expense }.reduce(0) { $0 + $1.actual } }
    public var actualSavings: Int64 { rows.filter { $0.kind != .expense }.reduce(0) { $0 + $1.actual } }
    public var upcoming: Int64 { rows.reduce(0) { $0 + $1.upcoming } }
    public var expectedIncome: Int64 { max(plannedIncome, actualIncome + upcomingIncome) }
    public var unallocated: Int64 { plannedIncome - plannedExpenses - plannedSavings }
    public var remaining: Int64 { expectedIncome - actualExpenses - actualSavings - upcoming }
    // Tracking is an envelope for expenses. Savings and income have separate progress.
    public var scheduledExpenses: Int64 {
        rows.filter { $0.kind == .expense }.reduce(0) { $0 + $1.upcoming }
    }
    public var spendingLimit: Int64 {
        plannedExpenses > 0 ? plannedExpenses : max(0, expectedIncome - max(plannedSavings, actualSavings + upcoming - scheduledExpenses))
    }
    public var spendingLeft: Int64 { spendingLimit - actualExpenses - scheduledExpenses }
    public var net: Int64 { actualIncome - actualExpenses - actualSavings }
    public init(entries: [LedgerEntry], pending: [WorkspaceOccurrence], groups: [WorkspaceGroup], income: Int64, key: String, allowance: Int64? = nil) {
        actualIncome = entries.filter { $0.kind == .income }.reduce(0) { $0 + $1.cents }
        upcomingIncome = pending.filter { $0.kind == .income }.reduce(0) { $0 + $1.cents }
        let postedIncome = entries.filter { $0.kind == .income && $0.source == "recurring" && !$0.id.hasPrefix("pwa-recurring:salary/") }.reduce(0) { $0 + $1.cents }
        let plannedOtherIncome = pending.filter { $0.kind == .income && !$0.id.hasPrefix("pwa-recurring:salary/") }.reduce(Int64(0)) { $0 + $1.cents }
        plannedIncome = income + plannedOtherIncome + postedIncome
        var output: [WorkspaceRow] = groups.map { .init(id: $0.id.uuidString, name: $0.name, kind: $0.kind, colorIndex: $0.colorIndex, planned: $0.target(key), actual: 0, upcoming: 0, groupID: $0.id) }
        var commitments: [String: [String: Int64]] = [:]
        func index(_ kind: EntryKind, _ category: String) -> Int {
            if let i = groups.firstIndex(where: { $0.matches(kind, category) }) { return i }
            let label = category.isEmpty ? "Uncategorized" : category
            let id = kind.rawValue + ":" + label.lowercased()
            if let i = output.firstIndex(where: { $0.id == id }) { return i }
            output.append(.init(id: id, name: label, kind: kind, colorIndex: output.count, planned: 0, actual: 0, upcoming: 0, groupID: nil)); return output.count - 1
        }
        for item in entries where item.kind != .income {
            if item.kind == .expense {
                for contribution in item.expenseContributions {
                    let i = index(item.kind, contribution.category)
                    output[i].actual += contribution.cents
                }
            } else {
                let i = index(item.kind, item.category)
                output[i].actual += item.cents
            }
            if item.source == "recurring" {
                let i = index(item.kind, item.category)
                commitments[output[i].id, default: [:]][item.category.lowercased(), default: 0] += item.cents
            }
        }
        for item in pending where item.kind != .income {
            let i = index(item.kind, item.category); output[i].upcoming += item.cents; commitments[output[i].id, default: [:]][item.category.lowercased(), default: 0] += item.cents
        }
        for i in output.indices {
            let amounts = commitments[output[i].id, default: [:]]
            output[i].planned = i < groups.count ? groups[i].planned(key, commitments: amounts) : max(0, amounts.values.reduce(0, +))
        }
        if let allowance {
            let categoryTargets = groups.flatMap { $0.items ?? [] }
                .filter { $0.category != nil }.reduce(Int64(0)) { $0 + $1.target(key) }
            let scheduledExtras = groups.enumerated().filter { $0.element.kind == .expense }
                .reduce(Int64(0)) { $0 + max(0, output[$1.offset].planned - $1.element.target(key)) }
            let reserve = max(0, allowance - categoryTargets - scheduledExtras)
            if reserve > 0 {
                output.append(.init(id: "reserve", name: "Unassigned allowance", kind: .expense, colorIndex: 7,
                                    planned: reserve, actual: 0, upcoming: 0, groupID: nil))
            }
        }
        rows = output
    }
}

enum CategoryCatalog {
    struct Section: Identifiable {
        let id: String
        let name: String
        let icon: String
        let colorIndex: Int
        var categories: [String]

        init(_ id: String, _ name: String, _ icon: String, _ colorIndex: Int, _ categories: [String]) {
            self.id = id
            self.name = name
            self.icon = icon
            self.colorIndex = colorIndex
            self.categories = categories
        }
    }

    static func presets(for kind: EntryKind) -> [Section] {
        switch kind {
        case .expense:
            return [
                .init("home", "Home & bills", "house", 0,
                      ["Rent", "Mortgage", "Real estate", "Utilities", "Electricity", "Water", "Home insurance", "Maintenance & repairs"]),
                .init("food", "Food & dining", "cart", 1, ["Groceries", "Restaurants", "Takeout", "Coffee"]),
                .init("transport", "Transport", "car", 2,
                      ["Transport", "Public transport", "Fuel", "Car loan", "Car insurance", "Parking", "Taxi", "Vehicle maintenance"]),
                .init("shopping", "Shopping & personal", "bag", 3, ["Shopping", "Clothing", "Personal care", "Gifts"]),
                .init("extras", "Subscriptions & leisure", "sparkles.tv", 4,
                      ["Subscriptions", "Phone & internet", "Entertainment & other", "Sports", "Hobbies"]),
                .init("essentials", "Health & education", "cross.case", 6,
                      ["Health", "Pharmacy", "Education", "Childcare", "Pets", "Taxes & fees"]),
                .init("travel", "Travel", "airplane", 7, ["Travel", "Flights", "Accommodation"]),
            ]
        case .income:
            return [
                .init("work", "Work", "briefcase", 5, ["Salary", "Bonus", "Freelance", "Overtime"]),
                .init("other-income", "Other income", "banknote", 1,
                      ["Interest", "Dividends", "Rental income", "Benefits", "Gifts received", "Reimbursements", "Other income"]),
            ]
        case .savings:
            return [.init("savings", "Savings", "banknote", 5, ["Savings", "Emergency fund", "Travel savings", "Home savings"])]
        case .investment:
            return [.init("investment", "Investments", "chart.line.uptrend.xyaxis", 4,
                          ["Investment", "ETFs", "Stocks", "Bonds", "Retirement"])]
        }
    }

    static func sections(for kind: EntryKind, groups: [WorkspaceGroup], current: String = "", additional: [String] = [], search: String = "") -> [Section] {
        let custom = groups.filter { $0.kind == kind || (kind == .expense && $0.items != nil) }.map {
            Section($0.id.uuidString, $0.name, "tag", $0.colorIndex, $0.categories)
        }
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        var names = Set<String>()
        let selected = current.isEmpty || !query.isEmpty ? [] : [Section("selected", "Selected", "checkmark.circle", 5, [current])]
        return (selected + custom + presets(for: kind) + [.init("current", "Other categories", "tag", 7, [current] + additional)]).compactMap { section in
            var result = section
            result.categories = section.categories.filter { name in
                let key = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
                return !key.isEmpty &&
                    (query.isEmpty || name.localizedStandardContains(query) || section.name.localizedStandardContains(query)) &&
                    names.insert(key).inserted
            }
            return result.categories.isEmpty ? nil : result
        }
    }
}

/// Offsets from the chart center, clockwise from twelve o'clock.
struct BudgetWheel {
    enum Hit: Equatable { case center, sector(Int) }
    let radius: CGFloat
    let icons: [Int: CGPoint]
    private let ends: [Double]

    init(amounts: [Int64], showIcons: Bool) {
        radius = showIcons ? 129 : 106
        let total = amounts.reduce(0.0) { $0 + Double(max(0, $1)) }
        var sum = 0.0
        var stops: [Double] = []
        var points: [Int: CGPoint] = [:]
        for (index, amount) in amounts.enumerated() {
            let value = Double(max(0, amount))
            if showIcons && value > 0 {
                let angle = (sum + value / 2) / total * 2 * Double.pi
                let point = CGPoint(x: sin(angle) * 109, y: -cos(angle) * 109)
                if points.values.allSatisfy({ hypot($0.x - point.x, $0.y - point.y) >= 46 }) {
                    points[index] = point
                }
            }
            sum += value
            stops.append(total > 0 ? sum / total : 0)
        }
        ends = stops
        icons = points
    }

    func hit(x: CGFloat, y: CGFloat) -> Hit? {
        let distance = hypot(x, y)
        guard distance <= radius, ends.last == 1 else { return nil }
        if distance < 52 { return .center }
        // Icons get a full fingertip beyond the chart. Inside the ring,
        // respect even the smallest visible slice next to another icon.
        if distance >= 92, let icon = icons.first(where: { hypot(x - $0.value.x, y - $0.value.y) <= 23 }) {
            return .sector(icon.key)
        }
        let angle = Double(atan2(x, -y)) / (2 * Double.pi)
        let fraction = angle < 0 ? angle + 1 : angle
        return ends.firstIndex { fraction < $0 }.map(Hit.sector)
    }
}

/// A single scale applies at the source, intermediate nodes and destinations.
/// Label spacing is extra whitespace, never a change in ribbon thickness.
struct MoneyFlow {
    enum Branch: Int { case spending, saving, available }
    struct Destination: Identifiable {
        let id: String
        let name: String
        let amount: Int64
        let branch: Branch
        let colorIndex: Int
    }
    struct Band: Identifiable {
        let item: Destination
        var id: String { item.id }
        let sourceY: CGFloat
        let branchY: CGFloat
        let targetY: CGFloat
        let thickness: CGFloat
        let rowHeight: CGFloat
    }

    let income: Int64
    let credits: Int64
    let gap: Int64
    let destinations: [Destination]
    var total: Int64 { income + credits + gap }

    init(summary: WorkspaceTotals, tracking: Bool) {
        let funds = tracking ? summary.expectedIncome : summary.plannedIncome
        var returned: Int64 = 0
        var used: Int64 = 0
        var items: [Destination] = []
        for row in summary.rows {
            let amount = tracking ? row.actual : row.planned
            if amount < 0 { returned -= amount }
            guard amount > 0 else { continue }
            used += amount
            items.append(Destination(id: row.id, name: row.name, amount: amount,
                                     branch: row.kind == .expense ? .spending : .saving,
                                     colorIndex: row.colorIndex))
        }
        items.sort {
            if $0.branch != $1.branch { return $0.branch.rawValue < $1.branch.rawValue }
            return $0.amount > $1.amount
        }
        let balance = funds + returned - used
        if balance > 0 {
            items.append(Destination(id: "free", name: tracking ? "Not yet spent" : "Unallocated",
                                     amount: balance, branch: .available, colorIndex: 0))
        }
        income = funds
        credits = returned
        gap = max(0, -balance)
        destinations = items
    }

    func bands(span: CGFloat, minimumRow: CGFloat) -> [Band] {
        guard total > 0 else { return [] }
        let widths = destinations.map { span * CGFloat($0.amount) / CGFloat(total) }
        let heights = widths.map { max(minimumRow, $0 + 10) }
        var source = (heights.reduce(0, +) - span) / 2
        var top: CGFloat = 0
        var branchTop: CGFloat = 0
        var result: [Band] = []
        for index in destinations.indices {
            let item = destinations[index]
            if index == 0 || destinations[index - 1].branch != item.branch {
                let group = destinations.indices.dropFirst(index).prefix { destinations[$0].branch == item.branch }
                let padding = group.reduce(CGFloat.zero) { $0 + heights[$1] - widths[$1] }
                branchTop = top + padding / 2
            }
            result.append(Band(item: item, sourceY: source, branchY: branchTop,
                               targetY: top + (heights[index] - widths[index]) / 2,
                               thickness: widths[index], rowHeight: heights[index]))
            source += widths[index]
            branchTop += widths[index]
            top += heights[index]
        }
        return result
    }
}

/// Filter the contributions, leaving the original transaction intact for editing.
struct LedgerScope: Equatable {
    var groupID = ""
    var category = ""
    var tripsOnly = false
    var tripID = ""
    var active: Bool { !groupID.isEmpty || !category.isEmpty || tripsOnly }

    func includesTrip(_ entry: LedgerEntry, trips: [[String: String]]) -> Bool {
        guard tripsOnly else { return true }
        let day = FinanceBackup.dateKey(entry.date)
        return entry.kind == .expense && trips.contains { trip in
            guard tripID.isEmpty || tripID == trip["id"],
                  let start = trip["start"], let end = trip["end"], start <= day, day <= end else { return false }
            let tag = trip["tag"] ?? ""
            return tag.isEmpty || (entry.notes ?? "").range(of: tag, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
    }

    func filtered(_ entry: LedgerEntry, groups: [WorkspaceGroup], trips: [[String: String]] = []) -> LedgerEntry? {
        guard includesTrip(entry, trips: trips) else { return nil }
        if groupID.isEmpty && category.isEmpty { return entry }
        func matches(_ name: String) -> Bool {
            if !category.isEmpty && name != category { return false }
            return groupID.isEmpty || groups.first { $0.matches(entry.kind, name) }?.id.uuidString == groupID
        }
        guard entry.kind == .expense else { return matches(entry.category) ? entry : nil }
        let parts = entry.expenseContributions.filter { matches($0.category) }
        guard !parts.isEmpty else { return nil }
        var value = entry
        value.splits = parts
        value.cents = parts.reduce(0) { $0 + $1.cents }
        return value
    }

    static func elapsedMonths(from start: Date, until end: Date, today: Date, calendar: Calendar) -> Int {
        let stop = start > today ? end : min(end, calendar.dateInterval(of: .month, for: today)?.end ?? end)
        guard let first = calendar.dateInterval(of: .month, for: start)?.start,
              let last = calendar.dateInterval(of: .month, for: stop.addingTimeInterval(-1))?.start else { return 1 }
        return max(1, (calendar.dateComponents([.month], from: first, to: last).month ?? 0) + 1)
    }

    static func elapsedDays(from start: Date, until end: Date, today: Date, calendar: Calendar) -> Int {
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: today)) ?? end
        let stop = start > today ? end : min(end, tomorrow)
        return max(1, calendar.dateComponents([.day], from: calendar.startOfDay(for: start),
                                              to: calendar.startOfDay(for: stop)).day ?? 1)
    }
}
