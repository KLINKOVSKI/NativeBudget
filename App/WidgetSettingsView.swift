import SwiftUI
import SwiftData

struct WidgetSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @AppStorage("workspaceTheme") private var themeName = "Cream"
    @State private var draft = WidgetPreferences.load()
    @State private var wide = true
    @State private var selected: WorkspaceRow?
    @State private var saveFailed = false
    let options: [WorkspaceRow]
    let start: Date

    private var theme: WorkspaceTheme { .named(themeName) }
    private var choices: WidgetChoices {
        (wide ? draft.wide : draft.small) ?? WidgetSpending.defaults(options)
    }
    private var ids: [String] { choices.visible(in: options) }
    private var shown: [WorkspaceRow] { ids.compactMap { id in options.first { $0.id == id } } }
    private var other: [WorkspaceRow] { options.filter { !ids.contains($0.id) && !choices.excluded.contains($0.id) } }
    private var excluded: [WorkspaceRow] { options.filter { choices.excluded.contains($0.id) } }
    private var spending: WidgetSpending { WidgetSpending(options, choices: choices) }

    private func update(_ value: WidgetChoices) {
        if wide { draft.wide = value } else { draft.small = value }
    }

    private func move(_ item: WorkspaceRow, to place: String, replacing: String? = nil) {
        var value = choices
        value.shown = ids.filter { $0 != item.id }
        value.excluded.remove(item.id)
        if place == "Excluded" { value.excluded.insert(item.id) }
        if place == "Show" {
            if let replacing, let index = value.shown.firstIndex(of: replacing) {
                value.shown[index] = item.id
            } else if value.shown.count < 4 {
                value.shown.append(item.id)
            }
        }
        update(value)
        selected = nil
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 4) {
                sizeButton("Small", false)
                sizeButton("Wide", true)
            }.padding(4).background(theme.border, in: Capsule()).padding(.horizontal)
            WidgetSpendingView(spending: spending, start: start, wide: wide, themeName: themeName)
                .padding(14).frame(maxWidth: wide ? 338 : 158).frame(height: 158)
                .background(theme.background, in: RoundedRectangle(cornerRadius: 23))
                .overlay { RoundedRectangle(cornerRadius: 23).stroke(theme.muted.opacity(0.3)) }
                .shadow(color: .black.opacity(0.08), radius: 5, y: 3)
            categoryList
        }
        .foregroundStyle(theme.ink).background(theme.background)
        .navigationTitle("Widgets").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                BudgetTool("Save widgets", "checkmark") {
                    do {
                        UserDefaults.standard.set(try JSONEncoder().encode(draft), forKey: WidgetPreferences.key)
                        BudgetStore.refreshWidget(context, force: true)
                        dismiss()
                    } catch { saveFailed = true }
                }
            }
        }
        .alert("Could not save widget settings", isPresented: $saveFailed) { Button("OK") {} }
        .sheet(item: $selected) { item in
            destinations(item).presentationDetents([.medium, .large])
        }
    }

    private func sizeButton(_ title: String, _ value: Bool) -> some View {
        Button { wide = value } label: {
            Text(title).font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 42)
                .foregroundStyle(wide == value ? Color.white : theme.ink)
                .background(wide == value ? theme.header : Color.clear, in: Capsule())
        }.buttonStyle(BudgetPressStyle()).accessibilityAddTraits(wide == value ? .isSelected : [])
    }

    private var categoryList: some View {
        List {
            Section {
                ForEach(shown) { item in category(item) }
                    .onMove { from, to in
                        var value = choices
                        value.shown = ids
                        value.shown.move(fromOffsets: from, toOffset: to)
                        update(value)
                    }
                if shown.isEmpty { Text("Choose up to four categories from Other.").font(.callout) }
            } header: { Text("Shown separately · " + String(shown.count) + "/4").accessibilityIdentifier("shown-\(shown.count)") }
            footer: { Text("Tap a row to move it. Hold and drag to reorder. A dash means no limit is set.") }
            .listRowBackground(theme.surface)
            Section {
                ForEach(other) { item in category(item) }
                HStack {
                    Text("Other limit")
                    Spacer()
                    Text(Money.format(spending.rows.last?.limit ?? 0))
                }.font(.subheadline.bold())
            } header: { Text("Grouped in Other") }
            footer: { Text("New categories go here after you customise this size. Limits follow your budget period.") }
            .listRowBackground(theme.surface)
            Section {
                ForEach(excluded) { item in category(item) }
                if excluded.isEmpty { Text("No exclusions").foregroundStyle(theme.muted) }
            } header: { Text("Excluded") }
            footer: { Text("Excluded spending and limits do not count toward this widget’s total. Only visible category names and summary amounts are shared with the widget.") }
            .listRowBackground(theme.surface)
        }.scrollContentBackground(.hidden).listStyle(.insetGrouped)
    }

    private func category(_ item: WorkspaceRow) -> some View {
        Button { selected = item } label: {
            HStack {
                Image(systemName: ids.contains(item.id) ? "line.3.horizontal" : "arrow.up.arrow.down.circle")
                    .foregroundStyle(theme.gold)
                Text(item.name).lineLimit(2)
                Spacer()
                Text(item.planned > 0 ? Money.format(item.planned) : "—").foregroundStyle(theme.muted)
                Image(systemName: "chevron.right").font(.caption)
            }.frame(minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel("Move " + item.name)
    }

    private func destinations(_ item: WorkspaceRow) -> some View {
        BudgetForm {
            Text(item.name).font(.title2.bold())
            if !ids.contains(item.id) {
                if shown.count == 4 {
                    Text("Choose a category to move to Other in its place.").foregroundStyle(theme.muted)
                    ForEach(shown) { existing in
                        BudgetAction("Replace " + existing.name, "arrow.triangle.2.circlepath") {
                            move(item, to: "Show", replacing: existing.id)
                        }
                    }
                } else {
                    BudgetAction("Show separately", "plus.circle") { move(item, to: "Show") }
                }
            }
            if ids.contains(item.id) || choices.excluded.contains(item.id) {
                BudgetAction("Move to Other", "square.stack") { move(item, to: "Other") }
            }
            if !choices.excluded.contains(item.id) {
                BudgetAction("Exclude from total", "eye.slash") { move(item, to: "Excluded") }
            }
            BudgetAction("Cancel", "xmark") { selected = nil }
        }.foregroundStyle(theme.ink)
    }
}
