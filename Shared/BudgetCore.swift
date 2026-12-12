import Foundation

public enum EntryKind: String, Codable, CaseIterable, Identifiable {
    case expense, income, savings, investment
    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }
}

public struct LedgerEntry: Codable, Identifiable, Equatable {
    public var id: String
    public var date: Date
    public var merchant: String
    public var cents: Int64
    public var category: String
    public var kind: EntryKind
    public var source: String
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
    public static func cents(_ text: String) throws -> Int64 {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "€", with: "").replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "\u{00a0}", with: "").replacingOccurrences(of: ",", with: ".")
        guard s.range(of: #"^[+-]?\d+(\.\d{1,2})?$"#, options: .regularExpression) != nil,
              let value = Decimal(string: s, locale: Locale(identifier: "en_US_POSIX")), abs(value) <= 1_000_000_000 else { throw BudgetError.invalidAmount }
        return NSDecimalNumber(decimal: value * 100).int64Value
    }
    public static func positive(_ text: String) throws -> Int64 {
        let n = try cents(text); guard n > 0 else { throw BudgetError.invalidAmount }; return n
    }
    public static func format(_ cents: Int64) -> String {
        (Decimal(cents) / 100).formatted(.currency(code: "EUR"))
    }
}
public struct CategoryTotal: Identifiable, Equatable {
    public var name: String; public var cents: Int64
    public var id: String { name }
}
public struct MonthSummary {
    public var income: Int64 = 0, expenses: Int64 = 0, savings: Int64 = 0, investments: Int64 = 0
    public var setAside: Int64 { savings + investments }
    public var remaining: Int64 { income - expenses - setAside }
    public var categories: [CategoryTotal] = []
    public init(entries: [LedgerEntry], month: Date = Date(), calendar: Calendar = .current) {
        var totals: [String: Int64] = [:]
        for entry in entries where calendar.isDate(entry.date, equalTo: month, toGranularity: .month) {
            switch entry.kind {
            case .income: income += entry.cents
            case .savings: savings += entry.cents
            case .investment: investments += entry.cents
            case .expense: expenses += entry.cents; totals[entry.category, default: 0] += entry.cents
            }
        }
        categories = totals.map { CategoryTotal(name: $0.key, cents: $0.value) }.sorted { $0.cents == $1.cents ? $0.name < $1.name : $0.cents > $1.cents }
    }
}

public enum CSVImport {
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
    public static func rows(_ input: String, separator: Character) throws -> [[String]] {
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
        guard !quoted else { throw BudgetError.invalidCSV("Unclosed quoted CSV field.") }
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
    public func target(_ key: String) -> Int64 { targets[key] ?? 0 }
    public func matches(_ kind: EntryKind, _ category: String) -> Bool {
        self.kind == kind && categories.contains { $0.caseInsensitiveCompare(category) == .orderedSame }
    }
}
public struct WorkspacePreferences: Codable {
    public var income: [String: Int64] = [:]
    public var groups: [WorkspaceGroup] = []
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
    public var days: [Date] {
        var result: [Date] = []; var d = start
        while d < end { result.append(d); d = calendar.date(byAdding: .day, value: 1, to: d)! }
        return result
    }
    public func contains(_ date: Date) -> Bool { date >= start && date < end }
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
    public var net: Int64 { actualIncome - actualExpenses - actualSavings }
    public init(entries: [LedgerEntry], pending: [WorkspaceOccurrence], groups: [WorkspaceGroup], income: Int64, key: String) {
        actualIncome = entries.filter { $0.kind == .income }.reduce(0) { $0 + $1.cents }
        upcomingIncome = pending.filter { $0.kind == .income }.reduce(0) { $0 + $1.cents }
        let postedIncome = entries.filter { $0.kind == .income && $0.source == "recurring" }.reduce(0) { $0 + $1.cents }
        plannedIncome = income + upcomingIncome + postedIncome
        var output: [WorkspaceRow] = groups.map { .init(id: $0.id.uuidString, name: $0.name, kind: $0.kind, colorIndex: $0.colorIndex, planned: $0.target(key), actual: 0, upcoming: 0, groupID: $0.id) }
        var commitments: [String: Int64] = [:]
        func index(_ kind: EntryKind, _ category: String) -> Int {
            if let i = groups.firstIndex(where: { $0.matches(kind, category) }) { return i }
            let label = category.isEmpty ? "Uncategorized" : category
            let id = kind.rawValue + ":" + label.lowercased()
            if let i = output.firstIndex(where: { $0.id == id }) { return i }
            output.append(.init(id: id, name: label, kind: kind, colorIndex: output.count, planned: 0, actual: 0, upcoming: 0, groupID: nil)); return output.count - 1
        }
        for item in entries where item.kind != .income {
            let i = index(item.kind, item.category); output[i].actual += item.cents
            if item.source == "recurring" { commitments[output[i].id, default: 0] += item.cents }
        }
        for item in pending where item.kind != .income {
            let i = index(item.kind, item.category); output[i].upcoming += item.cents; commitments[output[i].id, default: 0] += item.cents
        }
        for i in output.indices { output[i].planned = max(output[i].planned, commitments[output[i].id, default: 0]) }
        rows = output
    }
}
