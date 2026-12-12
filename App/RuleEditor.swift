import SwiftUI
import SwiftData

struct RuleEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @AppStorage("workspacePreferences.v1") private var preferencesData = Data()
    @State private var name: String
    @State private var amount: String
    @State private var category: String
    @State private var kind: EntryKind
    @State private var day: Int
    @State private var pattern: SchedulePattern
    @State private var start: Date
    @State private var end: Date
    @State private var hasStart: Bool
    @State private var hasEnd: Bool
    @State private var error: String?
    let existing: RecurringRule?

    init(initialKind: EntryKind = .expense, existing: RecurringRule? = nil) {
        self.existing = existing
        let previous = existing?.pattern ?? SchedulePattern()
        _name = State(initialValue: existing?.name ?? "")
        _amount = State(initialValue: existing.map { NSDecimalNumber(decimal: Decimal($0.cents) / 100).stringValue } ?? "")
        _category = State(initialValue: existing?.category ?? "")
        _kind = State(initialValue: existing.flatMap { EntryKind(rawValue: $0.kindRaw) } ?? initialKind)
        _day = State(initialValue: min(31, max(1, existing?.day ?? 1)))
        _pattern = State(initialValue: previous)
        _start = State(initialValue: previous.start.flatMap { CSVImport.walletDate($0) } ?? Date())
        _end = State(initialValue: previous.end.flatMap { CSVImport.walletDate($0) } ?? Date())
        _hasStart = State(initialValue: existing == nil || previous.start != nil)
        _hasEnd = State(initialValue: previous.end != nil)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Payment") {
                    TextField("Name", text: $name)
                    TextField("Amount (EUR)", text: $amount).keyboardType(.decimalPad)
                    TextField("Category", text: $category)
                    if !suggestedCategories.isEmpty {
                        Menu("Choose existing category") {
                            ForEach(suggestedCategories, id: \.self) { name in
                                Button(name) { category = name }
                            }
                        }
                    }
                    Picker("Type", selection: $kind) {
                        ForEach(EntryKind.allCases) { Text($0.title).tag($0) }
                    }
                }
                Section("Schedule") {
                    Toggle("Active", isOn: $pattern.active)
                    Picker("Frequency", selection: $pattern.frequency) {
                        ForEach(SchedulePattern.Frequency.allCases) { Text($0.title).tag($0) }
                    }
                    Stepper("Interval: \(pattern.every)", value: $pattern.every, in: 1...365)
                    scheduleDays
                    Toggle("Set start date", isOn: $hasStart)
                    if hasStart { DatePicker("Starts", selection: $start, displayedComponents: .date) }
                    Toggle("Set end date", isOn: $hasEnd)
                    if hasEnd { DatePicker("Ends", selection: $end, displayedComponents: .date) }
                }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle(existing == nil ? "New recurring item" : "Edit recurring item")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private var suggestedCategories: [String] {
        let groups = (try? JSONDecoder().decode(WorkspacePreferences.self, from: preferencesData))?.groups ?? []
        let names = groups.filter { $0.kind == kind || (kind == .expense && $0.items != nil) }.flatMap(\.categories)
        return Set(names).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    @ViewBuilder private var scheduleDays: some View {
        switch pattern.frequency {
        case .daily:
            EmptyView()
        case .weekly:
            let labels = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
            let fallback = [(Calendar.current.component(.weekday, from: start) + 5) % 7]
            ForEach(labels.indices, id: \.self) { index in
                Toggle(labels[index], isOn: Binding(
                    get: { (pattern.weekdays ?? fallback).contains(index) },
                    set: { enabled in
                        var selection = Set(pattern.weekdays ?? fallback)
                        if enabled { selection.insert(index) } else { selection.remove(index) }
                        pattern.weekdays = selection.sorted()
                    }
                ))
            }
        case .monthly, .twiceMonthly, .yearly:
            Stepper("Day of month: \(day)", value: $day, in: 1...31)
            if pattern.frequency == .twiceMonthly {
                Stepper("Second day: \(pattern.secondDay)", value: $pattern.secondDay, in: 1...31)
            }
            if pattern.frequency == .yearly {
                Picker("Month", selection: Binding(get: { pattern.yearMonth ?? Calendar.current.component(.month, from: start) },
                                                   set: { pattern.yearMonth = $0 })) {
                    ForEach(1...12, id: \.self) { month in
                        Text(Calendar.current.monthSymbols[month - 1]).tag(month)
                    }
                }
            } else {
                DisclosureGroup("Months") {
                    ForEach(1...12, id: \.self) { month in
                        Toggle(Calendar.current.monthSymbols[month - 1], isOn: Binding(
                            get: { pattern.months?.contains(month) ?? true },
                            set: { enabled in
                                var selection = Set(pattern.months ?? Array(1...12))
                                if enabled { selection.insert(month) } else { selection.remove(month) }
                                pattern.months = selection.count == 12 ? nil : selection.sorted()
                            }
                        ))
                    }
                }
            }
        }
    }

    private func save() {
        do {
            let cents = try Money.positive(amount)
            var schedule = pattern
            schedule.start = hasStart ? FinanceBackup.dateKey(start) : nil
            schedule.end = hasEnd ? FinanceBackup.dateKey(end) : nil
            if let start = schedule.start, let end = schedule.end, end < start {
                error = "The end date must follow the start date."
                return
            }
            if schedule.frequency == .weekly && schedule.weekdays == [] {
                error = "Choose at least one weekday."
                return
            }
            let encoded = try JSONEncoder().encode(schedule)
            let rule = existing ?? RecurringRule(name: name, cents: cents, category: category, kind: kind, day: day)
            rule.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            rule.cents = cents
            rule.category = category.isEmpty ? "Uncategorized" : category
            rule.kindRaw = kind.rawValue
            rule.day = day
            rule.patternData = encoded
            if existing == nil {
                rule.financeID = rule.id.uuidString
                context.insert(rule)
            }
            try context.save()
            dismiss()
        } catch {
            context.rollback()
            self.error = error.localizedDescription
        }
    }
}
