import SwiftUI
import SwiftData

struct RuleEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @AppStorage("workspaceTheme") private var themeName = "Cream"
    @State private var step = 0
    @State private var editingCategory = false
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
    let categoryHistory: [EntryKind: [String]]

    init(initialKind: EntryKind = .expense, existing: RecurringRule? = nil,
         categoryHistory: [EntryKind: [String]] = [:]) {
        self.existing = existing
        self.categoryHistory = categoryHistory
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

    private var theme: WorkspaceTheme { .named(themeName) }

    var body: some View {
        EditorPage(title: step == 0 ? (existing == nil ? "New recurring item" : "Edit recurring item") : "Set the schedule",
                   theme: theme, progress: (step + 1, 2), back: step > 0 ? { move(to: 0) } : nil,
                   close: { dismiss() }, actionTitle: step == 0 ? "Continue" : "Save recurring item",
                   action: advance) {
            if step == 0 { paymentFields } else { scheduleFields }
            if let error { Text(error).font(.subheadline).foregroundStyle(theme.negative) }
        }
        .sheet(isPresented: $editingCategory) {
            EditorPage(title: "Choose a category", theme: theme, close: { editingCategory = false },
                       actionTitle: "Done", action: { editingCategory = false }) {
                CategoryGrid(kind: kind, selection: $category, theme: theme, additionalNames: categoryHistory[kind] ?? [])
            }
        }
    }

    private var paymentFields: some View {
        VStack(spacing: 14) {
            EditorChoices(options: EntryKind.allCases.map { ($0, $0.title) }, selection: $kind, theme: theme)
                .onChange(of: kind) { _, _ in if existing == nil { category = "" } }
            EditorPanel(theme: theme) {
                Text("Amount (€)").font(.subheadline.weight(.medium)).foregroundStyle(theme.muted)
                TextField("0.00", text: $amount)
                    .font(.system(.largeTitle, design: .rounded, weight: .semibold)).monospacedDigit()
                    .keyboardType(.decimalPad).accessibilityLabel("Amount in euros")
                Divider()
                TextField("Name", text: $name).textInputAutocapitalization(.words)
                Divider()
                Button { editingCategory = true } label: {
                    HStack {
                        Label(category.isEmpty ? "Choose a category" : category, systemImage: "tag")
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    }.frame(minHeight: 32)
                }.buttonStyle(.plain)
            }
        }
    }

    private var scheduleFields: some View {
        VStack(spacing: 14) {
            EditorChoices(options: SchedulePattern.Frequency.allCases.map { ($0, $0.title) },
                          selection: $pattern.frequency, theme: theme)
            EditorPanel(theme: theme) {
                Toggle("Active", isOn: $pattern.active)
                Divider()
                Stepper("Repeat every \(pattern.every)", value: $pattern.every, in: 1...365)
                scheduleDays
            }
            EditorPanel(theme: theme) {
                Toggle("Set start date", isOn: $hasStart)
                if hasStart { DatePicker("Starts", selection: $start, displayedComponents: .date).datePickerStyle(.compact) }
                Divider()
                Toggle("Set end date", isOn: $hasEnd)
                if hasEnd { DatePicker("Ends", selection: $end, displayedComponents: .date).datePickerStyle(.compact) }
            }
        }
    }

    private func move(to next: Int) {
        error = nil
        withAnimation(.easeInOut(duration: 0.2)) { step = next }
    }

    private func advance() {
        if step == 1 { save(); return }
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            error = "Enter a name."
            return
        }
        do {
            _ = try Money.positive(amount)
            move(to: 1)
        } catch { self.error = error.localizedDescription }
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
                Text("Month").font(.subheadline.weight(.semibold))
                EditorChoices(options: (1...12).map { ($0, Calendar.current.shortMonthSymbols[$0 - 1]) },
                              selection: Binding(get: { pattern.yearMonth ?? Calendar.current.component(.month, from: start) },
                                                 set: { pattern.yearMonth = $0 }), theme: theme)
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
            let categoryName = category.trimmingCharacters(in: .whitespacesAndNewlines)
            rule.category = categoryName.isEmpty ? "Uncategorized" : categoryName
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
