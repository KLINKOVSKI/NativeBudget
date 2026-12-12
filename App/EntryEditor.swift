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
    let existing: StoredEntry?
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

    init(date: Date, existing: StoredEntry? = nil, initialKind: EntryKind = .expense) {
        self.existing = existing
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

    var body: some View {
        NavigationStack {
            Form {
                Section("Transaction") {
                    Picker("Type", selection: $kind) {
                        ForEach(EntryKind.allCases) { Text($0.title).tag($0) }
                    }
                    TextField("Name / merchant", text: $merchant)
                    TextField("Amount (EUR)", text: $amount).keyboardType(existing == nil ? .decimalPad : .numbersAndPunctuation)
                    TextField("Category", text: $category)
                    DatePicker("Date", selection: $date, displayedComponents: .date)
                }
                Section("Details") {
                    TextField("Subcategory", text: $subcategory)
                    TextField("Notes / tags", text: $notes, axis: .vertical).lineLimit(2...5)
                    if kind == .expense {
                        Toggle("Count toward everyday allowance", isOn: $included)
                    }
                }
                if kind == .expense { splitSection }
                if let existing {
                    Section {
                        if existing.source == "csv" {
                            Button("Restore imported values", action: resetImport)
                        }
                        Button(existing.source == "csv" ? "Exclude imported payment" : "Delete transaction", role: .destructive) {
                            confirmingRemoval = true
                        }
                    }
                }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle(existing == nil ? "New transaction" : "Edit transaction")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(merchant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .confirmationDialog("Remove this transaction?", isPresented: $confirmingRemoval, titleVisibility: .visible) {
                Button("Remove", role: .destructive, action: remove)
                Button("Cancel", role: .cancel) {}
            }
        }
    }

    private var splitSection: some View {
        Section("Split across categories") {
            ForEach($splits) { $split in
                VStack(alignment: .leading) {
                    TextField("Category", text: $split.category)
                    TextField("Subcategory", text: $split.subcategory)
                    TextField("Amount (EUR)", text: $split.amount).keyboardType(.numbersAndPunctuation)
                }
            }.onDelete { splits.remove(atOffsets: $0) }
            Button("Add split", systemImage: "plus") { splits.append(SplitDraft()) }
            if !splits.isEmpty {
                let sum = splits.compactMap { try? Money.cents($0.amount) }.reduce(0, +)
                LabeledContent("Split total", value: Money.format(sum))
            }
        }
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
