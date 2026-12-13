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
                    }.padding(.horizontal, 12).frame(minHeight: 48)
                        .background(theme.gold.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
                        .contentShape(Rectangle())
                }.buttonStyle(BudgetPressStyle()).accessibilityIdentifier("schedule.category")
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
                BudgetCounter(repeatInterval, value: $pattern.every, in: 1...365)
                scheduleDays
            }
            EditorPanel(theme: theme) {
                Toggle("Set start date", isOn: $hasStart)
                if hasStart { BudgetDateField(title: "Starts", selection: $start) }
                Divider()
                Toggle("Set end date", isOn: $hasEnd)
                if hasEnd { BudgetDateField(title: "Ends", selection: $end) }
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
            Text("DAYS OF THE WEEK").font(.caption2.bold()).foregroundStyle(theme.muted)
                HStack(spacing: 3) {
                ForEach(0..<7) { index in
                    let chosen = (pattern.weekdays ?? fallback).contains(index)
                    let title = labels[(index + 1) % 7]
                    Button {
                        var selection = Set(pattern.weekdays ?? fallback)
                        if chosen { selection.remove(index) } else { selection.insert(index) }
                        pattern.weekdays = selection.sorted()
                    } label: {
                        Text(String(title.prefix(1))).font(.subheadline.bold())
                            .foregroundStyle(chosen ? Color.white : theme.ink)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background { Circle().fill(chosen ? theme.deep : theme.background) }
                            .contentShape(Rectangle())
                    }.buttonStyle(BudgetPressStyle(minimumWidth: 0))
                        .accessibilityLabel(title).accessibilityAddTraits(chosen ? .isSelected : [])
                }
            }
        case .monthly, .twiceMonthly, .yearly:
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    monthOptions(columns: 2).frame(minWidth: 100)
                    dayOptions(columns: 5).frame(minWidth: 210)
                }
                VStack(alignment: .leading, spacing: 12) {
                    monthOptions(columns: 3)
                    dayOptions(columns: 5)
                }
            }
            if day > 28 { Text("Shorter months use the last day.").font(.caption).foregroundStyle(theme.muted) }
            if pattern.frequency == .twiceMonthly {
                BudgetCounter("Second day: \(pattern.secondDay)", value: $pattern.secondDay, in: 1...31)
            }
        }
    }

    private func dayOptions(columns: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Day of month").font(.subheadline.bold())
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: columns), spacing: 5) {
                ForEach(1...31, id: \.self) { number in
                    Button { withAnimation(reduceMotion ? nil : .snappy(duration: 0.26)) { day = number } } label: {
                        Text(String(number)).font(.subheadline.bold()).minimumScaleFactor(0.6)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .foregroundStyle(day == number ? Color.white : theme.ink)
                            .background {
                                Circle().fill(theme.background)
                                SlidingHighlight(active: day == number, namespace: dayIndicator, color: theme.deep)
                            }
                    }.buttonStyle(BudgetPressStyle(minimumWidth: 0)).accessibilityAddTraits(day == number ? .isSelected : [])
                }
            }
        }
    }

    private func monthOptions(columns: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if pattern.frequency == .yearly {
                Text("Month").font(.subheadline.weight(.semibold))
                EditorChoices(options: (1...12).map { ($0, Calendar.current.shortMonthSymbols[$0 - 1]) },
                              selection: Binding(get: { pattern.yearMonth ?? Calendar.current.component(.month, from: scheduleAnchor) },
                                                 set: { pattern.yearMonth = $0 }), theme: theme)
            } else {
                Text("MONTHS").font(.caption2.bold()).foregroundStyle(theme.muted)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: columns), spacing: 5) {
                    ForEach(1...12, id: \.self) { month in
                        let enabled = pattern.months?.contains(month) ?? true
                        Button {
                            var selection = Set(pattern.months ?? Array(1...12))
                            if enabled { selection.remove(month) } else { selection.insert(month) }
                            withAnimation(reduceMotion ? nil : .snappy) {
                                pattern.months = selection.count == 12 ? nil : selection.sorted()
                            }
                        } label: {
                            Text(Calendar.current.shortMonthSymbols[month - 1])
                                .font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 44)
                                .foregroundStyle(enabled ? theme.ink : theme.muted)
                                .background(enabled ? theme.positive.opacity(0.16) : theme.background,
                                            in: RoundedRectangle(cornerRadius: 9))
                        }.accessibilityAddTraits(enabled ? .isSelected : [])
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

// Present once per list. Attaching presentations to every ForEach child
// makes the number of SwiftUI preference transforms grow with the ledger.
struct ScheduledOccurrenceList: View {
    let items: [WorkspaceOccurrence]
    let theme: WorkspaceTheme
    let categoryHistory: () -> [EntryKind: [String]]
    let schedule: (WorkspaceOccurrence) -> RecurringRule?
    @State private var selected: WorkspaceOccurrence?

    var body: some View {
        LazyVStack(spacing: 10) {
            ForEach(items) { item in
                ScheduledOccurrenceRow(item: item, theme: theme) { selected = item }
            }
        }
        .sheet(item: $selected) { item in
            ScheduledPaymentDetails(item: item, theme: theme, rule: schedule(item),
                                    categoryHistory: categoryHistory)
        }
    }
}

private struct PaymentBadge: View {
    let item: WorkspaceOccurrence
    let theme: WorkspaceTheme
    let size: CGFloat
    private var incoming: Bool { item.kind == .income }

    var body: some View {
        Image(systemName: incoming ? "banknote" : item.category.lowercased().contains("grocer") ? "cart" : "arrow.triangle.2.circlepath")
            .font(.system(size: size * 0.42, weight: .semibold)).foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(incoming ? theme.deep : Color.teal, in: RoundedRectangle(cornerRadius: size * 0.32))
    }
}

private struct ScheduledOccurrenceRow: View {
    let item: WorkspaceOccurrence
    let theme: WorkspaceTheme
    let select: () -> Void

    private var incoming: Bool { item.kind == .income }
    private var due: Bool { Calendar.current.startOfDay(for: item.date) < Calendar.current.startOfDay(for: Date()) }
    private var signedAmount: String { (incoming ? "+" : "−") + Money.format(item.cents) }
    private var dayLabel: String {
        if due { return "Tap to confirm" }
        if Calendar.current.isDateInToday(item.date) { return "Today" }
        if Calendar.current.isDateInTomorrow(item.date) { return "Tomorrow" }
        return item.date.formatted(.dateTime.day().month(.abbreviated))
    }

    var body: some View {
        let color = incoming ? theme.positive : theme.negative
        Button(action: select) {
            HStack(spacing: 12) {
                PaymentBadge(item: item, theme: theme, size: 36)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 9, weight: .bold))
                            .foregroundStyle(theme.muted).padding(2).background(theme.surface, in: Circle())
                            .offset(x: 4, y: 3)
                    }
                    .overlay(alignment: .topTrailing) {
                        if due { Circle().fill(theme.negative).frame(width: 9, height: 9).offset(x: 3, y: -3) }
                    }
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.name).font(.subheadline.bold())
                    Text(dayLabel)
                        .font(.caption).foregroundStyle(theme.muted)
                }
                Spacer(minLength: 0)
                Text(signedAmount).font(.subheadline.bold()).foregroundStyle(color)
                    .padding(.horizontal, 9).padding(.vertical, 5).background(theme.surface, in: Capsule())
            }.padding(10).background(color.opacity(due ? 0.19 : 0.07), in: RoundedRectangle(cornerRadius: 14))
                .contentShape(Rectangle())
        }
        .buttonStyle(BudgetPressStyle())
        .accessibilityIdentifier("schedule.occurrence")
        .accessibilityHint("Opens scheduled payment details")
    }
}

private struct ScheduledPaymentDetails: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var editingRule: RecurringRule?
    @State private var error: String?
    let item: WorkspaceOccurrence
    let theme: WorkspaceTheme
    let rule: RecurringRule?
    let categoryHistory: () -> [EntryKind: [String]]

    private var incoming: Bool { item.kind == .income }
    private var signedAmount: String { (incoming ? "+" : "−") + Money.format(item.cents) }



    @State private var accountID = ""
    @State private var recordToday = false

    private var confirmation: String {
        let day = recordToday ? Date() : item.date
        let display = Calendar.current.isDateInToday(day) ? "today" : day.formatted(.dateTime.day().month(.abbreviated))
        return (incoming ? "Record income " : "Record payment ") + display + " · " + Money.format(item.cents)
    }

    var body: some View {
        EditorPage(title: "", theme: theme, close: { dismiss() },
                   actionTitle: confirmation, action: record) {
            VStack(spacing: 18) {
                PaymentBadge(item: item, theme: theme, size: 82)
                Text(item.name).font(.title2.bold())
                Text(signedAmount).font(.largeTitle.bold()).foregroundStyle(theme.muted)
                Text("To confirm").font(.caption.bold()).padding(.horizontal, 12).padding(.vertical, 6)
                    .background(theme.gold.opacity(0.24), in: Capsule())
            }.frame(maxWidth: .infinity).padding(.vertical, 20)
            EditorPanel(theme: theme) {
                LabeledContent("Category", value: item.category)
                if item.kind == .income || item.kind == .expense { AccountPicker(selection: $accountID) }
                Divider()
                LabeledContent("Scheduled", value: item.date.formatted(.dateTime.weekday(.wide).day().month(.wide).year()))
                if !Calendar.current.isDateInToday(item.date) {
                    Toggle(incoming ? "Income received today" : "Paid today", isOn: $recordToday)
                        .toggleStyle(BudgetSwitch(theme: theme))
                    if recordToday {
                        Text("Recorded today. Future dates stay on schedule.")
                            .font(.footnote).foregroundStyle(theme.muted)
                    }
                }
                if let rule {
                    LabeledContent("Frequency", value: rule.pattern.frequency.title)
                    BudgetAction("Edit recurring schedule", "calendar") { editingRule = rule }
                }
            }
            if let error { Text(error).font(.subheadline).foregroundStyle(theme.negative) }
        }
        .sheet(item: $editingRule, onDismiss: { dismiss() }) { rule in
            RuleEditor(existing: rule, categoryHistory: categoryHistory())
        }
    }

    private func record() {
        do {
            try BudgetStore.post(item, postedOn: recordToday ? Date() : item.date, account: accountID.isEmpty ? nil : accountID, into: context)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
