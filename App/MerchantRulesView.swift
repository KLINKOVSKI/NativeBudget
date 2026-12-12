import SwiftData
import SwiftUI

struct MerchantRulesView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var rules: [Rule] = []
    @State private var error: String?

    private struct Rule: Identifiable {
        var id = UUID()
        var pattern = ""
        var category = ""
        var subcategory = ""
        var include = true
    }

    var body: some View {
        Form {
            Section {
                ForEach($rules) { $rule in
                    VStack(alignment: .leading, spacing: 8) {
                        TextField("Merchant contains", text: $rule.pattern)
                        TextField("Category", text: $rule.category)
                        TextField("Subcategory", text: $rule.subcategory)
                        Toggle("Count toward everyday allowance", isOn: $rule.include)
                    }
                }.onDelete { rules.remove(atOffsets: $0) }
                    .onMove { rules.move(fromOffsets: $0, toOffset: $1) }
                Button("Add rule", systemImage: "plus") { rules.append(Rule()) }
            } footer: {
                Text("The first matching rule applies. Transaction edits take precedence.")
            }
            if let error { Text(error).foregroundStyle(.red) }
        }
        .navigationTitle("Merchant rules")
        .toolbar {
            ToolbarItem(placement: .primaryAction) { EditButton() }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", action: save).disabled(rules.contains { trimmed($0.pattern).isEmpty })
            }
        }
        .task {
            do {
                let backup = try BudgetStore.currentBackup(context)
                rules = (backup.state["rules"] as? [[String: Any]] ?? []).map {
                    let name = backup.categoryName($0["category"] as? String ?? "")
                    return Rule(pattern: $0["pattern"] as? String ?? "", category: name == "Uncategorized" ? "" : name,
                                subcategory: $0["sub"] as? String ?? "", include: $0["include"] as? Bool ?? true)
                }
            } catch { self.error = error.localizedDescription }
        }
    }

    private func trimmed(_ value: String) -> String { value.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func save() {
        do {
            try BudgetStore.applyMerchantRules(into: context) { document in
                var categories = document.state["categories"] as? [[String: Any]] ?? []
                document.state["rules"] = rules.map { rule -> [String: Any] in
                    let category = trimmed(rule.category)
                    let id: String
                    if category.isEmpty { id = "" }
                    else if let existing = categories.first(where: { $0["name"] as? String == category })?["id"] as? String { id = existing }
                    else {
                        id = "native-" + category
                        categories.append(["id": id, "name": category, "limit": 0])
                    }
                    return ["pattern": trimmed(rule.pattern), "category": id, "sub": trimmed(rule.subcategory), "include": rule.include]
                }
                document.state["categories"] = categories
            }
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}
