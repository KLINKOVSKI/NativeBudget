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
    var monthlyIncome: Int64? = nil
    var monthlyExpenses: Int64? = nil
    @State private var managing = false
    @State private var removing: Int?
    @State private var rows: [[String: Any]] = []
    @State private var draft: Draft?
    @State private var error: String?
    @State private var initial = "0"
    @State private var projectedIncome = "0"
    @State private var projectedExpenses = "0"
    @State private var rate = "4"
    @State private var inflation = "0"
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
                                BudgetAction(section == .trips ? "Add a trip" : section == .loans ? "Add a loan" : "Add item", "plus") {
                                    draft = Draft(row: ["id": UUID().uuidString], index: nil)
                                }
                            }
                        }
                    }
                    .navigationTitle(section.rawValue)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { BudgetTool("Done", "checkmark") { dismiss() } } }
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

    @State private var goalDetails = true

    private func goalCover(_ row: [String: Any]) -> some View {
        let target = FinanceBackup.number(row["target"]) ?? 0
        let monthly = FinanceBackup.number(row["monthly"]) ?? 0
        let linked = row["nativeNetWorth"] as? Bool == true
        let saved = linked ? Double(netWorth ?? 0) / 100 : FinanceBackup.number(row["balance"]) ?? 0
        let fraction = target > 0 ? min(1, max(0, saved / target)) : 0
        return VStack(alignment: .leading, spacing: 10) {
            Text(row[section.titleKey] as? String ?? "Savings goal").font(.title.bold())
            Text("Goal of " + euro(target)).font(.subheadline)
            Spacer(minLength: 130)
            if goalDetails {
                if saved >= target && target > 0 {
                    Text("Goal reached").font(.headline)
                } else if monthly > 0, let months = Int(exactly: ceil((target - saved) / monthly)),
                          months > 0, months <= 1200,
                          let date = Calendar.current.date(byAdding: .month, value: months, to: Date()) {
                    Text("At \(euro(monthly))/month, you'll reach your goal in \(date.formatted(.dateTime.month(.wide).year())).")
                        .font(.subheadline.bold()).padding(10).background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 12))
                } else {
                    Text(euro(max(0, target - saved)) + " remaining").font(.headline)
                }
            }
            Text(euro(saved)).font(.largeTitle.bold()).minimumScaleFactor(0.65)
            Text(linked ? "saved so far · Net worth" : "saved so far").font(.subheadline)
            HStack {
                ProgressView(value: fraction).tint(Color(hex: 0xE9CE84))
                Text(fraction.formatted(.percent.precision(.fractionLength(0)))).font(.caption.bold())
            }
        }.padding(18).frame(maxWidth: .infinity, minHeight: 365, alignment: .leading)
            .foregroundStyle(.white).background(MoneyArtwork()).clipShape(RoundedRectangle(cornerRadius: 22))
    }

    private var goalCards: some View {
        let theme = WorkspaceTheme.named(projectionTheme)
        return VStack(spacing: 14) {
            if section == .goals && !rows.isEmpty {
                Toggle("Details", isOn: $goalDetails.animation(reduceMotion ? nil : .snappy(duration: 0.28))).frame(maxWidth: 130).frame(maxWidth: .infinity, alignment: .trailing)
            }
            if section == .loans && rows.isEmpty {
                VStack(spacing: 14) {
                    Image(systemName: "building.columns").font(.title).foregroundStyle(.white)
                        .frame(width: 68, height: 68)
                        .background(Color(hex: 0xB5673F).gradient, in: RoundedRectangle(cornerRadius: 20))
                        .shadow(color: Color(hex: 0x965234).opacity(0.22), radius: 10, y: 6)
                    Text("A loan to pay off?").font(.title3.bold())
                    Text("Track what you still owe and when you’ll be debt free.")
                        .font(.subheadline).multilineTextAlignment(.center).foregroundStyle(theme.muted)
                }.frame(maxWidth: 265).padding(.top, 118).padding(.bottom, 8)
            }
            ForEach(rows.indices, id: \.self) { index in
                Button { draft = Draft(row: rows[index], index: index) } label: {
                    if section == .goals { goalCover(rows[index]) }
                    else {
                        EditorPanel(theme: theme) {
                            Text(rows[index][section.titleKey] as? String ?? section.rawValue).font(.title2.bold())
                            summary(rows[index])
                        }
                    }
                }.buttonStyle(BudgetPressStyle())
            }
            Button {
                draft = Draft(row: ["id": UUID().uuidString], index: nil)
            } label: {
                Label(section == .loans ? "Add a loan" : "Add a goal", systemImage: "plus.circle.fill")
                    .font(.headline).frame(maxWidth: section == .loans ? 200 : .infinity, minHeight: 50)
                    .foregroundStyle(.white).background((section == .loans ? Color(hex: 0xAE623B) : theme.deep).gradient, in: Capsule())
            }
            if !rows.isEmpty { BudgetAction("Manage " + section.rawValue.lowercased(), "slider.horizontal.3") { managing = true } }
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
            Text("\(euro(amount("budget") - actual)) remaining · \(matching.count) \(matching.count == 1 ? "payment" : "payments")").font(.caption)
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

    private func projectionChart(_ values: [Double], low: [Double], high: [Double], baseline: [Double]) -> some View {
        let color = WorkspaceTheme.named(projectionTheme).gold
        return Chart {
            ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                AreaMark(x: .value("Year", index), yStart: .value("Low", min(low[index], high[index])), yEnd: .value("High", max(low[index], high[index])))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(LinearGradient(colors: [color.opacity(0.3), color.opacity(0.02)],
                                                     startPoint: .top, endPoint: .bottom))
                    .accessibilityHidden(true)
                LineMark(x: .value("Year", index), y: .value("Value", baseline[index]), series: .value("Scenario", "No return"))
                    .foregroundStyle(Color.secondary).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                LineMark(x: .value("Year", index), y: .value("Value", value), series: .value("Scenario", "Expected"))
                    .interpolationMethod(.monotone).foregroundStyle(color)
                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
            }
            if let selectedYear, values.indices.contains(selectedYear) {
                RuleMark(x: .value("Year", selectedYear)).foregroundStyle(color.opacity(0.4))
                PointMark(x: .value("Year", selectedYear), y: .value("Value", values[selectedYear]))
                    .foregroundStyle(color).symbolSize(65)
            }
        }
        .chartYAxis(.hidden)
        .chartXSelection(value: $selectedYear)
        .chartPlotStyle { plot in plot.budgetReveal(.horizontal, trigger: String(years)) }
        .animation(reduceMotion ? nil : .smooth(duration: 0.4), value: values)
        .frame(height: 190)
    }

    private var projection: some View {
        let start = CSVImport.walletAmount(initial) ?? 0
        let monthly = (CSVImport.walletAmount(projectedIncome) ?? 0) - (CSVImport.walletAmount(projectedExpenses) ?? 0)
        let annual = min(100, max(-99, CSVImport.walletAmount(rate) ?? 0))
        let adjustment = min(100, max(0, CSVImport.walletAmount(inflation) ?? 0))
        func scenario(_ percent: Double) -> [Double] {
            let values = PlanningMath.projection(initial: start, monthly: monthly, annualPercent: percent, years: years)
            return PlanningMath.purchasingPower(values, inflation: adjustment)
        }
        let values = scenario(annual)
        let baseline = scenario(0)
        let total = values.last ?? start
        let capital = baseline.last ?? start
        return VStack(alignment: .leading, spacing: 14) {
            BudgetSegments("Horizon", selection: $years, options: [10, 20, 30].map { ($0, "\($0) years") })
                .onChange(of: years) { _, _ in selectedYear = nil }
            VStack(alignment: .leading, spacing: 5) {
                Text("PROJECTED NET WORTH").font(.caption2.bold()).tracking(1.1)
                Text(euro(total)).font(.largeTitle.bold()).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.55)
                    .contentTransition(.numericText(value: total))
                    .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: total)
                Text("\(years) years" + (adjustment > 0 ? " · In today’s euros" : "")).font(.caption)
                Divider().overlay(.white.opacity(0.6)).padding(.vertical, 5)
                HStack {
                    projectionFigure("Without returns", capital)
                    projectionFigure("Growth", total - capital)
                }
            }.padding(18).frame(maxWidth: .infinity, alignment: .leading).foregroundStyle(.white)
                .background { ProjectionLandscape() }.clipShape(RoundedRectangle(cornerRadius: 20))
            EditorPanel(theme: WorkspaceTheme.named(projectionTheme)) {
                Text("WEALTH EVOLUTION").font(.caption.bold()).tracking(0.8)
                projectionChart(values, low: scenario(max(-99, annual - 2)), high: scenario(annual + 2), baseline: baseline)
                Text("Shading ±2 percentage points  ·  Dashed line 0%").font(.caption2).foregroundStyle(.secondary)
                    .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
                if let selectedYear, values.indices.contains(selectedYear) {
                    LabeledContent("Year \(selectedYear)", value: euro(values[selectedYear]))
                        .font(.subheadline.bold()).monospacedDigit()
                } else {
                    Text("Slide along the curve to inspect a year.").font(.caption).foregroundStyle(.secondary)
                }
            }
            EditorPanel(theme: WorkspaceTheme.named(projectionTheme)) {
                HStack {
                    Text("Assumptions").font(.headline).fixedSize(horizontal: true, vertical: false)
                    Spacer()
                    BudgetAction("Use my budget", "arrow.counterclockwise", action: resetProjection).font(.caption.bold())
                }
                LazyVGrid(columns: [.init(.flexible()), .init(.flexible())], spacing: 12) {
                    assumption("Net income / month", $projectedIncome)
                    assumption("Expenses / month", $projectedExpenses)
                    assumption("Annual return (%)", $rate)
                    assumption("Inflation (%)", $inflation)
                }
                assumption("Starting capital (€)", $initial)
                LabeledContent(monthly >= 0 ? "Monthly surplus" : "Monthly shortfall", value: euro(abs(monthly)))
                    .font(.subheadline.bold())
            }
        }
    }

    private func projectionFigure(_ label: String, _ amount: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption2)
            Text(euro(amount)).font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.55)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func assumption(_ label: String, _ value: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            TextField("0", text: value).keyboardType(.numbersAndPunctuation)
                .accessibilityLabel(label).font(.headline.monospacedDigit())
        }
    }

    private func resetProjection() {
        do {
            let backup = try BudgetStore.currentBackup(context)
            initial = String(netWorth.map { Double($0) / 100 } ?? backup.projectionStartingCapital())
            let goals = backup.state["goals"] as? [[String: Any]] ?? []
            let fallback = goals.reduce(0.0) { $0 + (FinanceBackup.number($1["monthly"]) ?? 0) }
            projectedIncome = String(monthlyIncome.map { Double($0) / 100 } ?? fallback)
            projectedExpenses = String(Double(monthlyExpenses ?? 0) / 100)
            rate = "4"
            inflation = "0"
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
                ToolbarItem(placement: .cancellationAction) { BudgetTool("Cancel", "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    BudgetTool("Save", "checkmark") {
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
    case add, addType(String), edit(AccountBook.Account), transfer
    var id: String {
        switch self {
        case .add: return "add"
        case .addType(let type): return "add-" + type
        case .edit(let account): return "edit-" + account.id
        case .transfer: return "transfer"
        }
    }
}

private struct ProjectionLandscape: View {
    var body: some View {
        Canvas { context, size in
            let w = size.width, h = size.height
            context.fill(Path(CGRect(origin: .zero, size: size)),
                         with: .linearGradient(Gradient(colors: [Color(hex: 0x467276), Color(hex: 0xE8B16C)]),
                                               startPoint: .zero, endPoint: CGPoint(x: w, y: h * 0.7)))
            context.fill(Path(ellipseIn: CGRect(x: w * 0.74, y: 19, width: 50, height: 50)), with: .color(Color(hex: 0xFDE3A5)))
            for i in 0..<3 {
                let level = h * (0.35 + CGFloat(i) * 0.17)
                var path = Path()
                path.move(to: CGPoint(x: 0, y: level))
                for j in 1...14 {
                    let x = w * CGFloat(j) / 14
                    let y = level + sin(CGFloat(j + i * 3) * 0.7) * 18 + (j.isMultiple(of: 2) ? 7 : 0)
                    path.addLine(to: CGPoint(x: x, y: y))
                }
                path.addLine(to: CGPoint(x: w, y: h))
                path.addLine(to: CGPoint(x: 0, y: h))
                path.closeSubpath()
                context.fill(path, with: .color(Color(hex: 0x123D3D).opacity(0.42 + Double(i) * 0.25)))
            }
        }.overlay(LinearGradient(colors: [.black.opacity(0.42), .clear], startPoint: .leading, endPoint: .trailing))
            .allowsHitTesting(false)
    }
}

private struct MoneyArtwork: View {
    var body: some View {
        GeometryReader { area in
            let width = area.size.width
            ZStack {
                Color(hex: 0x23453C)
                ForEach(0..<12) { index in
                    RoundedRectangle(cornerRadius: 6)
                        .fill(palette[index % palette.count].gradient)
                        .overlay {
                            RoundedRectangle(cornerRadius: 4).stroke(.white.opacity(0.5), lineWidth: 1).padding(5)
                            Image(systemName: "eurosign.circle").resizable().scaledToFit()
                                .padding(14).foregroundStyle(.white.opacity(0.42))
                        }
                        .frame(width: width * 0.92, height: width * 0.4)
                        .rotationEffect(.degrees(Double(index) * 12 - 72), anchor: .bottomLeading)
                        .offset(x: -width * 0.15, y: width * 0.18)
                }
                LinearGradient(colors: [.black.opacity(0.65), .clear, .black.opacity(0.82)],
                               startPoint: .top, endPoint: .bottom)
            }.frame(width: area.size.width, height: area.size.height).clipped()
        }.allowsHitTesting(false)
    }
}

struct AccountSelector: View {
    let accounts: [AccountBook.Account]
    let book: AccountBook
    let theme: WorkspaceTheme
    @Binding var list: Bool
    let select: (AccountBook.Account) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var accountMode

    var body: some View {
        HStack {
            Label("Accounts", systemImage: "building.columns.fill").font(.subheadline.bold())
            Spacer()
            HStack(spacing: 0) {
                ForEach([false, true], id: \.self) { mode in
                    Button { withAnimation(reduceMotion ? nil : .snappy(duration: 0.28)) { list = mode } } label: {
                        Image(systemName: mode ? "list.bullet" : "rectangle.stack")
                            .frame(width: 44, height: 36)
                            .background {
                                if list == mode {
                                    RoundedRectangle(cornerRadius: 9).fill(theme.surface)
                                        .matchedGeometryEffect(id: "mode", in: accountMode)
                                        .allowsHitTesting(false)
                                }
                            }
                    }.buttonStyle(BudgetPressStyle()).accessibilityLabel(mode ? "List" : "Cards")
                        .accessibilityAddTraits(list == mode ? .isSelected : [])
                }
            }.padding(.horizontal, 4).background(theme.border, in: RoundedRectangle(cornerRadius: 12))
        }
        if list {
            ForEach(accounts) { account in accountButton(account) }
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(accounts) { account in
                        accountButton(account)
                            .containerRelativeFrame(.horizontal)
                            .scrollTransition { [reduceMotion] view, phase in
                                view.scaleEffect(reduceMotion || phase.isIdentity ? 1 : 0.94)
                            }
                    }
                }.scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .frame(height: 202)
        }
    }

    private func accountButton(_ account: AccountBook.Account) -> some View {
        let amount = book.balance(account, through: FinanceBackup.dateKey(Date()))
        return Button { select(account) } label: {
            let layout = list ? AnyLayout(HStackLayout()) : AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            layout {
                Image(systemName: account.cash ? "banknote.fill" : "building.columns.fill")
                    .foregroundStyle(list ? theme.gold : Color.white)
                    .frame(width: 36, height: 36).background(theme.gold.opacity(0.12), in: Circle())
                Text(account.name).font(.subheadline.bold())
                Spacer()
                Text(Money.format(amount)).monospacedDigit().font(.subheadline.bold())
                    .foregroundStyle(list ? (amount < 0 ? theme.negative : theme.positive) : Color.white)
            }.padding(list ? 12 : 20).frame(maxWidth: .infinity, minHeight: list ? 60 : 196, alignment: .leading)
                .foregroundStyle(list ? theme.ink : Color.white)
                .background { if list { theme.surface } else { MoneyArtwork() } }
                .clipShape(RoundedRectangle(cornerRadius: 14)).contentShape(Rectangle())
        }.buttonStyle(BudgetPressStyle())
            .accessibilityIdentifier("account.pick." + account.id)
    }
}

struct AccountCards: View {
    let book: AccountBook
    let theme: WorkspaceTheme
    let open: (AccountAction) -> Void

    var body: some View {
        let today = FinanceBackup.dateKey(Date())
        LazyVGrid(columns: [.init(.flexible()), .init(.flexible())], spacing: 10) {
            ForEach(book.accounts.filter { !$0.hidden }) { account in
                Button { open(.edit(account)) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(account.name).font(.subheadline.bold()).lineLimit(1)
                        Spacer(minLength: 16)
                        Text(Money.format(book.balance(account, through: today)))
                            .font(.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.55)
                    }.padding(12).frame(maxWidth: .infinity, minHeight: 96, alignment: .leading)
                        .foregroundStyle(.white).background(MoneyArtwork())
                        .clipShape(RoundedRectangle(cornerRadius: 13)).contentShape(Rectangle())
                }.buttonStyle(BudgetPressStyle())
            }
            Button { open(.add) } label: {
                VStack(spacing: 8) {
                    Image(systemName: "plus").font(.headline).frame(width: 36, height: 36)
                        .background(theme.surface, in: Circle()).foregroundStyle(theme.gold)
                    Text("Add an account").font(.caption)
                }.frame(maxWidth: .infinity, minHeight: 96)
                    .background(theme.border.opacity(0.6), in: RoundedRectangle(cornerRadius: 13))
                    .contentShape(Rectangle())
            }.buttonStyle(BudgetPressStyle())
        }
    }
}

struct WealthPage: View {
    let book: AccountBook
    let theme: WorkspaceTheme
    @Binding var range: String
    let open: (AccountAction) -> Void
    @State private var grouped = true
    @State private var showChange = false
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

    private var accountGroups: some View {
        let groups = Dictionary(grouping: book.accounts, by: \.type)
        let types = ["Everyday", "Savings", "Investments", "Credit", "Property", "Loan"]
        let others = groups.keys.filter { !types.contains($0) }.sorted()
        return ForEach(types + others, id: \.self) { type in
            let members = groups[type] ?? []
            let today = FinanceBackup.dateKey(Date())
            let sum = members.reduce(Int64(0)) { $0 + book.balance($1, through: today) }
            VStack(alignment: .leading, spacing: 6) {
                Button { open(.addType(type)) } label: {
                    HStack {
                        Text(type == "Credit" ? "Credit cards" : type == "Everyday" ? "Everyday money" : type)
                            .font(.headline)
                        if !members.isEmpty { Text(Money.format(sum)).font(.subheadline.bold()).foregroundStyle(theme.muted) }
                        Image(systemName: "plus").foregroundStyle(theme.gold).frame(width: 32, height: 32)
                            .background(theme.surface, in: Circle())
                        Spacer(minLength: 0)
                    }.contentShape(Rectangle())
                }.buttonStyle(BudgetPressStyle()).accessibilityHint("Add an account")
                if members.isEmpty {
                    Button { open(.addType(type)) } label: {
                        Label("Add an account", systemImage: "plus.circle.fill")
                            .font(.caption.bold()).foregroundStyle(theme.gold)
                            .frame(maxWidth: .infinity, minHeight: 64)
                            .background(theme.border.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
                    }
                }
                ForEach(members) { account in
                    Button { open(.edit(account)) } label: {
                        HStack {
                            if account.hidden { Image(systemName: "eye.slash").accessibilityLabel("Hidden from Activity") }
                            VStack(alignment: .leading) {
                                Text(account.name).font(.subheadline.bold())
                                if !account.detail.isEmpty { Text(account.detail).font(.caption).foregroundStyle(theme.muted) }
                            }
                            Spacer()
                            Text(Money.format(book.balance(account, through: FinanceBackup.dateKey(Date()))))
                                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                            Image(systemName: "chevron.right").font(.caption)
                        }.padding(.horizontal, 12).frame(minHeight: 68)
                            .foregroundStyle(.white).background(MoneyArtwork())
                            .clipShape(RoundedRectangle(cornerRadius: 13)).contentShape(Rectangle())
                    }.buttonStyle(BudgetPressStyle())
                }
            }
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
        let history = book.history(since: start)
        let baseline = history.first?.cents ?? 0
        let points = history.map { (date: $0.date, cents: $0.cents - (showChange ? baseline : 0)) }
        VStack(alignment: .leading, spacing: 16) {
            EditorPanel(theme: theme) {
                let change = book.total() - baseline
                BudgetSegments("Chart", selection: $showChange, options: [(false, "Net worth"), (true, "Change")])
                    .onChange(of: range) { _, _ in selected = nil }
                HStack {
                    Text((change > 0 ? "+" : "") + Money.format(change)).font(.title2.bold())
                    if baseline != 0 {
                        Text((Double(change) / abs(Double(baseline))).formatted(.percent.precision(.fractionLength(2))))
                            .font(.caption.bold()).padding(.horizontal, 7).padding(.vertical, 3)
                            .background(theme.background, in: Capsule())
                    }
                }
                Text("Since " + start.formatted(date: .abbreviated, time: .omitted))
                    .font(.caption).foregroundStyle(theme.muted)
                if book.accounts.isEmpty {
                    ContentUnavailableView("Track your net worth", systemImage: "chart.line.uptrend.xyaxis",
                                           description: Text("Add a balance to start your chart."))
                } else {
                    if let selected {
                        LabeledContent(selected.formatted(date: .abbreviated, time: .omitted),
                                       value: Money.format(book.total(on: selected) - (showChange ? baseline : 0)))
                    }
                    Chart {
                        ForEach(points, id: \.date) { point in
                            AreaMark(x: .value("Date", point.date), y: .value("Balance", point.cents))
                                .interpolationMethod(.monotone)
                                .foregroundStyle(LinearGradient(colors: [theme.positive.opacity(0.25), .clear],
                                                                 startPoint: .top, endPoint: .bottom))
                            LineMark(x: .value("Date", point.date), y: .value("Balance", point.cents))
                                .interpolationMethod(.monotone).foregroundStyle(theme.positive)
                        }
                        if let selected { RuleMark(x: .value("Date", selected)).foregroundStyle(theme.muted) }
                    }
                    .chartYAxis(.hidden).chartXSelection(value: $selected).frame(height: 185)
                    .chartPlotStyle { plot in plot.budgetReveal(.horizontal, trigger: range + String(showChange)) }
                    .animation(reduceMotion ? nil : .smooth, value: range)
                }
            }
            if !book.accounts.isEmpty {
                HStack {
                    Text("Allocation").font(.headline)
                    Spacer()
                    BudgetSegments("Allocation", selection: $grouped, options: [(true, "Category"), (false, "Account")])
                        .frame(maxWidth: 210)
                }
                let parts = allocation
                if parts.contains(where: { $0.cents != 0 }) {
                    AllocationMap(parts: parts, theme: theme)
                }
                ForEach(parts) { part in
                    LabeledContent(part.name, value: Money.format(part.cents)).font(.subheadline)
                }
            }
            Text("Accounts").font(.title3.bold())
            accountGroups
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

    @State private var step = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @AppStorage("accountListDisplay") private var accountList = true
    @State private var addDestination = false
    @State private var extraAccounts: [AccountBook.Account] = []

    private var transferAccounts: [AccountBook.Account] {
        book.accounts + extraAccounts.filter { extra in !book.accounts.contains { $0.id == extra.id } }
    }

    @State private var hidden = false
    @State private var detail = ""
    private var adding: Bool {
        switch action { case .add, .addType: return true; default: return false }
    }
    private var transferring: Bool { action.id == "transfer" }
    private var title: String {
        if adding { return ["Account name", "What type of account?", "Description", "Account balance?"][step] }
        return transferring ? ["Transfer from?", "For what amount?", "To which account?", "Review transfer"][step] : "Edit account"
    }

    private func move(_ delta: Int) {
        error = nil
        withAnimation(reduceMotion ? nil : .snappy) { step = min(3, max(0, step + delta)) }
    }

    private var nextTitle: String {
        if transferring && (step == 0 || step == 2) { return "+ Add another account" }
        if adding && step == 2 && detail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "Skip" }
        return (adding || transferring) && step < 3 ? "Continue" : "Save"
    }

    private func next() {
        if transferring {
            switch step {
            case 0, 2: addDestination = true
            case 1:
                guard (try? Money.positive(amount)) != nil else {
                    error = "Enter a positive amount."
                    return
                }
                move(1)
            default: save()
            }
            return
        }
        guard adding && step < 3 else { save(); return }
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            error = "Enter an account name."
            return
        }
        move(1)
    }

    private var descriptionSuggestions: [String] {
        switch type {
        case "Everyday": return ["Checking", "Joint Account", "Cash"]
        case "Savings": return ["Savings", "Emergency Fund", "Time Deposit"]
        case "Investments": return ["Brokerage", "Retirement"]
        default: return []
        }
    }

    @ViewBuilder private var transferFields: some View {
        if step == 0 || step == 2 {
            let choices = transferAccounts.filter { step == 0 || $0.id != from }
            if choices.isEmpty {
                VStack(spacing: 16) {
                    Image(systemName: "wallet.bifold").font(.system(size: 46)).foregroundStyle(theme.gold)
                    Text("Add another account to make a transfer.").foregroundStyle(theme.muted)
                    BudgetAction("Add an account", "plus") { addDestination = true }
                }.padding(.vertical, 44)
            } else {
                AccountSelector(accounts: choices, book: book, theme: theme, list: $accountList) { account in
                    if step == 0 { from = account.id; to = "" } else { to = account.id }
                    move(1)
                }
            }
        } else if step == 1 {
            TextField("0 €", text: $amount).textFieldStyle(.plain).keyboardType(.decimalPad)
                .font(.system(size: 54, weight: .heavy, design: .rounded))
                .foregroundStyle(theme.gold).multilineTextAlignment(.center)
                .frame(minHeight: 190).accessibilityLabel("Transfer amount")
        } else {
            EditorPanel(theme: theme) {
                LabeledContent("From", value: transferAccounts.first { $0.id == from }?.name ?? "")
                LabeledContent("To", value: transferAccounts.first { $0.id == to }?.name ?? "")
                LabeledContent("Amount", value: Money.format((try? Money.positive(amount)) ?? 0)).font(.headline)
                BudgetDateField(title: "Date", selection: $date, latest: Date())
            }
        }
    }

    private var types: some View {
        let names = ["Everyday", "Credit", "Savings", "Investments", "Property", "Loan"]
        let icons = ["banknote", "creditcard", "banknote.fill", "chart.line.uptrend.xyaxis", "house", "building.columns"]
        return LazyVGrid(columns: [.init(.flexible()), .init(.flexible())], spacing: 12) {
            ForEach(names.indices, id: \.self) { index in
                let selected = names[index] == type
                Button { withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { type = names[index] } } label: {
                    VStack(spacing: 12) {
                        Image(systemName: icons[index]).font(.title2).frame(width: 50, height: 50)
                            .background(.white.opacity(0.2), in: RoundedRectangle(cornerRadius: 14))
                        Text(names[index]).font(.subheadline.bold())
                    }.frame(maxWidth: .infinity, minHeight: 118)
                        .foregroundStyle(selected ? Color.white : theme.ink)
                        .background(selected ? Color(hex: 0x547F8D) : theme.surface, in: RoundedRectangle(cornerRadius: 20))
                }.accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    var body: some View {
        EditorPage(title: title, theme: theme, progress: adding || transferring ? (step + 1, 4) : nil,
                   back: step > 0 ? { move(-1) } : nil, close: { dismiss() },
                   actionTitle: nextTitle, action: next) {
            if transferring {
                transferFields
            } else {
                if !adding || step == 0 {
                    if case .edit(let account) = action {
                        VStack(alignment: .leading) {
                            Text(name).font(.headline)
                            Spacer()
                            Text(Money.format(book.balance(account, through: FinanceBackup.dateKey(Date()))))
                                .font(.title.bold()).monospacedDigit()
                        }.padding(18).frame(maxWidth: .infinity, minHeight: 150, alignment: .leading)
                            .foregroundStyle(.white).background(MoneyArtwork()).clipShape(RoundedRectangle(cornerRadius: 18))
                    }
                    TextField("Account name", text: $name)
                    if adding {
                        ForEach(["Cash", "Checking", "Joint Account", "Savings", "Emergency Fund", "Investments"], id: \.self) { suggestion in
                            Button {
                                name = suggestion
                                if case .add = action {
                                    type = ["Savings", "Emergency Fund"].contains(suggestion) ? "Savings" :
                                        suggestion == "Investments" ? "Investments" : "Everyday"
                                }
                                next()
                            } label: {
                                BudgetLinkLabel(title: suggestion, icon: "wallet.bifold")
                            }
                        }
                    }
                }
                if !adding || step == 1 { types }
                if adding && step == 2 {
                    TextField("Description (optional)", text: $detail)
                    ForEach(descriptionSuggestions, id: \.self) { suggestion in
                        BudgetAction(suggestion, "pencil") { detail = suggestion; next() }
                    }
                }
                if !adding || step == 3 {
                    EditorPanel(theme: theme) {
                        TextField("0 €", text: $amount).keyboardType(.numbersAndPunctuation)
                            .font(.largeTitle.bold()).multilineTextAlignment(.center).foregroundStyle(theme.gold)
                        if !adding { TextField("Description (optional)", text: $detail) }
                        Toggle("Hide from Activity", isOn: $hidden).toggleStyle(BudgetSwitch(theme: theme))
                        if hidden { Text("Included in wealth and available in Wealth → Accounts.").font(.footnote) }
                        BudgetDateField(title: "Opening month", selection: $date, monthOnly: true)
                        Text("Enter the balance at the beginning of the month. Use a minus sign for debt.")
                            .font(.footnote).foregroundStyle(theme.muted)
                    }
                }
            }
            if let error { Text(error).foregroundStyle(theme.negative) }
        }.onAppear {
            if case .addType(let preset) = action { type = preset }
            if case .edit(let account) = action {
                hidden = account.hidden
                detail = account.detail
                name = account.name
                type = account.type
                amount = NSDecimalNumber(decimal: Decimal(account.opening) / 100).stringValue
                date = CSVImport.walletDate(account.start + "-01") ?? Date()
            }
        }
        .sheet(isPresented: $addDestination) {
            AccountSheet(action: .add, didSave: { account in
                extraAccounts.append(account)
                didSave(account)
            }, book: book, theme: theme)
        }
    }

    private func save() {
        do {
            let day = FinanceBackup.dateKey(date)
            if case .transfer = action {
                let value = try Money.positive(amount)
                guard from != to, transferAccounts.filter({ ($0.id == from || $0.id == to) && day >= $0.start }).count == 2 else {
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
                                                  opening: value, start: String(day.prefix(7)), hidden: hidden, detail: detail)
                try BudgetStore.updateBackup(into: context) { backup in
                    try backup.saveAccount(account)
                }
                // Read through a fresh context so a cached object cannot mask a failed write.
                let saved = try BudgetStore.currentBackup(ModelContext(context.container))
                let accounts = AccountBook(state: saved.state).accounts
                guard accounts.contains(where: { $0.id == id && $0.name == title && $0.type == type &&
                    $0.opening == value && $0.start == account.start && $0.hidden == hidden && $0.detail == detail }) else {
                    error = "Could not verify this account. Check Wealth before trying again."
                    return
                }
                didSave(account)
            }
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}
