import SwiftUI
import SwiftData
import Charts
import UniformTypeIdentifiers
import WidgetKit

private let palette: [Color] = [.blue, .mint, .orange, .purple, .pink, .teal, .indigo, .yellow]
struct RootView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var phase
    @Query(sort: \StoredEntry.date, order: .reverse) private var entries: [StoredEntry]
    @Query(sort: \RecurringRule.name) private var rules: [RecurringRule]
    @Query private var plans: [MonthlyPlan]
    @State private var editingPlan = false
    @State private var planInput = ""
    @AppStorage("csvBookmark") private var bookmark: Data = Data()
    @State private var month = Date()
    @State private var tab = 0
    @State private var adding = false
    @State private var importing = false
    @State private var addRule = false
    @State private var editEntry: StoredEntry?
    @State private var message: String?
    private var monthly: [StoredEntry] { entries.filter { Calendar.current.isDate($0.date, equalTo: month, toGranularity: .month) } }
    private var summary: MonthSummary { MonthSummary(entries: monthly.map(\.value), month: month) }
    private var plan: MonthlyPlan? { plans.first { $0.monthKey == MonthlyPlan.key(month) } }
    var body: some View {
        TabView(selection: $tab) {
            NavigationStack { overview.navigationTitle("Budget").toolbar { addButton } }.tabItem { Label("Budget", systemImage: "chart.pie") }.tag(0)
            NavigationStack { transactions.navigationTitle("Transactions").toolbar { addButton } }.tabItem { Label("Transactions", systemImage: "list.bullet.rectangle") }.tag(1)
            NavigationStack { recurring.navigationTitle("Scheduled").toolbar { Button { addRule = true } label: { Image(systemName: "plus") } } }.tabItem { Label("Scheduled", systemImage: "calendar") }.tag(2)
            NavigationStack { settings.navigationTitle("Settings") }.tabItem { Label("Settings", systemImage: "gearshape") }.tag(3)
        }
        .sheet(isPresented: $adding) { EntryEditor(date: month) }
        .sheet(item: $editEntry) { EntryEditor(date: $0.date, existing: $0) }
        .sheet(isPresented: $addRule) { RuleEditor() }
        .alert("Monthly spending limit", isPresented: $editingPlan) {
            TextField("Amount in EUR", text: $planInput).keyboardType(.decimalPad)
            Button("Cancel", role: .cancel) {}
            Button("Remove", role: .destructive) { if let plan { context.delete(plan); save() } }
            Button("Save") { do { let cents = try Money.positive(planInput); if let plan { plan.expenseLimit = cents } else { context.insert(MonthlyPlan(monthKey: MonthlyPlan.key(month), expenseLimit: cents)) }; save() } catch { message = error.localizedDescription } }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.commaSeparatedText, .plainText]) { result in
            do {
                let url = try result.get(); let access = url.startAccessingSecurityScopedResource(); defer { if access { url.stopAccessingSecurityScopedResource() } }
                let count = try readCSV(url)
                do { bookmark = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil); message = "Imported \(count) new transactions." }
                catch { message = "Imported \(count) new transactions. Automatic reopening is unavailable for this file." }
            } catch { message = error.localizedDescription }
        }
        .alert("Budget", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) { Button("OK") { message = nil } } message: { Text(message ?? "") }
        .onChange(of: phase) { _, value in if value == .active { refreshCSV(silent: true) } }
        .task { refreshCSV(silent: true) }
    }
    private var addButton: some ToolbarContent { ToolbarItem(placement: .topBarTrailing) { Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel("Add transaction") } }
    private var monthSelector: some View {
        HStack {
            Button { shift(-1) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }.accessibilityLabel("Previous month")
            Spacer(); Text(month.formatted(.dateTime.month(.wide).year())).font(.headline); Spacer()
            Button { shift(1) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }.accessibilityLabel("Next month")
        }.buttonStyle(.plain)
    }
    private func shift(_ offset: Int) { month = Calendar.current.date(byAdding: .month, value: offset, to: month) ?? month }
    private var overview: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                monthSelector
                VStack(alignment: .leading, spacing: 12) {
                    Text("Remaining").font(.subheadline).foregroundStyle(.secondary)
                    Text(Money.format(summary.remaining)).font(.system(.largeTitle, design: .rounded, weight: .semibold)).contentTransition(.numericText()).minimumScaleFactor(0.6)
                    HStack(alignment: .top) { metric("Income", summary.income, .green); Spacer(); metric("Expenses", summary.expenses, .primary); Spacer(); metric("Set aside", summary.setAside, .blue) }
                    if summary.income > 0 { ProgressView(value: min(1, max(0, Double(summary.expenses + summary.setAside) / Double(summary.income)))).tint(summary.remaining < 0 ? .red : .blue) }
                }.padding(18).background(.background, in: RoundedRectangle(cornerRadius: 22))
                VStack(alignment: .leading, spacing: 12) {
                    HStack { Text("Spending budget").font(.headline); Spacer(); Button(plan == nil ? "Set limit" : "Edit") { planInput = plan.map { NSDecimalNumber(decimal: Decimal($0.expenseLimit) / 100).stringValue } ?? ""; editingPlan = true }.font(.subheadline) }
                    if let plan {
                        Text(Money.format(plan.expenseLimit - summary.expenses)).font(.title2.weight(.semibold)).foregroundStyle(plan.expenseLimit < summary.expenses ? Color.red : Color.primary)
                        ProgressView(value: min(1, Double(summary.expenses) / Double(max(1, plan.expenseLimit)))).tint(plan.expenseLimit < summary.expenses ? .red : .blue)
                        Text("\(Money.format(summary.expenses)) spent of \(Money.format(plan.expenseLimit))").font(.caption).foregroundStyle(.secondary)
                    } else { Text("No spending limit for this month.").font(.subheadline).foregroundStyle(.secondary) }
                    if summary.setAside > 0 { Divider(); HStack { metric("Savings", summary.savings, .blue); Spacer(); metric("Investments", summary.investments, .blue) } }
                }.padding(18).background(.background, in: RoundedRectangle(cornerRadius: 22))
                VStack(alignment: .leading, spacing: 14) {
                    Text("Spending breakdown").font(.headline)
                    if summary.categories.isEmpty { Text("No expenses this month").foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 100) }
                    else {
                        Chart(Array(summary.categories.enumerated()), id: \.element.id) { index, item in
                            SectorMark(angle: .value("Expenses", item.cents), innerRadius: .ratio(0.68), angularInset: 2).foregroundStyle(palette[index % palette.count]).cornerRadius(4)
                        }.frame(height: 180).accessibilityLabel("Expenses by category")
                        ForEach(Array(summary.categories.enumerated()), id: \.element.id) { index, item in
                            HStack { Circle().fill(palette[index % palette.count]).frame(width: 10, height: 10); Text(item.name); Spacer(); Text(Money.format(item.cents)).monospacedDigit() }.font(.subheadline)
                        }
                    }
                }.padding(18).background(.background, in: RoundedRectangle(cornerRadius: 22))
                if summary.income > 0 {
                    VStack(alignment: .leading, spacing: 10) { Text("Cash flow").font(.headline); FlowView(summary: summary).frame(height: 180) }.padding(18).background(.background, in: RoundedRectangle(cornerRadius: 22))
                }
                VStack(alignment: .leading, spacing: 12) {
                    HStack { Text("Recent transactions").font(.headline); Spacer(); Button("See all") { tab = 1 }.font(.subheadline) }
                    if monthly.isEmpty { Text("No transactions yet").foregroundStyle(.secondary) }
                    ForEach(monthly.prefix(5)) { entry in Button { editEntry = entry } label: { EntryRow(entry: entry) }.buttonStyle(.plain) }
                }.padding(18).background(.background, in: RoundedRectangle(cornerRadius: 22))
            }.padding(.horizontal, 16).padding(.bottom, 16)
        }.background(Color(uiColor: .systemGroupedBackground))
    }
    private func metric(_ label: String, _ amount: Int64, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) { Text(label).font(.caption).foregroundStyle(.secondary); Text(Money.format(amount)).font(.subheadline.weight(.semibold)).foregroundStyle(color).minimumScaleFactor(0.6).lineLimit(1) }.accessibilityElement(children: .combine)
    }
    private var transactions: some View {
        List {
            Section { monthSelector }
            if monthly.isEmpty { ContentUnavailableView("No transactions", systemImage: "list.bullet.rectangle") }
            ForEach(monthly) { entry in Button { editEntry = entry } label: { EntryRow(entry: entry) }.buttonStyle(.plain).swipeActions { Button(role: .destructive) { if entry.source == "csv" { context.insert(IgnoredCSVEntry(id: entry.id)) }; context.delete(entry); save() } label: { Label("Delete", systemImage: "trash") } } }
        }
    }
    private var recurring: some View {
        List {
            Section { monthSelector } footer: { Text("Scheduled entries are posted manually after confirming payment, so they are not counted as paid prematurely.") }
            if rules.isEmpty { ContentUnavailableView("No scheduled payments", systemImage: "calendar") }
            ForEach(rules) { rule in
                VStack(alignment: .leading, spacing: 8) {
                    HStack { Text(rule.name).font(.headline); Spacer(); Text(Money.format(rule.cents)) }
                    HStack { Text("Day \(rule.day) • \(rule.category)").font(.caption).foregroundStyle(.secondary); Spacer(); Button("Record this month") { do { try BudgetStore.post(rule, month: month, into: context); message = "Scheduled entry recorded (or already present)." } catch { message = error.localizedDescription } }.font(.caption).buttonStyle(.borderless) }
                }.swipeActions { Button(role: .destructive) { context.delete(rule); save() } label: { Label("Delete", systemImage: "trash") } }
            }
        }
    }
    private var settings: some View {
        List {
            Section("Transactions") {
                Button("Select budget.csv") { importing = true }
                Button("Refresh linked CSV") { refreshCSV(silent: false) }.disabled(bookmark.isEmpty)
                if !bookmark.isEmpty { Button("Unlink CSV", role: .destructive) { bookmark = Data() } }
                Text("Existing rows are imported once. The linked file is checked when the app becomes active. Do not send the same payment through both CSV and Shortcuts.").font(.footnote).foregroundStyle(.secondary)
            }
            Section("Apple Pay") { Text("In Shortcuts, create a Transaction automation and add Record Budget Payment. Map the available amount, merchant, currency and date fields. Run immediately when supported.").font(.subheadline) }
            Section("Storage") { Text("Local EUR ledger. No bank connections or investment accounts.") }
        }
    }
    private func readCSV(_ url: URL) throws -> Int { try BudgetStore.importCSV(String(contentsOf: url, encoding: .utf8), into: context) }
    private func refreshCSV(silent: Bool) {
        guard !bookmark.isEmpty else { return }
        do {
            var stale = false; let url = try URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
            let access = url.startAccessingSecurityScopedResource(); defer { if access { url.stopAccessingSecurityScopedResource() } }
            let count = try readCSV(url); if stale { bookmark = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) }
            if !silent { message = "Imported \(count) new transactions." }
        } catch { if !silent { message = error.localizedDescription } }
    }
    private func save() { do { try context.save(); WidgetCenter.shared.reloadAllTimelines() } catch { context.rollback(); message = error.localizedDescription } }
}
struct EntryRow: View {
    let entry: StoredEntry
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: entry.kindRaw == "income" ? "arrow.down.left" : ["savings", "investment"].contains(entry.kindRaw) ? "banknote" : "arrow.up.right").font(.subheadline.weight(.semibold)).frame(width: 38, height: 38).background(Color.secondary.opacity(0.10), in: Circle())
            VStack(alignment: .leading, spacing: 4) { Text(entry.merchant).font(.subheadline.weight(.medium)); Text("\(entry.category) • \(entry.date.formatted(.dateTime.day().month(.abbreviated)))").font(.caption).foregroundStyle(.secondary) }
            Spacer(minLength: 4); Text((entry.kindRaw == "income" ? "+" : "−") + Money.format(entry.cents)).font(.subheadline.weight(.medium)).monospacedDigit().foregroundStyle(entry.kindRaw == "income" ? Color.green : Color.primary)
        }.padding(.vertical, 3)
    }
}
struct EntryEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    var existing: StoredEntry?
    @State private var date: Date
    @State private var merchant: String
    @State private var amount: String
    @State private var category: String
    @State private var kind: EntryKind
    @State private var error: String?
    init(date: Date, existing: StoredEntry? = nil) {
        self.existing = existing; _date = State(initialValue: existing?.date ?? (Calendar.current.isDate(date, equalTo: Date(), toGranularity: .month) ? Date() : date)); _merchant = State(initialValue: existing?.merchant ?? ""); _amount = State(initialValue: existing.map { NSDecimalNumber(decimal: Decimal($0.cents) / 100).stringValue } ?? ""); _category = State(initialValue: existing?.category ?? ""); _kind = State(initialValue: existing.flatMap { EntryKind(rawValue: $0.kindRaw) } ?? .expense)
    }
    var body: some View {
        NavigationStack { Form {
            Picker("Type", selection: $kind) { ForEach(EntryKind.allCases) { Text($0.title).tag($0) } }.pickerStyle(.menu)
            TextField("Name / merchant", text: $merchant); TextField("Amount (EUR)", text: $amount).keyboardType(.decimalPad); TextField("Category", text: $category); DatePicker("Date", selection: $date)
            if let error { Text(error).foregroundStyle(.red) }
        }.navigationTitle(existing == nil ? "New transaction" : "Edit transaction").navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }; ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(merchant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) } } }
    }
    private func save() {
        do {
            let value = try Money.positive(amount); let name = merchant.trimmingCharacters(in: .whitespacesAndNewlines); let cat = category.trimmingCharacters(in: .whitespacesAndNewlines); let normalized = cat.isEmpty ? (kind == .expense ? "Uncategorized" : kind.title) : cat
            if let existing { existing.date = date; existing.merchant = name; existing.cents = value; existing.category = normalized; existing.kindRaw = kind.rawValue; try context.save(); WidgetCenter.shared.reloadAllTimelines() }
            else { try BudgetStore.add(LedgerEntry(date: date, merchant: name, cents: value, category: normalized, kind: kind), into: context) }
            dismiss()
        } catch { context.rollback(); self.error = error.localizedDescription }
    }
}
struct RuleEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var name = ""
    @State private var amount = ""
    @State private var category = ""
    @State private var kind = EntryKind.expense
    @State private var day = 1
    @State private var error: String?
    var body: some View {
        NavigationStack { Form {
            TextField("Name", text: $name); TextField("Amount (EUR)", text: $amount).keyboardType(.decimalPad); TextField("Category", text: $category)
            Picker("Type", selection: $kind) { ForEach(EntryKind.allCases) { Text($0.title).tag($0) } }
            Stepper("Day of month: \(day)", value: $day, in: 1...31)
            if let error { Text(error).foregroundStyle(.red) }
        }.navigationTitle("Scheduled entry").navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }; ToolbarItem(placement: .confirmationAction) { Button("Save") { do { let cents = try Money.positive(amount); context.insert(RecurringRule(name: name, cents: cents, category: category.isEmpty ? "Uncategorized" : category, kind: kind, day: day)); try context.save(); dismiss() } catch { context.rollback(); self.error = error.localizedDescription } }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) } } }
    }
}
struct FlowView: View {
    let summary: MonthSummary
    var body: some View {
        let values = [summary.expenses, summary.setAside, max(0, summary.remaining)]
        let total = max(1, values.reduce(0,+)); let colors: [Color] = [.orange, .blue, .green]
        Canvas { context, size in
            let x0: CGFloat = 12, x1 = size.width * 0.47, h = max(0, size.height - 20)
            var left: CGFloat = 10, right: CGFloat = 10
            for i in values.indices where values[i] > 0 {
                let thickness = h * CGFloat(values[i]) / CGFloat(total); let endThickness = max(1, thickness - 5)
                var path = Path(); path.move(to: CGPoint(x: x0, y: left)); path.addCurve(to: CGPoint(x: x1, y: right), control1: CGPoint(x: x1 * 0.55, y: left), control2: CGPoint(x: x1 * 0.75, y: right)); path.addLine(to: CGPoint(x: x1, y: right + endThickness)); path.addCurve(to: CGPoint(x: x0, y: left + thickness), control1: CGPoint(x: x1 * 0.75, y: right + endThickness), control2: CGPoint(x: x1 * 0.55, y: left + thickness)); path.closeSubpath(); context.fill(path, with: .color(colors[i].opacity(0.45)))
                left += thickness; right += thickness
            }
        }.overlay(alignment: .trailing) { VStack(alignment: .leading, spacing: 10) { ForEach(0..<3) { i in HStack { Circle().fill(colors[i]).frame(width: 8, height: 8); VStack(alignment: .leading) { Text(["Expenses", "Set aside", "Remaining"][i]).font(.caption); Text(Money.format(values[i])).font(.caption.weight(.semibold)) } } } }.frame(width: 115, alignment: .leading) }.accessibilityLabel("Cash allocation: expenses \(Money.format(summary.expenses)), set aside \(Money.format(summary.setAside)), remaining \(Money.format(summary.remaining))")
    }
}
