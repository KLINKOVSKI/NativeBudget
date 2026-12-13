import SwiftUI
import SwiftData
import WidgetKit

struct EntryEditor: View {
    struct SplitDraft: Identifiable {
        let id = UUID()
        var category = ""
        var subcategory = ""
        var amount = ""
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @AppStorage("workspaceTheme") private var themeName = "Cream"
    @State private var step = 0
    @State private var accounts = AccountBook()
    @AppStorage("accountListDisplay") private var accountList = true
    @State private var addAccount = false
    private var firstStep: Int { accounts.accounts.isEmpty || existing != nil ? 0 : -1 }
    @State private var accountID = ""
    @FocusState private var enteringAmount: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var history = MerchantHistory()
    @State private var choseCategory = false
    @State private var showCategories = false
    let existing: StoredEntry?
    let categoryHistory: [EntryKind: [String]]
    @State private var date: Date
    @State private var merchant: String
    @State private var amount: String
    @State private var refund: Bool
    @State private var category: String
    @State private var kind: EntryKind
    @State private var trips: [[String: String]] = []
    @State private var notes: String
    @State private var subcategory: String
    @State private var included: Bool
    @State private var splits: [SplitDraft]
    @State private var error: String?
    @State private var confirmingRemoval = false

    init(date: Date, existing: StoredEntry? = nil, repeatFrom: LedgerEntry? = nil, initialKind: EntryKind = .expense,
         categoryHistory: [EntryKind: [String]] = [:]) {
        self.existing = existing
        self.categoryHistory = categoryHistory
        let record = existing?.value ?? repeatFrom
        _accountID = State(initialValue: record?.account ?? "")
        _date = State(initialValue: existing?.date ?? date)
        _choseCategory = State(initialValue: repeatFrom != nil)
        _merchant = State(initialValue: record?.merchant ?? "")
        let isRefund = record?.kind == .expense && (record?.cents ?? 0) < 0
        _refund = State(initialValue: isRefund)
        _amount = State(initialValue: record.map { Self.amountText(abs($0.cents)) } ?? "")
        _category = State(initialValue: record?.category ?? "")
        _kind = State(initialValue: record?.kind ?? initialKind)
        _notes = State(initialValue: existing?.notes ?? "")
        _subcategory = State(initialValue: record?.subcategory ?? "")
        _included = State(initialValue: record?.included ?? true)
        _splits = State(initialValue: record?.splits?.map {
            SplitDraft(category: $0.category, subcategory: $0.subcategory,
                       amount: Self.amountText(isRefund ? -$0.cents : $0.cents))
        } ?? [])
    }

    private var theme: WorkspaceTheme { .named(themeName) }
    private var effectiveCategory: String {
        if existing != nil || choseCategory { return category }
        return history.suggestion(for: merchant, kind: kind) ?? ""
    }

    private var title: String {
        if existing != nil { return "Edit transaction" }
        if step == -1 { return kind == .income ? "To which account?" : "From which account?" }
        return ["For what amount?", kind.title + " details", "Optional"][step]
    }

    private func advance() {
        if step == -1 {
            withAnimation(reduceMotion ? nil : .snappy) { step = 0 }
            return
        }
        if existing != nil || step == 2 { save(); return }
        do {
            _ = try Money.transactionCents(amount, kind: kind, refund: refund)
        } catch { self.error = error.localizedDescription; return }
        if step == 1 && merchant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && effectiveCategory.isEmpty {
            error = "Choose a category or enter a name."
            return
        }
        enteringAmount = false
        error = nil
        withAnimation(reduceMotion ? nil : .snappy) { step += 1 }
    }

    private func goBack() {
        error = nil
        withAnimation(reduceMotion ? nil : .snappy) { step = max(firstStep, step - 1) }
    }

    var body: some View {
        EditorPage(title: title, theme: theme, progress: existing == nil ? (step + 1 - firstStep, 3 - firstStep) : nil,
                   back: step == firstStep ? nil : goBack, close: { dismiss() },
                   actionTitle: step == -1 ? "+ Add another account" : existing == nil && step < 2 ? "Continue" : existing == nil ? "Add " + kind.title.lowercased() : "Save transaction", action: { if step == -1 { addAccount = true } else { advance() } }) {
            if step == -1 { accountStep }
            if existing != nil { transactionFields }
            if existing == nil && step == 0 {
                TextField("0 €", text: $amount)
                    .textFieldStyle(.plain).keyboardType(.decimalPad).multilineTextAlignment(.center)
                    .font(.system(size: 54, weight: .heavy, design: .rounded)).foregroundStyle(theme.gold)
                    .focused($enteringAmount).onAppear { enteringAmount = true }
                    .frame(minHeight: 190).accessibilityLabel("Amount in euros")
                DisclosureGroup(kind.title) {
                    EditorChoices(options: EntryKind.allCases.map { ($0, $0.title) }, selection: $kind, theme: theme)
                        .onChange(of: kind) { _, _ in category = ""; choseCategory = false }
                    if kind == .expense {
                        BudgetSegments("Expense type", selection: $refund, options: [(false, "Purchase"), (true, "Refund")])
                    }
                }
            }
            if existing == nil && step == 1 {
                EditorPanel(theme: theme) { merchantFields }
                CategoryGrid(kind: kind, selection: Binding(get: { effectiveCategory }, set: chooseCategory),
                             theme: theme, additionalNames: categoryHistory[kind] ?? [])
            }
            if existing != nil || step == 2 {
                if existing == nil {
                    EditorPanel(theme: theme) {
                        LabeledContent(merchant.isEmpty ? effectiveCategory : merchant, value: amount + " €").font(.headline)
                        BudgetDateField(title: "Date", selection: $date)
                    }
                }
                categoryButton
                if kind == .expense || kind == .income { AccountPicker(selection: $accountID) }
                detailFields
                if existing != nil { removalActions }
            }
            if let error { Text(error).font(.subheadline).foregroundStyle(theme.negative) }
        }
        .task {
            do {
                trips = try BudgetStore.currentBackup(context).tripFilters
                guard existing == nil else { return }
                history = try BudgetStore.merchantHistory(context)
                accounts = try loadAccounts()
                #if targetEnvironment(simulator)
                if let page = ProcessInfo.processInfo.environment["BUDGET_SCREEN"],
                   ["amount", "details", "optional", "categories"].contains(page) {
                    accountID = "cash"
                    step = page == "amount" ? 0 : page == "optional" ? 2 : 1
                    if step > 0 { amount = "11.29"; merchant = "Groceries"; chooseCategory("Groceries") }
                    showCategories = page == "categories"
                    return
                }
                #endif
                if !accounts.accounts.isEmpty && step == 0 && amount.isEmpty {
                    step = -1
                    if accountID.isEmpty { accountID = accounts.accounts.first(where: { $0.cash })?.id ?? "" }
                }
            }
            catch { self.error = error.localizedDescription }
        }
        .sheet(isPresented: $showCategories) {
            EditorPage(title: "Choose a category", theme: theme, close: { showCategories = false },
                       actionTitle: "Done", action: { showCategories = false }) {
                CategoryGrid(kind: kind, selection: Binding(get: { effectiveCategory }, set: chooseCategory),
                             theme: theme, additionalNames: categoryHistory[kind] ?? [])
            }
        }
        .confirmationDialog("Remove this transaction?", isPresented: $confirmingRemoval, titleVisibility: .visible) {
            Button("Remove", role: .destructive, action: remove)
            Button("Cancel", role: .cancel) {}
        }
    }

    private func loadAccounts() throws -> AccountBook {
        let state = try BudgetStore.currentBackup(context).state
        let ledger = try context.fetch(FetchDescriptor<StoredEntry>()).map(\.value)
        return AccountBook(state: state, entries: ledger)
    }

    private var accountStep: some View {
        VStack(spacing: 18) {
            AccountSelector(accounts: accounts.accounts, book: accounts, theme: theme, list: $accountList) { account in
                accountID = account.id
                advance()
            }
            BudgetAction("Unassigned", accountID.isEmpty ? "checkmark.circle.fill" : "circle") {
                accountID = ""
                advance()
            }

        }.sheet(isPresented: $addAccount, onDismiss: {
            do { accounts = try loadAccounts() } catch { self.error = error.localizedDescription }
        }) {
            AccountSheet(action: .add, didSave: { accountID = $0.id }, book: accounts, theme: theme)
        }
    }

    private func chooseCategory(_ name: String) {
        category = name
        choseCategory = true
        showCategories = false
    }

    @ViewBuilder private var merchantFields: some View {
        TextField(existing == nil ? "Merchant or name (optional)" : "Name or merchant", text: $merchant)
            .textInputAutocapitalization(.words)
        if existing == nil {
            RecentMerchants(history: history, kind: kind, merchant: $merchant, theme: theme)
        }
    }

    private var transactionFields: some View {
        VStack(spacing: 14) {
            EditorChoices(options: EntryKind.allCases.map { ($0, $0.title) }, selection: $kind, theme: theme)
                .onChange(of: kind) { _, _ in
                    if existing == nil { category = ""; choseCategory = false }
                }
            EditorPanel(theme: theme) {
                if kind == .expense {
                    BudgetSegments("Expense type", selection: $refund, options: [(false, "Purchase"), (true, "Refund")])
                }
                Text("Amount (€)").font(.subheadline.weight(.medium)).foregroundStyle(theme.muted)
                TextField("0.00", text: $amount)
                    .font(.system(.largeTitle, design: .rounded, weight: .semibold)).monospacedDigit()
                    .keyboardType(existing == nil ? .decimalPad : .numbersAndPunctuation)
                    .multilineTextAlignment(existing == nil ? .center : .leading)
                    .focused($enteringAmount)
                    .onAppear { enteringAmount = existing == nil }
                    .accessibilityLabel("Amount in euros")
                if kind == .expense, let value = try? Money.transactionCents(amount, kind: kind, refund: refund) {
                    Text(refund ? "Adds \(Money.format(abs(value))) back" : "Subtracts \(Money.format(value))")
                        .font(.caption).foregroundStyle(refund ? theme.positive : theme.muted)
                }
                if existing != nil {
                    Divider()
                    merchantFields
                    Divider()
                    BudgetDateField(title: "Date", selection: $date)
                }
            }
        }
    }

    private var categoryButton: some View {
        Button { showCategories = true } label: {
            EditorPanel(theme: theme) {
                HStack {
                    Label(effectiveCategory.isEmpty ? "Choose a category" : effectiveCategory, systemImage: "tag")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    if existing == nil && !choseCategory && !effectiveCategory.isEmpty {
                        Text("Suggested").font(.caption).foregroundStyle(theme.muted)
                    }
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                }
            }
        }.buttonStyle(BudgetPressStyle())
    }

    private var tripOptions: some View {
        let day = FinanceBackup.dateKey(date)
        let matches = trips.filter { ($0["start"] ?? "") <= day && day <= ($0["end"] ?? "") }
        return ForEach(matches.indices, id: \.self) { index in
            let trip = matches[index]
            let tag = trip["tag"] ?? ""
            let linked = tag.isEmpty || notes.range(of: tag, options: [.caseInsensitive, .diacriticInsensitive]) != nil
            Button {
                if !linked { notes += (notes.isEmpty ? "" : " ") + tag }
            } label: {
                HStack {
                    Image(systemName: "suitcase")
                    Text(trip["name"] ?? "Trip")
                    Spacer()
                    Text(linked ? (tag.isEmpty ? "By date" : "Tagged") : "Add tag").font(.caption.bold())
                    Image(systemName: linked ? "checkmark.circle.fill" : "plus.circle")
                }.padding(.horizontal, 12).frame(minHeight: 46).background(theme.gold.opacity(0.10), in: RoundedRectangle(cornerRadius: 14)).contentShape(Rectangle())
            }.buttonStyle(BudgetPressStyle()).disabled(linked)
        }
    }

    private var detailFields: some View {
        EditorPanel(theme: theme) {
            TextField("Subcategory", text: $subcategory)
            Divider()
            TextField("Notes or tags", text: $notes, axis: .vertical).lineLimit(2...5)
            if kind == .expense {
                tripOptions
                Toggle("Count toward everyday allowance", isOn: $included).font(.subheadline)
                Divider()
                splitFields
            }
        }
    }

    private var removalActions: some View {
        VStack(spacing: 12) {
            if existing?.source == "csv" { BudgetAction("Restore imported values", "arrow.counterclockwise", action: resetImport) }
            BudgetAction(existing?.source == "csv" ? "Exclude imported payment" : "Delete transaction", "trash", role: .destructive) {
                confirmingRemoval = true
            }
        }.font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity)
    }

    private var splitFields: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach($splits) { $split in
                let id = split.id
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        TextField("Split category", text: $split.category)
                        Button(role: .destructive) {
                            splits.removeAll { $0.id == id }
                        } label: { Image(systemName: "minus.circle") }
                        .accessibilityLabel("Remove split")
                    }
                    TextField("Split subcategory", text: $split.subcategory)
                    TextField("Split amount (€)", text: $split.amount).keyboardType(.numbersAndPunctuation)
                    Divider()
                }
            }
            BudgetAction("Add split", "plus", action: { splits.append(SplitDraft()) })
            if !splits.isEmpty {
                let sum = splits.compactMap { try? Money.cents($0.amount) }.reduce(0, +)
                LabeledContent("Split total", value: Money.format(sum))
            }
        }.font(.subheadline)
    }

    private static func amountText(_ cents: Int64) -> String {
        NSDecimalNumber(decimal: Decimal(cents) / 100).stringValue
    }

    private func save() {
        do {
            let cents = try Money.transactionCents(amount, kind: kind, refund: refund)
            let parts: [ExpenseSplit] = try kind == .expense ? splits.map {
                ExpenseSplit(category: $0.category.trimmingCharacters(in: .whitespacesAndNewlines),
                             subcategory: $0.subcategory, cents: try Money.cents($0.amount) * (refund ? -1 : 1))
            } : []
            guard parts.isEmpty || parts.reduce(0, { $0 + $1.cents }) == cents else {
                error = "Split amounts must add up to the transaction amount."
                return
            }
            let fallback = kind == .expense ? "Uncategorized" : kind.title
            let name = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
            let group = effectiveCategory.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty || (existing == nil && !group.isEmpty) else {
                error = existing == nil ? "Choose a category or enter a name." : "Enter a name or merchant."
                return
            }
            var entry = LedgerEntry(date: date, merchant: name.isEmpty ? group : name, cents: cents,
                                    category: group.isEmpty ? fallback : group, kind: kind)
            entry.notes = notes
            entry.card = existing?.card
            entry.account = accountID.isEmpty ? nil : accountID
            entry.subcategory = subcategory
            entry.included = included
            entry.splits = parts
            if let existing {
                try existing.apply(entry)
                try context.save()
                WidgetCenter.shared.reloadAllTimelines()
            } else {
                try BudgetStore.add(entry, into: context)
            }
            dismiss()
        } catch { context.rollback(); self.error = error.localizedDescription }
    }

    private func resetImport() {
        guard let existing else { return }
        do {
            try BudgetStore.resetWalletEntry(existing, into: context)
            dismiss()
        } catch { self.error = error.localizedDescription }
    }

    private func remove() {
        guard let existing else { return }
        do {
            if ["csv", "shortcut"].contains(existing.source) { context.insert(IgnoredCSVEntry(id: existing.id)) }
            context.delete(existing)
            try context.save()
            WidgetCenter.shared.reloadAllTimelines()
            dismiss()
        } catch { context.rollback(); self.error = error.localizedDescription }
    }
}

extension StoredEntry {
    var needsCategory: Bool {
        kindRaw == EntryKind.expense.rawValue && (category.isEmpty || category == "Uncategorized")
            && (splitData == nil || value.splits?.isEmpty == true)
    }
}

struct CategoryReview: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var choices: [String: String] = [:]
    @State private var editing: MerchantGroup?
    @State private var history = MerchantHistory()
    @State private var error: String?
    let entries: [StoredEntry]
    let categoryNames: [String]
    let theme: WorkspaceTheme

    private struct MerchantGroup: Identifiable {
        let id: String
        let merchant: String
        let payments: [StoredEntry]
    }

    private var groups: [MerchantGroup] {
        Dictionary(grouping: entries) { entry in
            let key = MerchantHistory.key(entry.merchant)
            return MerchantHistory.canGroup(key) ? "merchant:" + key : "entry:" + entry.id
        }.compactMap { key, payments -> MerchantGroup? in
            guard let first = payments.first else { return nil }
            return MerchantGroup(id: key, merchant: first.merchant, payments: payments)
        }.sorted {
            if $0.payments.count != $1.payments.count { return $0.payments.count > $1.payments.count }
            return $0.id < $1.id
        }
    }

    var body: some View {
        let rows = groups
        let count = rows.filter { choices[$0.id] != nil }.reduce(0) { $0 + $1.payments.count }
        EditorPage(title: "Categorize expenses", theme: theme, close: { dismiss() },
                   actionTitle: count == 0 ? "Done" : (count == 1 ? "Apply to 1 expense" : "Apply to \(count) expenses"), action: save) {
            Text("Choose once per merchant for this budget period. Tap a selection to change it.")
                .font(.subheadline).foregroundStyle(theme.muted)
            LazyVStack(spacing: 10) {
                ForEach(rows) { group in
                    EditorPanel(theme: theme) {
                        Button { editing = group } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(group.merchant).font(.headline)
                                    Text(choices[group.id] ?? "Choose a category")
                                        .foregroundStyle(theme.gold)
                                }
                                Spacer()
                                Text(Money.format(group.payments.reduce(Int64(0)) { $0 + $1.cents }))
                                    .font(.subheadline.weight(.semibold))
                                Image(systemName: "chevron.right").font(.caption)
                            }.frame(minHeight: 44)
                        }.buttonStyle(BudgetPressStyle())
                        if group.payments.count == 1, let first = group.payments.first {
                            Text(first.date.formatted(date: .abbreviated, time: .omitted))
                                .font(.caption).foregroundStyle(theme.muted)
                        } else {
                            DisclosureGroup("\(group.payments.count) payments") {
                                ForEach(group.payments) { payment in
                                    LabeledContent(payment.date.formatted(date: .abbreviated, time: .omitted),
                                                   value: Money.format(payment.cents))
                                }
                            }.font(.subheadline)
                        }
                        if choices[group.id] != nil {
                            BudgetAction("Clear selection", "xmark.circle") { choices[group.id] = nil }.font(.caption)
                        } else if let suggestion = history.suggestion(for: group.merchant, kind: .expense) {
                            BudgetAction("Use \(suggestion)", "checkmark.circle") { choices[group.id] = suggestion }
                                .font(.subheadline.weight(.semibold))
                        }
                    }
                }
            }
        }
        .task {
            do { history = try BudgetStore.merchantHistory(context) }
            catch { self.error = error.localizedDescription }
        }
        .sheet(item: $editing) { group in
            EditorPage(title: group.merchant, theme: theme, close: { editing = nil },
                       actionTitle: "Cancel", action: { editing = nil }) {
                QuickCategories(theme: theme, selected: choices[group.id] ?? "") { choose($0, for: group) }
                CategoryGrid(kind: .expense, selection: Binding(
                    get: { choices[group.id] ?? "" }, set: { choose($0, for: group) }
                ), theme: theme, additionalNames: categoryNames + Array(choices.values))
            }
        }
        .alert("Categorize expenses", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: { Text(error ?? "") }
    }

    private func choose(_ name: String, for group: MerchantGroup) {
        choices[group.id] = name.isEmpty ? nil : name
        editing = nil
    }

    private func save() {
        guard !choices.isEmpty else { dismiss(); return }
        for group in groups {
            guard let name = choices[group.id] else { continue }
            for entry in group.payments where entry.needsCategory { entry.category = name }
        }
        do {
            try context.save()
            WidgetCenter.shared.reloadAllTimelines()
            dismiss()
        } catch {
            context.rollback()
            self.error = error.localizedDescription
        }
    }
}

struct RecentMerchants: View {
    let history: MerchantHistory
    let kind: EntryKind
    @Binding var merchant: String
    let theme: WorkspaceTheme

    var body: some View {
        let names = history.matches(merchant, kind: kind)
        if !names.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(names, id: \.self) { name in
                        Button { merchant = name } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(name)
                                if let category = history.suggestion(for: name, kind: kind) {
                                    Text(category).font(.caption2).foregroundStyle(theme.muted)
                                }
                            }
                                .font(.subheadline).padding(.horizontal, 12).frame(minHeight: 44)
                                .background(theme.background, in: Capsule())
                        }.buttonStyle(BudgetPressStyle())
                    }
                }
            }
        }
    }
}

struct QuickCategories: View {
    let theme: WorkspaceTheme
    let selected: String
    let choose: (String) -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 132), spacing: 8)], spacing: 8) {
            ForEach(["Needs", "Wants", "Culture", "Unexpected"], id: \.self) { name in
                Button { choose(name) } label: {
                    Text(name).font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(selected == name ? Color.white : theme.ink)
                        .background(selected == name ? theme.deep : theme.surface, in: RoundedRectangle(cornerRadius: 12))
                }.buttonStyle(BudgetPressStyle()).accessibilityAddTraits(selected == name ? .isSelected : [])
            }
        }
    }
}

/// Use the same short response for tabs, editors and local mode switches.
struct BudgetPressStyle: ButtonStyle {
    var minimumWidth: CGFloat = 44
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        // Resolve the label once before applying the press effects to the container.
        VStack(spacing: 0) { configuration.label }
            .frame(minWidth: minimumWidth, minHeight: 44)
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .opacity(enabled ? (configuration.isPressed ? 0.76 : 1) : 0.42)
            .foregroundColor(configuration.role == .destructive ? .red : nil)
            .animation(reduceMotion ? nil : .snappy(duration: 0.18), value: configuration.isPressed)
    }
}

struct SlidingHighlight: View {
    let active: Bool
    let namespace: Namespace.ID
    let color: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if active {
            if reduceMotion {
                Capsule().fill(color)
            } else {
                Capsule().fill(color)
                    .matchedGeometryEffect(id: "highlight", in: namespace)
            }
        }
    }
}

struct EditorPage<Content: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let title: String
    let theme: WorkspaceTheme
    var progress: (current: Int, total: Int)? = nil
    var back: (() -> Void)? = nil
    let close: () -> Void
    var cancelTitle: String? = nil
    let actionTitle: String
    let action: () -> Void
    @ViewBuilder let content: () -> Content
    @State private var movingBack = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                if let back {
                    control("Back", icon: "chevron.left") { movingBack = true; back() }
                }
                if let progress {
                    ProgressView(value: Double(progress.current), total: Double(progress.total))
                        .accessibilityLabel("Step \(progress.current) of \(progress.total)")
                } else { Spacer() }
                control("Close", icon: "xmark", action: close)
            }.padding(.horizontal, 18).padding(.top, 14).padding(.bottom, 8)
            if !title.isEmpty {
                Text(title)
                    .font(.system(.title, design: .rounded, weight: .heavy))
                    .accessibilityAddTraits(.isHeader)
                    .id(title)
                    .transition(reduceMotion ? .identity : .push(from: movingBack ? .leading : .trailing))
                    .frame(maxWidth: .infinity, alignment: title == "For what amount?" ? .center : .leading)
                    .padding(.horizontal, 18).padding(.bottom, 12)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 16, content: content)
                    .frame(maxWidth: 580)
                    .padding(.horizontal, 18).padding(.bottom, 18).padding(.top, 2)
                    .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .id(title)
            .onAppear { movingBack = false }
            .transition(reduceMotion ? .identity : .push(from: movingBack ? .leading : .trailing))
            HStack(spacing: 10) {
                if let cancelTitle {
                    Button(action: close) {
                        Text(cancelTitle).font(.headline).frame(maxWidth: .infinity, minHeight: 50)
                            .background(theme.border, in: Capsule())
                    }.buttonStyle(BudgetPressStyle())
                }
                Button { movingBack = false; action() } label: {
                    Text(actionTitle).font(.headline).multilineTextAlignment(.center).minimumScaleFactor(0.75)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .foregroundStyle(.white)
                        .background(progress != nil && (actionTitle == "Continue" || actionTitle.hasPrefix("+")) ? theme.gold : theme.deep, in: Capsule())
                }
                .buttonStyle(BudgetPressStyle())
            }
            .padding(.horizontal, 18).padding(.vertical, 10)
            .frame(maxWidth: 615)
        }
        .foregroundStyle(theme.ink)
        .budgetInputs(theme)
        .background(theme.background.ignoresSafeArea())
    }

    private func control(_ label: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.subheadline.weight(.semibold))
                .frame(width: 44, height: 44)
                .background(theme.surface, in: Circle())
        }.buttonStyle(BudgetPressStyle()).accessibilityLabel(label)
    }
}

struct EditorPanel<Content: View>: View {
    let theme: WorkspaceTheme
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 13, content: content)
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 18))
            .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(theme.border).allowsHitTesting(false) }
    }
}

struct EditorChoices<Value: Hashable>: View {
    @Namespace private var highlight
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let options: [(Value, String)]
    @Binding var selection: Value
    let theme: WorkspaceTheme

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 6)], spacing: 6) {
            ForEach(options.indices, id: \.self) { index in
                let (value, title) = options[index]
                let selected = selection == value
                Button {
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.3)) { selection = value }
                } label: {
                    Text(title).font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(theme.surface.opacity(0.52), in: RoundedRectangle(cornerRadius: 18))
                        .contentShape(Rectangle())
                        .background { SlidingHighlight(active: selected, namespace: highlight, color: theme.surface) }
                        .foregroundStyle(selected ? theme.ink : theme.muted)
                }.buttonStyle(BudgetPressStyle())
                    .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }.padding(5).background(theme.border.opacity(0.65), in: RoundedRectangle(cornerRadius: 15))
    }
}

struct CategoryGrid: View {
    let kind: EntryKind
    @Binding var selection: String
    let theme: WorkspaceTheme
    var additionalNames: [String] = []
    @AppStorage("workspacePreferences.v1") private var preferencesData = Data()
    @State private var search = ""
    @State private var customEntry = false
    @State private var newName = ""
    @ScaledMetric(relativeTo: .footnote) private var tileWidth = 89.0

    private var sections: [CategoryCatalog.Section] {
        let preferences = (try? JSONDecoder().decode(WorkspacePreferences.self, from: preferencesData)) ?? .init()
        return CategoryCatalog.sections(for: kind, groups: preferences.groups, current: selection,
                                        additional: additionalNames, search: search)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            EditorPanel(theme: theme) {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(theme.muted)
                    TextField("Find a category", text: $search).accessibilityLabel("Find a category")
                    if !search.isEmpty {
                        Button("Clear search", systemImage: "xmark.circle.fill") { search = "" }.labelStyle(.iconOnly)
                    }
                }
                if !selection.isEmpty {
                    HStack {
                        Label(selection, systemImage: "checkmark.circle.fill").font(.subheadline.weight(.semibold))
                        Spacer()
                        Button("Clear category", systemImage: "xmark.circle") { selection = "" }.labelStyle(.iconOnly)
                    }.foregroundStyle(theme.positive)
                }
            }
            if sections.isEmpty {
                Text("No categories found").font(.subheadline).foregroundStyle(theme.muted)
            }
            EditorPanel(theme: theme) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 8) {
                    Button {
                        newName = search
                        customEntry = true
                    } label: {
                        VStack {
                            Image(systemName: "plus").frame(width: 40, height: 40).background(theme.background, in: RoundedRectangle(cornerRadius: 10))
                            Text("Add").font(.footnote)
                        }.foregroundStyle(theme.gold).frame(maxWidth: .infinity, minHeight: 78)
                    }
                    ForEach(sections) { section in
                        ForEach(section.categories, id: \.self) { name in
                            tile(name, icon: section.icon, color: palette[abs(section.colorIndex % palette.count)])
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $customEntry) {
            EditorPage(title: "Custom category", theme: theme, close: { customEntry = false },
                       actionTitle: "Use category", action: {
                let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { return }
                customEntry = false
                selection = name
                search = ""
            }) {
                TextField("Category name", text: $newName)
            }.presentationDetents([.medium, .large])
        }
    }

    private func tile(_ name: String, icon: String, color: Color) -> some View {
        let selected = selection.caseInsensitiveCompare(name) == .orderedSame
        return Button {
            selection = name
        } label: {
            VStack(spacing: 6) {
                Image(systemName: selected ? "checkmark" : icon).font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white).frame(width: 41, height: 41)
                    .background(color, in: RoundedRectangle(cornerRadius: 10))
                Text(name).font(.footnote.weight(selected ? .bold : .medium)).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, minHeight: 73)
            .padding(4)
            .background(selected ? color.opacity(0.16) : theme.background.opacity(0.65),
                        in: RoundedRectangle(cornerRadius: 13))
            .overlay { RoundedRectangle(cornerRadius: 13).strokeBorder(selected ? color : Color.clear) }
        }.buttonStyle(BudgetPressStyle())
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct AccountPicker: View {
    @Query private var documents: [StoredFinanceBackup]
    @Binding var selection: String

    var body: some View {
        if let data = documents.first?.document, let backup = try? FinanceBackup(data: data) {
            let accounts = AccountBook(state: backup.state).accounts
            if !accounts.isEmpty {
                let previous = !selection.isEmpty && !accounts.contains(where: { $0.id == selection })
                let options = [("", "Unassigned")] + accounts.map { ($0.id, $0.name) }
                BudgetChoice(title: "Account", selection: $selection,
                             options: previous ? options + [(selection, "Previous account")] : options,
                             icon: "wallet.bifold")
            }
        }
    }
}
