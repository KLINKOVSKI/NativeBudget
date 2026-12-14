import SwiftUI

extension Color {
    init(hex: UInt32) { self.init(red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255) }
}
struct WorkspaceTheme {
    let background: Color
    let surface: Color
    let ink: Color
    let muted: Color
    let border: Color
    let header: Color
    let deep: Color
    let gold: Color
    let positive: Color
    let negative: Color
    static func named(_ name: String) -> Self {
        let values: [String: [UInt32]] = [
            "Cream": [0xf5f1e9,0xffffff,0x302b25,0x786f65,0xebe5db,0x3e7c5e,0x14392f,0x8b6c3e,0x397858,0xbc4943],
            "Forest": [0xe7eee8,0xffffff,0x263c31,0x5b7064,0xd7e2d9,0x32654a,0x234b36,0x668359,0x32654a,0xb34a59],
            "Ocean": [0xeaf1f6,0xffffff,0x263b4b,0x586d7d,0xd7e3ed,0x286488,0x173f60,0x387d9f,0x397858,0xb34a59],
            "Lavender": [0xf0edf8,0xffffff,0x3b324e,0x6d627d,0xe3dced,0x7255a3,0x49336f,0x8666b3,0x397858,0xb34a59],
            "Rose": [0xf8eeee,0xfffdfc,0x47343a,0x79656c,0xeddee2,0xa45169,0x713448,0xb96880,0x397858,0xb34a59],
            "Dark": [0x10151e,0x1b2330,0xedf1f7,0xaeb9ca,0x354153,0x304c68,0x203b5a,0xa7bdd3,0x9fd6ac,0xefa6ad]
        ]
        let c = (values[name] ?? values["Cream"]!).map { Color(hex: $0) }
        return .init(background:c[0],surface:c[1],ink:c[2],muted:c[3],border:c[4],header:c[5],deep:c[6],gold:c[7],positive:c[8],negative:c[9])
    }
}

// Shared by WidgetKit and the in-app preview.
struct WidgetSpendingView: View {
    let spending: WidgetSpending
    let start: Date
    let wide: Bool
    let themeName: String
    private var theme: WorkspaceTheme { .named(themeName) }
    private var total: WidgetSpending.Row { spending.total }
    private var accent: Color { themeName == "Dark" ? theme.gold : theme.header }

    private func status(_ row: WidgetSpending.Row) -> Color {
        guard let ratio = row.ratio else { return theme.muted }
        if ratio > 1 { return theme.negative }
        if ratio >= 0.8 { return themeName == "Dark" ? Color(hex: 0xffbd67) : Color(hex: 0xb96108) }
        return theme.positive
    }

    private func amount(_ value: Int64) -> String {
        (Decimal(value) / 100).formatted(.number.precision(.fractionLength(0...2)))
    }

    var body: some View {
        GeometryReader { proxy in
            let height = proxy.size.height
            let size = min(14, max(10, height / (wide ? 10.7 : 11.5)))
            if wide {
                HStack(spacing: 11) {
                    summary
                        .frame(width: proxy.size.width * 0.31)
                    Rectangle().fill(theme.border).frame(width: 1)
                    rows(size)
                }.frame(height: height)
            } else {
                VStack(spacing: 3) {
                    HStack(spacing: 4) {
                        Text(month).font(.system(size: size, weight: .semibold))
                        Spacer(minLength: 0)
                        Text("€" + amount(total.spent)).font(.system(size: size * 1.34, weight: .bold, design: .rounded))
                            .foregroundStyle(accent)
                    }
                    rows(size)
                }.frame(height: height)
            }
        }.foregroundStyle(theme.ink).minimumScaleFactor(0.66).lineLimit(1)
    }

    private var month: String {
        start.formatted(.dateTime.month(.abbreviated)) + " spent"
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(month).font(.system(size: 13, weight: .semibold))
            Text("€" + amount(total.spent)).font(.system(size: 25, weight: .bold, design: .rounded))
            Text(total.limit > 0 ? "of €" + amount(total.limit) : "No limit")
                .font(.system(size: 12)).foregroundStyle(theme.muted)
            if let ratio = total.ratio {
                ZStack {
                    Circle().stroke(theme.border, lineWidth: 7)
                    Circle().trim(from: 0, to: min(1, max(0, ratio)))
                        .stroke(ratio >= 0.8 ? status(total) : accent, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text(ratio.formatted(.percent.precision(.fractionLength(0))))
                        .font(.system(size: 15, weight: .bold, design: .rounded)).padding(5)
                }.aspectRatio(1, contentMode: .fit).padding(5)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func rows(_ size: CGFloat) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(spending.rows.enumerated()), id: \.offset) { _, row in
                VStack(spacing: 2) {
                    HStack(spacing: 3) {
                        if !wide { Circle().fill(status(row)).frame(width: 6, height: 6) }
                        Text(row.name).fontWeight(.semibold)
                        Spacer(minLength: 0)
                        Text(amount(row.spent)).bold().foregroundStyle((row.ratio ?? 0) > 1 ? theme.negative : theme.ink)
                        Text(row.limit > 0 ? "/ " + amount(row.limit) : "/ —").foregroundStyle(theme.muted)
                    }.font(.system(size: size, design: .rounded)).monospacedDigit()
                    if wide {
                        GeometryReader { track in
                            Capsule().fill(theme.border).overlay(alignment: .leading) {
                                Capsule().fill(status(row))
                                    .frame(width: track.size.width * min(1, max(0, row.ratio ?? 0)))
                            }
                        }.frame(height: 3)
                    }
                }.frame(maxHeight: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(row.name + ", " + Money.format(row.spent) + (row.limit > 0 ? " of " + Money.format(row.limit) : ", no limit"))
            }
        }
    }
}
