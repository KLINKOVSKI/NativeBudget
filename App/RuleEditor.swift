import SwiftUI
import SwiftData

struct RuleEditor: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var dayIndicator
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @AppStorage("workspaceTheme") private var themeName = "Cream"
    @State private var step = 0
    @State private var editingCategory = false
    @State private var history = MerchantHistory()
    @State private var choseCategory = false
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

    init(initialKind: EntryKind = .expense, initialDate: Date = Date(), initialCategory: String = "", existing: RecurringRule? = nil,
         categoryHistory: [EntryKind: [String]] = [:]) {
        self.existing = existing
        self.categoryHistory = categoryHistory
        let previous = existing?.pattern ?? SchedulePattern()
        _name = State(initialValue: existing?.name ?? initialCategory)
        _amount = State(initialValue: existing.map { NSDecimalNumber(decimal: Decimal($0.cents) / 100).stringValue } ?? "")
        _category = State(initialValue: existing?.category ?? initialCategory)
        _choseCategory = State(initialValue: !initialCategory.isEmpty)
        _kind = State(initialValue: existing.flatMap { EntryKind(rawValue: $0.kindRaw) } ?? initialKind)
        _day = State(initialValue: min(31, max(1, existing?.day ?? Calendar.current.component(.day, from: initialDate))))
        _pattern = State(initialValue: previous)
        let initialStart = previous.start.flatMap { CSVImport.walletDate($0) } ?? initialDate
        _start = State(initialValue: initialStart)
        _end = State(initialValue: previous.end.flatMap { CSVImport.walletDate($0) } ?? initialStart)
        _hasStart = State(initialValue: existing == nil || previous.start != nil)
        _hasEnd = State(initialValue: previous.end != nil)
    }

    private var theme: WorkspaceTheme { .named(themeName) }
    private var effectiveCategory: String {
        if existing != nil || choseCategory { return category }
        return history.suggestion(for: name, kind: kind) ?? ""
    }

    var body: some View {
        EditorPage(title: step == 0 ? (existing == nil ? "New recurring item" : "Edit recurring item") : "Set the schedule",
                   theme: theme, progress: (step + 1, 2), back: step > 0 ? { move(to: 0) } : nil,
                   close: { dismiss() }, actionTitle: step == 0 ? "Continue" : "Save recurring item",
                   action: advance) {
            if step == 0 { paymentFields } else { scheduleFields }
            if let error { Text(error).font(.subheadline).foregroundStyle(theme.negative) }
        }
        .task {
            guard existing == nil else { return }
            do { history = try BudgetStore.merchantHistory(context) }
            catch { self.error = error.localizedDescription }
        }
        .sheet(isPresented: $editingCategory) {
            EditorPage(title: "Choose a category", theme: theme, close: { editingCategory = false },
                       actionTitle: "Done", action: { editingCategory = false }) {
                CategoryGrid(kind: kind, selection: Binding(get: { effectiveCategory }, set: { value in
                    category = value
                    choseCategory = true
                    editingCategory = false
                }), theme: theme, additionalNames: categoryHistory[kind] ?? [])
            }
        }
    }

    private var paymentFields: some View {
        VStack(spacing: 14) {
            EditorChoices(options: EntryKind.allCases.map { ($0, $0.title) }, selection: $kind, theme: theme)
                .onChange(of: kind) { _, _ in
                    if existing == nil { category = ""; choseCategory = false }
                }
            EditorPanel(theme: theme) {
                Text("Amount (€)").font(.subheadline.weight(.medium)).foregroundStyle(theme.muted)
                TextField("0.00", text: $amount)
                    .font(.system(.largeTitle, design: .rounded, weight: .semibold)).monospacedDigit()
                    .keyboardType(.decimalPad).accessibilityLabel("Amount in euros")
                Divider()
                TextField("Name", text: $name).textInputAutocapitalization(.words)
                if existing == nil {
                    RecentMerchants(history: history, kind: kind, merchant: $name, theme: theme)
                }
                Divider()
                Button { editingCategory = true } label: {
                    HStack {
                        Label(effectiveCategory.isEmpty ? "Choose a category" : effectiveCategory, systemImage: "tag")
                        Spacer()
                        if existing == nil && !choseCategory && !effectiveCategory.isEmpty {
                            Text("Suggested").font(.caption).foregroundStyle(theme.muted)
                        }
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
                if pattern.active, let due = nextDue {
                    Label("Next due \(due.formatted(date: .abbreviated, time: .omitted))", systemImage: "calendar.badge.clock")
                        .font(.subheadline.bold()).foregroundStyle(theme.gold)
                }
                Toggle("Active", isOn: $pattern.active)
                Divider()
                Stepper(repeatInterval, value: $pattern.every, in: 1...365)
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

    private var nextDue: Date? {
        var rule = pattern
        let calendar = Calendar.current
        rule.start = hasStart ? FinanceBackup.dateKey(start) : nil
        rule.end = hasEnd ? FinanceBackup.dateKey(end) : nil
        var date = calendar.startOfDay(for: hasStart ? max(start, Date()) : Date())
        for _ in 0...366 {
            if hasEnd && date > end { break }
            if rule.occurs(on: date, day: day, calendar: calendar) { return date }
            guard let next = calendar.date(byAdding: .day, value: 1, to: date) else { break }
            date = next
        }
        return nil
    }

    private var repeatInterval: String {
        let unit: String
        switch pattern.frequency {
        case .daily: unit = pattern.every == 1 ? "day" : "days"
        case .weekly: unit = pattern.every == 1 ? "week" : "weeks"
        case .monthly, .twiceMonthly: unit = pattern.every == 1 ? "month" : "months"
        case .yearly: unit = pattern.every == 1 ? "year" : "years"
        }
        return pattern.every == 1 ? "Repeat every \(unit)" : "Repeat every \(pattern.every) \(unit)"
    }

    private var scheduleAnchor: Date {
        if hasStart { return start }
        return Calendar.current.date(from: DateComponents(year: 1, month: 1, day: 1)) ?? start
    }

    private func move(to next: Int) {
        error = nil
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.3)) { step = next }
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
            let calendar = Calendar.current
            let labels = calendar.standaloneWeekdaySymbols
            let fallback = [(calendar.component(.weekday, from: scheduleAnchor) + 5) % 7]
            ForEach(0..<7) { index in
                Toggle(labels[(index + 1) % 7], isOn: Binding(
                    get: { (pattern.weekdays ?? fallback).contains(index) },
                    set: { enabled in
                        var selection = Set(pattern.weekdays ?? fallback)
                        if enabled { selection.insert(index) } else { selection.remove(index) }
                        pattern.weekdays = selection.sorted()
                    }
                ))
            }
        case .monthly, .twiceMonthly, .yearly:
            Text("Day of month").font(.subheadline.bold())
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 5) {
                ForEach(1...31, id: \.self) { number in
                    Button { withAnimation(reduceMotion ? nil : .snappy(duration: 0.26)) { day = number } } label: {
                        Text(String(number)).font(.subheadline.bold()).minimumScaleFactor(0.6)
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .foregroundStyle(day == number ? Color.white : theme.ink)
                            .background {
                                Circle().fill(theme.background)
                                SlidingHighlight(active: day == number, namespace: dayIndicator, color: theme.deep)
                            }
                    }.buttonStyle(.plain).accessibilityAddTraits(day == number ? .isSelected : [])
                }
            }
            if day > 28 { Text("Shorter months use the last day.").font(.caption).foregroundStyle(theme.muted) }
            if pattern.frequency == .twiceMonthly {
                Stepper("Second day: \(pattern.secondDay)", value: $pattern.secondDay, in: 1...31)
            }
            if pattern.frequency == .yearly {
                Text("Month").font(.subheadline.weight(.semibold))
                EditorChoices(options: (1...12).map { ($0, Calendar.current.shortMonthSymbols[$0 - 1]) },
                              selection: Binding(get: { pattern.yearMonth ?? Calendar.current.component(.month, from: scheduleAnchor) },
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
            if (schedule.frequency == .monthly || schedule.frequency == .twiceMonthly) && schedule.months == [] {
                error = "Choose at least one month."
                return
            }
            let encoded = try JSONEncoder().encode(schedule)
            let rule = existing ?? RecurringRule(name: name, cents: cents, category: category, kind: kind, day: day)
            rule.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            rule.cents = cents
            let categoryName = effectiveCategory.trimmingCharacters(in: .whitespacesAndNewlines)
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

struct ScheduledOccurrenceRow: View {
    @Environment(\.modelContext) private var context
    @State private var showingDetails = false
    @State private var editingRule: RecurringRule?
    @State private var error: String?
    let item: WorkspaceOccurrence
    let theme: WorkspaceTheme
    let categoryHistory: () -> [EntryKind: [String]]
    let schedule: () -> RecurringRule?

    var body: some View {
        Button { showingDetails = true } label: {
            HStack {
                Image(systemName: "clock").foregroundStyle(theme.gold).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.name).font(.subheadline.weight(.semibold))
                    Text(item.date.formatted(.dateTime.day().month(.abbreviated)))
                        .font(.caption).foregroundStyle(theme.muted)
                }
                Spacer()
                Text(Money.format(item.cents)).bold()
                    .foregroundStyle(item.kind == .income ? theme.positive : theme.negative)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(theme.muted)
            }.frame(minHeight: 44)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens scheduled payment details")
        .sheet(isPresented: $showingDetails, onDismiss: openScheduleEditor) { details }
        .sheet(item: $editingRule) { RuleEditor(existing: $0, categoryHistory: categoryHistory()) }
    }

    @State private var accountID = ""
    @State private var editAfterDismissal = false

    private var details: some View {
        EditorPage(title: item.name, theme: theme, close: { showingDetails = false },
                   actionTitle: item.kind == .income ? "Record income" : "Record payment", action: record) {
            EditorPanel(theme: theme) {
                Label("Scheduled", systemImage: "clock").foregroundStyle(theme.gold)
                Text(Money.format(item.cents)).font(.system(.largeTitle, design: .rounded, weight: .semibold))
                    .foregroundStyle(item.kind == .income ? theme.positive : theme.negative)
                Divider()
                LabeledContent("Date", value: item.date.formatted(.dateTime.weekday(.wide).day().month(.wide).year()))
                LabeledContent("Type", value: item.kind.title)
                LabeledContent("Category", value: item.category)
                if item.kind == .income || item.kind == .expense { AccountPicker(selection: $accountID) }
                if let rule = schedule() {
                    LabeledContent("Frequency", value: rule.pattern.frequency.title)
                    Button {
                        editAfterDismissal = true
                        showingDetails = false
                    } label: {
                        Label("Edit recurring schedule", systemImage: "calendar")
                            .frame(minHeight: 44)
                    }.buttonStyle(.plain).foregroundStyle(theme.gold)
                }
            }
            if let error { Text(error).font(.subheadline).foregroundStyle(theme.negative) }
        }
        .onDisappear { error = nil }
    }

    private func openScheduleEditor() {
        guard editAfterDismissal else { return }
        editAfterDismissal = false
        editingRule = schedule()
    }

    private func record() {
        do {
            try BudgetStore.post(item, account: accountID.isEmpty ? nil : accountID, into: context)
            showingDetails = false
        } catch {
            self.error = error.localizedDescription
        }
    }
}
