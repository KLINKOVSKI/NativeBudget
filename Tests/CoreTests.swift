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
        print("PASS: CSV quoting, stable identifiers, repeated identical purchases, append detection, monthly totals, decimal precision, invalid input and currency rejection")
    }
}
