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
            else if c == "\n" && !quoted { row.append(field); if row.contains(where: { !$0.isEmpty }) { result.append(row) }; row = []; field = "" }
            else { field.append(c) }
            i += 1
        }
        guard !quoted else { throw BudgetError.invalidCSV("Unclosed quoted CSV field.") }
        row.append(field); if row.contains(where: { !$0.isEmpty }) { result.append(row) }
        return result
    }
    public static func parse(_ text: String) throws -> [LedgerEntry] {
        let candidates = try [rows(text, separator: ","), rows(text, separator: ";"), rows(text, separator: "\t")]
        let table = candidates.max { ($0.first?.count ?? 0) < ($1.first?.count ?? 0) } ?? []
        guard let header = table.first else { return [] }
        let keys = header.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        func index(_ names: [String]) -> Int? { keys.firstIndex { names.contains($0) } }
        guard let d = index(["date", "timestamp", "transaction date", "datetime"]), let m = index(["merchant", "description", "name", "payee", "commerçant", "libellé"]), let a = index(["amount", "montant", "price", "total"]) else { throw BudgetError.invalidCSV("CSV requires date, merchant/description and amount headers. Found: \(header.joined(separator: ", ")).") }
        let c = index(["category", "catégorie", "categorie"]), k = index(["kind", "type"]), currency = index(["currency", "devise"]), externalID = index(["id", "transaction_id", "transaction id"]), card = index(["card"])
        var counts: [String: Int] = [:], seenIDs = Set<String>(), entries: [LedgerEntry] = []
        for (i, original) in table.dropFirst().enumerated() {
            var row = original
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
            guard row.count == header.count else { throw BudgetError.invalidCSV("Unexpected number of columns at row \(i+2). Quote fields containing commas.") }
            func cell(_ j: Int?) -> String { guard let j, row.indices.contains(j) else { return "" }; return row[j].trimmingCharacters(in: .whitespacesAndNewlines) }
            let currencyCode = cell(currency).uppercased()
            guard currencyCode.isEmpty || currencyCode == "EUR" || currencyCode == "€" else { throw BudgetError.unsupportedCurrency }
            guard let date = parseDate(cell(d)), !cell(m).isEmpty else { throw BudgetError.invalidCSV("Invalid date or merchant at row \(i+2).") }
            let value = try Money.cents(cell(a)); guard value != 0 else { throw BudgetError.invalidCSV("Zero amount at row \(i+2).") }
            let kindText = cell(k).lowercased(); let kind: EntryKind
            switch kindText {
            case "income", "revenu", "credit": kind = .income
            case "savings", "saving", "épargne": kind = .savings
            case "investment", "investments", "investissement": kind = .investment
            case "", "expense", "payment", "debit", "dépense": kind = .expense
            default: throw BudgetError.invalidCSV("Unknown entry type at row \(i+2): \(kindText).")
            }
            // Apple Pay exports often use positive amounts for expenses. Untyped rows are expenses regardless of sign.
            let category = cell(c).isEmpty ? (kind == .expense ? "Uncategorized" : kind.title) : cell(c)
            let base = [String(date.timeIntervalSince1970), cell(m), String(abs(value)), kind.rawValue, cell(card)].map { "\($0.utf8.count):\($0)" }.joined()
            counts[base, default: 0] += 1
            let id = cell(externalID).isEmpty ? "csv:\(base):\(counts[base]!)" : "csv:id:\(cell(externalID))"
            guard seenIDs.insert(id).inserted else { throw BudgetError.invalidCSV("Duplicate transaction ID at row \(i+2).") }
            entries.append(LedgerEntry(id: id, date: date, merchant: cell(m), cents: abs(value), category: category, kind: kind, source: "csv"))
        }
        return entries
    }
    static func parseDate(_ text: String) -> Date? {
        let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: text) { return date }
        iso.formatOptions = [.withInternetDateTime]; if let date = iso.date(from: text) { return date }
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.isLenient = false
        for format in ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy-MM-dd", "dd/MM/yyyy, HH:mm:ss", "dd/MM/yyyy, HH:mm", "dd/MM/yyyy HH:mm:ss", "dd/MM/yyyy HH:mm", "dd/MM/yyyy", "dd.MM.yyyy", "yyyy/MM/dd", "yyyy.MM.dd"] { f.dateFormat = format; if let date = f.date(from: text) { return date } }
        return nil
    }
}
