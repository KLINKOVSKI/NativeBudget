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
        BudgetForm {
            Text("The first matching rule applies. Transaction edits take precedence.")
                .font(.footnote).foregroundStyle(.secondary)
            ForEach($rules) { $rule in
                VStack(alignment: .leading, spacing: 8) {
                    TextField("Merchant contains", text: $rule.pattern)
                    TextField("Category", text: $rule.category)
                    TextField("Subcategory", text: $rule.subcategory)
                    Toggle("Count toward everyday allowance", isOn: $rule.include)
                    HStack {
                        let id = rule.id
                        Button { moveRule(id, by: -1) } label: { Image(systemName: "arrow.up") }
                            .accessibilityLabel("Move up").disabled(rules.first?.id == id)
                        Button { moveRule(id, by: 1) } label: { Image(systemName: "arrow.down") }
                            .accessibilityLabel("Move down").disabled(rules.last?.id == id)
                        Spacer()
                        Button(role: .destructive) { rules.removeAll { $0.id == id } } label: {
                            Image(systemName: "trash")
                        }.accessibilityLabel("Remove rule")
                    }
                }
                Divider()
            }
            BudgetAction("Add rule", "plus") { rules.append(Rule()) }
            if let error { Text(error).foregroundStyle(.red) }
        }
        .navigationTitle("Merchant rules")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                BudgetTool("Save", "checkmark", action: save).disabled(rules.contains { trimmed($0.pattern).isEmpty })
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

    private func moveRule(_ id: UUID, by offset: Int) {
        guard let index = rules.firstIndex(where: { $0.id == id }), rules.indices.contains(index + offset) else { return }
        rules.swapAt(index, index + offset)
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
