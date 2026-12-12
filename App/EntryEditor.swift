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
    @State private var showCategories = false
    let existing: StoredEntry?
    let categoryHistory: [EntryKind: [String]]
    @State private var date: Date
    @State private var merchant: String
    @State private var amount: String
    @State private var category: String
    @State private var kind: EntryKind
    @State private var notes: String
    @State private var subcategory: String
    @State private var included: Bool
    @State private var splits: [SplitDraft]
    @State private var error: String?
    @State private var confirmingRemoval = false

    init(date: Date, existing: StoredEntry? = nil, initialKind: EntryKind = .expense,
         categoryHistory: [EntryKind: [String]] = [:]) {
        self.existing = existing
        self.categoryHistory = categoryHistory
        let record = existing?.value
        _date = State(initialValue: record?.date ?? date)
        _merchant = State(initialValue: record?.merchant ?? "")
        _amount = State(initialValue: record.map { Self.amountText($0.cents) } ?? "")
        _category = State(initialValue: record?.category ?? "")
        _kind = State(initialValue: record?.kind ?? initialKind)
        _notes = State(initialValue: record?.notes ?? "")
        _subcategory = State(initialValue: record?.subcategory ?? "")
        _included = State(initialValue: record?.included ?? true)
        _splits = State(initialValue: record?.splits?.map {
            SplitDraft(category: $0.category, subcategory: $0.subcategory, amount: Self.amountText($0.cents))
        } ?? [])
    }

    private var theme: WorkspaceTheme { .named(themeName) }
    private var title: String {
        if existing != nil { return "Edit transaction" }
        return ["Add transaction", "Choose a category", "Review transaction"][step]
    }
    private var hasName: Bool { !merchant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        EditorPage(title: title, theme: theme, progress: existing == nil ? (step + 1, 3) : nil,
                   back: existing == nil && step > 0 ? { move(to: step - 1) } : nil,
                   close: { dismiss() }, actionTitle: existing != nil || step == 2 ? "Save transaction" : "Continue",
                   action: advance) {
            if existing != nil {
                transactionFields
                categoryButton
                detailFields
                removalActions
            } else {
                switch step {
                case 0: transactionFields
                case 1: categoryGrid
                default:
                    categoryButton
                    detailFields
                }
            }
            if let error { Text(error).font(.subheadline).foregroundStyle(theme.negative) }
        }
        .sheet(isPresented: $showCategories) {
            EditorPage(title: "Choose a category", theme: theme, close: { showCategories = false },
                       actionTitle: "Done", action: { showCategories = false }) {
                categoryGrid
            }
        }
        .confirmationDialog("Remove this transaction?", isPresented: $confirmingRemoval, titleVisibility: .visible) {
            Button("Remove", role: .destructive, action: remove)
            Button("Cancel", role: .cancel) {}
        }
    }

    private var categoryGrid: some View {
        CategoryGrid(kind: kind, selection: $category, theme: theme, additionalNames: categoryHistory[kind] ?? [])
    }

    private var transactionFields: some View {
        VStack(spacing: 14) {
            EditorChoices(options: EntryKind.allCases.map { ($0, $0.title) }, selection: $kind, theme: theme)
                .onChange(of: kind) { _, _ in if existing == nil { category = "" } }
            EditorPanel(theme: theme) {
                Text("Amount (€)").font(.subheadline.weight(.medium)).foregroundStyle(theme.muted)
                TextField("0.00", text: $amount)
                    .font(.system(.largeTitle, design: .rounded, weight: .semibold)).monospacedDigit()
                    .keyboardType(existing == nil ? .decimalPad : .numbersAndPunctuation)
                    .accessibilityLabel("Amount in euros")
                Divider()
                TextField("Name or merchant", text: $merchant).textInputAutocapitalization(.words)
                Divider()
                DatePicker("Date", selection: $date, displayedComponents: .date).datePickerStyle(.compact)
            }
        }
    }

    private var categoryButton: some View {
        Button { showCategories = true } label: {
            EditorPanel(theme: theme) {
                HStack {
                    Label(category.isEmpty ? "Choose a category" : category, systemImage: "tag")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                }
            }
        }.buttonStyle(.plain)
    }

    private var detailFields: some View {
        EditorPanel(theme: theme) {
            TextField("Subcategory", text: $subcategory)
            Divider()
            TextField("Notes or tags", text: $notes, axis: .vertical).lineLimit(2...5)
            if kind == .expense {
                Toggle("Count toward everyday allowance", isOn: $included).font(.subheadline)
                Divider()
                splitFields
            }
        }
    }

    private var removalActions: some View {
        VStack(spacing: 12) {
            if existing?.source == "csv" { Button("Restore imported values", action: resetImport) }
            Button(existing?.source == "csv" ? "Exclude imported payment" : "Delete transaction", role: .destructive) {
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
            Button("Add split", systemImage: "plus", action: { splits.append(SplitDraft()) })
            if !splits.isEmpty {
                let sum = splits.compactMap { try? Money.cents($0.amount) }.reduce(0, +)
                LabeledContent("Split total", value: Money.format(sum))
            }
        }.font(.subheadline)
    }

    private func move(to next: Int) {
        error = nil
        withAnimation(.easeInOut(duration: 0.2)) { step = next }
    }

    private func advance() {
        guard hasName else { error = "Enter a name or merchant."; return }
        if existing != nil || step == 2 { save(); return }
        do {
            let cents = try Money.cents(amount)
            guard cents > 0 || kind == .expense else { throw BudgetError.invalidAmount }
            move(to: step + 1)
        } catch { self.error = error.localizedDescription }
    }

    private static func amountText(_ cents: Int64) -> String {
        NSDecimalNumber(decimal: Decimal(cents) / 100).stringValue
    }

    private func save() {
        do {
            let cents = try Money.cents(amount)
            guard cents > 0 || kind == .expense else { throw BudgetError.invalidAmount }
            let parts: [ExpenseSplit] = try kind == .expense ? splits.map {
                ExpenseSplit(category: $0.category.trimmingCharacters(in: .whitespacesAndNewlines),
                             subcategory: $0.subcategory, cents: try Money.cents($0.amount))
            } : []
            guard parts.isEmpty || parts.reduce(0, { $0 + $1.cents }) == cents else {
                error = "Split amounts must add up to the transaction amount."
                return
            }
            let fallback = kind == .expense ? "Uncategorized" : kind.title
            let name = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
            let group = category.trimmingCharacters(in: .whitespacesAndNewlines)
            var entry = LedgerEntry(date: date, merchant: name, cents: cents,
                                    category: group.isEmpty ? fallback : group, kind: kind)
            entry.notes = notes
            entry.card = existing?.card
            entry.account = existing?.account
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

struct EditorPage<Content: View>: View {
    let title: String
    let theme: WorkspaceTheme
    var progress: (current: Int, total: Int)? = nil
    var back: (() -> Void)? = nil
    let close: () -> Void
    let actionTitle: String
    let action: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                if let back {
                    control("Back", icon: "arrow.left", action: back)
                }
                if let progress {
                    ProgressView(value: Double(progress.current), total: Double(progress.total))
                        .accessibilityLabel("Step \(progress.current) of \(progress.total)")
                } else { Spacer() }
                control("Close", icon: "xmark", action: close)
            }.padding(.horizontal, 18).padding(.top, 14).padding(.bottom, 8)
            Text(title)
                .font(.system(.largeTitle, design: .rounded, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 22).padding(.bottom, 14)
            ScrollView {
                VStack(alignment: .leading, spacing: 16, content: content)
                    .frame(maxWidth: 580)
                    .padding(.horizontal, 18).padding(.bottom, 18).padding(.top, 2)
                    .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .id(title)
            Button(action: action) {
                Text(actionTitle).font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .foregroundStyle(.white)
                    .background(theme.deep, in: RoundedRectangle(cornerRadius: 16))
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 18).padding(.vertical, 10)
            .frame(maxWidth: 615)
        }
        .foregroundStyle(theme.ink)
        .tint(theme.gold)
        .background(theme.background.ignoresSafeArea())
    }

    private func control(_ label: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.subheadline.weight(.semibold))
                .frame(width: 44, height: 44)
                .background(theme.surface, in: Circle())
        }.buttonStyle(.plain).accessibilityLabel(label)
    }
}

struct EditorPanel<Content: View>: View {
    let theme: WorkspaceTheme
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 13, content: content)
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 18))
            .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(theme.border) }
    }
}

struct EditorChoices<Value: Hashable>: View {
    let options: [(Value, String)]
    @Binding var selection: Value
    let theme: WorkspaceTheme

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 6)], spacing: 6) {
            ForEach(options.indices, id: \.self) { index in
                let (value, title) = options[index]
                let selected = selection == value
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) { selection = value }
                } label: {
                    Text(title).font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .background(selected ? theme.surface : Color.clear, in: RoundedRectangle(cornerRadius: 11))
                        .foregroundStyle(selected ? theme.ink : theme.muted)
                }.buttonStyle(.plain)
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
            ForEach(sections) { section in
                EditorPanel(theme: theme) {
                    Text(section.name).font(.headline).accessibilityAddTraits(.isHeader)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: tileWidth), spacing: 10)], spacing: 10) {
                        ForEach(section.categories, id: \.self) { name in
                            tile(name, icon: section.icon, color: palette[abs(section.colorIndex % palette.count)])
                        }
                    }
                }
            }
            Button("Custom category", systemImage: "plus") {
                newName = search.isEmpty ? selection : search
                customEntry = true
            }.font(.subheadline.weight(.semibold))
        }
        .alert("Custom category", isPresented: $customEntry) {
            TextField("Category name", text: $newName)
            Button("Use category") {
                let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty { selection = name; search = "" }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func tile(_ name: String, icon: String, color: Color) -> some View {
        let selected = selection.caseInsensitiveCompare(name) == .orderedSame
        return Button {
            selection = name
        } label: {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(color).frame(width: 38, height: 38)
                    .background(color.opacity(0.16), in: RoundedRectangle(cornerRadius: 11))
                Text(name).font(.footnote.weight(.medium)).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, minHeight: 73)
            .padding(4)
            .background(selected ? color.opacity(0.16) : theme.background.opacity(0.65),
                        in: RoundedRectangle(cornerRadius: 13))
            .overlay { RoundedRectangle(cornerRadius: 13).strokeBorder(selected ? color : Color.clear) }
        }.buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
