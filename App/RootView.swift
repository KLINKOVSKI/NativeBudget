import SwiftUI
import SwiftData
import Charts
import UniformTypeIdentifiers
import WidgetKit

let palette: [Color] = [Color(hex: 0x997410), Color(hex: 0x189c90), Color(hex: 0x1767ac), Color(hex: 0xbf654e), Color(hex: 0x8970d9), Color(hex: 0x458f63), Color(hex: 0x9a628d), Color(hex: 0x687b91)]
enum BudgetRevealStyle { case ring, horizontal }

private struct ChartSweep: Shape {
    var progress: CGFloat
    let style: BudgetRevealStyle
    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        if progress >= 1 { return Path(rect) }
        if style == .horizontal {
            return Path(CGRect(x: rect.minX, y: rect.minY, width: rect.width * progress, height: rect.height))
        }
        var path = Path()
        let center = CGPoint(x: rect.midX, y: rect.midY)
        path.move(to: center)
        path.addArc(center: center, radius: hypot(rect.width, rect.height),
                    startAngle: .degrees(-90), endAngle: .degrees(Double(progress) * 360 - 90), clockwise: false)
        path.closeSubpath()
        return path
    }
}

private struct ChartEntrance: ViewModifier {
    let style: BudgetRevealStyle
    let trigger: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var progress: CGFloat = 0

    func body(content: Content) -> some View {
        content.mask(ChartSweep(progress: reduceMotion ? 1 : progress, style: style))
            .task(id: trigger) {
                guard !reduceMotion else { progress = 1; return }
                withTransaction(Transaction(animation: nil)) { progress = 0 }
                try? await Task.sleep(for: .milliseconds(35))
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.52)) { progress = 1 }
            }
    }
}

extension View {
    func budgetReveal(_ style: BudgetRevealStyle, trigger: String) -> some View {
        modifier(ChartEntrance(style: style, trigger: trigger))
    }
}

private struct RingPart: Identifiable {
    let id: String
    let name: String
    let value: Int64
    let color: Color
}
/// Interpolate only the displayed number. The ledger and accessibility always use the exact amount.
private struct StatsAmount: View, Animatable {
    let cents: Int64
    var animatableData: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(_ value: Int64) {
        cents = value
        animatableData = Double(value)
    }

    var body: some View {
        let shown = reduceMotion ? cents : Int64(exactly: animatableData.rounded()) ?? cents
        Text(Money.format(shown)).monospacedDigit()
            .accessibilityLabel(Money.format(cents))
    }
}

private struct ForecastPoint: Identifiable {
    let date: Date
    let value: Int64
    var id: Date { date }
}
/// Keep the axis domain fixed as the columns grow, including for negative net flows.
private struct BudgetBars: View {
    let points: [ForecastPoint]
    let title: String
    let unit: Calendar.Component
    let theme: WorkspaceTheme
    let income: Bool
    var forecast = false
    var selectedDate: Date? = nil
    var onSelect: ((Date?) -> Void)? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var ready = false
    @State private var selection: Date?

    private var selected: ForecastPoint? {
        if onSelect != nil {
            return points.first { $0.date == selectedDate }
        }
        guard let selection else { return nil }
        return points.first { Calendar.current.isDate($0.date, equalTo: selection, toGranularity: unit) }
    }

    private func select(_ x: CGFloat, in proxy: ChartProxy, width: CGFloat) {
        guard width > 0 else { return }
        let clamped = min(max(0, x), width)
        // Measure against bar centers, including variable-length months and empty days.
        let calendar = Calendar.current
        var nearest: ForecastPoint?
        var distance = CGFloat.infinity
        for point in points where onSelect == nil || point.value != 0 {
            guard let interval = calendar.dateInterval(of: unit, for: point.date),
                  let center = proxy.position(forX: interval.start.addingTimeInterval(interval.duration / 2)) else { continue }
            let delta = abs(center - clamped)
            if delta < distance { nearest = point; distance = delta }
        }
        guard let nearest else { return }
        if let onSelect {
            if nearest.date != selectedDate { onSelect(nearest.date) }
        } else {
            selection = nearest.date
        }
    }

    private func tint(_ point: ForecastPoint) -> Color {
        if forecast { return point.value < 0 ? theme.negative : theme.positive }
        return income ? theme.positive : theme.negative
    }

    var body: some View {
        let values = points.map { Double($0.value) / 100 }
        let lower = min(0, values.min() ?? 0)
        let upper = max(lower == 0 ? 1 : 0, values.max() ?? 0)
        let activeDay = selected?.date
        VStack(alignment: .leading, spacing: 6) {
            Chart {
                if forecast && points.contains(where: { Calendar.current.isDateInToday($0.date) }) {
                    RuleMark(x: .value("Today", Calendar.current.startOfDay(for: Date())))
                        .foregroundStyle(theme.gold).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                        .annotation(position: .top) { Text("Today").font(.caption2).foregroundStyle(theme.gold) }
                }
                ForEach(points) { point in
                    BarMark(x: .value("Date", point.date, unit: unit),
                            y: .value(title, ready || reduceMotion ? Double(point.value) / 100 : 0))
                        .cornerRadius(4)
                        .foregroundStyle(tint(point).gradient)
                        .opacity(activeDay != nil && activeDay != point.date ? 0.3 :
                                 (forecast && point.date > Date() ? 0.65 : 1))
                }
            }
            .chartYScale(domain: lower...upper)
            .chartXAxis {
                if onSelect != nil && unit == .day {
                    AxisMarks(values: points.map(\.date)) { value in
                        if let day = value.as(Date.self) {
                            let number = Calendar.current.component(.day, from: day)
                            if points.count <= 7 || number == 1 || number.isMultiple(of: 5) {
                                AxisValueLabel(centered: true) { Text(String(number)).font(.caption2) }
                            }
                        }
                    }
                } else if onSelect != nil && unit == .month && points.count == 12 {
                    AxisMarks(values: points.map(\.date)) { value in
                        AxisValueLabel(format: .dateTime.month(.narrow), centered: true)
                    }
                } else {
                    AxisMarks()
                }
            }
            .chartYAxis(.hidden)
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    if let plot = proxy.plotFrame {
                        let frame = geometry[plot]
                        Rectangle().fill(.clear).contentShape(Rectangle())
                            .onTapGesture(coordinateSpace: .local) { point in
                                select(point.x - frame.minX, in: proxy, width: frame.width)
                            }
                            .simultaneousGesture(DragGesture(minimumDistance: 8).onChanged { gesture in
                                guard abs(gesture.translation.width) > abs(gesture.translation.height) else { return }
                                select(gesture.location.x - frame.minX, in: proxy, width: frame.width)
                            })
                            .accessibilityHidden(true)
                    }
                }
            }
            .frame(height: forecast ? 208 : 196)
            .accessibilityIdentifier(onSelect == nil ? "history.chart" : "stats.chart")
            .animation(reduceMotion ? nil : .smooth(duration: 0.5), value: ready)
            .animation(reduceMotion ? nil : .smooth(duration: 0.35), value: values)
            .task {
                guard !ready else { return }
                try? await Task.sleep(for: .milliseconds(50))
                if !Task.isCancelled { ready = true }
            }
            if onSelect != nil {
                EmptyView()
            } else if let selected {
                LabeledContent(selected.date.formatted(.dateTime.month(.abbreviated).day().year()),
                               value: Money.format(selected.value))
                    .font(.caption.bold()).monospacedDigit()
            } else {
                Text("Tap or slide across the bars").font(.caption2).foregroundStyle(theme.muted)
            }
        }
    }
}

private struct CalendarDayActivity {
    var recorded: [StoredEntry] = []
    var scheduled: [WorkspaceOccurrence] = []

    var recordedNet: Int64 {
        recorded.reduce(0) { $0 + ($1.kindRaw == EntryKind.income.rawValue ? $1.cents : -$1.cents) }
    }
    var scheduledNet: Int64 {
        scheduled.reduce(0) { $0 + ($1.kind == .income ? $1.cents : -$1.cents) }
    }
    var isEmpty: Bool { recorded.isEmpty && scheduled.isEmpty }
}

struct RootView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var pageIndicator
    @Namespace private var ringIndicator
    @State private var tabForward = true
    @State private var pageForward = true
    @State private var monthForward = true

    private var motion: Animation? { reduceMotion ? nil : .snappy(duration: 0.32) }

    private func slide(_ forward: Bool) -> AnyTransition {
        reduceMotion ? .identity : .push(from: forward ? .trailing : .leading)
    }

    private func selectBudgetPage(_ index: Int) {
        guard index != budgetView, (0...2).contains(index) else { return }
        pageForward = index > budgetView
        withAnimation(motion) { budgetView = index }
    }

    private func selectTab(_ index: Int) {
        guard tab != index else { return }
        tabForward = (index == 4 ? -1 : index) > (tab == 4 ? -1 : tab)
        withAnimation(motion) {
            tab = index
            selectedRing = nil
        }
    }

    private func swipe(_ action: @escaping (Int) -> Void) -> some Gesture {
        DragGesture(minimumDistance: 28).onEnded { gesture in
            let d = gesture.translation
            guard abs(d.width) > 48, abs(d.width) > 1.5 * abs(d.height) else { return }
            action(d.width < 0 ? 1 : -1)
        }
    }
    @Environment(\.modelContext) private var context
    @Query(sort: \StoredEntry.date, order: .reverse) private var entries: [StoredEntry]
    @Query(sort: \RecurringRule.name) private var rules: [RecurringRule]
    @Query private var plans: [MonthlyPlan]
    @AppStorage("walletPurchaseSign") private var purchaseSign = 1
    @AppStorage("csvBookmark") private var bookmark = Data()
    @State private var pickedBookmark: Data?
    @AppStorage("workspacePreferences.v1") private var preferencesData = Data()
    @AppStorage("workspaceTheme") private var themeName = "Cream"
    @AppStorage("workspaceStartDay") private var startDay = 1
    @AppStorage("workspaceHaptics") private var haptics = false
    @State private var month = Date()
    @State private var selectedDay = Date()
    @State private var entryDate = Date()
    @State private var entryKind = EntryKind.expense
    @State private var ruleKind = EntryKind.expense
    @State private var ruleStart = Date()
    @State private var tab = 1
    @State private var goalPage = PlanningSection.goals
    @State private var accountAction: AccountAction?
    @State private var savedAccount: AccountBook.Account?
    @State private var deletingRule: RecurringRule?
    @State private var statsRange = "1M"
    @State private var statsScope = LedgerScope()
    @State private var showStatsFilters = false
    @State private var statsAnchor = Date()
    @State private var wealthRange = "All"
    @State private var hideWorth = false
    @Query private var documents: [StoredFinanceBackup]

    private var book: AccountBook {
        guard let data = documents.first?.document, let backup = try? FinanceBackup(data: data) else { return AccountBook() }
        return AccountBook(state: backup.state, entries: entries.filter { !($0.account ?? "").isEmpty }.map(\.value))
    }

    @State private var budgetView = 1
    @State private var tracking = false
    @State private var yearMode = false
    @State private var adding = false
    @State private var choosingDayEntry = false
    @State private var queuedDayKind: EntryKind?
    @State private var importing = false
    @State private var showWallet = false
    @State private var showPaymentSetup = false
    @State private var showBackups = false
    @State private var planningSection: PlanningSection?
    @State private var openBackupsWhenSettingsClose = false
    @State private var openWalletWhenSettingsClose = false
    @State private var pastedCSV = ""
    @State private var csvPreview: CSVImport.WalletImport?
    @State private var reviewingCSV = false
    @State private var confirmingSignChange = false
    @State private var importMessage: String?
    @State private var addRule = false
    @State private var editingRule: RecurringRule?
    @Environment(\.scenePhase) private var scenePhase
    @State private var widgetStatus = ""
    @State private var showSettings = false
    @State private var showGroups = false
    @State private var managerDraft: WorkspaceGroup?
    @State private var groupKind = EntryKind.expense
    @State private var groupSearch = ""
    @State private var editingPeriod = false
    @State private var draftStart = 1
    @State private var calendarMonth = true
    @State private var allocationCategory: CategoryProgress?
    @State private var groupEntry: StoredEntry?
    @State private var showFlow = false
    @State private var statsIncome = false
    @State private var quickPlan = false
    @State private var groupSchedule: WorkspaceGroup?
    @State private var editingIncome = false
    @State private var incomeInput = ""
    @State private var editEntry: StoredEntry?
    @State private var repeatEntry: LedgerEntry?
    @State private var editGroup: WorkspaceGroup?
    @State private var detailGroup: WorkspaceRow?
    @State private var message: String?
    @State private var search = ""
    @State private var showActivityFilters = false
    @State private var searching = false
    @State private var accountFilter = ""
    @State private var refundsOnly = false
    @FocusState private var searchFocused: Bool

    private func clearFilters() {
        activityScope = LedgerScope()
        activityStart = nil
        activityEnd = nil
        activityType = ""
        accountFilter = ""
        refundsOnly = false
        search = ""
    }
    @State private var reviewingCategories = false
    @State private var activityScope = LedgerScope()
    @State private var activityStart: Date?
    @State private var activityEnd: Date?
    private var activityRange: Range<Date> {
        let cal = period.calendar
        let first = activityStart.map { cal.startOfDay(for: $0) } ?? period.start
        let last = activityEnd.flatMap { cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: $0)) } ?? period.end
        return first..<max(first, last)
    }
    @State private var activityType = ""
    @State private var selectedRing: String?
    private var theme: WorkspaceTheme { .named(themeName) }
    private var key: String { MonthlyPlan.key(month) }
    private var prefs: WorkspacePreferences { (try? JSONDecoder().decode(WorkspacePreferences.self, from: preferencesData)) ?? .init() }
    private var period: WorkspacePeriod { .init(month: month, startDay: startDay) }
    private var monthly: [StoredEntry] { entries.filter { period.contains($0.date) } }
    private var pending: [WorkspaceOccurrence] { BudgetStore.occurrences(in: period, entries: entries, rules: rules, preferences: prefs) }
    private var totals: WorkspaceTotals { .init(entries: monthly.map(\.value), pending: pending, groups: prefs.groups, income: prefs.plannedIncome(key), key: key, allowance: prefs.allowance?.target(key)) }
    private var selected: Date { period.contains(selectedDay) ? selectedDay : period.start }
    private var categoryHistory: [EntryKind: [String]] {
        let ledger = Dictionary(grouping: entries, by: \.kindRaw)
        let recurring = Dictionary(grouping: rules, by: \.kindRaw)
        return Dictionary(uniqueKeysWithValues: EntryKind.allCases.map { kind in
            let names = (ledger[kind.rawValue] ?? []).map(\.category) + (recurring[kind.rawValue] ?? []).map(\.category)
            return (kind, Set(names).sorted { $0.localizedStandardCompare($1) == .orderedAscending })
        })
    }
    private func persist(_ value: WorkspacePreferences) { do { preferencesData = try JSONEncoder().encode(value) } catch { message = error.localizedDescription } }
    private func selectPeriod(_ date: Date) {
        statsSelection = nil
        expandedDay = false
        monthForward = date > month
        month = date
        selectedDay = defaultDate
        selectedRing = nil
        activityScope = LedgerScope()
        activityStart = nil
        activityEnd = nil
    }
    private func shift(_ amount: Int, by unit: Calendar.Component = .month) {
        let calendar = Calendar.current
        guard let first = calendar.dateInterval(of: .month, for: month)?.start,
              let date = calendar.date(byAdding: unit, value: amount, to: first) else { return }
        withAnimation(motion) { selectPeriod(date) }
    }
    private func showToday() {
        let today = Date()
        selectPeriod(WorkspacePeriod.active(at: today, startDay: startDay).start)
        expandedDay = true
        yearMode = false
    }
    private func openAdd(_ date: Date, kind: EntryKind = .expense) { entryDate = date; entryKind = kind; adding = true }
    private func openRule(_ kind: EntryKind = .expense, start: Date = Date()) {
        ruleKind = kind
        ruleStart = start
        addRule = true
    }
    private var defaultDate: Date { period.contains(Date()) ? Date() : period.start }
    private var shell: some View {
        VStack(spacing: 0) {
            if tab == 2 { budgetHeader } else { plainHeader }
            ZStack(alignment: .top) {
                workspacePage.id(tab).transition(slide(tabForward))
            }.clipped()
            bottomNav
        }
        .background((tab == 2 ? theme.header : theme.background).ignoresSafeArea())
        .foregroundStyle(theme.ink).tint(theme.gold).preferredColorScheme(themeName == "Dark" ? .dark : .light)
    }

    // Keep presentation groups small so the unoptimized SwiftUI view value
    // does not put the entire navigation tree on the launch stack.
    private var accountPresentation: some View {
        AnyView(shell)
        .fullScreenCover(item: $accountAction) { action in
            AccountSheet(action: action, didSave: { savedAccount = $0 }, book: book, theme: theme)
        }
        .overlay(alignment: .top) {
            if let savedAccount {
                Label("\(savedAccount.name) saved", systemImage: "checkmark.circle.fill")
                    .font(.subheadline.bold()).padding(12)
                    .background(theme.surface, in: Capsule()).shadow(radius: 4)
                    .padding(.top, 8).allowsHitTesting(false)
                    .task(id: savedAccount.id) {
                        try? await Task.sleep(for: .seconds(3))
                        if !Task.isCancelled { self.savedAccount = nil }
                    }
            }
        }
        .confirmationDialog("Delete this recurring schedule?", isPresented: Binding(
            get: { deletingRule != nil }, set: { if !$0 { deletingRule = nil } }), presenting: deletingRule) { rule in
            Button("Delete schedule", role: .destructive) { context.delete(rule); save() }
        } message: { _ in Text("Recorded transactions will stay in your history.") }
    }

    private var entryPresentation: some View {
        AnyView(accountPresentation)
        .fullScreenCover(isPresented: $adding) { EntryEditor(date: entryDate, initialKind: entryKind, categoryHistory: categoryHistory) }
        .sheet(isPresented: $choosingDayEntry, onDismiss: openDayEntry) { dayEntryChooser }
        .sheet(item: $editEntry) { EntryEditor(date: $0.date, existing: $0, categoryHistory: categoryHistory) }
        .sheet(item: $repeatEntry) { EntryEditor(date: defaultDate, repeatFrom: $0, categoryHistory: categoryHistory) }
        .fullScreenCover(isPresented: $addRule) { RuleEditor(initialKind: ruleKind, initialDate: ruleStart, categoryHistory: categoryHistory) }
        .sheet(item: $editingRule) { RuleEditor(existing: $0, categoryHistory: categoryHistory) }
    }

    private var settingsPresentation: some View {
        AnyView(entryPresentation)
        .sheet(isPresented: $showSettings, onDismiss: openSettingsDestination) { settings.presentationDetents([.large]) }
        .sheet(isPresented: $showWallet) { walletImports }
        .sheet(isPresented: $showBackups) {
            BackupView(startDay: $startDay, themeName: $themeName, preferencesData: $preferencesData)
        }
        .sheet(isPresented: $showGroups) {
            if let managerDraft { groupEditor(managerDraft, onClose: { self.managerDraft = nil }) }
            else { groupsManager }
        }
    }

    private var planningPresentation: some View {
        AnyView(settingsPresentation)
        .sheet(isPresented: $editingPeriod) { periodEditor.presentationCornerRadius(26) }
        .sheet(item: $planningSection) { PlanningView(section: $0) }
        .sheet(isPresented: $showFlow) { flowDetail }
        .sheet(item: $editGroup) { group in groupEditor(group) }
        .sheet(item: $detailGroup) { row in
            groupDetail(row)
                .sheet(item: $groupEntry) { entry in
                    EntryEditor(date: entry.date, existing: entry, categoryHistory: categoryHistory)
                }
                .sheet(item: $groupSchedule) { group in
                    RuleEditor(initialKind: group.kind, initialDate: defaultDate,
                               initialCategory: group.categories.first ?? group.name, categoryHistory: categoryHistory)
                }
        }
    }

    var body: some View {
        AnyView(planningPresentation)
        .sheet(isPresented: $quickPlan) {
            QuickPlan(preferences: prefs, periodKey: key, ledger: monthly.map(\.value),
                      scheduled: pending, theme: theme, commit: persist)
        }
        .sheet(isPresented: $editingIncome) {
            EditorPage(title: "Monthly income plan", theme: theme, close: { editingIncome = false },
                       actionTitle: "Save", action: {
                guard let value = try? Money.cents(incomeInput), value >= 0 else { return }
                var updated = prefs
                updated.income[key] = value
                persist(updated)
                editingIncome = false
            }) {
                TextField("Amount in EUR", text: $incomeInput).keyboardType(.decimalPad)
                if (try? Money.cents(incomeInput)) ?? -1 < 0 {
                    Text("Enter a positive amount or zero.").foregroundStyle(theme.negative)
                }
                Text("Planned income is separate from received transactions.").foregroundStyle(theme.muted)
            }.presentationDetents([.medium, .large])
        }
        .alert("Finance", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) { Button("OK") { message = nil } } message: { Text(message ?? "") }
        .task {
            if !period.contains(Date()) { shift(-1) }
            #if targetEnvironment(simulator)
            if ProcessInfo.processInfo.arguments.contains("-ChartPreview") {
                let page = ProcessInfo.processInfo.environment["BUDGET_SCREEN"] ?? "wheel"
                switch page {
                case "housing-detail": tab = 2; detailGroup = totals.rows.first { $0.name == "Housing" }
                case "wealth": tab = 4
                case "goals": tab = 0
                case "loans": tab = 0; goalPage = .loans
                case "projection": tab = 0; goalPage = .projection
                case "stats", "stats-paid": tab = 3
                case "stats-day": tab = 3; statsSelection = Calendar.current.startOfDay(for: Date())
                case "stats-income": tab = 3; statsIncome = true
                case "income": openAdd(Date(), kind: .income)
                case "calendar": tab = 2; budgetView = 0; expandedDay = true
                case "forecast": tab = 2; budgetView = 2
                case "tracking": tab = 2; tracking = true
                case "flow": tab = 2; showFlow = true
                case "filters": showActivityFilters = true
                case "expense", "amount", "details", "optional", "categories": openAdd(Date())
                case "edit-account": if let account = book.accounts.first { accountAction = .edit(account) }
                case "year": tab = 2; budgetView = 0; yearMode = true
                case "stats-filters": tab = 3; showStatsFilters = true
                case "transfer": accountAction = .transfer
                case "account": accountAction = .add
                case "recurring": openRule()
                case "transaction-edit": editEntry = entries.first
                case "group-edit": editGroup = prefs.groups.first
                case "settings": showSettings = true
                case "groups": showGroups = true
                case "period": editingPeriod = true
                case "plan": tab = 2; quickPlan = true
                case "backup": showBackups = true
                case "imports": showWallet = true
                case "trips": planningSection = .trips
                case "activity": break
                default: tab = 2
                }
            }
            #endif
        }
        .onChange(of: startDay) { BudgetStore.refreshWidget(context) }
        .onChange(of: themeName) { BudgetStore.refreshWidget(context) }
        .onChange(of: preferencesData) { BudgetStore.refreshWidget(context) }
        .task(id: scenePhase) { await refreshAfterActivation() }
        .onOpenURL { url in
            guard !adding else { return }
            switch url.absoluteString {
            case "nativebudget://tracking":
                showToday()
                expandedDay = false
                budgetView = 1
                tracking = true
                selectTab(2)
            case "nativebudget://expense": openAdd(Date())
            case "nativebudget://income": openAdd(Date(), kind: .income)
            default: break
            }
        }
        .sensoryFeedback(.selection, trigger: tab) { _, _ in haptics }
        .sensoryFeedback(.selection, trigger: budgetView) { _, _ in haptics }
        .sensoryFeedback(.selection, trigger: tracking) { _, _ in haptics }
    }
    @MainActor private func refreshAfterActivation() async {
        guard scenePhase == .active else { return }
        // Let the scene settle first. SwiftUI cancels this task on interruption.
        do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
        guard !Task.isCancelled, scenePhase == .active else { return }
        BudgetStore.refreshWidgetOnActivation(context)
        if showSettings { widgetStatus = WidgetBridge.status }
        #if targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-CheckPopulatedLaunch"),
           entries.count == 400, pending.count >= 392, tab == 1,
           let report = WidgetBridge.timeline(at: Date()).first,
           report.left == totals.spendingLeft, report.due == totals.scheduledExpenses,
           report.spent == totals.actualExpenses {
            let marker = URL.documentsDirectory.appending(path: "activity-ready")
            try? Data("loaded".utf8).write(to: marker)
        }
        #endif
    }

    private var workspacePage: some View {
        ScrollView {
            VStack(spacing: 0) {
                if tab == 2 { budgetControls.padding(.bottom, 3).background(theme.deep) }
                ZStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 16) {
                        switch tab {
                        case 4: WealthPage(book: book, theme: theme, range: $wealthRange) { accountAction = $0 }
                        case 0: AnyView(goals)
                        case 1: AnyView(activity)
                        case 3: AnyView(stats)
                        default:
                            switch budgetView { case 0: AnyView(calendarView); case 2: AnyView(forecast); default: AnyView(budget) }
                        }
                    }.padding(.horizontal, 15).padding(.bottom, 24).padding(.top, tab == 2 ? 0 : 10)
                        .frame(maxWidth: 760).frame(maxWidth: .infinity)
                        .id(tab == 2 ? budgetView : -1)
                        .transition(slide(pageForward))
                }
                .background(alignment: .top) {
                    if tab == 2 { theme.deep.frame(height: 40) }
                    if tab == 4 || tab == 3 { (headerColors.last ?? theme.background).frame(height: 50) }
                }
            }
        }.background(theme.background).budgetInputs(theme)
    }

    private var headerColors: [Color] {
        if tab == 4 { return [Color(hex: 0xE9CE84), Color(hex: 0xAD832D)] }
        if tab == 3 { return statsIncome ? [Color(hex: 0x5CA87D), theme.positive] : [Color(hex: 0xDB7666), Color(hex: 0x9B4233)] }
        return [theme.background, theme.background]
    }

    private var plainHeader: some View {
        VStack(spacing: 6) {
            HStack(spacing: 0) {
                if tab == 3 {
                    Color.clear.frame(width: 40, height: 1)
                    statsNavigation
                } else {
                    Color.clear.frame(width: 46, height: 1)
                    Text(tab == 4 ? "NET WORTH" : tab == 1 ? "Total wealth" : goalPage == .loans ? "Loans" : goalPage == .projection ? "Projection" : "Goals")
                        .font(tab == 0 ? .headline : .subheadline.weight(.medium))
                        .tracking(tab == 4 ? 1 : 0).frame(maxWidth: .infinity)
                }
                roundButton("gearshape") { showSettings = true }
            }
            if tab == 4 || tab == 1 {
                let amount = book.total()
                Button { withAnimation(motion) { hideWorth.toggle() } } label: {
                    HStack(spacing: 8) {
                        Image(systemName: hideWorth ? "eye.slash" : "eye").font(.subheadline)
                        Text(hideWorth ? "••••" : Money.format(amount))
                            .font(.system(.largeTitle, design: .rounded, weight: .heavy))
                            .lineLimit(1).minimumScaleFactor(0.55).monospacedDigit()
                            .contentTransition(.numericText(value: Double(amount)))
                            .animation(motion, value: amount)
                    }
                }.buttonStyle(BudgetPressStyle()).foregroundStyle(tab == 4 ? Color.white : theme.ink).accessibilityHint("Toggle header amount")
            }
            if tab == 4 {
                BudgetSegments("Period", selection: $wealthRange, options: ["1M", "YTD", "1Y", "All"].map { ($0, $0) }, onColor: true)
                    .frame(maxWidth: 280)
            } else if tab == 3 {
                BudgetSegments("Range", selection: $statsRange, options: ["7 days", "1M", "1Y", "All"].map { ($0, $0) }, onColor: true)
            } else if tab == 0 {
                BudgetSegments("Goals", selection: $goalPage, options: [(.goals, "Goals"), (.loans, "Loans"), (.projection, "Projection")])
            }
        }
        .padding(.horizontal, 14).padding(.bottom, 6)
        .foregroundStyle(tab == 4 || tab == 3 ? Color.white : theme.ink)
        .background(LinearGradient(colors: headerColors, startPoint: .top, endPoint: .bottom).ignoresSafeArea(edges: .top))
    }

    private func roundButton(_ icon: String, action: @escaping () -> Void) -> some View { Button(action:action) { Image(systemName:icon).font(.system(size:19,weight:.medium)).foregroundStyle(tab == 4 || tab == 3 || tab == 2 ? .white : theme.ink).frame(width:44,height:44).background(Color.white.opacity(0.15),in:Circle()) }.buttonStyle(BudgetPressStyle()).accessibilityLabel(icon == "plus" ? "Add transaction" : "Settings") }
    private var budgetHeader: some View {
        VStack(spacing: 12) {
            HStack(spacing: 2) {
                Color.clear.frame(width: 40, height: 1)
                if budgetView == 0 && yearMode { yearControl } else { monthControl(light: true) }
                roundButton("gearshape") { showSettings = true }
            }
        }
        .contentShape(Rectangle())
        .simultaneousGesture(swipe { shift($0, by: budgetView == 0 && yearMode ? .year : .month) })
        .foregroundStyle(.white)
        .padding(.horizontal, 12).padding(.vertical, 3)
        .background(theme.header)
    }

    private var budgetControls: some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                ForEach(0..<3) { index in
                    let selected = budgetView == index
                    Button {
                        selectBudgetPage(index)
                    } label: {
                        Label(["Calendar", "Budget", "Forecast"][index],
                              systemImage: ["calendar", "chart.pie", "chart.line.uptrend.xyaxis"][index])
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1).minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity).frame(minHeight: 34)
                            .foregroundStyle(selected ? theme.deep : Color.white)
                            .contentShape(Rectangle())
                            .background {
                                SlidingHighlight(active: selected, namespace: pageIndicator, color: Color(hex: 0xf8faf5))
                            }
                    }.buttonStyle(BudgetPressStyle()).accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier("page.\(index)")
                }
            }
            .padding(.horizontal, 4).background(.white.opacity(0.12), in: Capsule())
            .overlay { Capsule().strokeBorder(.white.opacity(0.32)).allowsHitTesting(false) }
            if budgetView == 1 {
                Button {
                    draftStart = startDay
                    calendarMonth = startDay == 1
                    editingPeriod = true
                } label: {
                    Label(periodRange.formatted(.interval.day().month(.abbreviated)), systemImage: "chevron.down")
                        .font(.caption.weight(.semibold)).padding(.horizontal, 13)
                        .frame(minHeight: 27)
                        .background(.white.opacity(0.13), in: Capsule()).foregroundStyle(.white)
                }
                .buttonStyle(BudgetPressStyle())
                .accessibilityLabel("Budget period").accessibilityHint("Change the budget period start day")
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14).padding(.top, 2)
        .contentShape(Rectangle())
        .simultaneousGesture(swipe { selectBudgetPage(budgetView + $0) })
        .background(LinearGradient(colors: [theme.header, theme.deep], startPoint: .topLeading, endPoint: .bottomTrailing))
    }
    private var yearControl: some View {
        HStack {
            Button { shift(-1, by: .year) } label: { Image(systemName: "chevron.left").foregroundStyle(Color.white).frame(width: 44, height: 44) }
                .accessibilityLabel("Previous year")
            Text(month.formatted(.dateTime.year())).font(.system(.title2, design: .rounded, weight: .bold))
                .frame(maxWidth: .infinity)
            Button { shift(1, by: .year) } label: { Image(systemName: "chevron.right").foregroundStyle(Color.white).frame(width: 44, height: 44) }
                .accessibilityLabel("Next year")
        }.buttonStyle(BudgetPressStyle())
    }
    private var periodRange: Range<Date> {
        let inclusiveEnd = period.calendar.date(byAdding: .day, value: -1, to: period.end) ?? period.end
        return period.start..<inclusiveEnd
    }
    private func monthControl(light: Bool = false) -> some View {
        HStack(spacing: 3) {
            monthNeighbor(-1, light: light)
            ZStack {
                Text(month.formatted(.dateTime.month(.abbreviated).year()))
                    .font(.system(.title3, design: .rounded, weight: .heavy))
                    .minimumScaleFactor(0.72).lineLimit(1)
                    .id(key).transition(slide(monthForward))
            }.frame(minWidth: 86, maxWidth: .infinity).layoutPriority(1).clipped()
            monthNeighbor(1, light: light)
        }.buttonStyle(.plain)
    }

    private func monthNeighbor(_ offset: Int, light: Bool) -> some View {
        let date = period.calendar.date(byAdding: .month, value: offset, to: month) ?? month
        return Button { shift(offset) } label: {
            Text(date.formatted(.dateTime.month(.abbreviated).year()))
                .font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(light ? Color.white.opacity(0.78) : theme.muted)
                .frame(minWidth: 48, maxWidth: .infinity, minHeight: 34)
                .background((light ? Color.white : theme.gold).opacity(0.13), in: Capsule())
                .frame(minHeight: 44).contentShape(Rectangle())
        }.accessibilityLabel(date.formatted(.dateTime.month(.wide).year()))
    }
    private var bottomNav: some View {
        let scheduled = pending
        return HStack(spacing: 0) {
            ForEach([4, 0, 1, 2, 3], id: \.self) { index in
                let selected = tab == index
                Button {
                    selectTab(index)
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: ["target", "arrow.up.arrow.down", "calendar", "chart.bar.xaxis", "wallet.bifold"][index])
                            .font(.system(size: 20, weight: selected ? .semibold : .regular))
                            .frame(width: 50, height: 30)
                            .overlay(alignment: .topTrailing) {
                                if index == 1 && scheduled.contains(where: { $0.date < Calendar.current.startOfDay(for: Date()) }) {
                                    Circle().fill(theme.negative).frame(width: 8, height: 8)
                                } else if index == 2 && !scheduled.isEmpty {
                                    Circle().fill(Color.orange).frame(width: 8, height: 8)
                                }
                            }
                            .scaleEffect(selected && !reduceMotion ? 1.08 : 1)
                        Text(["Goals", "Activity", "Budget", "Stats", "Wealth"][index])
                            .font(.caption.weight(selected ? .bold : .medium)).lineLimit(1).minimumScaleFactor(0.7)
                    }.foregroundStyle(selected ? theme.gold : theme.muted)
                        .frame(maxWidth: .infinity, minHeight: 58).contentShape(Rectangle())
                }.buttonStyle(BudgetPressStyle()).accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier("tab.\(index)")
            }
        }
        .padding(.horizontal, 4).padding(.vertical, 2)
        .background(theme.background.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Rectangle().fill(theme.border).frame(height: 1) }
    }
    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View { VStack(alignment:.leading,spacing:12,content:content).padding(14).frame(maxWidth:.infinity,alignment:.leading).background(theme.surface,in:RoundedRectangle(cornerRadius:20)).overlay(RoundedRectangle(cornerRadius:20).strokeBorder(theme.border,lineWidth:1).allowsHitTesting(false)) }
    private func heading(_ name: String, _ amount: Int64? = nil) -> some View { HStack { Text(name).font(.system(size:17,weight:.bold)); Spacer(); if let amount { Text(Money.format(amount)).font(.system(size:18,weight:.heavy)).lineLimit(1).minimumScaleFactor(0.6) } }.padding(.horizontal,10) }
    private func metric(_ name: String, _ value: Int64, _ color: Color) -> some View { VStack(alignment:.leading,spacing:5) { Text(name).font(.caption2.weight(.medium)).foregroundStyle(theme.muted).lineLimit(1).minimumScaleFactor(0.7); Text(Money.format(value)).monospacedDigit().contentTransition(.numericText(value: Double(value))).animation(motion, value: value).font(.system(size:17,weight:.heavy)).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.5) }.padding(9).frame(maxWidth:.infinity,alignment:.leading).background(theme.background,in:RoundedRectangle(cornerRadius:12)) }
    private var ringParts: [RingPart] {
        let t = totals
        if tracking { return [.init(id:"expenses",name:"Expenses",value:t.actualExpenses,color:theme.negative),.init(id:"upcoming",name:"Upcoming",value:t.scheduledExpenses,color:Color(hex:0xd7a1a0)),.init(id:"remaining",name:"Remaining",value:t.spendingLeft,color:Color(hex:0xbfb59a))].filter { $0.value > 0 } }
        var parts = t.rows.filter { $0.kind == .expense && $0.planned > 0 }.map { RingPart(id:$0.id,name:$0.name,value:$0.planned,color:palette[abs($0.colorIndex % palette.count)]) }
        parts += [.init(id:"savings",name:"Savings & investments",value:t.plannedSavings,color:Color(hex:0x55a06b)),.init(id:"free",name:"Unallocated",value:t.unallocated,color:Color(hex:0x2d6345))].filter { $0.value > 0 }; return parts
    }
    private var ringControl: some View {
        HStack(spacing: 2) {
            ForEach([false, true], id: \.self) { mode in
                Button {
                    withAnimation(motion) {
                        tracking = mode
                        selectedRing = nil
                    }
                } label: {
                    Label(mode ? "Tracking" : "Budget", systemImage: mode ? "chart.bar" : "chart.pie")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(tracking == mode ? theme.gold : theme.muted)
                        .frame(maxWidth: .infinity, minHeight: 32).contentShape(Rectangle())
                        .background {
                            SlidingHighlight(active: tracking == mode, namespace: ringIndicator, color: theme.surface)
                        }
                }.buttonStyle(BudgetPressStyle()).accessibilityAddTraits(tracking == mode ? .isSelected : [])
            }
        }.padding(.horizontal, 3).background(theme.background, in: Capsule())
            .frame(maxWidth: 240).frame(maxWidth: .infinity)
    }

    private func selectSlice(_ part: RingPart) {
        withAnimation(motion) { selectedRing = selectedRing == part.id ? nil : part.id }
    }

    private func sliceSummary(_ part: RingPart, share: Double) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Circle().fill(part.color).frame(width: 10, height: 10)
                Text(part.name).lineLimit(1)
                Spacer(minLength: 4)
                Text(Money.format(part.value)).lineLimit(1).minimumScaleFactor(0.7)
            }.font(.caption.bold())
            ProgressView(value: min(1, share)).tint(part.color)
            if share > 0 {
                Text(share.formatted(.percent.precision(.fractionLength(0))) +
                     (tracking ? " of spending budget" : " of planned income"))
                    .font(.caption2.bold()).foregroundStyle(theme.muted)
            }
        }
        .padding(12).frame(maxWidth: 230)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 16))
        .shadow(color: .black.opacity(0.16), radius: 10, y: 4)
        .allowsHitTesting(false)
    }

    private func wheel(_ parts: [RingPart], center: Int64, percent: String, income: Int64) -> some View {
        let geometry = BudgetWheel(amounts: parts.map(\.value), showIcons: !tracking)
        let selection = parts.first { $0.id == selectedRing }
        let share = income > 0 ? Double(selection?.value ?? 0) / Double(income) : 0
        let percentage = share.formatted(.percent.precision(.fractionLength(0)))
        return ZStack {
            if parts.isEmpty {
                Circle().stroke(theme.border, lineWidth: 26).frame(width: 150, height: 150)
            } else {
                Chart(parts) { part in
                    SectorMark(angle: .value(part.name, part.value),
                               innerRadius: .ratio(0.72), outerRadius: .ratio(selection?.id == part.id ? 1 : 0.94), angularInset: 1.1)
                        .cornerRadius(3)
                        .foregroundStyle(part.color)
                        .opacity(selection == nil || selection?.id == part.id ? 1 : 0.65)
                }
                .chartLegend(.hidden)
                .frame(width: 190, height: 190)
                .budgetReveal(.ring, trigger: key + String(tracking))
                .allowsHitTesting(false)

                ForEach(Array(parts.enumerated()), id: \.element.id) { index, part in
                    if let point = geometry.icons[index] {
                        Image(systemName: categoryIcon(part.name, kind: part.id == "free" || part.id == "savings" ? .savings : .expense))
                            .font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                            .frame(width: 32, height: 32).background(part.color, in: Circle())
                            .overlay(Circle().stroke(theme.surface, lineWidth: 2))
                            .scaleEffect(selection?.id == part.id && !reduceMotion ? 1.12 : 1)
                            .offset(x: point.x, y: point.y)
                    }
                }.allowsHitTesting(false)
            }
            VStack(spacing: 3) {
                Text(selection.map { income > 0 ? percentage : Money.format($0.value) } ?? (tracking ? Money.format(center) : percent))
                    .font(.system(size: tracking || selection != nil ? 24 : 32, weight: .heavy)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.45).frame(width: 110)
                    .contentTransition(.numericText())
                    .foregroundStyle(selection?.color ?? (center < 0 ? theme.negative : theme.positive))
                Text(selection?.name ?? (tracking ? "remaining" : "savings & free"))
                    .font(.caption2.weight(.semibold)).foregroundStyle(theme.muted)
                    .lineLimit(2).multilineTextAlignment(.center).frame(width: 104)
            }.allowsHitTesting(false)
        }
        .frame(width: geometry.radius * 2, height: geometry.radius * 2)
        .contentShape(Circle())
        .onTapGesture(coordinateSpace: .local) { point in
            switch geometry.hit(x: point.x - geometry.radius, y: point.y - geometry.radius) {
            case .sector(let index): selectSlice(parts[index])
            case .center:
                if selection != nil { withAnimation(motion) { selectedRing = nil } }
                else { showFlow = true }
            case nil: break
            }
        }
        .accessibilityRepresentation {
            VStack {
                Button("Money flow") { showFlow = true }
                    .accessibilityValue(tracking ? Money.format(center) : percent)
                ForEach(parts) { part in
                    Button(part.name) { selectSlice(part) }
                        .accessibilityValue(Money.format(part.value))
                        .accessibilityAddTraits(selection?.id == part.id ? .isSelected : [])
                }
            }
        }
        .frame(maxWidth: .infinity)
        .overlay(alignment: .top) {
            if let selection {
                sliceSummary(selection, share: share)
                    .id(selection.id)
                    .transition(reduceMotion ? .identity : .scale(scale: 0.92, anchor: .bottom).combined(with: .opacity))
            }
        }
        .animation(motion, value: center)
    }

    private var ring: some View {
        let parts = ringParts
        let summary = totals
        let center = tracking ? summary.spendingLeft : totals.plannedSavings + totals.unallocated
        return card {
            ringControl
            let income = tracking ? summary.spendingLimit : summary.plannedIncome
            let percent = !tracking && income > 0 ? (Double(center) / Double(income)).formatted(.percent.precision(.fractionLength(0))) : "—"
            wheel(parts, center: center, percent: percent, income: income)
            if !tracking && BudgetWheel(amounts: parts.map(\.value), showIcons: true).icons.count < parts.count {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(parts) { part in
                            Button { selectSlice(part) } label: {
                                Label(part.name, systemImage: categoryIcon(part.name, kind: part.id == "free" || part.id == "savings" ? .savings : .expense))
                                    .font(.caption.bold()).padding(.horizontal, 12).frame(minHeight: 44)
                                    .background(part.color.opacity(selectedRing == part.id ? 0.3 : 0.12), in: Capsule())
                            }.buttonStyle(BudgetPressStyle())
                        }
                    }
                }
            }
            if let part = parts.first(where: { $0.id == selectedRing }) {
                HStack {
                    if let row = summary.rows.first(where: { $0.id == part.id }) {
                        destinationButton("View group", "square.grid.2x2.fill", part.color) { detailGroup = row }
                    }
                    Button { withAnimation(motion) { selectedRing = nil } } label: {
                        Image(systemName: "xmark.circle.fill").font(.title2).frame(width: 44, height: 44)
                    }.accessibilityLabel("Close breakdown")
                }
                if part.id == "upcoming" {
                    occurrenceList(pending.filter { $0.kind == .expense })
                }
            }
            if tracking {
                LabeledContent(totals.plannedExpenses > 0 ? "Spending budget" : "Available after savings",
                               value: Money.format(totals.spendingLimit)).font(.subheadline.bold())

            }
            HStack(spacing: 7) {
                if tracking {
                    metric("Expenses", summary.actualExpenses, theme.negative)
                    metric("Upcoming", summary.scheduledExpenses, theme.negative)
                    metric("Remaining", summary.spendingLeft, summary.spendingLeft < 0 ? theme.negative : theme.positive)
                } else {
                    let spent = income > 0 ? (Double(summary.plannedExpenses) / Double(income)).formatted(.percent.precision(.fractionLength(0))) : "—"
                    metric("Expenses (\(spent))", summary.plannedExpenses, theme.negative)
                    metric("Savings & free (\(percent))", center, center < 0 ? theme.negative : theme.positive)
                }
            }
            if tracking {
                balanceStrip([(totals.actualExpenses, theme.negative), (totals.scheduledExpenses, theme.negative.opacity(0.45)),
                              (max(0, totals.spendingLeft), theme.border)], pendingIndex: 1)
            } else {
                balanceStrip([(totals.plannedExpenses, theme.negative), (max(0, center), theme.positive)])
            }
            if !tracking && totals.unallocated < 0 { Text("Overallocated by \(Money.format(-totals.unallocated))").font(.caption).foregroundStyle(theme.negative) }
        }
    }
    private func categoryIcon(_ name: String, kind: EntryKind) -> String {
        if name == "Housing" { return "house" }
        return CategoryCatalog.presets(for: kind).first {
            $0.categories.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame })
        }?.icon ?? (kind == .expense ? "square.grid.2x2" : "banknote")
    }

    private func groupRow(_ row: WorkspaceRow) -> some View {
        let color = palette[abs(row.colorIndex % palette.count)]
        let amount = tracking ? row.actual : row.planned
        let denominator = tracking ? row.planned : totals.plannedIncome
        let group = prefs.groups.first { $0.id == row.groupID }
        let fallbackIcon = categoryIcon(row.name, kind: row.kind)
        let icon = group?.icon.flatMap { GroupEditor.icons[$0] } ?? fallbackIcon
        return Button { detailGroup = row } label: {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 19, weight: .medium))
                    .foregroundStyle(color).frame(width: 39, height: 39)
                    .background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 7) {
                    Text(row.name).font(.subheadline.weight(.semibold))
                    ProgressView(value: denominator > 0 ? min(1, max(0, Double(amount) / Double(denominator))) : 0)
                        .tint(color).animation(motion, value: amount)
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 4) {
                    Text(Money.format(amount)).font(.subheadline.weight(.heavy))
                    if tracking {
                        Text("/ \(Money.format(row.planned))").font(.caption2).foregroundStyle(theme.muted)
                    }
                }.lineLimit(1).minimumScaleFactor(0.55)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(theme.muted)
            }.padding(.vertical, 6)
        }.buttonStyle(BudgetPressStyle())
    }
    private var budget: some View {
        VStack(alignment:.leading,spacing:16) {
            ring
            if tracking {
                refundReview
            } else {
                Button { quickPlan = true } label: {
                    Label(totals.plannedExpenses == 0 ? "Set up my budget" : "Edit monthly amounts", systemImage: "slider.horizontal.3")
                        .font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 44)
                        .background(theme.surface, in: RoundedRectangle(cornerRadius: 14))
                }
            }
            heading("Income", tracking ? totals.actualIncome : totals.plannedIncome)
            card {
                Button {
                    incomeInput = NSDecimalNumber(decimal: Decimal(prefs.plannedIncome(key)) / 100).stringValue
                    editingIncome = true
                } label: {
                    HStack {
                        Image(systemName: "wallet.bifold").foregroundStyle(theme.positive).frame(width: 39, height: 39)
                            .background(theme.positive.opacity(0.13), in: RoundedRectangle(cornerRadius: 10))
                        VStack(alignment: .leading) {
                            Text("Salary / income plan").font(.subheadline.weight(.semibold))
                            Text(prefs.salaryDay.map { "Every month, day \($0)" } ?? "Monthly planned income")
                                .font(.caption2).foregroundStyle(theme.muted)
                        }
                        Spacer()
                        Text(Money.format(prefs.plannedIncome(key))).font(.subheadline.weight(.bold))
                            .foregroundStyle(theme.positive)
                        Image(systemName: "chevron.right").font(.caption)
                    }
                }.buttonStyle(BudgetPressStyle())
                if tracking {
                    ForEach(monthly.filter { $0.kindRaw == EntryKind.income.rawValue }) { entry in
                        Button { editEntry = entry } label: { EntryRow(entry: entry) }.buttonStyle(BudgetPressStyle())
                    }
                    occurrenceList(pending.filter { $0.kind == .income })
                } else {
                    ForEach(rules.filter { $0.kindRaw == EntryKind.income.rawValue }) { rule in
                        Divider()
                        recurringRuleRow(rule)
                    }
                }
                Divider()
                destinationButton(tracking ? "Add income" : "Add recurring income", "plus", theme.positive) {
                    if tracking { openAdd(defaultDate, kind: .income) } else { openRule(.income) }
                }
            }
            heading("Spending by group", tracking ? totals.actualExpenses : totals.plannedExpenses)
            card {
                ForEach(totals.rows) { row in groupRow(row); Divider() }
                HStack { Image(systemName:"banknote").foregroundStyle(theme.positive).frame(width:39,height:39); VStack(alignment:.leading) { Text(tracking ? "Remaining" : "Unallocated").font(.subheadline.weight(.semibold)); Text(tracking ? "After recorded and scheduled expenses" : "Not assigned to a group").font(.caption2).foregroundStyle(theme.muted) }; Spacer(); Text(Money.format(tracking ? totals.spendingLeft : totals.unallocated)).font(.subheadline.weight(.heavy)).lineLimit(1).minimumScaleFactor(0.5) }.padding(8).background(theme.positive.opacity(0.1),in:RoundedRectangle(cornerRadius:12))
                BudgetAction("Add a group", "plus") {
                    editGroup = WorkspaceGroup(name: "", kind: .expense, categories: [], colorIndex: prefs.groups.count)
                }
            }
            destinationButton("Manage my groups", "square.grid.2x2", theme.gold) { showGroups = true }
            card {
                Button { showFlow = true } label: {
                    HStack {
                        Text("Where your money goes").font(.headline)
                        Spacer()
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                    }.frame(minHeight: 44).contentShape(Rectangle())
                }
                WorkspaceFlow(summary: totals, tracking: tracking, theme: theme)
            }
        }
    }
    @ViewBuilder private var refundReview: some View {
        let credits = monthly.filter { $0.kindRaw == EntryKind.expense.rawValue && $0.cents < 0 }
        if !credits.isEmpty {
            card {
                DisclosureGroup {
                    Text("These entries increase your remaining balance. Tap an entry to change it to a purchase.")
                        .font(.subheadline).foregroundStyle(theme.muted)
                    ForEach(credits) { entry in
                        Button { editEntry = entry } label: { EntryRow(entry: entry) }.buttonStyle(BudgetPressStyle())
                    }
                    if credits.contains(where: { $0.source == "csv" }) {
                        BudgetAction("Review CSV purchase sign", "plusminus") { showWallet = true }
                    }
                } label: {
                    LabeledContent("Refunds", value: "+" + Money.format(credits.reduce(Int64(0)) { $0 - $1.cents }))
                        .font(.subheadline.weight(.semibold))
                }
            }
        }
    }

    @State private var expandedDay = false

    private func balanceStrip(_ values: [(Int64, Color)], pendingIndex: Int? = nil) -> some View {
        let sum = max(1, values.reduce(0.0) { $0 + abs(Double($1.0)) })
        return GeometryReader { proxy in
            HStack(spacing: 0) {
                ForEach(values.indices, id: \.self) { i in
                    values[i].1.frame(width: proxy.size.width * abs(Double(values[i].0)) / sum)
                        .overlay {
                            if pendingIndex == i {
                                Canvas { context, size in
                                    var stripes = Path()
                                    for x in stride(from: -size.height, to: size.width, by: 11) {
                                        stripes.move(to: CGPoint(x: x, y: 0))
                                        stripes.addLine(to: CGPoint(x: x + size.height, y: size.height))
                                    }
                                    context.stroke(stripes, with: .color(.white.opacity(0.38)), lineWidth: 5)
                                }.clipped()
                            }
                        }
                }
            }.frame(maxWidth: .infinity, alignment: .leading).background(theme.border).clipShape(Capsule())
        }.frame(height: 22).accessibilityHidden(true)
    }

    private var calendarView: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                todayButton
                Spacer()
                BudgetSegments("Calendar", selection: $yearMode, options: [(false, "Month"), (true, "Year")], onColor: true)
                    .frame(maxWidth: 174)
            }.padding(.horizontal, 2).padding(.bottom, 12)
                .background(theme.deep.padding(.horizontal, -16).padding(.bottom, -36))
                .padding(.bottom, -18)
            if yearMode { yearView } else {
                let activity = calendarActivity
                calendarGrid(activity)
                    .id(key).transition(slide(monthForward))
                if expandedDay {
                    calendarDay(activity[period.calendar.startOfDay(for: selected)] ?? .init())
                        .id(selected).transition(reduceMotion ? .identity : .opacity.combined(with: .offset(y: 10)))
                }
                calendarSchedules
                upcomingCard
            }
        }
    }

    private var todayButton: some View {
        Button(action: showToday) {
            Text("Today").font(.subheadline.weight(.semibold)).foregroundStyle(Color.white).padding(.horizontal, 12)
                .frame(minHeight: 36).background(.white.opacity(0.17), in: Capsule())
        }.buttonStyle(BudgetPressStyle()).foregroundStyle(.white)
    }

    private var calendarActivity: [Date: CalendarDayActivity] {
        let calendar = period.calendar
        var activity: [Date: CalendarDayActivity] = [:]
        for entry in monthly {
            activity[calendar.startOfDay(for: entry.date), default: .init()].recorded.append(entry)
        }
        for item in pending {
            activity[calendar.startOfDay(for: item.date), default: .init()].scheduled.append(item)
        }
        return activity
    }

    private func calendarGrid(_ activity: [Date: CalendarDayActivity]) -> some View {
        let calendar = period.calendar
        let weekdays = calendar.veryShortStandaloneWeekdaySymbols
        let leadingDays = (calendar.component(.weekday, from: period.start) + 5) % 7
        return card {
            HStack(spacing: 5) {
                let accounts = book
                let cash = accounts.accounts.contains(where: \.cash)
                let value = cash ? accounts.total(cashOnly: true) : totals.net
                metric(cash ? "Cash" : "Recorded net", value, value < 0 ? theme.negative : theme.positive)
                metric("Upcoming", totals.upcoming, theme.negative)
                metric("Upcoming income", totals.upcomingIncome, theme.positive)
            }
            let accountBook = book
            let cashValue = accountBook.accounts.contains(where: \.cash) ? accountBook.total(cashOnly: true) : totals.net
            balanceStrip([(cashValue, cashValue < 0 ? theme.negative : theme.positive),
                          (totals.upcoming, theme.negative.opacity(0.45)), (totals.upcomingIncome, theme.positive.opacity(0.5))], pendingIndex: 1)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 0), spacing: 3), count: 7), spacing: 5) {
                ForEach(0..<7) { offset in
                    Text(weekdays[(offset + 1) % 7]).font(.caption2.weight(.semibold))
                        .foregroundStyle(theme.muted).accessibilityHidden(true)
                }
                ForEach(0..<leadingDays, id: \.self) { _ in Color.clear.frame(height: 50).accessibilityHidden(true) }
                ForEach(period.days, id: \.self) { day in
                    calendarCell(day, activity: activity[day] ?? .init())
                }
            }

        }
    }

    private func calendarDay(_ activity: CalendarDayActivity) -> some View {
        card {
            Text(selected.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                .font(.headline).accessibilityAddTraits(.isHeader)
            if !activity.isEmpty {
                calendarDayTotal("Day net incl. scheduled", cents: activity.recordedNet + activity.scheduledNet, icon: "equal.circle")
            }
            if activity.isEmpty {
                Text("No activity for this day.").font(.subheadline).foregroundStyle(theme.muted)
            }
            Button { choosingDayEntry = true } label: {
                Label("Add a transaction", systemImage: "plus")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, alignment: .leading).padding(13)
                    .background(theme.background, in: RoundedRectangle(cornerRadius: 12))
            }.buttonStyle(BudgetPressStyle())
            if !activity.recorded.isEmpty {
                calendarDayTotal("Recorded net", cents: activity.recordedNet, icon: "checkmark.circle.fill")
                ForEach(activity.recorded) { entry in
                    Button { editEntry = entry } label: { EntryRow(entry: entry) }.buttonStyle(BudgetPressStyle())
                }
            }
            if !activity.scheduled.isEmpty {
                calendarDayTotal("Scheduled net", cents: activity.scheduledNet, icon: "clock")
                occurrenceList(activity.scheduled)
            }
        }
    }

    private func calendarDayTotal(_ title: String, cents: Int64, icon: String) -> some View {
        LabeledContent {
            Text(Money.format(cents)).foregroundStyle(cents < 0 ? theme.negative : theme.positive)
        } label: {
            Label(title, systemImage: icon).foregroundStyle(theme.muted)
        }.font(.subheadline.weight(.semibold))
    }

    private var dayEntryChooser: some View {
        EditorPage(title: "Add to \(selected.formatted(.dateTime.day().month(.abbreviated)))", theme: theme,
                   close: { choosingDayEntry = false }, actionTitle: "Cancel", action: { choosingDayEntry = false }) {
            EditorPanel(theme: theme) {
                ForEach(EntryKind.allCases) { kind in
                    Button {
                        queuedDayKind = kind
                        choosingDayEntry = false
                    } label: {
                        HStack {
                            Label(kind.title, systemImage: kind == .expense ? "arrow.up.right" :
                                    kind == .income ? "arrow.down.right" :
                                    kind == .savings ? "banknote" : "chart.line.uptrend.xyaxis")
                                .font(.headline)
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption)
                        }.padding(.horizontal, 12).frame(minHeight: 48)
                            .background(theme.gold.opacity(0.09), in: RoundedRectangle(cornerRadius: 16))
                            .contentShape(Rectangle())
                    }.buttonStyle(BudgetPressStyle())
                }
            }
        }.presentationDetents([.medium, .large])
    }

    private func openDayEntry() {
        guard let kind = queuedDayKind else { return }
        queuedDayKind = nil
        openAdd(selected, kind: kind)
    }

    private func scheduleShortcut(_ kind: EntryKind, tint: Color) -> some View {
        Button { openRule(kind, start: selected) } label: {
            HStack(spacing: 5) {
                Image(systemName: "plus.circle.fill").font(.title3).accessibilityHidden(true)
                Text(kind == .expense ? "Recurring expense" : "Recurring income")
                    .font(.caption.bold()).minimumScaleFactor(0.82).multilineTextAlignment(.leading)
            }
            .foregroundStyle(tint).padding(.horizontal, 6).padding(.vertical, 7)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 18))
            .contentShape(Rectangle())
        }
    }

    private var calendarSchedules: some View {
        card {
            HStack {
                scheduleShortcut(.expense, tint: theme.negative)
                scheduleShortcut(.income, tint: theme.positive)
                Button { accountAction = .transfer } label: {
                    Image(systemName: "arrow.left.arrow.right").frame(width: 44, height: 44)
                        .foregroundStyle(.white).background(theme.gold, in: Circle())
                }.accessibilityLabel("Transfer")
            }.font(.subheadline.bold()).buttonStyle(BudgetPressStyle()).frame(minHeight: 44)
            Divider()
            recurringRuleSection(.expense, title: "Recurring expenses", addTitle: "Add recurring expense",
                                 icon: "arrow.up.right.circle")
            Divider()
            recurringRuleSection(.income, title: "Recurring income", addTitle: "Add recurring income",
                                 icon: "arrow.down.left.circle")
            Divider()
            recurringRuleSection(.savings, title: "Recurring savings", addTitle: "Add recurring savings",
                                 icon: "banknote")
            Divider()
            recurringRuleSection(.investment, title: "Recurring investments", addTitle: "Add recurring investment",
                                 icon: "chart.line.uptrend.xyaxis")
        }
    }

    private func recurringRuleSection(_ kind: EntryKind, title: String, addTitle: String, icon: String) -> some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(rules.filter { $0.kindRaw == kind.rawValue }) { rule in
                    recurringRuleRow(rule)
                    Divider()
                }
                BudgetAction(addTitle, "plus") { openRule(kind, start: selected) }
                    .font(.subheadline.weight(.semibold))
            }.padding(.top, 9)
        } label: {
            Label(title, systemImage: icon).font(.subheadline.weight(.semibold))
        }
    }

    private func recurringRuleRow(_ rule: RecurringRule) -> some View {
        VStack(spacing: 4) {
            Button { editingRule = rule } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(rule.name).font(.subheadline.weight(.semibold))
                        Text(rule.pattern.active ? "\(rule.pattern.frequency.title) · \(rule.category)" : "Paused · \(rule.category)")
                            .font(.caption).foregroundStyle(theme.muted)
                    }
                    Spacer()
                    Text(Money.format(rule.cents)).font(.subheadline.weight(.bold))
                        .foregroundStyle(rule.kindRaw == EntryKind.income.rawValue ? theme.positive : theme.ink)
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(theme.muted)
                }.padding(.vertical, 4)
            }.buttonStyle(BudgetPressStyle())
            HStack {
                BudgetAction(rule.pattern.active ? "Pause" : "Resume", rule.pattern.active ? "pause.circle" : "play.circle") {
                    toggleSchedule(rule)
                }.foregroundStyle(theme.gold)
                Spacer()
                Button(role: .destructive) { deletingRule = rule } label: {
                    Image(systemName: "trash").frame(width: 46, height: 44).background(theme.negative.opacity(0.12), in: Circle())
                }.accessibilityLabel("Delete schedule")
            }.font(.subheadline.weight(.medium))
        }
    }

    private func toggleSchedule(_ rule: RecurringRule) {
        var pattern = rule.pattern
        pattern.active.toggle()
        do {
            rule.patternData = try JSONEncoder().encode(pattern)
            save()
        } catch { message = error.localizedDescription }
    }

    private func calendarCell(_ day: Date, activity: CalendarDayActivity) -> some View {
        let calendar = period.calendar
        let active = expandedDay && calendar.isDate(day, inSameDayAs: selected)
        let today = calendar.isDateInToday(day)
        let net = activity.recordedNet + activity.scheduledNet
        let tint = activity.isEmpty ? theme.gold : net < 0 ? theme.negative : theme.positive
        return Button {
            withAnimation(motion) {
                expandedDay = !active || !expandedDay
                selectedDay = day
            }
        } label: {
            VStack(spacing: 2) {
                Text(day.formatted(.dateTime.day())).font(.caption.weight(today ? .heavy : .semibold))
                    .foregroundStyle(active ? Color.white : today ? theme.gold : theme.ink)
                if !activity.isEmpty {
                    let category = activity.recorded.first?.category ?? activity.scheduled.first?.category ?? ""
                    let kind = activity.recorded.first.flatMap { EntryKind(rawValue: $0.kindRaw) } ?? activity.scheduled.first?.kind ?? .expense
                    Image(systemName: categoryIcon(category, kind: kind))
                        .font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 19, height: 18)
                        .background(kind == .income ? theme.deep : Color.teal, in: RoundedRectangle(cornerRadius: 5))
                    Text(Money.format(net)).font(.system(size: 9, weight: .semibold))
                        .lineLimit(1).minimumScaleFactor(0.55)
                        .foregroundStyle(active ? Color.white : tint)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(active ? tint : activity.isEmpty ? theme.border.opacity(0.26) : tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(today ? theme.gold : Color.clear, lineWidth: 1.5) }
            .overlay(alignment: .topTrailing) {
                if !activity.scheduled.isEmpty {
                    let late = day < calendar.startOfDay(for: Date())
                    Circle().fill(late ? theme.negative : theme.gold)
                        .frame(width: 7, height: 7).overlay(Circle().stroke(.white, lineWidth: 1)).padding(2)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(BudgetPressStyle(minimumWidth: 0))
        .accessibilityLabel(day.formatted(.dateTime.weekday(.wide).day().month(.wide).year()))
        .accessibilityIdentifier("calendar.day.\(calendar.component(.day, from: day))")
        .accessibilityValue(activity.isEmpty ? "No activity" :
            "Recorded \(Money.format(activity.recordedNet)), scheduled \(Money.format(activity.scheduledNet))")
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var yearView: some View {
        let calendar = period.calendar
        let first = calendar.dateInterval(of: .year, for: month)?.start ?? month
        let start = WorkspacePeriod(month: first, startDay: startDay).start
        let end = calendar.date(byAdding: .year, value: 1, to: start) ?? start
        let records = entries.filter { $0.date >= start && $0.date < end }
        let income = records.filter { $0.kindRaw == "income" }.reduce(Int64(0)) { $0 + $1.cents }
        let net = CalendarDayActivity(recorded: records).recordedNet
        return card {
            HStack {
                metric("Spent", income - net, theme.negative)
                metric("Income", income, theme.positive)
                metric(net < 0 ? "Overspent" : "Net", abs(net), net < 0 ? theme.negative : theme.positive)
            }
            balanceStrip([(income - net, theme.negative), (income, theme.positive)])
            ForEach(1...12, id: \.self) { index in
                let calendar = period.calendar
                if let date = calendar.date(from: DateComponents(year: calendar.component(.year, from: month), month: index, day: 1)) {
                    let window = WorkspacePeriod(month: date, startDay: startDay)
                    let rows = entries.filter { window.contains($0.date) }
                    let net = CalendarDayActivity(recorded: rows).recordedNet
                    Button {
                        selectPeriod(date)
                        yearMode = false
                    } label: {
                        HStack {
                            Text(date.formatted(.dateTime.month(.abbreviated))).frame(width: 40, alignment: .leading)
                            let received = rows.filter { $0.kindRaw == "income" }.reduce(Int64(0)) { $0 + $1.cents }
                            balanceStrip([(received - net, theme.negative), (received, theme.positive)])
                                .frame(maxWidth: .infinity).scaleEffect(x: 1, y: 0.48)
                            Text(Money.format(net)).bold().foregroundStyle(net < 0 ? theme.negative : theme.positive)
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(theme.muted)
                        }.padding(.horizontal, 10).frame(minHeight: 48)
                            .background(theme.gold.opacity(0.07), in: RoundedRectangle(cornerRadius: 14))
                            .contentShape(Rectangle())
                    }.buttonStyle(BudgetPressStyle())
                    if index < 12 { Divider() }
                }
            }
        }
    }
    private func forecastPoints(_ accounts: AccountBook) -> [ForecastPoint] {
        if accounts.accounts.contains(where: \.cash) {
            return accounts.cashForecast(period: period, pending: pending).map {
                ForecastPoint(date: $0.date, value: $0.cents)
            }
        }
        let calendar = Calendar.current
        var amounts: [Date: Int64] = [:]
        for entry in monthly {
            let day = calendar.startOfDay(for: entry.date)
            amounts[day, default: 0] += entry.kindRaw == "income" ? entry.cents : -entry.cents
        }
        for item in pending {
            amounts[calendar.startOfDay(for: item.date), default: 0] += item.kind == .income ? item.cents : -item.cents
        }
        var running: Int64 = 0
        return period.days.map { day in
            running += amounts[day, default: 0]
            return ForecastPoint(date: day, value: running)
        }
    }

    private var forecast: some View {
        let accounts = book
        let cash = accounts.accounts.contains(where: \.cash)
        let points = forecastPoints(accounts)
        let actual = cash ? accounts.total(cashOnly: true) : totals.net
        let end = points.last?.value ?? 0
        return VStack(alignment: .leading, spacing: 14) {
            card {
                Label("Cash forecast", systemImage: "banknote").font(.headline).frame(maxWidth: .infinity)
                HStack(spacing: 5) {
                    metric(cash ? "Cash today" : "Recorded net", actual, actual < 0 ? theme.negative : theme.positive)
                    metric("End of period", end, end < 0 ? theme.negative : theme.positive)
                    metric("Change", end - actual, theme.muted)
                }
                BudgetBars(points: points, title: "Net cash flow", unit: .day, theme: theme,
                           income: false, forecast: true)
                if let low = points.first(where: { $0.value < 0 && $0.date >= Calendar.current.startOfDay(for: Date()) }) {
                    Label("Negative balance on \(low.date.formatted(.dateTime.day().month())) · \(Money.format(low.value))", systemImage: "exclamationmark.triangle")
                        .font(.subheadline.bold()).foregroundStyle(theme.negative)
                        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                        .background(theme.negative.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
                }
                Text(cash ? "Cash includes assigned transactions. Overdue payments stay in Activity until confirmed." : "Monthly net cash flow from zero. Recorded and unconfirmed scheduled payments are included once.")
                    .font(.caption).foregroundStyle(theme.muted)
            }
            if cash {
                card {
                    Text("Upcoming").font(.headline)
                    let upcoming = pending.filter { $0.date >= Calendar.current.startOfDay(for: Date()) }
                    if upcoming.isEmpty { Text("No upcoming payments.").foregroundStyle(theme.muted) }
                    occurrenceList(upcoming)
                }
            } else { upcomingCard }
        }
    }

    private var upcomingCard: some View {
        card {
            Text("Upcoming this period").font(.headline)
            if pending.isEmpty { Text("No scheduled payments.").foregroundStyle(theme.muted).font(.subheadline) }
            occurrenceList(pending)
        }
    }

    private func occurrenceList(_ items: [WorkspaceOccurrence]) -> some View {
        ScheduledOccurrenceList(items: items, theme: theme, categoryHistory: { categoryHistory }) { item in
            rules.first { $0.occurrence(on: item.date, calendar: period.calendar)?.id == item.id }
        }
    }

    private func quickAction(_ label: String, _ icon: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.title2.bold()).foregroundStyle(color)
                    .frame(width: 52, height: 52)
                    .background(LinearGradient(colors: [theme.surface, color.opacity(0.22)],
                                               startPoint: .topLeading, endPoint: .bottomTrailing), in: Circle())
                    .overlay(Circle().stroke(.white.opacity(0.7), lineWidth: 1.5))
                    .shadow(color: color.opacity(0.23), radius: 7, y: 5)
                Text(label).font(.subheadline.weight(.medium)).foregroundStyle(theme.ink)
            }.frame(maxWidth: .infinity)
        }.buttonStyle(BudgetPressStyle())
    }

    private func matchingTransfers(_ accounts: AccountBook, range: Range<Date>) -> [AccountBook.Transfer] {
        guard (activityType.isEmpty || activityType == "transfer"), !activityScope.active, !refundsOnly else { return [] }
        return accounts.transfers.filter {
            range.contains($0.date) && (search.isEmpty || $0.route.localizedStandardContains(search)) &&
                (accountFilter.isEmpty || accountFilter == $0.from || accountFilter == $0.to)
        }.sorted { $0.date > $1.date }
    }

    @ViewBuilder private func transferHistory(_ rows: [AccountBook.Transfer]) -> some View {
        if !rows.isEmpty {
            heading("Transfers")
            card {
                ForEach(rows) { row in
                    HStack {
                        Image(systemName: "arrow.left.arrow.right").foregroundStyle(theme.gold)
                        VStack(alignment: .leading) {
                            Text(row.route).font(.subheadline.bold())
                            Text(row.date, style: .date).font(.caption).foregroundStyle(theme.muted)
                        }
                        Spacer()
                        Text(Money.format(row.cents)).monospacedDigit()
                    }
                }
            }
        }
    }

    @ViewBuilder private var scheduledActivity: some View {
        let today = Calendar.current.startOfDay(for: Date())
        let matches = pending.filter {
            search.isEmpty || $0.name.localizedStandardContains(search) || $0.category.localizedStandardContains(search)
        }
        let due = matches.filter { $0.date < today }
        let later = matches.filter { $0.date >= today }
        if !due.isEmpty {
            Text("TO VALIDATE").font(.caption.bold()).foregroundStyle(theme.negative)
            occurrenceList(due)
        }
        if !later.isEmpty {
            Text("UPCOMING").font(.caption.bold()).foregroundStyle(theme.muted)
            occurrenceList(later)
        }
    }

    private func transactionCountLabel(_ count: Int) -> String {
        count == 1 ? "Show 1 transaction" : "Show \(count) transactions"
    }

    private var activityTypeButtons: some View {
        let kinds: [(String, String, String, Color)] = [
            ("income", "Income", "arrow.down.right", theme.positive),
            ("expense", "Expense", "arrow.up.right", theme.negative),
            ("transfer", "Transfer", "arrow.left.arrow.right", theme.gold),
            ("savings", "Savings", "banknote", theme.positive),
            ("investment", "Investment", "chart.line.uptrend.xyaxis", .teal),
            ("", "All", "square.grid.2x2", theme.deep)
        ]
        return LazyVGrid(columns: [.init(.adaptive(minimum: 94), spacing: 8)], spacing: 8) {
            ForEach(kinds, id: \.0) { key, title, icon, color in
                let active = key == activityType
                Button { withAnimation(motion) { activityType = active ? "" : key } } label: {
                    HStack(spacing: 4) {
                        Image(systemName: active ? "checkmark" : icon).accessibilityHidden(true)
                        Text(title).minimumScaleFactor(0.8)
                    }.font(.caption.bold()).foregroundStyle(active ? Color.white : color)
                        .padding(.horizontal, 3).frame(maxWidth: .infinity, minHeight: 46)
                        .background(active ? color : color.opacity(0.09), in: RoundedRectangle(cornerRadius: 14))
                        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(color.opacity(0.22)).allowsHitTesting(false) }
                        .contentShape(Rectangle())
                }.buttonStyle(BudgetPressStyle()).accessibilityAddTraits(active ? .isSelected : [])
            }
        }
    }

    private var activity: some View {
        let accounts = book
        let range = activityRange
        let current = entries.filter { range.contains($0.date) }
        let groups = prefs.groups
        let transfers = matchingTransfers(accounts, range: range)
        let categories = Set(current.flatMap { $0.value.filterCategories }).sorted()
        let filtered = current.filter { entry in
            activityScope.filtered(entry.value, groups: groups) != nil &&
            (activityType.isEmpty || entry.kindRaw == activityType) &&
            (accountFilter.isEmpty || entry.account == accountFilter) &&
            (!refundsOnly || (entry.kindRaw == "expense" && entry.cents < 0)) &&
            (search.isEmpty || ([entry.merchant, entry.category, entry.notes ?? ""] + entry.value.filterCategories).contains { $0.localizedCaseInsensitiveContains(search) })
        }
        let uncategorized = filtered.filter { $0.needsCategory }
        func total(_ kind: EntryKind) -> Int64 {
            filtered.filter { $0.kindRaw == kind.rawValue }.reduce(0) { $0 + (activityScope.filtered($1.value, groups: groups)?.cents ?? 0) }
        }
        return VStack(alignment: .leading, spacing: 14) {
            AccountCards(book: accounts, theme: theme) { accountAction = $0 }
            HStack {
                quickAction("Expense", "arrow.up.right", theme.negative) { openAdd(defaultDate) }
                quickAction("Income", "arrow.down.right", theme.positive) { openAdd(defaultDate, kind: .income) }
                quickAction("Transfer", "arrow.left.arrow.right", theme.gold) {
                    accountAction = .transfer
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Transactions").font(.title2.bold())
                    Spacer()
                    Button {
                        withAnimation(motion) { searching.toggle() }
                        if !searching { search = "" }
                    } label: {
                        Image(systemName: searching ? "xmark" : "magnifyingglass").frame(width: 44, height: 44)
                            .background(theme.background, in: Circle())
                    }.accessibilityLabel("Search transactions")
                    Button { withAnimation(motion) { showActivityFilters.toggle() } } label: {
                        Image(systemName: "slider.horizontal.3").frame(width: 44, height: 44)
                            .background(theme.background, in: Circle())
                    }.accessibilityLabel("Filters and period")
                }
                if searching {
                    TextField("Search transactions", text: $search).focused($searchFocused)
                        .onAppear { searchFocused = true }
                }
                if activityType.isEmpty && !activityScope.active && accountFilter.isEmpty && !refundsOnly && activityStart == nil && activityEnd == nil {
                    scheduledActivity
                } else {
                    BudgetAction("Clear filters and show scheduled payments", "line.3.horizontal.decrease.circle") {
                        clearFilters()
                    }
                }
                if !uncategorized.isEmpty && activityType != "transfer" {
                    Button { reviewingCategories = true } label: {
                        EditorPanel(theme: theme) {
                            HStack {
                                Label("Categorize expenses (\(uncategorized.count))", systemImage: "tag")
                                    .font(.subheadline.weight(.semibold))
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(theme.muted)
                            }
                        }
                    }.buttonStyle(BudgetPressStyle())
                }

                transferHistory(transfers)
                if !filtered.isEmpty { Text("RECORDED").font(.caption.bold()).foregroundStyle(theme.muted) }
                if filtered.isEmpty && transfers.isEmpty { Text("No transactions").foregroundStyle(theme.muted) }
                if !filtered.isEmpty {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(filtered) { entry in
                            ActivityTransactionRow(entry: entry, filter: activityScope.category,
                                                   filteredAmount: activityScope.filtered(entry.value, groups: groups)?.cents, tint: theme.gold,
                                                   edit: { editEntry = entry },
                                                   repeatPayment: { repeatEntry = entry.value })
                        }
                    }
                    .padding(14).background(theme.surface, in: RoundedRectangle(cornerRadius: 20))
                }
                destinationButton("Apple Pay & imports", "square.and.arrow.down", theme.gold) { showWallet = true }
                destinationButton("Reimbursements", "arrow.uturn.backward", .teal) { planningSection = .debts }
            }.padding(16).background(theme.surface, in: RoundedRectangle(cornerRadius: 28)).padding(.horizontal, -14)
        }
        .sheet(isPresented: $showActivityFilters) {
            EditorPage(title: "Filters", theme: theme, close: { showActivityFilters = false },
                       actionTitle: transactionCountLabel(filtered.count + transfers.count), action: { showActivityFilters = false }) {
                Text("Type").font(.headline)
                activityTypeButtons
                    .onChange(of: activityType) { _, kind in
                        if kind == "transfer" { activityScope = LedgerScope() }
                        if !kind.isEmpty && kind != "expense" { refundsOnly = false }
                    }
                BudgetChoice(title: "Account", selection: $accountFilter,
                             options: [("", "All accounts")] + accounts.accounts.map { ($0.id, $0.name) },
                             icon: "building.columns")
                if activityType.isEmpty || activityType == "expense" {
                    BudgetSegments("Status", selection: $refundsOnly, options: [(false, "All"), (true, "Refunded")])
                }
                Text("Period").font(.headline)
                monthControl()
                BudgetDateField(title: "Start date", selection: Binding(
                    get: { range.lowerBound }, set: { date in
                        activityStart = date
                        if date >= range.upperBound { activityEnd = date }
                    }))
                BudgetDateField(title: "End date", selection: Binding(
                    get: { range.upperBound.addingTimeInterval(-1) }, set: { date in
                        activityEnd = date
                        if date < range.lowerBound { activityStart = date }
                    }))
                if activityType != "transfer" {
                    BudgetChoice(title: "Group", selection: $activityScope.groupID,
                                 options: [("", "All groups")] + groups.map { ($0.id.uuidString, $0.name) })
                    BudgetChoice(title: "Category", selection: $activityScope.category,
                                 options: [("", "All categories")] + categories.map { ($0, $0) })
                    HStack {
                        metric("Income", total(.income), theme.positive)
                        metric("Expenses", total(.expense), theme.negative)
                    }
                }
                BudgetAction("Clear all", "arrow.counterclockwise", action: clearFilters).frame(maxWidth: .infinity)
            }
        }
        .sheet(isPresented: $reviewingCategories) {
            CategoryReview(entries: uncategorized, categoryNames: categoryHistory[.expense] ?? [], theme: theme)
        }
    }

    private var goals: some View {
        VStack(alignment: .leading, spacing: 16) {
            PlanningView(section: goalPage, embedded: true, netWorth: book.total(),
                         monthlyIncome: totals.plannedIncome, monthlyExpenses: totals.plannedExpenses)
                .id(goalPage).transition(reduceMotion ? .identity : .opacity)
            if goalPage == .goals {
                heading("Savings & investments")
                card {
                    ForEach(totals.rows.filter { $0.kind != .expense }) { groupRow($0) }
                    BudgetAction("Add a savings group", "plus") {
                        editGroup = WorkspaceGroup(name: "", kind: .savings, categories: [], colorIndex: 5)
                    }
                    destinationButton("Wishlist", "heart.fill", theme.gold) { planningSection = .wishlist }
                }
            }
        }
    }

    @State private var statsSelection: Date?

    private var statsStart: Date {
        let cal = period.calendar
        switch statsRange {
        case "7 days":
            let weekday = cal.component(.weekday, from: statsAnchor)
            return cal.date(byAdding: .day, value: -((weekday + 5) % 7), to: cal.startOfDay(for: statsAnchor)) ?? statsAnchor
        case "1Y": return cal.dateInterval(of: .year, for: statsAnchor)?.start ?? statsAnchor
        case "All": return min(entries.last?.date ?? Date(), Date())
        default: return period.start
        }
    }

    private var statsEnd: Date {
        let cal = period.calendar
        switch statsRange {
        case "7 days": return cal.date(byAdding: .day, value: 7, to: statsStart) ?? statsStart
        case "1Y": return cal.date(byAdding: .year, value: 1, to: statsStart) ?? statsStart
        case "All": return cal.date(byAdding: .day, value: 1, to: max(entries.first?.date ?? Date(), Date())) ?? Date()
        default: return period.end
        }
    }

    private func shiftStats(_ direction: Int) {
        if statsRange == "1M" { shift(direction) }
        else if statsRange != "All" {
            let unit: Calendar.Component = statsRange == "1Y" ? .year : .weekOfYear
            statsAnchor = period.calendar.date(byAdding: unit, value: direction, to: statsAnchor) ?? statsAnchor
        }
        statsSelection = nil
    }

    private var statsNavigation: some View {
        let last = statsEnd.addingTimeInterval(-1)
        return Group {
            if statsRange == "1M" {
                monthControl(light: true)
            } else if statsRange == "1Y" {
                HStack(spacing: 3) {
                    ForEach(-1...1, id: \.self) { offset in
                        let date = period.calendar.date(byAdding: .year, value: offset, to: statsAnchor) ?? statsAnchor
                        if offset == 0 {
                            Text(date.formatted(.dateTime.year())).font(.title3.bold()).frame(maxWidth: .infinity)
                        } else {
                            Button { shiftStats(offset) } label: {
                                Text(date.formatted(.dateTime.year())).font(.subheadline.bold()).foregroundStyle(.white)
                                    .frame(maxWidth: .infinity, minHeight: 34)
                                    .background(.white.opacity(0.14), in: Capsule())
                                    .frame(minHeight: 44).contentShape(Rectangle())
                            }.buttonStyle(BudgetPressStyle())
                        }
                    }
                }
            } else if statsRange == "All" {
                Text("All time").font(.title3.bold()).frame(maxWidth: .infinity)
            } else {
                HStack {
                    Button { shiftStats(-1) } label: { Image(systemName: "chevron.left") }.accessibilityLabel("Previous period")
                    Text((statsStart..<last).formatted(.interval.day().month(.abbreviated)))
                        .font(.title3.bold()).frame(maxWidth: .infinity)
                    Button { shiftStats(1) } label: { Image(systemName: "chevron.right") }.accessibilityLabel("Next period")
                }.foregroundStyle(.white).buttonStyle(BudgetPressStyle())
            }
        }.contentShape(Rectangle())
            .simultaneousGesture(swipe { shiftStats($0) })
            .onChange(of: statsRange) { _, _ in statsSelection = nil }
            .onChange(of: statsScope) { _, _ in statsSelection = nil }
            .onChange(of: statsIncome) { _, _ in statsSelection = nil; statsScope = LedgerScope() }
    }

    @State private var statsGrouped = true

    private var tripsForStats: [[String: String]] {
        guard let data = documents.first?.document, let backup = try? FinanceBackup(data: data) else { return [] }
        return backup.tripFilters
    }

    private func statsFilters(groups: [WorkspaceGroup], trips: [[String: String]], categories: [String], count: Int) -> some View {
        EditorPage(title: "Filter", theme: theme, close: { showStatsFilters = false },
                   actionTitle: transactionCountLabel(count), action: { showStatsFilters = false }) {
            if !statsIncome {
                if !trips.isEmpty {
                    Toggle("Trips only", isOn: $statsScope.tripsOnly)
                    if statsScope.tripsOnly {
                        BudgetChoice(title: "Trip", selection: $statsScope.tripID,
                                     options: [("", "All trips")] + trips.compactMap { trip in
                                         guard let id = trip["id"] else { return nil }
                                         return (id, trip["name"] ?? "Trip")
                                     })
                    }
                }
                BudgetChoice(title: "Group", selection: $statsScope.groupID,
                             options: [("", "All groups")] + groups.filter { $0.kind == .expense }.map { ($0.id.uuidString, $0.name) })
            }
            BudgetChoice(title: "Category", selection: $statsScope.category,
                         options: [("", "All categories")] + categories.map { ($0, $0) })
            BudgetAction("Clear all", "arrow.counterclockwise") { statsScope = LedgerScope() }.frame(maxWidth: .infinity)
        }.presentationDetents([.medium, .large])
    }

    private func comparison(start: Date, total: Int64, groups: [WorkspaceGroup], trips: [[String: String]]) -> some View {
        let previous: Date
        let cal = period.calendar
        switch statsRange {
        case "7 days": previous = cal.date(byAdding: .day, value: -7, to: start) ?? start
        case "1Y": previous = cal.date(byAdding: .year, value: -1, to: start) ?? start
        default:
            let priorMonth = cal.date(byAdding: .month, value: -1, to: month) ?? month
            previous = WorkspacePeriod(month: priorMonth, startDay: startDay, calendar: cal).start
        }
        let prior = entries.filter {
            $0.kindRaw == (statsIncome ? "income" : "expense") && $0.date >= previous && $0.date < start
        }.reduce(Int64(0)) { $0 + (statsScope.filtered($1.value, groups: groups, trips: trips)?.cents ?? 0) }
        let change = total - prior
        let label = statsRange == "1Y" ? previous.formatted(.dateTime.year()) :
            statsRange == "1M" && startDay == 1 ? previous.formatted(.dateTime.month(.wide)) : "previous period"
        return HStack {
            Image(systemName: change == 0 ? "equal" : change > 0 ? "arrow.up.right" : "arrow.down.right")
                .frame(width: 32, height: 32).background(.quaternary, in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(Money.format(abs(change))).contentTransition(.numericText())
                Text("vs " + label).font(.caption).foregroundStyle(theme.muted)
            }
        }.font(.subheadline.bold()).foregroundStyle(change == 0 ? theme.muted :
            ((change > 0) == statsIncome ? theme.positive : theme.negative))
    }

    private func destinationButton(_ title: String, _ icon: String, _ tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.headline).foregroundStyle(.white)
                    .frame(width: 36, height: 36).background(tint, in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityHidden(true)
                Text(title).font(.headline).foregroundStyle(theme.ink)
                Spacer()
                Image(systemName: "chevron.right").font(.subheadline.bold()).foregroundStyle(theme.muted)
                    .accessibilityHidden(true)
            }
            .padding(.leading, 10).padding(.trailing, 16).padding(.vertical, 10)
            .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 18))
            .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(tint.opacity(0.25)).allowsHitTesting(false) }
            .contentShape(Rectangle())
        }.buttonStyle(BudgetPressStyle())
    }

    private var emptyStats: some View {
        let color = statsIncome ? theme.positive : theme.negative
        let periodName = statsRange == "1M" ? "month" : statsRange == "1Y" ? "year" : "week"
        let suffix = statsRange == "All" ? " yet" : " this " + periodName
        return VStack(spacing: 16) {
            ZStack(alignment: .bottom) {
                HStack(alignment: .bottom, spacing: 8) {
                    ForEach([20, 46, 32, 58, 42, 24, 50, 28], id: \.self) { height in
                        RoundedRectangle(cornerRadius: 5).fill(color.opacity(0.11))
                            .frame(width: 19, height: CGFloat(height))
                    }
                }
                Image(systemName: statsIncome ? "banknote" : "receipt")
                    .font(.system(size: 48, weight: .light)).foregroundStyle(color)
                    .frame(width: 88, height: 88).background(theme.surface, in: Circle())
                    .rotationEffect(.degrees(-8))
            }.accessibilityHidden(true)
            Text((statsIncome ? "No income" : "No expenses") + suffix).font(.headline)
                .accessibilityIdentifier("stats.empty")
        }.frame(maxWidth: .infinity, minHeight: 196)
    }

    private var stats: some View {
        let calendar = period.calendar
        let start = statsStart
        let end = statsEnd
        let groups = prefs.groups
        let trips = tripsForStats
        let candidates = entries.filter { entry in
            guard entry.kindRaw == (statsIncome ? "income" : "expense") else { return false }
            return entry.date >= start && entry.date < end
        }
        let spending = candidates.compactMap { statsScope.filtered($0.value, groups: groups, trips: trips) }
        let unit: Calendar.Component = statsRange == "1Y" || statsRange == "All" ? .month : .day
        let buckets = Dictionary(grouping: spending) { calendar.dateInterval(of: unit, for: $0.date)?.start ?? $0.date }
        let dates: [Date]
        switch statsRange {
        case "7 days": dates = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
        case "1M": dates = period.days
        case "1Y": dates = (0..<12).compactMap { calendar.date(byAdding: .month, value: $0, to: start) }
        default: dates = buckets.keys.sorted()
        }
        let bars = dates.map { day in
            ForecastPoint(date: day, value: (buckets[day] ?? []).reduce(Int64(0)) { $0 + $1.cents })
        }
        let detailDate = statsSelection.flatMap { buckets[$0] == nil ? nil : $0 } ?? buckets.keys.max()
        let contributions = spending.flatMap { value -> [ExpenseSplit] in
            return statsIncome ? [ExpenseSplit(category: value.category, subcategory: "", cents: value.cents)] : value.expenseContributions
        }
        let categories = Dictionary(grouping: contributions) { part -> String in
            if statsGrouped && !statsIncome {
                return groups.first { $0.matches(.expense, part.category) }?.name ?? "Ungrouped"
            }
            return part.category.isEmpty ? "Uncategorized" : part.category
        }
            .map { CategoryTotal(name: $0.key.isEmpty ? "Uncategorized" : $0.key, cents: $0.value.reduce(0) { $0 + $1.cents }) }
            .sorted { $0.cents > $1.cents }
        let positive = categories.filter { $0.cents > 0 }
        let merchants = Dictionary(grouping: spending, by: \.merchant).map {
            CategoryTotal(name: $0.key, cents: $0.value.reduce(0) { $0 + $1.cents })
        }.sorted { $0.cents > $1.cents }
        let sum = spending.reduce(Int64(0)) { $0 + $1.cents }
        let count = unit == .month
            ? LedgerScope.elapsedMonths(from: start, until: end, today: Date(), calendar: calendar)
            : LedgerScope.elapsedDays(from: start, until: end, today: Date(), calendar: calendar)
        let average = Int64((Double(sum) / Double(count)).rounded())
        return VStack(alignment: .leading, spacing: 14) {
            card {
                HStack {
                    BudgetSegments("Measure", selection: $statsIncome, options: [(false, "Expense"), (true, "Income")],
                                   activeColor: statsIncome ? theme.positive : theme.negative)
                    Button { showStatsFilters = true } label: {
                        Image(systemName: "slider.horizontal.3").frame(width: 44, height: 44)
                            .background(statsScope.active ? theme.gold.opacity(0.23) : theme.background, in: Circle())
                    }.accessibilityLabel("Filter statistics")
                }
                .sheet(isPresented: $showStatsFilters) {
                    statsFilters(groups: groups, trips: trips,
                                 categories: Set(candidates.flatMap { $0.value.filterCategories }).sorted(), count: spending.count)
                }
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        StatsAmount(sum).font(.title.bold()).minimumScaleFactor(0.6).lineLimit(1)
                            .animation(reduceMotion ? nil : .easeInOut(duration: 0.52), value: sum)
                            .accessibilityIdentifier("stats.total")
                        if statsRange == "1Y" {
                            Text(start.formatted(.dateTime.year())).font(.caption).foregroundStyle(theme.muted)
                        } else if statsRange == "1M" {
                            Text(startDay == 1 ? month.formatted(.dateTime.month(.wide).year()) :
                                 (start..<end.addingTimeInterval(-1)).formatted(.interval.day().month(.abbreviated)))
                                .font(.caption).foregroundStyle(theme.muted)
                        }
                    }
                    Spacer()
                    VStack(alignment: .trailing) {
                        StatsAmount(average).font(.headline.bold()).minimumScaleFactor(0.65).lineLimit(1)
                            .animation(reduceMotion ? nil : .easeInOut(duration: 0.52), value: average)
                        Text(unit == .month ? "average / month" : "average / day").font(.caption).foregroundStyle(theme.muted)
                    }
                }.foregroundStyle(statsIncome ? theme.positive : theme.negative)
                if statsRange != "All" { comparison(start: start, total: sum, groups: groups, trips: trips) }
                if spending.isEmpty {
                    emptyStats
                } else {
                    BudgetBars(points: bars, title: statsIncome ? "Income" : "Expenses", unit: unit,
                               theme: theme, income: statsIncome, selectedDate: detailDate,
                               onSelect: { statsSelection = $0 })
                        .id(statsRange + String(statsIncome) + FinanceBackup.dateKey(start))
                }
            }
            if let date = detailDate, let items = buckets[date] {
                card {
                    let largest = max(1.0, items.map { abs(Double($0.cents)) }.max() ?? 1)
                    LabeledContent(unit == .month ? date.formatted(.dateTime.month(.wide).year()) : date.formatted(date: .abbreviated, time: .omitted), value: Money.format(items.reduce(0) { $0 + $1.cents })).font(.headline)
                    ForEach(items, id: \.id) { value in
                        if let entry = candidates.first(where: { $0.id == value.id }) {
                            Button { editEntry = entry } label: {
                                HStack {
                                    Text(value.merchant).font(.caption.bold()).lineLimit(1)
                                    ProgressView(value: abs(Double(value.cents)), total: largest)
                                        .tint(statsIncome ? theme.positive : Color.teal)
                                    Text(Money.format(value.cents)).font(.caption.bold()).monospacedDigit()
                                }.frame(minHeight: 44).contentShape(Rectangle())
                            }.accessibilityIdentifier("stats.detail." + value.merchant)
                        }
                    }
                }
            }
            if !spending.isEmpty {
                card {
                    if statsIncome { Text("By category").font(.headline) }
                    else { BudgetSegments("Breakdown", selection: $statsGrouped, options: [(true, "Group"), (false, "Category")]) }
                    if positive.isEmpty { Text(statsIncome ? "No income this period" : "No positive spending this period").foregroundStyle(theme.muted) }
                    else {
                        AllocationMap(parts: positive, theme: theme)
                    }
                    ForEach(categories) { item in LabeledContent(item.name, value: Money.format(item.cents)) }
                }
                card {
                    Text(statsIncome ? "Income sources" : "Top merchants").font(.headline)
                    ForEach(Array(merchants.prefix(8))) { item in
                        LabeledContent(item.name, value: Money.format(item.cents)).font(.subheadline)
                    }
                }
            }
            if !statsScope.active && !spending.isEmpty {
                weeklyCard
                historyCard
            }
            card {
                destinationButton("Trips", "suitcase.fill", theme.gold) { planningSection = .trips }
                destinationButton("Money flow", "arrow.triangle.branch", .teal) { showFlow = true }
                destinationButton("Cash forecast", "chart.line.uptrend.xyaxis", theme.positive) { budgetView = 2; selectTab(2) }
            }
        }
    }

    private var weeklyCard: some View {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        let start = calendar.dateInterval(of: .weekOfYear, for: defaultDate)?.start ?? defaultDate
        let points = (0..<6).reversed().compactMap { index -> ForecastPoint? in
            guard let day = calendar.date(byAdding: .weekOfYear, value: -index, to: start),
                  let end = calendar.date(byAdding: .weekOfYear, value: 1, to: day) else { return nil }
            let total = entries.filter { $0.kindRaw == (statsIncome ? "income" : "expense") && $0.date >= day && $0.date < end }
                .reduce(Int64(0)) { $0 + $1.cents }
            return ForecastPoint(date: day, value: total)
        }
        return card {
            Text(statsIncome ? "Weekly income" : "Weekly spending").font(.headline)
            BudgetBars(points: points, title: statsIncome ? "Income" : "Expenses", unit: .weekOfYear,
                       theme: theme, income: statsIncome)
        }
    }
    private var historyCard: some View {
        let points = (0..<6).reversed().map { offset -> ForecastPoint in
            let date = Calendar.current.date(byAdding:.month,value:-offset,to:month) ?? month
            let window = WorkspacePeriod(month:date,startDay:startDay)
            let cents = entries.filter { window.contains($0.date) && $0.kindRaw == (statsIncome ? "income" : "expense") }.reduce(Int64(0)) { $0+$1.cents }
            return ForecastPoint(date:window.start,value:cents)
        }
        return card {
            Text(statsIncome ? "Monthly income history" : "Monthly spending history").font(.headline)
            BudgetBars(points: points, title: statsIncome ? "Income" : "Expenses", unit: .month,
                       theme: theme, income: statsIncome)
        }
    }
    private func categoryBreakdown(_ group: WorkspaceGroup, entries: [StoredEntry], scheduled: [WorkspaceOccurrence]) -> some View {
        let breakdown = group.categoryProgress(key: key, entries: entries.map(\.value), pending: scheduled)
        let shared = breakdown.count > 1 && group.target(key) > 0 &&
            (group.items == nil || WorkspacePreferences.inherited(group.targets, at: key) != nil)
        return VStack(alignment: .leading, spacing: 10) {
            heading("Budget categories")
            card {
                if shared {
                    HStack {
                        Text("Shared group budget")
                        Spacer()
                        Text(Money.format(group.target(key))).bold()
                    }
                    Divider()
                }
                HStack {
                    Text("Category")
                    Spacer()
                    Text("Spent / allocated")
                }.font(.caption.bold()).foregroundStyle(theme.muted)
                ForEach(breakdown) { item in
                    Button { allocationCategory = item } label: {
                        HStack(spacing: 6) {
                            Text(item.name).font(.subheadline)
                            Spacer(minLength: 2)
                            Text(item.displayAmount).font(.subheadline.bold()).monospacedDigit()
                                .lineLimit(1).minimumScaleFactor(0.65).layoutPriority(1)
                                .foregroundStyle(item.spent > (item.allocated ?? .max) ? theme.negative : theme.ink)
                            Image(systemName: "pencil").font(.caption.bold()).foregroundStyle(theme.gold)
                                .frame(width: 26, height: 26).background(theme.gold.opacity(0.12), in: Circle())
                        }.frame(minHeight: 46).contentShape(Rectangle())
                    }.buttonStyle(BudgetPressStyle())
                        .accessibilityLabel(item.name + ", " + item.displayAmount)
                        .accessibilityHint("Edit monthly allocation")
                        .accessibilityIdentifier("allocation." + item.name)
                }
                if breakdown.contains(where: { $0.allocated == nil }) {
                    Text("A single amount shows spending without an individual limit.")
                        .font(.caption).foregroundStyle(theme.muted)
                }
            }
        }
    }

    private func groupDetail(_ initial: WorkspaceRow) -> some View {
        let rows = totals.rows
        let row = rows.first(where: { $0.id == initial.id }) ?? rows.first(where: {
            initial.groupID == nil && $0.name == initial.name && $0.kind == initial.kind
        }) ?? initial
        let group = prefs.groups.first(where: { $0.id == row.groupID }) ?? WorkspaceGroup(name:row.name,kind:row.kind,categories:[row.name],colorIndex:row.colorIndex)
        let color = palette[abs(row.colorIndex % palette.count)]
        let matches = monthly.filter { item in
            let entry = item.value
            if entry.kind == .expense {
                return entry.expenseContributions.contains { group.matches(.expense, $0.category) }
            }
            return group.matches(entry.kind, entry.category)
        }
        let scheduled = pending.filter { group.matches($0.kind,$0.category) }
        return NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:16) {
                    card {
                        Text(tracking ? "USED" : "MONTHLY BUDGET").font(.caption.bold()).foregroundStyle(theme.muted)
                        HStack(alignment: .firstTextBaseline) {
                            Text(Money.format(tracking ? row.actual : row.planned)).font(.title.bold())
                            if tracking { Text("/ " + Money.format(row.planned)).foregroundStyle(theme.muted) }
                        }
                        ProgressView(value: row.planned > 0 ? min(1, max(0, Double(row.actual) / Double(row.planned))) : 0).tint(color)
                        let remaining = row.planned - row.actual
                        Text("\(Money.format(remaining)) left before scheduled payments")
                            .font(.caption.bold()).foregroundStyle(remaining < 0 ? theme.negative : theme.positive)
                        if row.upcoming != 0 {
                            Text("\(Money.format(remaining - row.upcoming)) after scheduled payments")
                                .font(.caption).foregroundStyle(theme.muted)
                        }
                    }
                    heading("This month's transactions", row.actual)
                    card {
                        if matches.isEmpty { Text("No spending this period.").foregroundStyle(theme.muted) }
                        ForEach(matches) { entry in
                            let parts = entry.value.expenseContributions.filter { group.matches(.expense, $0.category) }
                            let amount = entry.kindRaw == "expense" ? parts.reduce(Int64(0)) { $0 + $1.cents } : entry.cents
                            Button { groupEntry = entry } label: {
                                VStack(alignment: .leading) {
                                    HStack {
                                        Text(entry.merchant).font(.subheadline.bold())
                                        Spacer()
                                        Text(Money.format(amount)).font(.subheadline.bold())
                                    }
                                    Text(entry.date.formatted(date: .abbreviated, time: .omitted)).font(.caption)
                                    if row.actual != 0 {
                                        ProgressView(value: min(1, abs(Double(amount) / Double(row.actual)))).tint(color)
                                    }
                                }.frame(minHeight: 56)
                            }
                            Divider()
                        }
                    }
                    if row.id != "reserve" && !group.categories.isEmpty {
                        categoryBreakdown(group, entries: matches, scheduled: scheduled)
                    }
                    heading("Scheduled payments")
                    if row.id != "reserve" {
                        BudgetAction("Add recurring " + row.kind.title.lowercased(), "plus") { groupSchedule = group }
                    }
                    card { occurrenceList(scheduled); if scheduled.isEmpty { Text("No scheduled payments.").foregroundStyle(theme.muted) } }
                }.padding()
            }.background(theme.background).budgetInputs(theme).navigationTitle(row.name).navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement:.cancellationAction) { BudgetTool("Done", "checkmark") { detailGroup = nil } }; ToolbarItem(placement:.primaryAction) { BudgetTool("Edit", "pencil") { detailGroup = nil; DispatchQueue.main.asyncAfter(deadline:.now()+0.4) { editGroup = group } } } }
        }
        .sheet(item: $allocationCategory) { item in
            CategoryAllocationEditor(group: group, category: item, key: key, periodStart: period.start, theme: theme) { updated in
                var preferences = prefs
                if let index = preferences.groups.firstIndex(where: { $0.id == updated.id }) {
                    preferences.groups[index] = updated
                } else {
                    preferences.groups.append(updated)
                }
                preferencesData = try JSONEncoder().encode(preferences)
            }
        }
    }
    private var periodEditor: some View {
        EditorPage(title: "When my month starts", theme: theme, close: { editingPeriod = false }, cancelTitle: "Cancel",
                   actionTitle: "Save", action: {
            startDay = calendarMonth ? 1 : draftStart
            selectedDay = defaultDate
            expandedDay = false
            editingPeriod = false
        }) {
            Text("Pick the day your budget month starts.")
            Toggle("From the first to the last day of the month", isOn: $calendarMonth)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 7), spacing: 5) {
                ForEach(1...31, id: \.self) { day in
                    let active = (calendarMonth ? 1 : draftStart) == day
                    Button { draftStart = day } label: {
                        Text(String(day)).font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 46)
                            .foregroundStyle(active ? Color.white : theme.ink)
                            .background(active ? theme.gold : theme.surface, in: RoundedRectangle(cornerRadius: 9))
                    }.buttonStyle(BudgetPressStyle(minimumWidth: 0)).disabled(calendarMonth)
                        .accessibilityAddTraits(active ? .isSelected : [])
                }
            }
            Text(calendarMonth ? "Calendar month, first to last day" : "Uses the last day in shorter months.")
                .font(.subheadline.bold()).foregroundStyle(theme.gold).frame(maxWidth: .infinity)

        }.presentationDetents([.height(620), .large])
    }

    private var groupsManager: some View {
        let query = groupSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        let groups = prefs.groups.filter { group in
            group.kind == groupKind && (query.isEmpty || group.name.localizedStandardContains(query) ||
                group.categories.contains { $0.localizedStandardContains(query) })
        }
        return EditorPage(title: "My groups", theme: theme, close: { showGroups = false },
                          actionTitle: "Add group", action: {
            managerDraft = WorkspaceGroup(name: "", kind: groupKind, categories: [], colorIndex: prefs.groups.count)
        }) {
            EditorChoices(options: [(.expense, "Spending"), (.savings, "Savings"), (.investment, "Investing")],
                          selection: $groupKind, theme: theme)
            EditorPanel(theme: theme) {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(theme.muted)
                    TextField("Find a group or category", text: $groupSearch)
                }
            }
            if groups.isEmpty {
                Text(query.isEmpty ? "No groups yet" : "No matching groups")
                    .font(.subheadline).foregroundStyle(theme.muted).padding(.horizontal, 4)
            }
            ForEach(groups) { group in
                Button { managerDraft = group } label: {
                    EditorPanel(theme: theme) {
                        HStack(spacing: 12) {
                            let color = palette[abs(group.colorIndex % palette.count)]
                            Image(systemName: GroupEditor.icons[group.icon ?? "grid"] ?? "tag")
                                .foregroundStyle(color).frame(width: 38, height: 38)
                                .background(color.opacity(0.15), in: RoundedRectangle(cornerRadius: 11))
                            VStack(alignment: .leading, spacing: 4) {
                                Text(group.name).font(.headline)
                                Text(group.categories.count == 1 ? "1 category" : "\(group.categories.count) categories").font(.caption).foregroundStyle(theme.muted)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                        }
                    }
                }.buttonStyle(BudgetPressStyle())
            }
        }
    }

    private func groupEditor(_ group: WorkspaceGroup, onClose: (() -> Void)? = nil) -> some View {
        let close = onClose ?? { editGroup = nil }
        let allCategories = entries.map(\.category) + rules.map(\.category) + prefs.groups.flatMap(\.categories)
        return GroupEditor(group: group, key: key, theme: theme, isExisting: prefs.groups.contains { $0.id == group.id }, close: close, available: Array(Set(allCategories)).sorted(), onSave: { draft in
            var preferences = prefs
            var updated = draft
            for index in preferences.groups.indices where preferences.groups[index].id != draft.id {
                let other = preferences.groups[index]
                guard other.kind == draft.kind || draft.items != nil || other.items != nil else { continue }
                let moved = Set(other.categories.filter { category in
                    draft.categories.contains { $0.caseInsensitiveCompare(category) == .orderedSame }
                })
                preferences.groups[index].categories.removeAll { moved.contains($0) }
                let transferred = (other.items ?? []).filter { $0.category.map(moved.contains) ?? false }
                preferences.groups[index].items?.removeAll { $0.category.map(moved.contains) ?? false }
                if updated.items != nil {
                    for item in transferred {
                        if let destination = updated.items?.firstIndex(where: { $0.category == item.category }) {
                            updated.items?[destination] = item
                        }
                    }
                }
            }
            if let index = preferences.groups.firstIndex(where: { $0.id == updated.id }) { preferences.groups[index] = updated }
            else { preferences.groups.append(updated) }
            persist(preferences)
            close()
        }, onDelete: {
            var preferences = prefs
            preferences.groups.removeAll { $0.id == group.id }
            persist(preferences)
            close()
        })
    }
    private var flowDetail: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    BudgetSegments("Mode", selection: $tracking, options: [(false, "Budget"), (true, "Tracking")])
                    card { WorkspaceFlow(summary: totals, tracking: tracking, theme: theme, expanded: true) }
                    Text(tracking ? "Recorded spending and contributions only. Upcoming payments are excluded." :
                            "Planned groups, savings and unallocated funds.")
                        .font(.caption).foregroundStyle(theme.muted)
                }.padding()
            }
            .background(theme.background).navigationTitle("Money flow")
            .toolbar { ToolbarItem(placement: .confirmationAction) { BudgetTool("Done", "checkmark") { showFlow = false } } }
        }
    }
    private func openSettingsDestination() {
        if openWalletWhenSettingsClose {
            openWalletWhenSettingsClose = false
            showWallet = true
        }
        if openBackupsWhenSettingsClose {
            openBackupsWhenSettingsClose = false
            showBackups = true
        }
    }

    private var currentWidgetPeriod: WorkspacePeriod { .active(at: Date(), startDay: startDay) }

    private var currentWidgetOptions: [WorkspaceRow] {
        let window = currentWidgetPeriod
        let key = MonthlyPlan.key(window.start)
        let preferences = prefs
        let pending = BudgetStore.occurrences(in: window, entries: entries, rules: rules, preferences: preferences)
        let summary = WorkspaceTotals(entries: entries.filter { window.contains($0.date) }.map(\.value),
            pending: pending, groups: preferences.groups, income: preferences.plannedIncome(key),
            key: key, allowance: preferences.allowance?.target(key))
        return BudgetStore.widgetOptions(summary, preferences: preferences, key: key, entries: entries)
    }

    private var settings: some View {
        NavigationStack {
            BudgetForm {
                NavigationLink {
                    WidgetSettingsView(options: currentWidgetOptions, start: currentWidgetPeriod.start)
                } label: {
                    BudgetLinkLabel(title: "Widgets", icon: "rectangle.grid.2x2.fill")
                }
                Text("Appearance").font(.headline)
                let themes = ["Cream", "Forest", "Ocean", "Lavender", "Rose", "Dark"]
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 10) {
                    ForEach(themes, id: \.self) { name in
                        let sample = WorkspaceTheme.named(name)
                        Button { themeName = name } label: {
                            VStack(spacing: 8) {
                                Image(systemName: name == themeName ? "checkmark.circle.fill" : "circle.fill")
                                    .font(.title2).foregroundStyle(sample.header)
                                Text(name).font(.caption.bold()).foregroundStyle(sample.ink)
                            }.frame(maxWidth: .infinity, minHeight: 80)
                                .background(sample.background, in: RoundedRectangle(cornerRadius: 16))
                                .overlay { RoundedRectangle(cornerRadius: 16).stroke(themeName == name ? theme.gold : theme.border) }
                        }.accessibilityAddTraits(themeName == name ? .isSelected : [])
                    }
                }
                Group {
                    Toggle("Haptic feedback", isOn: $haptics)
                    BudgetCounter("Period start day: \(startDay)", value: $startDay, in: 1...31)
                    BudgetCounter(prefs.salaryDay.map { "Salary day: \($0)" } ?? "Salary unscheduled",
                            value: Binding(get: { prefs.salaryDay ?? 0 }, set: { day in
                                var updated = prefs
                                updated.salaryDay = day == 0 ? nil : day
                                persist(updated)
                            }), in: 0...31)
                }
                Divider()
                Button { openWalletWhenSettingsClose = true; showSettings = false } label: {
                    BudgetLinkLabel(title: "Apple Pay & imports", icon: "wallet.bifold")
                }
                Button { openBackupsWhenSettingsClose = true; showSettings = false } label: {
                    BudgetLinkLabel(title: "Backups & export", icon: "square.and.arrow.up")
                }
                NavigationLink { MerchantRulesView() } label: {
                    BudgetLinkLabel(title: "Merchant rules", icon: "tag")
                }
                Divider()
                Section("Storage") {
                    Text(widgetStatus).onAppear { widgetStatus = WidgetBridge.status }
                    BudgetAction("Refresh widget", "arrow.clockwise") {
                        BudgetStore.refreshWidget(context, force: true)
                        widgetStatus = WidgetBridge.status
                    }
                }
                if let old = plans.first(where: { $0.monthKey == key }) {
                    Section("Previous version") {
                        Text("Previous monthly spending limit: \(Money.format(old.expenseLimit))")
                    }
                }
            }
            .navigationTitle("My NativeBudget")
            .toolbar { ToolbarItem(placement: .confirmationAction) { BudgetTool("Done", "checkmark") { showSettings = false } } }
        }
    }

    private var walletImports: some View {
        EditorPage(title: "Apple Pay & imports", theme: theme, close: { showWallet = false },
                   actionTitle: bookmark.isEmpty ? "Choose Budget.csv" : "Review linked CSV",
                   action: startWalletImport) {
            EditorPanel(theme: theme) {
                Label("Wallet CSV", systemImage: "doc.text").font(.headline)
                Text("Import the Budget.csv file your Wallet Shortcut appends to.")
                    .font(.subheadline).foregroundStyle(theme.muted)
                if !bookmark.isEmpty {
                    HStack {
                        BudgetAction("Choose another file", "folder") { importing = true }
                        Spacer()
                        BudgetAction("Unlink", "link.badge.minus", role: .destructive) { bookmark = Data() }
                    }.font(.subheadline.weight(.semibold))
                }
                Text("How does a purchase appear in Budget.csv?").font(.subheadline.weight(.medium))
                EditorChoices(options: [(1, "100.00"), (-1, "−100.00")],
                              selection: Binding(get: { purchaseSign }, set: { sign in
                                  guard sign != purchaseSign else { return }
                                  if entries.contains(where: { $0.source == "csv" && $0.kindRaw == "expense" }) {
                                      confirmingSignChange = true
                                  } else {
                                      changePurchaseSign(sign)
                                  }
                              }), theme: theme)
                Text("Amounts with the opposite sign count as refunds.")
                    .font(.caption).foregroundStyle(theme.muted)
                DisclosureGroup("Paste CSV") {
                    TextEditor(text: $pastedCSV)
                        .font(.system(.footnote, design: .monospaced))
                        .frame(minHeight: 100).accessibilityLabel("Paste CSV text")
                    BudgetAction("Review pasted CSV", "doc.text.magnifyingglass") { pickedBookmark = nil; reviewCSV(pastedCSV) }
                        .disabled(pastedCSV.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }.font(.subheadline.weight(.medium))
            }
            Button { showPaymentSetup = true } label: {
                EditorPanel(theme: theme) {
                    HStack {
                        Label("Record directly with Shortcuts", systemImage: "bolt.circle").font(.headline)
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    }
                }
            }.buttonStyle(BudgetPressStyle())
        }
        .sheet(isPresented: $showPaymentSetup) {
            NavigationStack {
                paymentSetup.toolbar {
                    ToolbarItem(placement: .confirmationAction) { BudgetTool("Done", "checkmark") { showPaymentSetup = false } }
                }
            }
        }
        .onAppear {
            if let backup = try? BudgetStore.currentBackup(context), !(backup.csv ?? "").isEmpty {
                purchaseSign = backup.purchaseSign
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.commaSeparatedText, .plainText, .data]) { result in
            do {
                let url = try result.get()
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let file = try CSVImport.decode(Data(contentsOf: url))
                pickedBookmark = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
                reviewCSV(file)
            } catch {
                importMessage = error.localizedDescription
            }
        }
        .confirmationDialog("Reverse CSV purchases and refunds?", isPresented: $confirmingSignChange, titleVisibility: .visible) {
            Button("Reverse CSV expenses") { changePurchaseSign(-purchaseSign) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This switches purchases and refunds across all periods for expenses linked to the archived CSV, including splits. Future imports will use this sign too.")
        }
        .confirmationDialog("Import Apple Pay payments", isPresented: $reviewingCSV, titleVisibility: .visible) {
            Button("Merge into ledger") {
                guard let preview = csvPreview else { return }
                defer { csvPreview = nil; pickedBookmark = nil }
                do {
                    let summary = try BudgetStore.importCSV(preview, purchaseSign: purchaseSign, into: context)
                    if let pickedBookmark { bookmark = pickedBookmark }
                    importMessage = summary.message
                    pastedCSV = ""
                } catch {
                    importMessage = error.localizedDescription
                }
            }
            Button("Cancel", role: .cancel) { csvPreview = nil; pickedBookmark = nil }
        } message: {
            if let preview = csvPreview {
                let purchases = preview.rows.filter { $0.amount * Double(purchaseSign) > 0 }.count
                let refunds = preview.rows.filter { $0.amount * Double(purchaseSign) < 0 }.count
                Text("\(purchases) purchases · \(refunds) refunds · \(preview.skipped) skipped · \(preview.repaired) repaired. Matching payments will be retained. If purchases appear as refunds, cancel and change the purchase sign.")
            }
        }
        .alert("Apple Pay import", isPresented: Binding(get: { importMessage != nil }, set: { if !$0 { importMessage = nil } })) {
            Button("OK", role: .cancel) { importMessage = nil }
        } message: {
            Text(importMessage ?? "")
        }
    }

    private func startWalletImport() {
        if bookmark.isEmpty { importing = true }
        else { reviewLinkedCSV() }
    }

    private var paymentSetup: some View {
        BudgetForm {
            Section("One-time setup in Shortcuts") {
                if #available(iOS 27.0, *) {
                    Label("In Library → Automation, tap +. In the editor, choose Automation → Wallet and select the cards to track.", systemImage: "1.circle")
                    Label("Add Record Budget Payment. Set Amount and Merchant using Select Variable → Transaction under the Wallet trigger. In each field, select the matching property under Get.", systemImage: "2.circle")
                    Label("Make sure Automation is on and save.", systemImage: "3.circle")
                } else {
                    Label("Under Automation, add a Transaction automation, select your cards and choose Run Immediately.", systemImage: "1.circle")
                    Label("Add Record Budget Payment. Use Shortcut Input for Amount and Merchant, then select the matching property for each field.", systemImage: "2.circle")
                    Label("Tap Done to save the automation.", systemImage: "3.circle")
                }
                Label("Check Activity after your next eligible tap payment.", systemImage: "4.circle")
                if let url = URL(string: "shortcuts://") {
                    Link(destination: url) { BudgetLinkLabel(title: "Open Shortcuts", icon: "arrow.up.right") }
                }
            }
            Section("Optional fields") {
                Text("Set Card from Card or Pass if available, and pass Date and Transaction ID if provided. Currency defaults to EUR. Record only EUR amounts.")
            }
            Section {
                Text("The automation saves directly to the ledger. Use CSV for earlier payments or for payments the automation did not record. A payment sent through both routes can appear twice.")
            }
        }
        .navigationTitle("Apple Pay automation")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func changePurchaseSign(_ sign: Int) {
        do {
            try BudgetStore.setPurchaseSign(sign, into: context)
            purchaseSign = sign
        } catch { importMessage = error.localizedDescription }
    }

    private func reviewLinkedCSV() {
        do {
            var stale = false
            let url = try URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let file = try CSVImport.decode(Data(contentsOf: url))
            pickedBookmark = stale ? try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) : nil
            reviewCSV(file)
        } catch { importMessage = error.localizedDescription }
    }

    private func reviewCSV(_ text: String) {
        do {
            let parsed = try CSVImport.walletRows(text)
            guard !parsed.rows.isEmpty else {
                throw BudgetError.invalidCSV("No valid Apple Pay rows. Expected Date, Merchant, Amount, Card.")
            }
            csvPreview = parsed
            reviewingCSV = true
        } catch {
            pickedBookmark = nil
            importMessage = error.localizedDescription
        }
    }
    private func save() { do { try context.save(); BudgetStore.refreshWidget(context) } catch { context.rollback(); message = error.localizedDescription } }
}
private struct CategoryAllocationEditor: View {
    @Environment(\.dismiss) private var dismiss
    let group: WorkspaceGroup
    let category: CategoryProgress
    let key: String
    let periodStart: Date
    let theme: WorkspaceTheme
    let save: (WorkspaceGroup) throws -> Void
    @State private var amount = ""
    @State private var error: String?

    private var draft: WorkspaceGroup? {
        guard let cents = try? Money.cents(amount), cents >= 0 else { return nil }
        return group.allocating(cents, to: category.name, key: key)
    }

    var body: some View {
        EditorPage(title: category.name, theme: theme, close: { dismiss() }, cancelTitle: "Cancel",
                   actionTitle: "Save allocation", action: {
            guard let draft else { error = "Enter zero or a positive amount with up to two decimal places."; return }
            do { try save(draft); dismiss() }
            catch { self.error = error.localizedDescription }
        }) {
            EditorPanel(theme: theme) {
                Text("Monthly allocation").font(.headline)
                HStack {
                    Text("€").font(.title2.bold()).foregroundStyle(theme.gold)
                    TextField("0", text: $amount).keyboardType(.decimalPad)
                        .font(.title2.bold()).monospacedDigit().accessibilityLabel("Allocation in euros")
                    BudgetTool("Clear amount", "xmark") { amount = "" }
                }
                Text("Spent " + Money.format(category.spent)).font(.subheadline).foregroundStyle(theme.muted)
            }
            if let draft {
                EditorPanel(theme: theme) {
                    HStack {
                        Text(group.name + " budget").font(.headline)
                        Spacer()
                        Text(Money.format(draft.target(key))).bold().monospacedDigit()
                    }
                    if draft.target(key) != group.target(key) {
                        Text("Previously " + Money.format(group.target(key))).font(.subheadline).foregroundStyle(theme.muted)
                    }
                }
            }
            Text("Applies from " + periodStart.formatted(.dateTime.month(.wide).year()) +
                 " until the next saved allocation. Payments stay unchanged.")
                .font(.subheadline).foregroundStyle(theme.muted)
            if let error { Text(error).foregroundStyle(theme.negative) }
        }
        .onAppear {
            if let value = category.allocated {
                amount = NSDecimalNumber(decimal: Decimal(value) / 100).stringValue
            }
        }
        .onChange(of: amount) { error = nil }
    }
}

private struct GroupEditor: View {
    @State var group: WorkspaceGroup
    let key: String
    let theme: WorkspaceTheme
    let isExisting: Bool
    let close: () -> Void
    let available: [String]
    let onSave: (WorkspaceGroup) -> Void
    let onDelete: () -> Void
    @State private var target = ""
    @State private var itemAmounts: [String: String] = [:]
    @State private var categoryToAdd = ""
    @State private var addingCategory = false
    @State private var error: String?
    @State private var confirmingDeletion = false

    var body: some View {
        EditorPage(title: isExisting ? "Edit group" : "New group", theme: theme, close: close,
                   actionTitle: "Save group", action: save) {
            EditorChoices(options: [(.expense, "Spending"), (.savings, "Savings"), (.investment, "Investing")],
                          selection: $group.kind, theme: theme)
            EditorPanel(theme: theme) {
                TextField("Group name", text: $group.name).textInputAutocapitalization(.words)
                if group.items == nil {
                    Divider()
                    TextField("Monthly target (€)", text: $target).keyboardType(.decimalPad)
                }
            }
            appearance
            if let items = group.items, !items.isEmpty {
                EditorPanel(theme: theme) {
                    Text("Item targets (€)").font(.headline)
                    ForEach(items) { item in
                        TextField(item.name, text: Binding(get: { itemAmounts[item.id] ?? "" },
                                                           set: { itemAmounts[item.id] = $0 }))
                            .keyboardType(.decimalPad).accessibilityLabel(item.name)
                    }
                }
            }
            EditorPanel(theme: theme) {
                Text("Categories").font(.headline)
                ForEach(group.categories, id: \.self) { category in
                    HStack {
                        Text(category)
                        Spacer()
                        Button("Remove \(category)", systemImage: "minus.circle") {
                            setMembership(category, enabled: false)
                        }.labelStyle(.iconOnly)
                    }.frame(minHeight: 32)
                }
                BudgetAction("Add a category", "plus") {
                    categoryToAdd = ""
                    addingCategory = true
                }.font(.subheadline.weight(.semibold))
            }
            if let error { Text(error).font(.subheadline).foregroundStyle(theme.negative) }
            if isExisting { BudgetAction("Delete group", "trash", role: .destructive) { confirmingDeletion = true } }
        }
        .onAppear {
            target = text(group.target(key))
            group.colorIndex = abs(group.colorIndex % palette.count)
            for item in group.items ?? [] { itemAmounts[item.id] = text(item.target(key)) }
        }
        .sheet(isPresented: $addingCategory) {
            EditorPage(title: "Add a category", theme: theme, close: { addingCategory = false },
                       actionTitle: "Add category", action: {
                if !categoryToAdd.isEmpty { setMembership(categoryToAdd, enabled: true) }
                addingCategory = false
            }) {
                CategoryGrid(kind: group.kind, selection: $categoryToAdd, theme: theme, additionalNames: available)
            }
        }
        .confirmationDialog("Delete this group?", isPresented: $confirmingDeletion, titleVisibility: .visible) {
            Button("Delete group", role: .destructive, action: onDelete)
            Button("Cancel", role: .cancel) {}
        }
    }

    private var appearance: some View {
        EditorPanel(theme: theme) {
            Text("Color and icon").font(.headline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 46))]) {
                ForEach(palette.indices, id: \.self) { index in
                    Button { group.colorIndex = index } label: {
                        Circle().fill(palette[index]).frame(width: 29, height: 29)
                            .overlay {
                                if group.colorIndex == index {
                                    Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white)
                                }
                            }.frame(width: 46, height: 46)
                    }.buttonStyle(BudgetPressStyle()).accessibilityLabel(Self.colorNames[index])
                        .accessibilityAddTraits(group.colorIndex == index ? .isSelected : [])
                }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 46))]) {
                ForEach(Self.icons.keys.sorted(), id: \.self) { key in
                    let selected = (group.icon ?? "grid") == key
                    Button { group.icon = key } label: {
                        Image(systemName: Self.icons[key] ?? "tag")
                            .frame(width: 46, height: 46)
                            .background(selected ? theme.gold.opacity(0.22) : theme.background,
                                        in: RoundedRectangle(cornerRadius: 12))
                    }.buttonStyle(BudgetPressStyle()).accessibilityLabel(key.capitalized)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }

    private static let colorNames = ["Ochre", "Teal", "Blue", "Terracotta", "Violet", "Green", "Plum", "Slate"]

    static let icons = [
        "grid": "square.grid.2x2", "home": "house", "cart": "cart", "car": "car", "food": "fork.knife",
        "wallet": "wallet.bifold", "save": "banknote", "heart": "heart", "gift": "gift",
        "travel": "airplane", "health": "cross.case", "work": "briefcase",
        "repeat": "repeat", "tag": "tag"
    ]

    private func text(_ cents: Int64) -> String {
        NSDecimalNumber(decimal: Decimal(cents) / 100).stringValue
    }

    private func setMembership(_ category: String, enabled: Bool) {
        if enabled, !group.categories.contains(where: { $0.caseInsensitiveCompare(category) == .orderedSame }) {
            group.categories.append(category)
            if group.items != nil {
                group.items?.append(.init(id: "c:native-" + category, name: category, category: category, base: 0, targets: [:]))
            }
        } else if !enabled {
            group.categories.removeAll { $0 == category }
            group.items?.removeAll { $0.category == category }
        }
    }

    private func save() {
        let name = group.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { error = "Enter a group name."; return }
        group.name = name
        do {
            if var items = group.items {
                for index in items.indices {
                    let field = itemAmounts[items[index].id] ?? ""
                    let cents = field.isEmpty ? 0 : try Money.cents(field)
                    guard cents >= 0 else { throw BudgetError.invalidAmount }
                    if cents != items[index].target(key) { items[index].targets[key] = cents }
                }
                group.items = items
            } else {
                let cents = target.isEmpty ? 0 : try Money.cents(target)
                guard cents >= 0 else { throw BudgetError.invalidAmount }
                group.targets[key] = cents
            }
            if group.categories.isEmpty && group.items == nil { group.categories = [group.name] }
            onSave(group)
        } catch { self.error = error.localizedDescription }
    }
}
private struct WorkspaceFlow: View {
    let summary: WorkspaceTotals
    let tracking: Bool
    let theme: WorkspaceTheme
    var expanded = false
    @ScaledMetric(relativeTo: .caption) private var minimumRow: CGFloat = 52
    @Environment(\.dynamicTypeSize) private var typeSize

    private func branchColor(_ branch: MoneyFlow.Branch) -> Color {
        switch branch {
        case .spending: return theme.gold
        case .saving: return theme.positive
        case .available: return theme.deep
        }
    }

    private func color(_ item: MoneyFlow.Destination) -> Color {
        item.branch == .spending ? palette[abs(item.colorIndex % palette.count)] : branchColor(item.branch)
    }

    private func ribbon(from x: CGFloat, _ y: CGFloat, to end: CGFloat, _ target: CGFloat, width: CGFloat) -> Path {
        let mid = (x + end) / 2
        var path = Path()
        path.move(to: CGPoint(x: x, y: y))
        path.addCurve(to: CGPoint(x: end, y: target),
                      control1: CGPoint(x: mid, y: y), control2: CGPoint(x: mid, y: target))
        path.addLine(to: CGPoint(x: end, y: target + width))
        path.addCurve(to: CGPoint(x: x, y: y + width),
                      control1: CGPoint(x: mid, y: target + width), control2: CGPoint(x: mid, y: y + width))
        path.closeSubpath()
        return path
    }

    private func diagram(_ flow: MoneyFlow, bands: [MoneyFlow.Band], span: CGFloat) -> some View {
        Canvas { context, size in
            let mid = size.width * 0.42
            let end = size.width - 5
            for band in bands {
                let branch = branchColor(band.item.branch)
                let destination = color(band.item)
                let first = ribbon(from: 4, band.sourceY, to: mid, band.branchY, width: band.thickness)
                let last = ribbon(from: mid, band.branchY, to: end, band.targetY, width: band.thickness)
                context.fill(first, with: .color(branch.opacity(0.46)))
                context.fill(last, with: .linearGradient(
                    Gradient(colors: [branch.opacity(0.46), destination.opacity(0.72)]),
                    startPoint: CGPoint(x: mid, y: 0), endPoint: CGPoint(x: end, y: 0)))
                context.fill(Path(CGRect(x: mid - 2, y: band.branchY, width: 4, height: band.thickness)),
                             with: .color(branch))
                context.fill(Path(CGRect(x: end, y: band.targetY, width: 5, height: band.thickness)),
                             with: .color(destination))
            }
            var start = (size.height - span) / 2
            for (amount, tint) in [(flow.income, theme.deep), (flow.credits, theme.positive), (flow.gap, theme.negative)] where amount > 0 {
                let height = span * CGFloat(amount) / CGFloat(flow.total)
                context.fill(Path(CGRect(x: 0, y: start, width: 5, height: height)), with: .color(tint))
                start += height
            }
        }
        .budgetReveal(.horizontal, trigger: String(tracking) + String(flow.total))
        .accessibilityHidden(true).allowsHitTesting(false)
    }

    private func source(_ name: String, _ amount: Int64, _ tint: Color) -> some View {
        HStack {
            RoundedRectangle(cornerRadius: 2).fill(tint).frame(width: 5, height: 20)
            Text(name)
            Spacer(minLength: 4)
            Text(Money.format(amount)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
        }.font(.subheadline.bold()).accessibilityElement(children: .combine)
    }

    var body: some View {
        let flow = MoneyFlow(summary: summary, tracking: tracking)
        let span: CGFloat = min(expanded ? 245 : 158, CGFloat(flow.destinations.count) * 52 + 42)
        let bands = flow.bands(span: span, minimumRow: minimumRow)
        let height = bands.reduce(CGFloat.zero) { $0 + $1.rowHeight }
        VStack(alignment: .leading, spacing: 10) {
            if bands.isEmpty {
                Text("Set your income and group budgets to see your money flow.")
                    .font(.caption).foregroundStyle(theme.muted)
            } else {
                source(tracking ? "Expected income" : "Planned income", flow.income, theme.deep)
                if flow.credits > 0 { source("Net credits", flow.credits, theme.positive) }
                if flow.gap > 0 { source("Funding gap", flow.gap, theme.negative) }
                Divider()
                if typeSize.isAccessibilitySize {
                    ForEach(bands) { band in
                        source(band.item.name, band.item.amount, color(band.item))
                    }
                } else {
                    HStack(spacing: 9) {
                        diagram(flow, bands: bands, span: span).frame(height: height)
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(bands) { band in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(band.item.name).font(.caption).lineLimit(2).minimumScaleFactor(0.8)
                                    Text(Money.format(band.item.amount)).font(.subheadline.bold())
                                        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                                }.frame(height: band.rowHeight).accessibilityElement(children: .combine)
                            }
                        }.frame(width: expanded ? 125 : 110, alignment: .leading)
                    }
                }
            }
        }
        .foregroundStyle(theme.ink)
    }
}
// One concrete child per lazy-list element. Keep row actions outside
// the workspace's animated button style and sheet presentation chain.
private struct ActivityTransactionRow: View {
    let entry: StoredEntry
    let filter: String
    let filteredAmount: Int64?
    let tint: Color
    let edit: () -> Void
    let repeatPayment: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button(action: edit) {
                EntryRow(entry: entry, filter: filter, filteredAmount: filteredAmount)
                    .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                    .contentShape(Rectangle())
            }
            Button(action: repeatPayment) {
                Image(systemName: "arrow.clockwise").foregroundStyle(tint)
                    .frame(width: 36, height: 36).background(tint.opacity(0.12), in: Circle())
                .frame(width: 46, height: 52).contentShape(Rectangle())
            }.accessibilityLabel("Repeat transaction")
        }
        .buttonStyle(BudgetPressStyle())
        .overlay(alignment: .bottom) { Divider().allowsHitTesting(false) }
    }
}

struct EntryRow: View {
    let entry: StoredEntry
    var filter = ""
    var filteredAmount: Int64? = nil
    @AppStorage("workspaceTheme") private var themeName = "Cream"
    var body: some View {
        let theme = WorkspaceTheme.named(themeName)
        let amount = filteredAmount ?? entry.value.amount(in: filter) ?? entry.cents
        let credit = entry.kindRaw == "income" || amount < 0
        let tint = credit ? theme.positive : theme.negative
        HStack(spacing: 12) {
            Image(systemName: credit ? "arrow.down.left" : "arrow.up.right")
                .font(.subheadline.bold()).foregroundStyle(tint)
                .frame(width: 38, height: 38).background(tint.opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.merchant).font(.subheadline.weight(.medium))
                Text("\(filter.isEmpty ? entry.category : filter) • \(entry.date.formatted(.dateTime.day().month(.abbreviated)))")
                    .font(.caption).foregroundStyle(theme.muted)
            }
            Spacer(minLength: 4)
            Text((credit ? "+" : "−") + Money.format(abs(amount)))
                .font(.subheadline.bold()).monospacedDigit().foregroundStyle(tint)
        }.padding(.vertical, 7)
    }
}

private struct QuickPlan: View {
    @Environment(\.dismiss) private var dismiss
    let preferences: WorkspacePreferences
    let periodKey: String
    let ledger: [LedgerEntry]
    let scheduled: [WorkspaceOccurrence]
    let theme: WorkspaceTheme
    let commit: (WorkspacePreferences) -> Void
    @State private var income = ""
    @State private var amounts: [String: String] = [:]

    @State private var setupStep = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var suggestions: [WorkspaceGroup] {
        let names = ["Housing", "Groceries", "Transport", "Restaurants", "Subscriptions"]
        let categories = [["Mortgage", "Rent"], ["Groceries"], ["Transport", "Public transport", "Fuel"], ["Restaurants"], ["Subscriptions"]]
        return names.indices.compactMap { i in
            let available = categories[i].filter { category in
                !preferences.groups.contains { $0.matches(.expense, category) }
            }
            guard !available.isEmpty, !preferences.groups.contains(where: { $0.name.caseInsensitiveCompare(names[i]) == .orderedSame }) else { return nil }
            return WorkspaceGroup(name: names[i], kind: .expense, categories: available, colorIndex: i)
        }
    }

    private func amountBinding(_ key: String) -> Binding<String> {
        Binding(get: { amounts[key] ?? "" }, set: { amounts[key] = $0 })
    }

    private func field(_ name: String, value: Binding<String>, current: Int64) -> some View {
        HStack {
            Text(name).font(.subheadline.weight(.medium))
            Spacer()
            TextField(Money.format(current), text: value)
                .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                .frame(maxWidth: 140).accessibilityLabel(name + " in euros")
                .padding(10).background(theme.background, in: RoundedRectangle(cornerRadius: 10))
        }
    }

    private func draft(_ presets: [WorkspaceGroup]) -> WorkspacePreferences? {
        var result = preferences
        if !income.isEmpty {
            guard let cents = try? Money.cents(income), cents >= 0 else { return nil }
            result.income[periodKey] = cents
        }
        for i in result.groups.indices {
            let key = result.groups[i].id.uuidString
            guard let input = amounts[key], !input.isEmpty else { continue }
            guard let cents = try? Money.cents(input), cents >= 0 else { return nil }
            result.groups[i].targets[periodKey] = cents
        }
        for var group in presets {
            guard let input = amounts[group.name], !input.isEmpty else { continue }
            guard let cents = try? Money.cents(input), cents >= 0 else { return nil }
            if cents > 0 {
                group.targets[periodKey] = cents
                result.groups.append(group)
            }
        }
        return result
    }

    var body: some View {
        if preferences.groups.isEmpty && preferences.plannedIncome(periodKey) == 0 {
            guidedSetup
        } else {
            monthlyEditor
        }
    }

    private func previousStep() {
        withAnimation(reduceMotion ? nil : .snappy) { setupStep = max(0, setupStep - 1) }
    }

    private var guidedSetup: some View {
        let presets = suggestions
        let names = ["Salary"] + presets.map(\.name)
        let index = min(setupStep, names.count - 1)
        let name = names[index]
        let plan = draft(presets)
        let last = index == names.count - 1
        return EditorPage(title: name, theme: theme, progress: (index + 1, names.count),
                          back: index == 0 ? nil : previousStep, close: { dismiss() },
                          actionTitle: last ? "Save budget" : "Continue", action: {
            guard let plan else { return }
            if last { commit(plan); dismiss() }
            else { withAnimation(reduceMotion ? nil : .snappy) { setupStep += 1 } }
        }) {
            if let plan {
                let summary = WorkspaceTotals(entries: ledger, pending: scheduled, groups: plan.groups,
                                              income: plan.plannedIncome(periodKey), key: periodKey,
                                              allowance: plan.allowance?.target(periodKey))
                let ratio = Double(max(0, summary.unallocated)) / Double(max(1, summary.plannedIncome))
                ZStack {
                    Circle().stroke(theme.border, lineWidth: 16)
                    Circle().trim(from: 0, to: min(1, ratio)).stroke(theme.gold, style: StrokeStyle(lineWidth: 16, lineCap: .round))
                        .rotationEffect(.degrees(-90)).animation(reduceMotion ? nil : .smooth, value: ratio)
                    VStack {
                        Text(summary.unallocated < 0 ? "Overallocated" : "Left to allocate").font(.caption)
                        Text(Money.format(abs(summary.unallocated))).font(.title2.bold()).minimumScaleFactor(0.6).lineLimit(1)
                            .foregroundStyle(summary.unallocated < 0 ? theme.negative : theme.positive)
                    }.padding(26)
                }.frame(width: 210, height: 210).frame(maxWidth: .infinity).padding(.vertical)
            } else { Text("Use positive amounts or zero.").foregroundStyle(theme.negative) }
            EditorPanel(theme: theme) {
                field("Monthly amount", value: index == 0 ? $income : amountBinding(name), current: 0)
                Text("Leave blank to skip. You can edit your plan later.").font(.footnote).foregroundStyle(theme.muted)
            }
        }
    }

    private var monthlyEditor: some View {
        let presets = suggestions
        let plan = draft(presets)
        return NavigationStack {
            VStack(spacing: 12) {
                if let plan {
                    let totals = WorkspaceTotals(entries: ledger, pending: scheduled, groups: plan.groups,
                                                 income: plan.plannedIncome(periodKey), key: periodKey,
                                                 allowance: plan.allowance?.target(periodKey))
                    Text(totals.unallocated < 0 ? "Overallocated" : "Left to allocate")
                        .font(.subheadline.weight(.medium))
                    Text(Money.format(abs(totals.unallocated)))
                        .font(.largeTitle.bold()).monospacedDigit()
                        .foregroundStyle(totals.unallocated < 0 ? theme.negative : theme.positive)
                } else {
                    Text("Use positive amounts or zero.").foregroundStyle(theme.negative)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Leave any field blank to keep it unchanged. Amounts carry forward until the next override. Scheduled commitments are included.")
                            .font(.footnote).foregroundStyle(theme.muted)
                        EditorPanel(theme: theme) {
                            field("Salary", value: $income, current: preferences.plannedIncome(periodKey))
                            ForEach(preferences.groups) { group in
                                field(group.name, value: amountBinding(group.id.uuidString), current: group.target(periodKey))
                            }
                        }
                        if !presets.isEmpty {
                            Text("Suggested groups").font(.headline)
                            EditorPanel(theme: theme) {
                                ForEach(presets, id: \.name) { group in
                                    field(group.name, value: amountBinding(group.name), current: 0)
                                }
                            }
                        }
                    }.padding()
                }.scrollDismissesKeyboard(.interactively)
            }
            .background(theme.background).foregroundStyle(theme.ink).budgetInputs(theme)
            .navigationTitle("Monthly amounts").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { BudgetTool("Cancel", "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    BudgetTool("Save", "checkmark") { if let plan { commit(plan); dismiss() } }.disabled(plan == nil)
                }
            }
        }.tint(theme.gold)
    }
}
