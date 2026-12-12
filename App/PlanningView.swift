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
        NavigationStack {
            Group {
                if section == .projection { projection }
                else {
                    List {
                        ForEach(rows.indices, id: \.self) { index in
                            Button { draft = Draft(row: rows[index], index: index) } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(rows[index][section.titleKey] as? String ?? section.rawValue).font(.headline)
                                    summary(rows[index])
                                }
                            }.foregroundStyle(.primary)
                        }
                        .onDelete { offsets in
                            var updated = rows
                            updated.remove(atOffsets: offsets)
                            save(updated)
                        }
                        Button("Add item", systemImage: "plus") {
                            draft = Draft(row: ["id": UUID().uuidString], index: nil)
                        }
                    }
                }
            }
            .navigationTitle(section.rawValue)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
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
    }

    @ViewBuilder private func summary(_ row: [String: Any]) -> some View {
        let amount: (String) -> Double = { FinanceBackup.number(row[$0]) ?? 0 }
        switch section {
        case .goals:
            progress(amount("balance"), target: amount("target"))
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
        return Form {
            Picker("Horizon", selection: $years) {
                ForEach([10, 20, 30], id: \.self) { Text("\($0) years").tag($0) }
            }.pickerStyle(.segmented).onChange(of: years) { _, _ in selectedYear = nil }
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
                TextField("Starting capital (€)", text: $initial).keyboardType(.numbersAndPunctuation)
                TextField("Monthly contribution (€)", text: $contribution).keyboardType(.decimalPad)
                TextField("Annual return (%)", text: $rate).keyboardType(.numbersAndPunctuation)
                Button("Use current budget", action: resetProjection)
            }
        }
    }

    private func resetProjection() {
        do {
            let backup = try BudgetStore.currentBackup(context)
            initial = String(backup.projectionStartingCapital())
            let goals = backup.state["goals"] as? [[String: Any]] ?? []
            contribution = String(goals.reduce(0.0) { $0 + (FinanceBackup.number($1["monthly"]) ?? 0) })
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
            Form {
                ForEach(section.fields) { field in
                    switch field.type {
                    case .text, .number:
                        TextField(field.title, text: Binding(get: {
                            if let value = record[field.id] as? String { return value }
                            if let value = record[field.id] as? NSNumber { return value.stringValue }
                            return ""
                        }, set: { record[field.id] = $0 }))
                        .keyboardType(field.type == .number ? .decimalPad : .default)
                    case .date:
                        DatePicker(field.title, selection: Binding(
                            get: { CSVImport.walletDate(record[field.id] as? String ?? "") ?? Date() },
                            set: { record[field.id] = FinanceBackup.dateKey($0) }
                        ), displayedComponents: .date)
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
