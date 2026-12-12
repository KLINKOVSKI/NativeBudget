import SwiftUI
import WidgetKit
import SwiftData
import Charts

struct BudgetWidgetEntry: TimelineEntry {
    let date: Date
    let summary: MonthSummary?
}
struct BudgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> BudgetWidgetEntry { .init(date: Date(), summary: MonthSummary(entries: [])) }
    func getSnapshot(in context: Context, completion: @escaping (BudgetWidgetEntry) -> Void) { completion(load()) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<BudgetWidgetEntry>) -> Void) {
        completion(Timeline(entries: [load()], policy: .after(Date().addingTimeInterval(30 * 60))))
    }
    private func load() -> BudgetWidgetEntry {
        do {
            let now = Date()
            let calendar = Calendar.current
            let initial = WorkspacePeriod(month: now, startDay: BudgetStore.widgetStartDay, calendar: calendar)
            let previous = calendar.date(byAdding: .month, value: -1, to: now) ?? now
            let period = initial.contains(now) ? initial : WorkspacePeriod(month: previous, startDay: BudgetStore.widgetStartDay, calendar: calendar)
            let container = try BudgetStore.container(requireShared: true)
            let context = ModelContext(container)
            let start = period.start
            let end = period.end
            let values = try context.fetch(FetchDescriptor<StoredEntry>(predicate: #Predicate { $0.date >= start && $0.date < end })).map(\.value)
            return .init(date: period.start, summary: MonthSummary(entries: values, period: period))
        } catch {
            return .init(date: Date(), summary: nil)
        }
    }
}
struct BudgetWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: BudgetWidgetEntry
    var body: some View {
        Group {
            if let summary = entry.summary {
                switch family {
                case .accessoryRectangular: VStack(alignment: .leading) { Text("Remaining budget").font(.caption); Text(Money.format(summary.remaining)).font(.headline) }
                case .accessoryInline: Text("Budget: \(Money.format(summary.remaining))")
                default:
                    VStack(alignment: .leading, spacing: 8) {
                        Text(entry.date.formatted(.dateTime.month(.wide).year())).font(.caption).foregroundStyle(.secondary)
                        Text("Remaining").font(.caption)
                        Text(Money.format(summary.remaining)).font(.system(.title2, design: .rounded, weight: .semibold)).minimumScaleFactor(0.5).lineLimit(1)
                        if family != .systemSmall {
                            HStack { value("Income", summary.income, .green); Spacer(); value("Expenses", summary.expenses, .primary); Spacer(); value("Set aside", summary.setAside, .blue) }
                        } else { Text("Spent \(Money.format(summary.expenses))").font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.6) }
                        if summary.income > 0 { ProgressView(value: min(1, max(0, Double(summary.expenses + summary.setAside) / Double(summary.income)))) }
                        if family == .systemLarge && !summary.categories.isEmpty {
                            Chart(summary.categories.prefix(5)) { item in BarMark(x: .value("Expenses", item.cents), y: .value("Category", item.name)).foregroundStyle(.blue) }.chartXAxis(.hidden).frame(maxHeight: 130)
                        }
                        Spacer(minLength: 0)
                    }
                }
            } else { Text("Shared storage unavailable").font(.caption) }
        }.containerBackground(.background, for: .widget)
    }
    private func value(_ label: String, _ cents: Int64, _ color: Color) -> some View { VStack(alignment: .leading) { Text(label).font(.caption2).foregroundStyle(.secondary); Text(Money.format(cents)).font(.caption.weight(.semibold)).foregroundStyle(color).minimumScaleFactor(0.5).lineLimit(1) } }
}
@main struct BudgetWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "BudgetOverview", provider: BudgetProvider()) { BudgetWidgetView(entry: $0) }.configurationDisplayName("Budget overview").description("Your monthly income, expenses, savings and remaining amount.").supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline])
    }
}
