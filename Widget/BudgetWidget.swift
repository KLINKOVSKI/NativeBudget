import SwiftUI
import WidgetKit
import Charts

struct BudgetWidgetEntry: TimelineEntry {
    let date: Date
    let report: WidgetReport?
}

struct BudgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> BudgetWidgetEntry { .init(date: Date(), report: nil) }

    func getSnapshot(in context: Context, completion: @escaping (BudgetWidgetEntry) -> Void) {
        let now = Date()
        completion(.init(date: now, report: context.isPreview ? nil : WidgetBridge.timeline(at: now).first))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<BudgetWidgetEntry>) -> Void) {
        let now = Date()
        let reports = WidgetBridge.timeline(at: now)
        var entries = [BudgetWidgetEntry(date: now, report: reports.first)]
        for report in reports.dropFirst() { entries.append(.init(date: report.start, report: report)) }
        if let last = reports.last { entries.append(.init(date: last.end, report: nil)) }
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(1800))))
    }
}

struct BudgetWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: BudgetWidgetEntry
    private var theme: WorkspaceTheme { .named(entry.report?.theme ?? "Cream") }
    private var green: Color { theme.positive }
    private var coral: Color { theme.negative }

    var body: some View {
        Group {
            switch family {
            case .accessoryInline:
                if let r = entry.report { Text("Left \(Money.format(r.left))").privacySensitive() }
                else { Label("Open Tracking", systemImage: "chart.pie.fill") }
            case .accessoryRectangular:
                if let r = entry.report { balance(r) } else { shortcut }
            case .systemSmall, .systemMedium:
                if let r = entry.report {
                    let wide = family == .systemMedium
                    WidgetSpendingView(spending: wide ? r.wide : r.small, start: r.start,
                                       wide: wide, themeName: r.theme).privacySensitive()
                } else {
                    VStack {
                        shortcut
                        if family == .systemMedium {
                            HStack {
                                action("Expense", "expense", "arrow.up.right", coral)
                                action("Income", "income", "arrow.down.right", green)
                            }
                        }
                    }
                }
            default:
                VStack(alignment: .leading, spacing: 6) {
                    if let r = entry.report {
                        HStack {
                            balance(r)
                            Spacer()
                            metric("Spent", r.spent)
                            metric("Upcoming", r.due)
                        }
                        progress(r)
                        if family == .systemLarge {
                            HStack {
                                metric("Income", r.income)
                                Spacer()
                                metric("Set aside", r.saved)
                                Spacer()
                                metric("Recorded net", r.income - r.spent - r.saved)
                            }
                            if !r.categories.isEmpty {
                                Chart(r.categories) { item in
                                    BarMark(x: .value("Expenses", item.cents), y: .value("Category", item.name))
                                        .foregroundStyle(green)
                                }.chartXAxis(.hidden).frame(maxHeight: 110).privacySensitive()
                            }
                        }
                    } else { shortcut }
                    Spacer(minLength: 0)
                    HStack {
                        action("Expense", "expense", "arrow.up.right", coral)
                        action("Income", "income", "arrow.down.right", green)
                    }
                }
            }
        }
        .widgetURL(URL(string: "nativebudget://tracking"))
        .foregroundStyle(theme.ink)
        .containerBackground(for: .widget) { theme.background }
    }

    private var shortcut: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Budget", systemImage: "chart.pie.fill").font(.caption.bold()).foregroundStyle(green)
            Label("Open Tracking", systemImage: "arrow.right.circle.fill").font(.headline)
                .minimumScaleFactor(0.7)
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func action(_ label: String, _ route: String, _ icon: String, _ color: Color) -> some View {
        Link(destination: URL(string: "nativebudget://" + route)!) {
            Label(label, systemImage: icon).font(.subheadline.bold()).foregroundStyle(color)
                .frame(maxWidth: .infinity, minHeight: 44).background(color.opacity(0.13), in: Capsule())
        }
    }

    private func balance(_ report: WidgetReport) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Left to spend").font(.caption)
            Text(Money.format(report.left)).font(.system(.title3, design: .rounded, weight: .bold))
                .foregroundStyle(report.left < 0 ? coral : green).minimumScaleFactor(0.5).lineLimit(1)
        }.privacySensitive()
    }

    @ViewBuilder private func progress(_ report: WidgetReport) -> some View {
        if report.limit > 0 {
            ProgressView(value: min(1, max(0, 1 - Double(report.left) / Double(report.limit))))
                .tint(report.left < 0 ? coral : green).privacySensitive()
        }
    }

    private func metric(_ label: String, _ amount: Int64) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.caption2).foregroundStyle(.secondary)
            Text(Money.format(amount)).font(.caption.bold()).minimumScaleFactor(0.5).lineLimit(1)
        }.privacySensitive()
    }
}

@main struct BudgetWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "BudgetOverview", provider: BudgetProvider()) { BudgetWidgetView(entry: $0) }
            .configurationDisplayName("Budget overview")
            .description("Compare spending with your limits. Choose categories in Settings → Widgets.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline])
    }
}
