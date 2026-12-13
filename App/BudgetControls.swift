import SwiftUI

/// Secondary actions have one continuous hit target, even beside a text field.
struct BudgetAction: View {
    let title: String
    let icon: String
    let role: ButtonRole?
    let action: () -> Void
    @AppStorage("workspaceTheme") private var themeName = "Cream"

    init(_ title: String, _ icon: String, role: ButtonRole? = nil, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.role = role
        self.action = action
    }

    var body: some View {
        let theme = WorkspaceTheme.named(themeName)
        let tint = role == .destructive ? theme.negative : theme.gold
        Button(role: role, action: action) {
            HStack(spacing: 9) {
                Image(systemName: icon).foregroundStyle(tint).accessibilityHidden(true)
                Text(title).foregroundStyle(role == .destructive ? theme.negative : theme.ink)
                    .multilineTextAlignment(.center)
            }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 12).padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
            .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(tint.opacity(0.24)).allowsHitTesting(false) }
            .contentShape(Rectangle())
        }.buttonStyle(BudgetPressStyle())
    }
}

struct BudgetTool: View {
    let title: String
    let icon: String
    let action: () -> Void
    @AppStorage("workspaceTheme") private var themeName = "Cream"

    init(_ title: String, _ icon: String, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.action = action
    }

    var body: some View {
        let theme = WorkspaceTheme.named(themeName)
        Button(action: action) {
            Image(systemName: icon).font(.body.bold())
                .foregroundStyle(icon == "xmark" ? theme.ink : Color.white)
                .frame(width: 36, height: 36)
                .background(icon == "xmark" ? theme.border : theme.deep, in: Circle())
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }.buttonStyle(BudgetPressStyle()).accessibilityLabel(title)
    }
}

struct BudgetFieldStyle: TextFieldStyle {
    let theme: WorkspaceTheme

    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration.modifier(FieldSurface(theme: theme))
    }

    private struct FieldSurface: ViewModifier {
        let theme: WorkspaceTheme
        @FocusState private var focused: Bool

        func body(content: Content) -> some View {
            content.focused($focused)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .frame(minHeight: 48)
            .background(theme.border.opacity(0.45), in: RoundedRectangle(cornerRadius: 14))
            .overlay {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(focused ? theme.gold : Color.clear, lineWidth: 1.5)
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .simultaneousGesture(TapGesture().onEnded { focused = true })
        }
    }
}

struct BudgetSwitch: ToggleStyle {
    let theme: WorkspaceTheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        Button {
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) { configuration.isOn.toggle() }
        } label: {
            HStack {
                configuration.label.foregroundStyle(theme.ink)
                Spacer()
                Capsule().fill(configuration.isOn ? theme.deep : theme.muted.opacity(0.35))
                    .frame(width: 52, height: 30)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle().fill(.white).frame(width: 24, height: 24)
                            .overlay {
                                if configuration.isOn {
                                    Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(theme.deep)
                                }
                            }.padding(3)
                    }
            }.frame(minHeight: 48).contentShape(Rectangle())
        }
        .buttonStyle(BudgetPressStyle())
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch) }
    }
}

struct BudgetDisclosure: DisclosureGroupStyle {
    let theme: WorkspaceTheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(reduceMotion ? nil : .snappy) { configuration.isExpanded.toggle() }
            } label: {
                HStack {
                    configuration.label
                    Spacer(minLength: 6)
                    Image(systemName: "chevron.down").font(.caption.bold()).foregroundStyle(theme.gold)
                        .rotationEffect(.degrees(configuration.isExpanded ? 180 : 0))
                }.padding(.horizontal, 12).frame(minHeight: 48)
                    .background(theme.gold.opacity(0.09), in: RoundedRectangle(cornerRadius: 14))
                    .contentShape(Rectangle())
            }.buttonStyle(BudgetPressStyle())
                .accessibilityValue(configuration.isExpanded ? "Expanded" : "Collapsed")
            if configuration.isExpanded { configuration.content }
        }
    }
}

extension View {
    func budgetInputs(_ theme: WorkspaceTheme) -> some View {
        self.textFieldStyle(BudgetFieldStyle(theme: theme))
            .toggleStyle(BudgetSwitch(theme: theme))
            .disclosureGroupStyle(BudgetDisclosure(theme: theme))
            .buttonStyle(BudgetPressStyle())
            .tint(theme.gold)
    }
}

struct BudgetForm<Content: View>: View {
    @AppStorage("workspaceTheme") private var themeName = "Cream"
    @ViewBuilder let content: () -> Content

    var body: some View {
        let theme = WorkspaceTheme.named(themeName)
        ScrollView {
            VStack(alignment: .leading, spacing: 16, content: content)
                .padding(16).frame(maxWidth: 600, alignment: .leading)
                .background(theme.surface, in: RoundedRectangle(cornerRadius: 22))
                .padding(16).frame(maxWidth: .infinity)
        }.scrollDismissesKeyboard(.interactively)
            .background(theme.background.ignoresSafeArea())
            .foregroundStyle(theme.ink).budgetInputs(theme)
    }
}

struct BudgetCounter: View {
    let title: String
    @Binding var value: Int
    let bounds: ClosedRange<Int>
    @AppStorage("workspaceTheme") private var themeName = "Cream"

    init(_ title: String, value: Binding<Int>, in bounds: ClosedRange<Int>) {
        self.title = title
        _value = value
        self.bounds = bounds
    }

    private func control(_ delta: Int) -> some View {
        let theme = WorkspaceTheme.named(themeName)
        return Button { if bounds.contains(value + delta) { value += delta } } label: {
            Image(systemName: delta < 0 ? "minus" : "plus").font(.headline)
                .foregroundStyle(theme.gold).frame(width: 46, height: 46)
                .background(theme.gold.opacity(0.12), in: Circle())
        }.buttonStyle(BudgetPressStyle()).buttonRepeatBehavior(.enabled)
            .disabled(!bounds.contains(value + delta))
            .accessibilityLabel(delta < 0 ? "Decrease" : "Increase")
    }

    var body: some View {
        HStack {
            Text(title).font(.subheadline.weight(.semibold)).monospacedDigit()
            Spacer()
            control(-1)
            control(1)
        }.accessibilityElement(children: .contain)
    }
}

struct BudgetSegments<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let options: [(Value, String)]
    let onColor: Bool
    let activeColor: Color?
    @AppStorage("workspaceTheme") private var themeName = "Cream"
    @Namespace private var indicator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var size

    init(_ title: String, selection: Binding<Value>, options: [(Value, String)], onColor: Bool = false, activeColor: Color? = nil) {
        self.activeColor = activeColor
        self.onColor = onColor
        self.title = title
        _selection = selection
        self.options = options
    }

    var body: some View {
        let theme = WorkspaceTheme.named(themeName)
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        layout {
            ForEach(options.indices, id: \.self) { index in
                let (value, name) = options[index]
                let active = value == selection
                Button {
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.26)) { selection = value }
                } label: {
                    HStack(spacing: 4) {
                        if title == "Goals" && !size.isAccessibilitySize {
                            Image(systemName: index == 0 ? "target" : index == 1 ? "building.columns" : "chart.line.uptrend.xyaxis")
                                .font(.caption2)
                        }
                        Text(name).font(.subheadline.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.75)
                    }
                        .foregroundStyle(active ? (activeColor ?? theme.gold) : onColor ? Color.white : theme.muted)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background { SlidingHighlight(active: active, namespace: indicator, color: theme.surface) }
                        .contentShape(Rectangle())
                }.buttonStyle(BudgetPressStyle())
                    .accessibilityAddTraits(active ? .isSelected : [])
            }
        }.padding(.horizontal, 3).background(onColor ? Color.white.opacity(0.14) : theme.border.opacity(0.7), in: RoundedRectangle(cornerRadius: 26))
            .overlay { RoundedRectangle(cornerRadius: 26).stroke(onColor ? Color.white.opacity(0.35) : theme.border).allowsHitTesting(false) }
            .accessibilityElement(children: .contain).accessibilityLabel(title)
    }
}

struct BudgetChoice: View {
    let title: String
    @Binding var selection: String
    let options: [(String, String)]
    var icon = "tag"
    @State private var showing = false
    @State private var search = ""
    @AppStorage("workspaceTheme") private var themeName = "Cream"

    private var theme: WorkspaceTheme { .named(themeName) }

    var body: some View {
        Button { search = ""; showing = true } label: {
            HStack(spacing: 10) {
                Image(systemName: icon).foregroundStyle(theme.gold).frame(width: 24)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.caption).foregroundStyle(theme.muted)
                    Text(options.first { $0.0 == selection }?.1 ?? selection)
                        .font(.subheadline.bold()).foregroundStyle(theme.ink)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.down").font(.caption.bold()).foregroundStyle(theme.gold)
            }.padding(12).frame(maxWidth: .infinity, minHeight: 58)
                .background(theme.border.opacity(0.45), in: RoundedRectangle(cornerRadius: 16))
                .contentShape(Rectangle())
        }.buttonStyle(BudgetPressStyle())
            .sheet(isPresented: $showing) {
                VStack(spacing: 12) {
                    HStack {
                        Text(title).font(.title2.bold())
                        Spacer()
                        Button { showing = false } label: {
                            Image(systemName: "xmark").frame(width: 46, height: 46)
                                .background(theme.surface, in: Circle())
                        }.accessibilityLabel("Close")
                    }
                    if options.count > 8 { TextField("Search", text: $search) }
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(options.indices, id: \.self) { index in
                                let (key, name) = options[index]
                                if search.isEmpty || name.localizedStandardContains(search) {
                                    Button { selection = key; showing = false } label: {
                                        HStack {
                                            Image(systemName: key == selection ? "checkmark.circle.fill" : "circle")
                                                .foregroundStyle(key == selection ? theme.gold : theme.muted)
                                            Text(name).font(.body.weight(.medium))
                                            Spacer()
                                        }.padding(.horizontal, 16).frame(minHeight: 56)
                                            .background(theme.surface, in: RoundedRectangle(cornerRadius: 16))
                                            .contentShape(Rectangle())
                                    }.accessibilityAddTraits(key == selection ? .isSelected : [])
                                }
                            }
                        }
                    }.scrollDismissesKeyboard(.interactively)
                }.padding(18).budgetInputs(theme).foregroundStyle(theme.ink)
                    .background(theme.background.ignoresSafeArea())
                    .presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
            }
    }
}

struct BudgetDateField: View {
    let title: String
    @Binding var selection: Date
    var latest: Date? = nil
    var monthOnly = false
    @AppStorage("workspaceTheme") private var themeName = "Cream"
    @State private var showing = false
    @State private var cursor = Date()
    @State private var choosingMonth = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let calendar = Calendar(identifier: .gregorian)
    private var theme: WorkspaceTheme { .named(themeName) }
    private var start: Date { calendar.dateInterval(of: .month, for: cursor)?.start ?? cursor }
    private var monthTitle: String { cursor.formatted(.dateTime.month(.wide).year()) }

    var body: some View {
        Button {
            cursor = selection
            choosingMonth = monthOnly
            showing = true
        } label: {
            HStack {
                Image(systemName: "calendar").foregroundStyle(theme.gold)
                Text(title).font(.subheadline)
                Spacer()
                Text(monthOnly ? selection.formatted(.dateTime.month(.wide).year()) :
                     selection.formatted(date: .abbreviated, time: .omitted)).font(.subheadline.bold())
                Image(systemName: "chevron.down").font(.caption.bold()).foregroundStyle(theme.gold)
            }.padding(.horizontal, 12).frame(minHeight: 52).foregroundStyle(theme.ink)
                .background(theme.border.opacity(0.45), in: RoundedRectangle(cornerRadius: 14))
                .contentShape(Rectangle())
        }.buttonStyle(BudgetPressStyle())
            .sheet(isPresented: $showing) {
                ScrollView {
                    VStack(spacing: 14) {
                        HStack {
                            Text(title).font(.title2.bold())
                            Spacer()
                            Button { showing = false } label: {
                                Image(systemName: "xmark").frame(width: 46, height: 46)
                                    .background(theme.surface, in: Circle())
                            }.accessibilityLabel("Close")
                        }
                        HStack {
                            arrow(-1)
                            Button {
                                withAnimation(reduceMotion ? nil : .snappy) { choosingMonth.toggle() }
                            } label: {
                                Text(choosingMonth ? cursor.formatted(.dateTime.year()) : monthTitle)
                                    .font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                                    .background(theme.surface, in: Capsule()).contentShape(Rectangle())
                            }.disabled(monthOnly)
                            arrow(1)
                        }
                        if choosingMonth { months } else { days }
                        BudgetAction(monthOnly ? "This month" : "Today", "calendar.circle") { choose(Date()) }
                            .foregroundStyle(theme.gold).font(.headline)
                    }.padding(.horizontal, 12).padding(.vertical, 20)
                }.budgetInputs(theme).foregroundStyle(theme.ink)
                    .background(theme.background.ignoresSafeArea())
                    .presentationDetents([.height(580), .large]).presentationDragIndicator(.visible)
            }
    }

    private func arrow(_ delta: Int) -> some View {
        Button {
            let unit: Calendar.Component = choosingMonth ? .year : .month
            if let date = calendar.date(byAdding: unit, value: delta, to: start) {
                withAnimation(reduceMotion ? nil : .snappy) { cursor = date }
            }
        } label: {
            Image(systemName: delta < 0 ? "chevron.left" : "chevron.right")
                .frame(width: 48, height: 48).background(theme.surface, in: Circle())
        }.accessibilityLabel(delta < 0 ? "Previous" : "Next")
    }

    private func choose(_ date: Date) {
        selection = monthOnly ? calendar.dateInterval(of: .month, for: date)?.start ?? date : date
        showing = false
    }

    private func tile(_ date: Date, _ label: String, month: Bool) -> some View {
        let active = calendar.isDate(date, equalTo: selection, toGranularity: month ? .month : .day)
        return Button {
            if month && !monthOnly {
                cursor = date
                choosingMonth = false
            } else { choose(date) }
        } label: {
            Text(label).font(.subheadline.bold()).minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, minHeight: 48)
                .foregroundStyle(active ? Color.white : theme.ink)
                .background((active ? theme.deep : theme.surface), in: RoundedRectangle(cornerRadius: 14))
                .contentShape(Rectangle())
        }.buttonStyle(BudgetPressStyle(minimumWidth: 0)).disabled(latest.map { date > $0 } ?? false)
            .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var months: some View {
        let year = calendar.dateInterval(of: .year, for: cursor)?.start ?? start
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3)) {
            ForEach(0..<12) { i in
                if let date = calendar.date(byAdding: .month, value: i, to: year) {
                    tile(date, calendar.shortMonthSymbols[i], month: true)
                }
            }
        }
    }

    private var days: some View {
        let offset = (calendar.component(.weekday, from: start) + 5) % 7
        let count = calendar.range(of: .day, in: .month, for: start)?.count ?? 0
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 4) {
            ForEach(0..<7) { i in
                Text(calendar.veryShortStandaloneWeekdaySymbols[(i + 1) % 7])
                    .font(.caption.bold()).foregroundStyle(theme.muted)
            }
            ForEach(0..<offset, id: \.self) { _ in Color.clear.frame(height: 1) }
            ForEach(0..<count, id: \.self) { i in
                if let date = calendar.date(byAdding: .day, value: i, to: start) {
                    tile(date, String(i + 1), month: false)
                }
            }
        }
    }
}

struct BudgetLinkLabel: View {
    let title: String
    let icon: String
    @AppStorage("workspaceTheme") private var themeName = "Cream"

    var body: some View {
        let theme = WorkspaceTheme.named(themeName)
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(theme.gold)
                .frame(width: 38, height: 38).background(theme.gold.opacity(0.12), in: Circle())
            Text(title).font(.subheadline.bold()).foregroundStyle(theme.ink)
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(theme.muted)
        }.padding(.horizontal, 12).frame(minHeight: 56)
            .background(theme.gold.opacity(0.09), in: RoundedRectangle(cornerRadius: 16))
            .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(theme.gold.opacity(0.18)).allowsHitTesting(false) }
            .contentShape(Rectangle())
    }
}

// Partition by amount, cutting along the longer side of each rectangle.
struct AllocationMap: View {
    let parts: [CategoryTotal]
    let theme: WorkspaceTheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func tiles(_ items: ArraySlice<CategoryTotal>, in rect: CGRect) -> [(CategoryTotal, CGRect)] {
        guard let first = items.first else { return [] }
        if items.count == 1 { return [(first, rect)] }
        let total = items.reduce(0.0) { $0 + abs(Double($1.cents)) }
        var left = 0.0
        var count = 0
        for item in items.dropLast() {
            left += abs(Double(item.cents))
            count += 1
            if left >= total / 2 { break }
        }
        let wide = rect.width >= rect.height
        let size = (wide ? rect.width : rect.height) * CGFloat(left / total)
        let pair = rect.divided(atDistance: size, from: wide ? .minXEdge : .minYEdge)
        return tiles(items.prefix(count), in: pair.slice) + tiles(items.dropFirst(count), in: pair.remainder)
    }

    var body: some View {
        let sorted = parts.filter { $0.cents != 0 }.sorted { $0.cents.magnitude > $1.cents.magnitude }
        let visible = Array(sorted.prefix(10))
        GeometryReader { proxy in
            let blocks = tiles(visible[...], in: CGRect(origin: .zero, size: proxy.size))
            ForEach(Array(blocks.enumerated()), id: \.element.0.name) { index, block in
                let item = block.0
                let bounds = block.1
                let color = item.cents < 0 ? theme.negative : palette[index % palette.count]
                Rectangle().fill(color.gradient)
                    .overlay {
                        if bounds.width > 48 && bounds.height > 26 {
                            VStack(spacing: 2) {
                                Text(item.name).font(.caption.bold())
                                if bounds.height > 45 { Text(Money.format(item.cents)).font(.caption2.monospacedDigit()) }
                            }.foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.65).padding(4)
                        }
                    }
                    .frame(width: max(0, bounds.width - 2), height: max(0, bounds.height - 2))
                    .clipped().position(x: bounds.midX, y: bounds.midY)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(item.name).accessibilityValue(Money.format(item.cents))
            }
        }.frame(height: 204).clipShape(RoundedRectangle(cornerRadius: 15))
            .animation(reduceMotion ? nil : .smooth(duration: 0.35), value: visible)
        if sorted.count > visible.count { Text("Largest 10 shown").font(.caption).foregroundStyle(theme.muted) }
    }
}
