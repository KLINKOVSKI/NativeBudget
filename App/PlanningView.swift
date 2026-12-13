import Charts
import SwiftData
import SwiftUI

enum PlanningSection: String, Identifiable {
    case goals = "Savings goals"
    case wishlist = "Wishlist"
    case loans = "Loans"
    case projection = "Wealth projection"
    case debts = "Reimbursements"
    case trips = "Trips"

    var id: Self { self }

    var storageKey: String {
        switch self {
        case .goals: return "goals"
        case .wishlist: return "wishlist"
        case .loans: return "loans"
        case .debts: return "debts"
        case .trips: return "trips"
        case .projection: return ""
        }
    }

    var inSettings: Bool { self == .loans || self == .trips }
    var titleKey: String { self == .debts ? "person" : "name" }

    enum FieldType { case text, number, date, toggle }
    struct Field: Identifiable {
        let id: String
        let title: String
        let type: FieldType
        init(_ id: String, _ title: String, _ type: FieldType = .text) {
            self.id = id
            self.title = title
            self.type = type
        }
    }

    var fields: [Field] {
        switch self {
        case .goals: return [.init("name", "Name"), .init("balance", "Current balance (€)", .number),
                             .init("target", "Target (€)", .number), .init("monthly", "Monthly contribution (€)", .number)]
        case .wishlist: return [.init("name", "Item"), .init("price", "Price (€)", .number),
                                .init("saved", "Saved (€)", .number), .init("priority", "Priority / notes"),
                                .init("url", "Product URL"), .init("bought", "Purchased", .toggle)]
        case .loans: return [.init("name", "Loan name"), .init("balance", "Outstanding principal (€)", .number),
                             .init("rate", "Annual rate (%)", .number), .init("months", "Remaining months", .number)]
        case .debts: return [.init("person", "Person"), .init("description", "Description"),
                             .init("amount", "Expected (€)", .number), .init("received", "Received (€)", .number),
                             .init("date", "Date", .date)]
        case .trips: return [.init("name", "Trip name"), .init("start", "Start date", .date), .init("end", "End date", .date),
                             .init("budget", "Budget (€)", .number), .init("tag", "Optional notes filter")]
        case .projection: return []
        }
    }
}

struct PlanningView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var ledger: [StoredEntry]
    let section: PlanningSection
    var embedded = false
    var netWorth: Int64? = nil
    var monthlySurplus: Int64? = nil
    @State private var managing = false
    @State private var removing: Int?
    @State private var rows: [[String: Any]] = []
    @State private var draft: Draft?
    @State private var error: String?
    @State private var initial = "0"
    @State private var contribution = "0"
    @State private var rate = "4"
    @State private var years = 20
    @State private var selectedYear: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("workspaceTheme") private var projectionTheme = "Cream"

    private struct Draft: Identifiable {
        let id = UUID()
        let row: [String: Any]
        let index: Int?
    }

    var body: some View {
        Group {
            if embedded {
                if section == .projection { projection }
                else { goalCards }
            } else {
                NavigationStack {
                    Group {
                        if section == .projection { projection }
                        else {
                            BudgetForm {
                                ForEach(rows.indices, id: \.self) { index in
                                    HStack {
                                        Button { draft = Draft(row: rows[index], index: index) } label: {
                                            VStack(alignment: .leading, spacing: 6) {
                                                Text(rows[index][section.titleKey] as? String ?? section.rawValue).font(.headline)
                                                summary(rows[index])
                                            }.frame(maxWidth: .infinity, alignment: .leading)
                                        }
                                        Button(role: .destructive) { removing = index } label: {
                                            Image(systemName: "trash").frame(width: 46, height: 46)
                                        }.accessibilityLabel("Delete item")
                                    }
                                    Divider()
                                }
                                Button("Add item", systemImage: "plus") {
                                    draft = Draft(row: ["id": UUID().uuidString], index: nil)
                                }
                            }
                        }
                    }
                    .navigationTitle(section.rawValue)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
                }
            }
        }
        .confirmationDialog("Delete this item?", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { index in
            Button("Delete", role: .destructive) {
                guard rows.indices.contains(index) else { return }
                var updated = rows
                updated.remove(at: index)
                save(updated)
            }
        }
        .sheet(isPresented: $managing, onDismiss: load) {
            PlanningView(section: section, netWorth: netWorth)
        }
        .task { load() }
        .sheet(item: $draft) { selected in
            PlanningEditor(section: section, record: selected.row) { updated in
                var result = rows
                if let index = selected.index { result[index] = updated }
                else { result.append(updated) }
                save(result)
            }
        }
        .alert(section.rawValue, isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) { error = nil }
        } message: { Text(error ?? "") }
    }

    private var goalCards: some View {
        let theme = WorkspaceTheme.named(projectionTheme)
        return VStack(spacing: 14) {
            ForEach(rows.indices, id: \.self) { index in
                Button { draft = Draft(row: rows[index], index: index) } label: {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Image(systemName: section == .loans ? "building.columns.fill" : "mountain.2.fill")
                                .font(.title).foregroundStyle(theme.gold)
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(theme.muted)
                        }
                        Text(rows[index][section.titleKey] as? String ?? section.rawValue).font(.title2.bold())
                        summary(rows[index])
                    }
                    .padding(20).frame(maxWidth: .infinity, alignment: .leading)
                    .background(LinearGradient(colors: [theme.gold.opacity(0.14), theme.surface],
                                               startPoint: .topLeading, endPoint: .bottomTrailing),
                                in: RoundedRectangle(cornerRadius: 24))
                }.buttonStyle(BudgetPressStyle())
            }
            Button {
                draft = Draft(row: ["id": UUID().uuidString], index: nil)
            } label: {
                Label(section == .loans ? "Add a loan" : "Add a goal", systemImage: "plus.circle.fill")
                    .font(.headline).frame(maxWidth: .infinity, minHeight: 52)
                    .foregroundStyle(.white).background(theme.deep, in: Capsule())
            }
            if !rows.isEmpty { Button("Manage " + section.rawValue.lowercased()) { managing = true } }
        }
    }

    @ViewBuilder private func summary(_ row: [String: Any]) -> some View {
        let amount: (String) -> Double = { FinanceBackup.number(row[$0]) ?? 0 }
        switch section {
        case .goals:
            let linked = row["nativeNetWorth"] as? Bool == true
            progress(linked ? Double(netWorth ?? 0) / 100 : amount("balance"), target: amount("target"))
            if linked { Label("Net worth", systemImage: "link").font(.caption) }
            Text("\(euro(amount("monthly"))) monthly contribution").font(.caption).foregroundStyle(.secondary)
        case .wishlist:
            progress(amount("saved"), target: amount("price"))
            Text(row["bought"] as? Bool == true ? "Purchased" : row["priority"] as? String ?? "")
                .font(.caption).foregroundStyle(.secondary)
        case .loans:
            let months = Int(min(1200, max(0, amount("months").rounded())))
            if let result = PlanningMath.loan(principal: amount("balance"), annualPercent: amount("rate"), months: months) {
                Text("\(euro(result.payment)) per month · \(euro(result.interest)) interest").font(.caption)
            } else {
                Text("Enter remaining months to calculate.").font(.caption)
            }
        case .debts:
            Text("\(euro(amount("amount") - amount("received"))) outstanding").font(.caption)
        case .trips:
            let start = row["start"] as? String ?? ""
            let end = row["end"] as? String ?? ""
            let tag = row["tag"] as? String ?? ""
            let matching = ledger.filter { entry in
                let day = FinanceBackup.dateKey(entry.date)
                return entry.kindRaw == "expense" && start <= day && day <= end &&
                    (tag.isEmpty || (entry.notes ?? "").range(of: tag, options: [.caseInsensitive, .diacriticInsensitive]) != nil)
            }
            let actual = Double(matching.reduce(Int64(0)) { $0 + $1.cents }) / 100
            progress(actual, target: amount("budget"))
            Text("\(euro(amount("budget") - actual)) remaining · \(matching.count) payments").font(.caption)
        case .projection: EmptyView()
        }
    }

    private func progress(_ amount: Double, target: Double) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(euro(amount)) / \(euro(target))").font(.caption)
            ProgressView(value: target > 0 ? min(1, max(0, amount / target)) : 0)
        }
    }

    private func euro(_ value: Double) -> String { value.formatted(.currency(code: "EUR")) }

    private func projectionChart(_ values: [Double]) -> some View {
        let color = WorkspaceTheme.named(projectionTheme).positive
        return Chart {
            ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                AreaMark(x: .value("Year", index), y: .value("Value", value))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(LinearGradient(colors: [color.opacity(0.3), color.opacity(0.02)],
                                                     startPoint: .top, endPoint: .bottom))
                    .accessibilityHidden(true)
                LineMark(x: .value("Year", index), y: .value("Value", value))
                    .interpolationMethod(.monotone).foregroundStyle(color)
                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
            }
            if let selectedYear, values.indices.contains(selectedYear) {
                RuleMark(x: .value("Year", selectedYear)).foregroundStyle(color.opacity(0.4))
                PointMark(x: .value("Year", selectedYear), y: .value("Value", values[selectedYear]))
                    .foregroundStyle(color).symbolSize(65)
            }
        }
        .chartXSelection(value: $selectedYear)
        .chartPlotStyle { plot in plot.budgetReveal(.horizontal, trigger: String(years)) }
        .animation(reduceMotion ? nil : .smooth(duration: 0.4), value: values)
        .frame(height: 190)
    }

    private var projection: some View {
        let start = CSVImport.walletAmount(initial) ?? 0
        let monthly = max(0, CSVImport.walletAmount(contribution) ?? 0)
        let annual = min(100, max(-99, CSVImport.walletAmount(rate) ?? 0))
        let values = PlanningMath.projection(initial: start, monthly: monthly, annualPercent: annual, years: years)
        let total = values.last ?? start
        let capital = start + monthly * Double(years * 12)
        return VStack(alignment: .leading, spacing: 14) {
            BudgetSegments("Horizon", selection: $years, options: [10, 20, 30].map { ($0, "\($0) years") })
                .onChange(of: years) { _, _ in selectedYear = nil }
            Section("Projection") {
                LabeledContent("Value", value: euro(total))
                    .font(.headline).monospacedDigit()
                    .contentTransition(.numericText(value: total))
                    .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: total)
                LabeledContent("Capital", value: euro(capital))
                LabeledContent("Growth", value: euro(total - capital))
                projectionChart(values)
                if let selectedYear, values.indices.contains(selectedYear) {
                    LabeledContent("Year \(selectedYear)", value: euro(values[selectedYear]))
                        .font(.subheadline.bold()).monospacedDigit()
                } else {
                    Text("Slide along the curve to inspect a year.").font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Assumptions") {
                LabeledContent("Starting capital (€)") {
                    TextField("0", text: $initial).keyboardType(.numbersAndPunctuation).multilineTextAlignment(.trailing)
                }
                LabeledContent("Monthly contribution (€)") {
                    TextField("0", text: $contribution).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                }
                LabeledContent("Annual return (%)") {
                    TextField("0", text: $rate).keyboardType(.numbersAndPunctuation).multilineTextAlignment(.trailing)
                }
                Button("Use current budget", action: resetProjection)
            }
        }
    }

    private func resetProjection() {
        do {
            let backup = try BudgetStore.currentBackup(context)
            initial = String(netWorth.map { Double($0) / 100 } ?? backup.projectionStartingCapital())
            let goals = backup.state["goals"] as? [[String: Any]] ?? []
            contribution = String(goals.reduce(0.0) { $0 + (FinanceBackup.number($1["monthly"]) ?? 0) })
            if let monthlySurplus { contribution = String(Double(max(0, monthlySurplus)) / 100) }
            rate = "4"
        } catch { self.error = error.localizedDescription }
    }

    private func load() {
        if section == .projection { resetProjection(); return }
        do {
            let backup = try BudgetStore.currentBackup(context)
            let container = section.inSettings ? (backup.state["settings"] as? [String: Any] ?? [:]) : backup.state
            rows = container[section.storageKey] as? [[String: Any]] ?? []
        } catch { self.error = error.localizedDescription }
    }

    private func save(_ updated: [[String: Any]]) {
        do {
            try BudgetStore.updateBackup(into: context) { backup in
                if section.inSettings {
                    var settings = backup.state["settings"] as? [String: Any] ?? [:]
                    settings[section.storageKey] = updated
                    backup.state["settings"] = settings
                } else {
                    backup.state[section.storageKey] = updated
                }
            }
            rows = updated
        } catch { self.error = error.localizedDescription }
    }
}

private struct PlanningEditor: View {
    @Environment(\.dismiss) private var dismiss
    let section: PlanningSection
    @State var record: [String: Any]
    let onSave: ([String: Any]) -> Void

    var body: some View {
        NavigationStack {
            BudgetForm {
                if section == .goals {
                    Toggle("Track my net worth", isOn: Binding(get: { record["nativeNetWorth"] as? Bool ?? false },
                                                               set: { record["nativeNetWorth"] = $0 }))
                }
                ForEach(section.fields) { field in
                    switch field.type {
                    case .text, .number:
                        Text(field.title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        TextField(field.title, text: Binding(get: {
                            if let value = record[field.id] as? String { return value }
                            if let value = record[field.id] as? NSNumber { return value.stringValue }
                            return ""
                        }, set: { record[field.id] = $0 }))
                        .keyboardType(field.type == .number ? .decimalPad : .default)
                    case .date:
                        BudgetDateField(title: field.title, selection: Binding(
                            get: { CSVImport.walletDate(record[field.id] as? String ?? "") ?? Date() },
                            set: { record[field.id] = FinanceBackup.dateKey($0) }
                        ))
                    case .toggle:
                        Toggle(field.title, isOn: Binding(get: { record[field.id] as? Bool ?? false },
                                                          set: { record[field.id] = $0 }))
                    }
                }
            }
            .navigationTitle(section.rawValue)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        var output = record
                        for field in section.fields {
                            if field.type == .number {
                                if let amount = output[field.id] as? String { output[field.id] = CSVImport.walletAmount(amount) ?? 0 }
                                else { output[field.id] = FinanceBackup.number(output[field.id]) ?? 0 }
                            }
                            if field.type == .date && output[field.id] == nil { output[field.id] = FinanceBackup.dateKey(Date()) }
                        }
                        onSave(output)
                        dismiss()
                    }.disabled((record[section.titleKey] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

enum AccountAction: Identifiable {
    case add, edit(AccountBook.Account), transfer
    var id: String {
        switch self {
        case .add: return "add"
        case .edit(let account): return "edit-" + account.id
        case .transfer: return "transfer"
        }
    }
}

struct AccountCards: View {
    let book: AccountBook
    let theme: WorkspaceTheme
    let open: (AccountAction) -> Void

    var body: some View {
        let today = FinanceBackup.dateKey(Date())
        LazyVGrid(columns: [.init(.flexible()), .init(.flexible())], spacing: 10) {
            ForEach(book.accounts) { account in
                Button { open(.edit(account)) } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(account.type, systemImage: account.cash ? "creditcard.fill" : "building.columns.fill")
                            .font(.caption.bold()).foregroundStyle(theme.gold)
                        Text(account.name).font(.subheadline).lineLimit(1)
                        Text(Money.format(book.balance(account, through: today)))
                            .font(.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.55)
                    }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
                    .background(theme.surface, in: RoundedRectangle(cornerRadius: 20))
                }.buttonStyle(BudgetPressStyle())
            }
            Button { open(.add) } label: {
                Label("Add account", systemImage: "plus.circle")
                    .font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 94)
                    .overlay(RoundedRectangle(cornerRadius: 20).stroke(theme.gold.opacity(0.6), style: StrokeStyle(dash: [5])))
            }
        }
    }
}

struct WealthPage: View {
    let book: AccountBook
    let theme: WorkspaceTheme
    let open: (AccountAction) -> Void
    @State private var range = "1M"
    @State private var grouped = true
    @State private var selected: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var start: Date {
        let now = Date()
        let calendar = Calendar.current
        switch range {
        case "All": return book.accounts.compactMap { CSVImport.walletDate($0.start + "-01") }.min() ?? now
        case "YTD": return calendar.dateInterval(of: .year, for: now)?.start ?? now
        default: return calendar.date(byAdding: range == "1M" ? .month : .year, value: -1, to: now) ?? now
        }
    }

    private var allocation: [CategoryTotal] {
        let today = FinanceBackup.dateKey(Date())
        var amounts: [String: Int64] = [:]
        for account in book.accounts {
            amounts[grouped ? account.type : account.name, default: 0] += book.balance(account, through: today)
        }
        return amounts.map { CategoryTotal(name: $0.key, cents: $0.value) }.sorted { $0.cents > $1.cents }
    }

    var body: some View {
        let points = book.history(since: start)
        VStack(alignment: .leading, spacing: 16) {
            EditorPanel(theme: theme) {
                BudgetSegments("Period", selection: $range, options: ["1M", "YTD", "1Y", "All"].map { ($0, $0) })
                    .onChange(of: range) { _, _ in selected = nil }
                if book.accounts.isEmpty {
                    ContentUnavailableView("Track your net worth", systemImage: "chart.line.uptrend.xyaxis",
                                           description: Text("Add a balance to start your chart."))
                } else {
                    if let selected {
                        LabeledContent(selected.formatted(date: .abbreviated, time: .omitted),
                                       value: Money.format(book.total(on: selected)))
                    }
                    Chart {
                        ForEach(points, id: \.date) { point in
                            AreaMark(x: .value("Date", point.date), y: .value("Balance", point.cents))
                                .interpolationMethod(.stepEnd)
                                .foregroundStyle(LinearGradient(colors: [theme.gold.opacity(0.25), .clear],
                                                                 startPoint: .top, endPoint: .bottom))
                            LineMark(x: .value("Date", point.date), y: .value("Balance", point.cents))
                                .interpolationMethod(.stepEnd).foregroundStyle(theme.gold)
                        }
                        if let selected { RuleMark(x: .value("Date", selected)).foregroundStyle(theme.muted) }
                    }
                    .chartYAxis(.hidden).chartXSelection(value: $selected).frame(height: 185)
                    .animation(reduceMotion ? nil : .smooth, value: range)
                }
            }
            Text("Accounts").font(.title3.bold())
            AccountCards(book: book, theme: theme, open: open)
            if !book.accounts.isEmpty {
                EditorPanel(theme: theme) {
                    Text("Allocation").font(.headline)
                    BudgetSegments("Allocation", selection: $grouped, options: [(true, "By group"), (false, "By account")])
                    let parts = allocation
                    let largest = parts.map { abs($0.cents) }.max() ?? 0
                    ForEach(parts) { part in
                        LabeledContent(part.name, value: Money.format(part.cents))
                        ProgressView(value: Double(abs(part.cents)), total: Double(max(1, largest)))
                            .tint(part.cents < 0 ? theme.negative : theme.gold)
                    }
                }
            }
        }
    }
}

struct AccountSheet: View {
    let action: AccountAction
    let didSave: (AccountBook.Account) -> Void
    @State private var newID = UUID().uuidString
    let book: AccountBook
    let theme: WorkspaceTheme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var name = ""
    @State private var type = "Everyday"
    @State private var amount = ""
    @State private var date = Date()
    @State private var from = ""
    @State private var to = ""
    @State private var error: String?

    var body: some View {
        EditorPage(title: action.id == "transfer" ? "Transfer" : action.id == "add" ? "Add account" : "Edit account", theme: theme,
                   close: { dismiss() }, actionTitle: "Save", action: save) {
            EditorPanel(theme: theme) {
                if case .transfer = action {
                    let accounts = book.accounts.map { ($0.id, $0.name) }
                    BudgetChoice(title: "From", selection: $from, options: accounts, icon: "arrow.up.right")
                    BudgetChoice(title: "To", selection: $to, options: accounts, icon: "arrow.down.left")
                    BudgetDateField(title: "Date", selection: $date, latest: Date())
                } else {
                    TextField("Account name", text: $name)
                    let groups = ["Everyday", "Credit", "Savings", "Investments", "Property", "Loan"]
                    BudgetChoice(title: "Group", selection: $type, options: groups.map { ($0, $0) }, icon: "square.grid.2x2")
                    BudgetDateField(title: "Opening month", selection: $date, monthOnly: true)
                    Text("Enter your balance at the beginning of the month. Use a minus sign for debt.")
                        .font(.footnote).foregroundStyle(theme.muted)
                }
                TextField("Amount (€)", text: $amount).keyboardType(.numbersAndPunctuation).font(.title2)
            }
            if let error { Text(error).foregroundStyle(theme.negative) }
        }.onAppear {
            if case .edit(let account) = action {
                name = account.name
                type = account.type
                amount = NSDecimalNumber(decimal: Decimal(account.opening) / 100).stringValue
                date = CSVImport.walletDate(account.start + "-01") ?? Date()
            } else if case .transfer = action {
                from = book.accounts.first?.id ?? ""
                to = book.accounts.dropFirst().first?.id ?? ""
            }
        }
    }

    private func save() {
        do {
            let day = FinanceBackup.dateKey(date)
            if case .transfer = action {
                let value = try Money.positive(amount)
                guard from != to, book.accounts.filter({ ($0.id == from || $0.id == to) && day >= $0.start }).count == 2 else {
                    error = "Choose two different accounts open on this date."
                    return
                }
                try BudgetStore.updateBackup(into: context) { backup in
                    var rows = backup.state["transfers"] as? [[String: Any]] ?? []
                    rows.append(["id": UUID().uuidString, "date": day, "from": from, "to": to, "amount": Double(value) / 100])
                    backup.state["transfers"] = rows
                }
            } else {
                let value = try Money.cents(amount.isEmpty ? "0" : amount)
                let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !title.isEmpty else { error = "Enter an account name."; return }
                let id: String
                if case .edit(let account) = action { id = account.id } else { id = newID }
                let account = AccountBook.Account(id: id, name: title, type: type,
                                                  opening: value, start: String(day.prefix(7)))
                try BudgetStore.updateBackup(into: context) { backup in
                    try backup.saveAccount(account)
                }
                // Read through a fresh context so a cached object cannot mask a failed write.
                let saved = try BudgetStore.currentBackup(ModelContext(context.container))
                let accounts = AccountBook(state: saved.state).accounts
                guard accounts.contains(where: { $0.id == id && $0.name == title && $0.type == type &&
                    $0.opening == value && $0.start == account.start }) else {
                    error = "Could not verify this account. Check Wealth before trying again."
                    return
                }
                didSave(account)
            }
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}
