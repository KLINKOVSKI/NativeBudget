import Foundation

@main struct CoreTests {
    // All fixture transactions, merchants, dates and amounts are synthetic.
    static func main() throws {
        let csv = "date;merchant;amount;category;type;currency\n2020-12-01;Example income;1000;Income;income;EUR\n2020-12-02;\"Shop; A\";24,50;Groceries;expense;EUR\n2020-12-02;\"Shop; A\";24,50;Groceries;expense;EUR\n2020-12-03;Example savings;100;Savings;savings;EUR\n2020-11-30;Other;99;Other;expense;EUR"
        let entries = try CSVImport.parse(csv)
        precondition(entries.count == 5)
        precondition(Set(entries.map(\.id)).count == 5)
        let again = try CSVImport.parse(csv)
        precondition(entries.map(\.id) == again.map(\.id))
        let month = entries[0].date
        let contribution = LedgerEntry(date: month, merchant: "Example investment", cents: 10000, category: "Investment", kind: .investment)
        let withInvestment = MonthSummary(entries: entries + [contribution], month: month)
        precondition(withInvestment.investments == 10000 && withInvestment.setAside == 20000 && withInvestment.remaining == 75100)
        let summary = MonthSummary(entries: entries, month: month)
        precondition(summary.income == 100000 && summary.expenses == 4900 && summary.savings == 10000 && summary.remaining == 85100)
        precondition(summary.categories.first?.name == "Groceries")
        let quoted = try CSVImport.parse("date,merchant,amount\r\n2020-12-10,\"Cafe \"\"A\"\", test\",-1.23\r\n")
        precondition(quoted.first?.merchant == "Cafe \"A\", test" && quoted.first?.cents == 123)
        let extended = try CSVImport.parse(csv + "\n2020-12-10;Cafe;3;Food;expense;EUR")
        precondition(Array(extended.prefix(5)).map(\.id) == entries.map(\.id))
        let cents = try Money.positive("24,50"); precondition(cents == 2450)
        for invalid in ["1.234", "-3", "0", "NaN", "1,2.3"] { do { _ = try Money.positive(invalid); fatalError("Accepted \(invalid)") } catch {} }
        do { _ = try CSVImport.parse("date,merchant,amount,currency\n2020-12-10,Shop,5,USD"); fatalError("Accepted USD") } catch {}
        let legacy = try CSVImport.parse("Date,Merchant,Amount,Card\n\"09/12/2020, 12:01\",Example Shop,25.00,Example Card\n10/12/2020, 08:15,Bakery,3,50,Example Card\n\"10/12/2020, 09:00\",\"Cafe, Central\",4.25,Example Card\n")
        precondition(legacy.map(\.cents) == [2500,350,425])
        precondition(legacy[2].merchant == "Cafe, Central")
        let tsv = try CSVImport.parse("Date\tMerchant\tAmount\tCard\n2020-12-10\tShop\t5\tExample Card")
        precondition(tsv.first?.cents == 500)
        let formats = "Date;Merchant;Amount;Card\n10-12-2020 8:15 AM;Shop;1.234,56 EUR;Card\n10.12.2020, 14:30;Shop;1 234,56 €;Card\n2020/12/10 at 12:00;Shop;1,234.56;Card\n2020-12-10;Shop;0;Card"
        let formatted = try CSVImport.parse(formats)
        precondition(formatted.map(\.cents) == [123456,123456,123456,0])
        let decoded = try CSVImport.decode(formats.data(using: .utf16)!)
        precondition(decoded == formats)
        let noHeader = try CSVImport.parse("2020-12-10,Shop,5,Card")
        precondition(noHeader.count == 1 && noHeader[0].cents == 500)
        do { _ = try CSVImport.parse("Date,Merchant,Amount,Card\n2020-12-10,Shop,bad,Card"); fatalError("Accepted invalid amount") }
        catch { precondition(error.localizedDescription == "Invalid EUR amount at row 2.") }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let january = calendar.date(from: DateComponents(year: 2024, month: 1, day: 1))!
        let window = WorkspacePeriod(month: january, startDay: 31, calendar: calendar)
        precondition(calendar.component(.day, from: window.start) == 31)
        precondition(calendar.component(.day, from: window.end) == 29)
        precondition(window.days.count == 29 && !window.contains(window.end))
        let group = WorkspaceGroup(name: "Example group", kind: .expense, categories: ["Food"], colorIndex: 1, targets: ["2024-1": 15000])
        let savings = WorkspaceGroup(name: "Reserve", kind: .savings, categories: ["Reserve"], colorIndex: 5, targets: ["2024-1": 10000])
        let recorded = LedgerEntry(date: january, merchant: "Example purchase", cents: 2000, category: "Food", kind: .expense)
        let scheduled = WorkspaceOccurrence(id: "example", date: january, name: "Example scheduled", category: "Food", kind: .expense, cents: 16000)
        let initial = WorkspaceTotals(entries: [recorded], pending: [scheduled], groups: [group, savings], income: 100000, key: "2024-1")
        precondition(initial.plannedExpenses == 16000 && initial.plannedSavings == 10000 && initial.unallocated == 74000 && initial.remaining == 82000)
        let posted = LedgerEntry(id: "example", date: january, merchant: "Example scheduled", cents: 16000, category: "Food", kind: .expense, source: "recurring")
        let settled = WorkspaceTotals(entries: [recorded, posted], pending: [], groups: [group, savings], income: 100000, key: "2024-1")
        precondition(settled.plannedExpenses == initial.plannedExpenses && settled.remaining == initial.remaining && settled.upcoming == 0)
        let uncategorized = LedgerEntry(date: january, merchant: "Example other", cents: 500, category: "Other", kind: .expense)
        let more = WorkspaceTotals(entries: [recorded, posted, uncategorized], pending: [], groups: [group, savings], income: 100000, key: "2024-1")
        precondition(more.actualExpenses == 18500 && more.rows.count == 3)
        print("PASS: custom period boundaries, group allocation, scheduled commitments and settlement reconciliation")
        print("PASS: grouped currency, narrow spaces, date variants, UTF-16, headerless CSV and field diagnostics")
        print("PASS: CSV quoting, stable identifiers, repeated identical purchases, append detection, monthly totals, decimal precision, invalid input and currency rejection")
    }
}
