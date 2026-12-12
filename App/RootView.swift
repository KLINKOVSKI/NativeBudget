import SwiftUI
import SwiftData
import Charts
import UniformTypeIdentifiers
import WidgetKit

private let palette: [Color] = [Color(hex: 0x997410), Color(hex: 0x189c90), Color(hex: 0x1767ac), Color(hex: 0xbf654e), Color(hex: 0x8970d9), Color(hex: 0x458f63), Color(hex: 0x9a628d), Color(hex: 0x687b91)]
private extension Color {
    init(hex: UInt32) { self.init(red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255) }
}
private struct WorkspaceTheme {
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
            "Cream": [0xf3efe6,0xffffff,0x38342e,0x807a70,0xe9e3d8,0x397858,0x214d38,0x957329,0x397858,0xb34a59],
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
private struct RingPart: Identifiable {
    let id: String
    let name: String
    let value: Int64
    let color: Color
}
private struct ForecastPoint: Identifiable {
    let date: Date
    let value: Int64
    var id: Date { date }
}
struct RootView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var phase
    @Query(sort: \StoredEntry.date, order: .reverse) private var entries: [StoredEntry]
    @Query(sort: \RecurringRule.name) private var rules: [RecurringRule]
    @Query private var plans: [MonthlyPlan]
    @AppStorage("csvBookmark") private var bookmark = Data()
    @AppStorage("workspacePreferences.v1") private var preferencesData = Data()
    @AppStorage("workspaceTheme") private var themeName = "Cream"
    @AppStorage("workspaceStartDay") private var startDay = 1
    @State private var month = Date()
    @State private var selectedDay = Date()
    @State private var entryDate = Date()
    @State private var entryKind = EntryKind.expense
    @State private var ruleKind = EntryKind.expense
    @State private var tab = 2
    @State private var budgetView = 1
    @State private var tracking = false
    @State private var yearMode = false
    @State private var adding = false
    @State private var importing = false
    @State private var addRule = false
    @State private var showSettings = false
    @State private var showGroups = false
    @State private var showFlow = false
    @State private var editingIncome = false
    @State private var incomeInput = ""
    @State private var editEntry: StoredEntry?
    @State private var editGroup: WorkspaceGroup?
    @State private var detailGroup: WorkspaceRow?
    @State private var message: String?
    @State private var search = ""
    @State private var selectedRing: String?
    private var theme: WorkspaceTheme { .named(themeName) }
    private var key: String { MonthlyPlan.key(month) }
    private var prefs: WorkspacePreferences { (try? JSONDecoder().decode(WorkspacePreferences.self, from: preferencesData)) ?? .init() }
    private var period: WorkspacePeriod { .init(month: month, startDay: startDay) }
    private var monthly: [StoredEntry] { entries.filter { period.contains($0.date) } }
    private var pending: [WorkspaceOccurrence] { occurrences(in: period) }
    private var totals: WorkspaceTotals { .init(entries: monthly.map(\.value), pending: pending, groups: prefs.groups, income: prefs.income[key] ?? 0, key: key) }
    private var selected: Date { period.contains(selectedDay) ? selectedDay : period.start }
    private func occurrences(in window: WorkspacePeriod) -> [WorkspaceOccurrence] {
        let cal = Calendar.current
        let ids = Set(entries.map(\.id))
        return window.days.flatMap { date -> [WorkspaceOccurrence] in
            let parts = cal.dateComponents([.year, .month, .day], from: date)
            let last = cal.range(of: .day, in: .month, for: date)!.count
            return rules.compactMap { rule in
                guard parts.day == min(max(1,rule.day),last) else { return nil }
                let id = "recurring:\(rule.id):\(parts.year ?? 0)-\(parts.month ?? 0)"
                guard !ids.contains(id) else { return nil }
                return .init(id:id,date:date,name:rule.name,category:rule.category,kind:EntryKind(rawValue:rule.kindRaw) ?? .expense,cents:rule.cents)
            }
        }
    }
    private func persist(_ value: WorkspacePreferences) { do { preferencesData = try JSONEncoder().encode(value) } catch { message = error.localizedDescription } }
    private func shift(_ amount: Int) { month = Calendar.current.date(byAdding: .month, value: amount, to: Calendar.current.dateInterval(of: .month, for: month)!.start) ?? month; selectedRing = nil }
    private func openAdd(_ date: Date, kind: EntryKind = .expense) { entryDate = date; entryKind = kind; adding = true }
    private func openRule(_ kind: EntryKind = .expense) { ruleKind = kind; addRule = true }
    private var defaultDate: Date { period.contains(Date()) ? Date() : period.start }
    var body: some View {
        VStack(spacing: 0) {
            if tab == 2 { budgetHeader } else { plainHeader }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch tab {
                    case 0: goals
                    case 1: activity
                    case 3: stats
                    default:
                        switch budgetView { case 0: calendarView; case 2: forecast; default: budget }
                    }
                }.padding(.horizontal, 15).padding(.bottom, 24).padding(.top, tab == 2 ? 0 : 10)
                    .frame(maxWidth: 760).frame(maxWidth: .infinity)
            }.background(alignment: .top) {
                if tab == 2 { VStack(spacing:0) { theme.deep.frame(height: 18); theme.background } } else { theme.background }
            }
            bottomNav
        }
        .background((tab == 2 ? theme.header : theme.background).ignoresSafeArea())
        .foregroundStyle(theme.ink).tint(theme.gold).preferredColorScheme(themeName == "Dark" ? .dark : .light)
        .sheet(isPresented: $adding) { EntryEditor(date: entryDate, initialKind: entryKind) }
        .sheet(item: $editEntry) { EntryEditor(date: $0.date, existing: $0) }
        .sheet(isPresented: $addRule) { RuleEditor(initialKind: ruleKind) }
        .sheet(isPresented: $showSettings) { settings }
        .sheet(isPresented: $showGroups) { groupsManager }
        .sheet(isPresented: $showFlow) { flowDetail }
        .sheet(item: $editGroup) { group in groupEditor(group) }
        .sheet(item: $detailGroup) { row in groupDetail(row) }
        .alert("Monthly income plan", isPresented: $editingIncome) {
            TextField("Amount in EUR", text: $incomeInput).keyboardType(.decimalPad)
            Button("Cancel", role: .cancel) {}
            Button("Save") { do { let value = try Money.cents(incomeInput); guard value >= 0 else { throw BudgetError.invalidAmount }; var p = prefs; p.income[key] = value; persist(p) } catch { message = error.localizedDescription } }
        } message: { Text("Planned income is separate from received transactions.") }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.commaSeparatedText,.plainText]) { result in
            do { let url = try result.get(); let access = url.startAccessingSecurityScopedResource(); defer { if access { url.stopAccessingSecurityScopedResource() } }; let count = try readCSV(url); bookmark = (try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)) ?? Data(); message = "Imported \(count) new transactions." } catch { message = error.localizedDescription }
        }
        .alert("Finance", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) { Button("OK") { message = nil } } message: { Text(message ?? "") }
        .onChange(of: phase) { _, value in if value == .active { refreshCSV(silent: true) } }
        .task { if !period.contains(Date()) { shift(-1) }; refreshCSV(silent: true) }
    }
    private var plainHeader: some View {
        HStack {
            VStack(alignment:.leading,spacing:4) { Text(["SAVING FOR THE FUTURE","YOUR LEDGER","MONTHLY OVERVIEW","SPENDING PATTERNS"][tab]).font(.caption2.weight(.semibold)).tracking(1).foregroundStyle(theme.muted); Text(["Goals","Activity","Budget","Stats"][tab]).font(.system(size:28,weight:.heavy)) }
            Spacer()
            if tab == 1 { roundButton("plus") { openAdd(defaultDate) } }
            roundButton("gearshape") { showSettings = true }
        }.padding(.horizontal,16).padding(.vertical,10)
    }
    private func roundButton(_ icon: String, action: @escaping () -> Void) -> some View { Button(action:action) { Image(systemName:icon).font(.system(size:19,weight:.medium)).frame(width:38,height:38).background(theme.surface.opacity(tab == 2 ? 0.15 : 1),in:RoundedRectangle(cornerRadius:13)) }.buttonStyle(.plain).accessibilityLabel(icon == "plus" ? "Add transaction" : "Settings") }
    private var budgetHeader: some View {
        VStack(spacing:8) {
            HStack { Spacer(); roundButton("gearshape") { showSettings = true } }
            monthControl(light:true)
            HStack(spacing:3) {
                ForEach(0..<3) { index in
                    Button { budgetView = index } label: { Label(["Calendar","Budget","Forecast"][index],systemImage:["calendar","creditcard","chart.line.uptrend.xyaxis"][index]).font(.system(size:13,weight:.semibold)).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth:.infinity).padding(.vertical,11).foregroundStyle(budgetView == index ? theme.deep : Color.white.opacity(0.9)).background(budgetView == index ? Color(hex:0xf8faf5) : Color.clear,in:Capsule()) }.buttonStyle(.plain)
                }
            }.padding(4).background(.white.opacity(0.12),in:Capsule()).overlay(Capsule().strokeBorder(.white.opacity(0.2)))
            Menu { ForEach(1...31,id:\.self) { day in Button("Day \(day)") { startDay = day } } } label: { Text(startDay == 1 ? "Calendar month" : "Period starts on day \(startDay)").font(.caption2.weight(.semibold)).padding(.horizontal,13).padding(.vertical,5).background(.white.opacity(0.13),in:Capsule()) }
        }.foregroundStyle(.white).padding(.horizontal,16).padding(.bottom,13).background(LinearGradient(colors:[theme.header,theme.deep],startPoint:.top,endPoint:.bottom))
    }
    private func monthControl(light: Bool = false) -> some View {
        HStack(spacing:3) {
            Button { shift(-1) } label: { Label(Calendar.current.date(byAdding:.month,value:-1,to:month)?.formatted(.dateTime.month(.abbreviated)) ?? "",systemImage:"chevron.left").font(.caption.weight(.semibold)).frame(maxWidth:.infinity) }.foregroundStyle(light ? .white.opacity(0.65) : theme.muted)
            Text(month.formatted(.dateTime.month(.abbreviated).year())).font(.system(size:23,weight:.heavy)).minimumScaleFactor(0.65).lineLimit(1).frame(maxWidth:.infinity)
            Button { shift(1) } label: { HStack(spacing:4) { Text(Calendar.current.date(byAdding:.month,value:1,to:month)?.formatted(.dateTime.month(.abbreviated)) ?? ""); Image(systemName:"chevron.right") }.font(.caption.weight(.semibold)).frame(maxWidth:.infinity) }.foregroundStyle(light ? .white.opacity(0.65) : theme.muted)
        }.buttonStyle(.plain)
    }
    private var bottomNav: some View {
        HStack(spacing:0) { ForEach(0..<4) { index in
            Button { tab = index; selectedRing = nil } label: { VStack(spacing:5) { Image(systemName:["target","arrow.up.arrow.down","calendar","chart.bar.xaxis"][index]).font(.system(size:24,weight:tab == index ? .semibold : .regular)); Text(["Goals","Activity","Budget","Stats"][index]).font(.caption.weight(tab == index ? .bold : .medium)) }.foregroundStyle(tab == index ? theme.gold : theme.muted).frame(maxWidth:.infinity).frame(height:57) }.buttonStyle(.plain).accessibilityAddTraits(tab == index ? .isSelected : [])
        } }.padding(.horizontal,10).padding(.top,7).background(theme.surface.ignoresSafeArea(edges:.bottom)).overlay(alignment:.top) { Rectangle().fill(theme.border).frame(height:1) }
    }
    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View { VStack(alignment:.leading,spacing:12,content:content).padding(14).frame(maxWidth:.infinity,alignment:.leading).background(theme.surface,in:RoundedRectangle(cornerRadius:20)).overlay(RoundedRectangle(cornerRadius:20).strokeBorder(theme.border,lineWidth:1)) }
    private func heading(_ name: String, _ amount: Int64? = nil) -> some View { HStack { Text(name).font(.system(size:17,weight:.bold)); Spacer(); if let amount { Text(Money.format(amount)).font(.system(size:18,weight:.heavy)).lineLimit(1).minimumScaleFactor(0.6) } }.padding(.horizontal,10) }
    private func metric(_ name: String, _ value: Int64, _ color: Color) -> some View { VStack(alignment:.leading,spacing:5) { Text(name).font(.caption2.weight(.medium)).foregroundStyle(theme.muted).lineLimit(1).minimumScaleFactor(0.7); Text(Money.format(value)).font(.system(size:17,weight:.heavy)).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.5) }.padding(9).frame(maxWidth:.infinity,alignment:.leading).background(theme.background,in:RoundedRectangle(cornerRadius:12)) }
    private var ringParts: [RingPart] {
        let t = totals
        if tracking { return [.init(id:"expenses",name:"Expenses",value:t.actualExpenses+t.actualSavings,color:theme.negative),.init(id:"upcoming",name:"Upcoming",value:t.upcoming,color:Color(hex:0xd7a1a0)),.init(id:"remaining",name:"Remaining",value:t.remaining,color:Color(hex:0xbfb59a))].filter { $0.value > 0 } }
        var parts = t.rows.filter { $0.kind == .expense && $0.planned > 0 }.map { RingPart(id:$0.id,name:$0.name,value:$0.planned,color:palette[abs($0.colorIndex % palette.count)]) }
        parts += [.init(id:"savings",name:"Savings & investments",value:t.plannedSavings,color:Color(hex:0x55a06b)),.init(id:"free",name:"Unallocated",value:t.unallocated,color:Color(hex:0x2d6345))].filter { $0.value > 0 }; return parts
    }
    private var flowParts: [RingPart] {
        if !tracking { return ringParts }
        var parts = totals.rows.filter { $0.actual > 0 }.map { RingPart(id:$0.id,name:$0.name,value:$0.actual,color:palette[abs($0.colorIndex % palette.count)]) }
        let left = totals.expectedIncome - totals.actualExpenses - totals.actualSavings
        if left > 0 { parts.append(.init(id:"free",name:"Not yet spent",value:left,color:Color(hex:0x8dc49a))) }
        return parts
    }
    private var ring: some View {
        let parts = ringParts
        let total = max(1,parts.reduce(Int64(0)) { $0 + $1.value })
        let center = tracking ? totals.remaining : totals.plannedSavings + totals.unallocated
        return card {
            HStack { Spacer(); HStack(spacing:3) { ForEach([false,true],id:\.self) { mode in Button { tracking = mode; selectedRing = nil } label: { Label(mode ? "Tracking" : "Budget",systemImage:mode ? "chart.bar" : "chart.pie").font(.caption.weight(.semibold)).padding(.horizontal,13).padding(.vertical,8).foregroundStyle(tracking == mode ? theme.gold : theme.muted).background(tracking == mode ? theme.surface : Color.clear,in:RoundedRectangle(cornerRadius:9)) }.buttonStyle(.plain) } }.padding(3).background(theme.background,in:RoundedRectangle(cornerRadius:12)); Spacer() }
            ZStack {
                Circle().stroke(theme.border,lineWidth:26).frame(width:150,height:150)
                ForEach(Array(parts.enumerated()),id:\.element.id) { i, part in
                    let start = Double(parts.prefix(i).reduce(Int64(0)) { $0 + $1.value }) / Double(total)
                    let end = start + Double(part.value)/Double(total)
                    Circle().trim(from:start,to:min(1,end)).stroke(part.color,lineWidth:26).rotationEffect(.degrees(-90)).frame(width:150,height:150).onTapGesture { selectedRing = part.id }
                }
                VStack(spacing:3) { Text(Money.format(center)).font(.system(size:27,weight:.heavy)).foregroundStyle(center < 0 ? theme.negative : theme.positive).lineLimit(1).minimumScaleFactor(0.45); Text(tracking ? "Remaining" : "Savings & free").font(.caption2.weight(.semibold)).foregroundStyle(theme.muted) }.frame(width:125)
            }.frame(maxWidth:.infinity).frame(height:200)
            if let part = parts.first(where: { $0.id == selectedRing }) { HStack { Circle().fill(part.color).frame(width:10,height:10); Text(part.name); Spacer(); Text(Money.format(part.value)).bold(); Button { selectedRing = nil } label: { Image(systemName:"xmark.circle.fill") } }.font(.caption) }
            HStack(spacing:7) { if tracking { metric("Expenses",totals.actualExpenses+totals.actualSavings,theme.negative); metric("Upcoming",totals.upcoming,theme.negative); metric("Remaining",totals.remaining,theme.positive) } else { metric("Expenses",totals.plannedExpenses,theme.negative); metric("Savings & free",center,theme.positive) } }
            GeometryReader { proxy in HStack(spacing:0) { ForEach(parts) { p in Rectangle().fill(p.color).frame(width:proxy.size.width*CGFloat(p.value)/CGFloat(total)) } }.frame(maxWidth:.infinity,alignment:.leading).background(theme.border).clipShape(Capsule()) }.frame(height:17)
            if !tracking && totals.unallocated < 0 { Text("Overallocated by \(Money.format(-totals.unallocated))").font(.caption).foregroundStyle(theme.negative) }
        }
    }
    private func groupRow(_ row: WorkspaceRow) -> some View {
        let color = palette[abs(row.colorIndex % palette.count)]
        let amount = tracking ? row.actual : row.planned
        let denominator = tracking ? row.planned : totals.plannedIncome
        return Button { detailGroup = row } label: {
            HStack(spacing:12) { Image(systemName:row.kind == .expense ? "square.grid.2x2" : "banknote").font(.system(size:19,weight:.medium)).foregroundStyle(color).frame(width:39,height:39).background(color.opacity(0.13),in:RoundedRectangle(cornerRadius:10)); VStack(alignment:.leading,spacing:7) { Text(row.name).font(.subheadline.weight(.semibold)); ProgressView(value:denominator > 0 ? min(1,max(0,Double(amount)/Double(denominator))) : 0).tint(color) }; Spacer(minLength:4); VStack(alignment:.trailing,spacing:4) { Text(Money.format(amount)).font(.subheadline.weight(.heavy)); if tracking { Text("/ \(Money.format(row.planned))").font(.caption2).foregroundStyle(theme.muted) } }.lineLimit(1).minimumScaleFactor(0.55); Image(systemName:"chevron.right").font(.caption).foregroundStyle(theme.muted) }.padding(.vertical,6)
        }.buttonStyle(.plain)
    }
    private var budget: some View {
        VStack(alignment:.leading,spacing:16) {
            ring
            heading("Income", tracking ? totals.actualIncome : totals.plannedIncome)
            card {
                Button { incomeInput = NSDecimalNumber(decimal:Decimal(prefs.income[key] ?? 0)/100).stringValue; editingIncome = true } label: { HStack { Image(systemName:"wallet.bifold").foregroundStyle(theme.positive).frame(width:39,height:39).background(theme.positive.opacity(0.13),in:RoundedRectangle(cornerRadius:10)); VStack(alignment:.leading) { Text("Salary / income plan").font(.subheadline.weight(.semibold)); Text("Monthly planned income").font(.caption2).foregroundStyle(theme.muted) }; Spacer(); Text(Money.format(prefs.income[key] ?? 0)).font(.subheadline.weight(.bold)).foregroundStyle(theme.positive); Image(systemName:"chevron.right").font(.caption) } }.buttonStyle(.plain)
                if tracking { ForEach(monthly.filter { $0.kindRaw == "income" }) { entry in Button { editEntry = entry } label: { EntryRow(entry:entry) }.buttonStyle(.plain) } }
                Divider(); Button(tracking ? "+ Add an income" : "+ Add recurring income") { if tracking { openAdd(defaultDate, kind: .income) } else { openRule(.income) } }.font(.subheadline.weight(.semibold)).foregroundStyle(theme.positive).frame(maxWidth:.infinity)
            }
            heading("Spending by group", tracking ? totals.actualExpenses : totals.plannedExpenses)
            card {
                ForEach(totals.rows) { row in groupRow(row); Divider() }
                HStack { Image(systemName:"banknote").foregroundStyle(theme.positive).frame(width:39,height:39); VStack(alignment:.leading) { Text(tracking ? "Remaining" : "Unallocated").font(.subheadline.weight(.semibold)); Text(tracking ? "After recorded and scheduled payments" : "Not assigned to a group").font(.caption2).foregroundStyle(theme.muted) }; Spacer(); Text(Money.format(tracking ? totals.remaining : totals.unallocated)).font(.subheadline.weight(.heavy)).lineLimit(1).minimumScaleFactor(0.5) }.padding(8).background(theme.positive.opacity(0.1),in:RoundedRectangle(cornerRadius:12))
                Button("+ Add a group") { editGroup = WorkspaceGroup(name:"",kind:.expense,categories:[],colorIndex:prefs.groups.count) }.font(.subheadline.weight(.bold)).frame(maxWidth:.infinity)
            }
            card { Button { showGroups = true } label: { Label("Manage my groups",systemImage:"square.grid.2x2").font(.subheadline.weight(.semibold)).frame(maxWidth:.infinity) } }
            card { Button { showFlow = true } label: { HStack { Spacer(); Text("Where your money goes").font(.headline); Spacer(); Image(systemName:"arrow.up.left.and.arrow.down.right") } }; WorkspaceFlow(parts:flowParts, source:tracking ? "Expected income" : "Planned income", income:tracking ? totals.expectedIncome : totals.plannedIncome, theme:theme).frame(minHeight:190) }
        }
    }
    private var calendarView: some View {
        VStack(alignment:.leading,spacing:14) {
            Picker("Calendar view",selection:$yearMode) { Text("Month").tag(false); Text("Year").tag(true) }.pickerStyle(.segmented)
            if yearMode { yearView } else {
                card {
                    HStack(spacing:5) { metric("Cash today",totals.net,theme.positive); metric("Upcoming",totals.upcoming,theme.negative); metric("Upcoming income",totals.upcomingIncome,theme.positive) }
                    LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:3),count:7),spacing:5) {
                        ForEach(Array(["M","T","W","T","F","S","S"].enumerated()),id:\.offset) { _, label in Text(label).font(.caption2.weight(.semibold)).foregroundStyle(theme.muted) }
                        ForEach(0..<((Calendar.current.component(.weekday,from:period.start)+5)%7),id:\.self) { _ in Color.clear.frame(height:47) }
                        ForEach(period.days,id:\.self) { day in calendarCell(day) }
                    }
                    Text("Recorded amounts and scheduled items • select a day").font(.caption2).foregroundStyle(theme.muted)
                }
                card { HStack { Text(selected.formatted(.dateTime.day().month(.wide).year())).font(.headline); Spacer(); Button { openAdd(selected) } label: { Image(systemName:"plus.circle.fill").font(.title3) } }; HStack { Button("+ Expense") { openAdd(selected) }; Spacer(); Button("+ Income") { openAdd(selected,kind:.income) } }.font(.caption.weight(.semibold)); ForEach(monthly.filter { Calendar.current.isDate($0.date,inSameDayAs:selected) }) { entry in Button { editEntry = entry } label: { EntryRow(entry:entry) }.buttonStyle(.plain) }; ForEach(pending.filter { Calendar.current.isDate($0.date,inSameDayAs:selected) }) { occurrenceRow($0) }; if monthly.allSatisfy({ !Calendar.current.isDate($0.date,inSameDayAs:selected) }) && pending.allSatisfy({ !Calendar.current.isDate($0.date,inSameDayAs:selected) }) { Text("Nothing scheduled or recorded.").font(.subheadline).foregroundStyle(theme.muted) } }
                upcomingCard
            }
        }
    }
    private func dayNet(_ day: Date) -> Int64 { monthly.filter { Calendar.current.isDate($0.date,inSameDayAs:day) }.reduce(0) { $0 + ($1.kindRaw == "income" ? $1.cents : -$1.cents) } + pending.filter { Calendar.current.isDate($0.date,inSameDayAs:day) }.reduce(0) { $0 + ($1.kind == .income ? $1.cents : -$1.cents) } }
    private func calendarCell(_ day: Date) -> some View {
        let amount = dayNet(day); let active = Calendar.current.isDate(day,inSameDayAs:selected)
        return Button { selectedDay = day } label: { VStack(spacing:3) { Text("\(Calendar.current.component(.day,from:day))").font(.caption.weight(.semibold)); if amount != 0 { Text(Money.format(amount)).font(.system(size:9,weight:.semibold)).lineLimit(1).minimumScaleFactor(0.45).foregroundStyle(amount < 0 ? theme.negative : theme.positive) } }.frame(maxWidth:.infinity).frame(height:47).background(active ? theme.gold.opacity(0.18) : theme.background,in:RoundedRectangle(cornerRadius:8)).overlay(RoundedRectangle(cornerRadius:8).strokeBorder(active ? theme.gold : Color.clear)) }.buttonStyle(.plain)
    }
    private var yearView: some View { card { Text(month.formatted(.dateTime.year())).font(.headline); ForEach(1...12,id:\.self) { m in let date = Calendar.current.date(from:DateComponents(year:Calendar.current.component(.year,from:month),month:m,day:1))!; let w = WorkspacePeriod(month:date,startDay:startDay); let rows = entries.filter { w.contains($0.date) }; let net = rows.reduce(Int64(0)) { $0 + ($1.kindRaw == "income" ? $1.cents : -$1.cents) }; Button { month = date; yearMode = false } label: { HStack { Text(date.formatted(.dateTime.month(.wide))); Spacer(); Text(Money.format(net)).bold().foregroundStyle(net < 0 ? theme.negative : theme.positive); Image(systemName:"chevron.right").font(.caption) } }.buttonStyle(.plain); Divider() } } }
    private var forecastPoints: [ForecastPoint] { var running: Int64 = 0; return period.days.map { day in running += dayNet(day); return ForecastPoint(date:day,value:running) } }
    private var forecast: some View { VStack(alignment:.leading,spacing:14) { card { Text("Cash forecast").font(.headline); HStack(spacing:5) { metric("Cash today",totals.net,theme.positive); metric("End of period",forecastPoints.last?.value ?? 0,theme.positive); metric("Change",(forecastPoints.last?.value ?? 0)-totals.net,theme.muted) }; Chart(forecastPoints) { point in BarMark(x:.value("Date",point.date,unit:.day),y:.value("Net cash flow",Double(point.value)/100)).foregroundStyle(point.value < 0 ? theme.negative : theme.positive).cornerRadius(2) }.frame(height:180); Text("Monthly net cash flow from zero, not a bank balance. Recorded and unconfirmed scheduled payments are included once.").font(.caption).foregroundStyle(theme.muted) }; upcomingCard } }
    private var upcomingCard: some View { card { Text("Upcoming this period").font(.headline); if pending.isEmpty { Text("No scheduled payments.").foregroundStyle(theme.muted).font(.subheadline) }; ForEach(pending) { occurrenceRow($0) } } }
    private func occurrenceRow(_ item: WorkspaceOccurrence) -> some View { VStack(alignment:.leading,spacing:7) { HStack { VStack(alignment:.leading) { Text(item.name).font(.subheadline.weight(.semibold)); Text(item.date.formatted(.dateTime.day().month(.abbreviated))).font(.caption).foregroundStyle(theme.muted) }; Spacer(); Text(Money.format(item.cents)).bold().foregroundStyle(item.kind == .income ? theme.positive : theme.negative) }; Button("Record payment") { if let rule = rules.first(where: { item.id.hasPrefix("recurring:\($0.id):") }) { do { try BudgetStore.post(rule,month:item.date,into:context) } catch { message = error.localizedDescription } } }.font(.caption.weight(.semibold)).buttonStyle(.bordered); Divider() } }
    private var activity: some View { VStack(alignment:.leading,spacing:14) { monthControl(); card { HStack { metric("Income",totals.actualIncome,theme.positive); metric("Expenses",totals.actualExpenses,theme.negative) }; TextField("Search transactions",text:$search).textFieldStyle(.roundedBorder); Button { importing = true } label: { Label("Apple Pay & imports",systemImage:"square.and.arrow.down") }.font(.subheadline.weight(.semibold)) }; upcomingCard; heading("Transactions"); card { let filtered = monthly.filter { search.isEmpty || $0.merchant.localizedCaseInsensitiveContains(search) || $0.category.localizedCaseInsensitiveContains(search) }; if filtered.isEmpty { Text("No transactions").foregroundStyle(theme.muted) }; ForEach(filtered) { entry in Button { editEntry = entry } label: { EntryRow(entry:entry) }.buttonStyle(.plain).contextMenu { Button("Delete",role:.destructive) { if entry.source == "csv" { context.insert(IgnoredCSVEntry(id:entry.id)) }; context.delete(entry); save() } }; Divider() } } } }
    private var goals: some View { VStack(alignment:.leading,spacing:14) { heading("Savings & investments"); card { ForEach(totals.rows.filter { $0.kind != .expense }) { groupRow($0) }; Button("+ Add a savings goal") { editGroup = WorkspaceGroup(name:"",kind:.savings,categories:[],colorIndex:5) }.font(.subheadline.weight(.semibold)) }; heading("Recurring payments"); card { ForEach(rules) { rule in HStack { VStack(alignment:.leading) { Text(rule.name).font(.subheadline.weight(.semibold)); Text("Every month, day \(rule.day) • \(rule.category)").font(.caption).foregroundStyle(theme.muted) }; Spacer(); Text(Money.format(rule.cents)).bold() }.contextMenu { Button("Delete",role:.destructive) { context.delete(rule); save() } }; Divider() }; Button("+ Recurring item") { openRule() }.font(.subheadline.weight(.semibold)) }; upcomingCard } }
    private var stats: some View { VStack(alignment:.leading,spacing:14) { monthControl(); heading("By category"); card { let expenseRows = totals.rows.filter { $0.kind == .expense && $0.actual > 0 }; if expenseRows.isEmpty { Text("No spending this period").foregroundStyle(theme.muted) } else { Chart(expenseRows) { row in SectorMark(angle:.value("Expenses",row.actual),innerRadius:.ratio(0.68),angularInset:1).foregroundStyle(palette[abs(row.colorIndex % palette.count)]) }.frame(height:180); ForEach(expenseRows) { row in HStack { Text(row.name); Spacer(); Text(Money.format(row.actual)).bold() } } } }; card { Text("Top merchants this month").font(.headline); let merchants = Dictionary(grouping:monthly.filter { $0.kindRaw == "expense" },by:{$0.merchant}).map { (name:$0.key,cents:$0.value.reduce(Int64(0)){$0+$1.cents}) }.sorted { $0.cents > $1.cents }; ForEach(Array(merchants.prefix(8).enumerated()),id:\.offset) { _, item in HStack { Text(item.name); Spacer(); Text(Money.format(item.cents)).bold() }.font(.subheadline) } }; historyCard; card { Button("Money flow") { showFlow = true }; Button("Cash forecast") { tab = 2; budgetView = 2 } } } }
    private var historyCard: some View {
        let points = (0..<6).reversed().map { offset -> ForecastPoint in
            let date = Calendar.current.date(byAdding:.month,value:-offset,to:month) ?? month
            let window = WorkspacePeriod(month:date,startDay:startDay)
            let cents = entries.filter { window.contains($0.date) && $0.kindRaw == "expense" }.reduce(Int64(0)) { $0+$1.cents }
            return ForecastPoint(date:window.start,value:cents)
        }
        return card { Text("Monthly spending history").font(.headline); Chart(points) { point in BarMark(x:.value("Month",point.date,unit:.month),y:.value("Expenses",Double(point.value)/100)).foregroundStyle(theme.negative).cornerRadius(3) }.frame(height:160) }
    }
    private func groupDetail(_ initial: WorkspaceRow) -> some View {
        let row = totals.rows.first(where: { $0.id == initial.id }) ?? initial
        let group = prefs.groups.first(where: { $0.id == row.groupID }) ?? WorkspaceGroup(name:row.name,kind:row.kind,categories:[row.name],colorIndex:row.colorIndex)
        let color = palette[abs(row.colorIndex % palette.count)]
        let matches = monthly.filter { entry in group.matches(EntryKind(rawValue:entry.kindRaw) ?? .expense,entry.category) }
        let scheduled = pending.filter { group.matches($0.kind,$0.category) }
        return NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:16) {
                    card { Text(tracking ? "USED" : "MONTHLY BUDGET").font(.caption.weight(.bold)).foregroundStyle(theme.muted); Text(Money.format(tracking ? row.actual : row.planned)).font(.largeTitle.bold()).foregroundStyle(color); ProgressView(value:row.planned > 0 ? min(1,Double(row.actual)/Double(row.planned)) : 0).tint(color); Text("\(Money.format(row.planned-row.actual-row.upcoming)) remaining after scheduled payments").font(.caption).foregroundStyle(theme.muted) }
                    heading("Budget categories")
                    card { ForEach(group.categories,id:\.self) { category in HStack { Text(category); Spacer(); Text(Money.format(matches.filter { $0.category.caseInsensitiveCompare(category) == .orderedSame }.reduce(Int64(0)) { $0 + $1.cents })).bold() } } }
                    heading("This month's transactions",row.actual)
                    card { if matches.isEmpty { Text("No spending this period.").foregroundStyle(theme.muted) }; ForEach(matches) { entry in EntryRow(entry:entry); Divider() } }
                    heading("Scheduled payments")
                    card { ForEach(scheduled) { occurrenceRow($0) }; if scheduled.isEmpty { Text("No scheduled payments.").foregroundStyle(theme.muted) } }
                }.padding()
            }.background(theme.background).navigationTitle(row.name).navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement:.cancellationAction) { Button("Done") { detailGroup = nil } }; ToolbarItem(placement:.primaryAction) { Button("Edit") { detailGroup = nil; DispatchQueue.main.asyncAfter(deadline:.now()+0.4) { editGroup = group } } } }
        }
    }
    private var groupsManager: some View { NavigationStack { List { ForEach(prefs.groups) { group in Button(group.name) { showGroups = false; DispatchQueue.main.asyncAfter(deadline:.now()+0.4) { editGroup = group } } }; Button("+ Add group") { showGroups = false; DispatchQueue.main.asyncAfter(deadline:.now()+0.4) { editGroup = WorkspaceGroup(name:"",kind:.expense,categories:[],colorIndex:prefs.groups.count) } } }.navigationTitle("My groups").toolbar { ToolbarItem(placement:.confirmationAction) { Button("Done") { showGroups = false } } } } }
    private func groupEditor(_ group: WorkspaceGroup) -> some View { GroupEditor(group:group,key:key,available:Array(Set(entries.map(\.category)+rules.map(\.category))).sorted(),onSave:{ value in var p = prefs; if let i = p.groups.firstIndex(where:{$0.id == value.id}) { p.groups[i] = value } else { p.groups.append(value) }; for i in p.groups.indices where p.groups[i].id != value.id && p.groups[i].kind == value.kind { p.groups[i].categories.removeAll { category in value.categories.contains { $0.caseInsensitiveCompare(category) == .orderedSame } } }; persist(p); editGroup = nil },onDelete:{ var p = prefs; p.groups.removeAll { $0.id == group.id }; persist(p); editGroup = nil }) }
    private var flowDetail: some View { NavigationStack { ScrollView { VStack(spacing:16) { Picker("Mode",selection:$tracking) { Text("Budget").tag(false);Text("Tracking").tag(true) }.pickerStyle(.segmented); WorkspaceFlow(parts:flowParts,source:tracking ? "Expected income" : "Planned income",income:tracking ? totals.expectedIncome : totals.plannedIncome,theme:theme).frame(minHeight:340); Text(tracking ? "Recorded spending and contributions only. Upcoming payments are excluded." : "Planned groups, savings and unallocated funds.").font(.caption).foregroundStyle(theme.muted) }.padding() }.background(theme.background).navigationTitle("Money flow").toolbar { ToolbarItem(placement:.confirmationAction) { Button("Done") { showFlow = false } } } } }
    private var settings: some View { NavigationStack { Form { Section("Appearance") { Picker("Theme",selection:$themeName) { ForEach(["Cream","Forest","Ocean","Lavender","Rose","Dark"],id:\.self) { Text($0) } }; Stepper("Period start day: \(startDay)",value:$startDay,in:1...31) }; Section("Apple Pay & imports") { Button("Choose Apple Pay CSV") { showSettings = false; DispatchQueue.main.asyncAfter(deadline:.now()+0.4) { importing = true } }; Button("Refresh linked CSV") { refreshCSV(silent:false) }.disabled(bookmark.isEmpty); if !bookmark.isEmpty { Button("Unlink CSV",role:.destructive) { bookmark = Data() } }; Text("Select your cumulative Budget.csv or use the Record Budget Payment Shortcuts action. Do not use both for the same payment.").font(.footnote) }; Section("Storage") { Text("All records are stored locally. Widgets require a valid shared App Group.") }; Section("Previous version") { if let old = plans.first(where:{$0.monthKey == key}) { Text("Previous monthly spending limit: \(Money.format(old.expenseLimit)). Set group targets to use it in the new workspace.").font(.footnote) } } }.navigationTitle("Settings").toolbar { ToolbarItem(placement:.confirmationAction) { Button("Done") { showSettings = false } } } } }
    private func readCSV(_ url: URL) throws -> Int { let data: Data; do { data = try Data(contentsOf:url) } catch { throw BudgetError.invalidCSV("Cannot read CSV. Download it in Files first.") }; let text = try CSVImport.decode(data); do { return try BudgetStore.importCSV(text,into:context) } catch let error as BudgetError { throw error } catch { throw BudgetError.invalidCSV("Could not save imported transactions (database error \((error as NSError).code)).") } }
    private func refreshCSV(silent: Bool) { guard !bookmark.isEmpty else { return }; do { var stale = false; let url = try URL(resolvingBookmarkData:bookmark,options:[],relativeTo:nil,bookmarkDataIsStale:&stale); let access = url.startAccessingSecurityScopedResource(); defer { if access { url.stopAccessingSecurityScopedResource() } }; let count = try readCSV(url); if stale { bookmark = try url.bookmarkData(options:[],includingResourceValuesForKeys:nil,relativeTo:nil) }; if !silent { message = "Imported \(count) new transactions." } } catch { if !silent { message = error.localizedDescription } } }
    private func save() { do { try context.save(); WidgetCenter.shared.reloadAllTimelines() } catch { context.rollback(); message = error.localizedDescription } }
}
private struct GroupEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var group: WorkspaceGroup
    let key: String
    let available: [String]
    let onSave: (WorkspaceGroup)->Void
    let onDelete: ()->Void
    @State private var target = ""
    @State private var newCategory = ""
    @State private var error: String?
    init(group: WorkspaceGroup, key: String, available: [String], onSave: @escaping (WorkspaceGroup)->Void, onDelete: @escaping ()->Void) { _group = State(initialValue: group); self.key = key; self.available = available; self.onSave = onSave; self.onDelete = onDelete }
    var body: some View { NavigationStack { Form { Section("Group") { TextField("Name",text:$group.name); Picker("Purpose",selection:$group.kind) { ForEach([EntryKind.expense,.savings,.investment]) { Text($0.title).tag($0) } }; Picker("Color",selection:$group.colorIndex) { ForEach(palette.indices,id:\.self) { i in HStack { Circle().fill(palette[i]).frame(width:16,height:16); Text("Color \(i+1)") }.tag(i) } }; TextField("Monthly target (EUR)",text:$target).keyboardType(.decimalPad) }; Section("Categories") { ForEach(Array(Set(available+group.categories)).sorted(),id:\.self) { category in Toggle(category,isOn:Binding(get:{group.categories.contains(category)},set:{ if $0 { group.categories.append(category) } else { group.categories.removeAll{$0 == category} } })) }; HStack { TextField("New category",text:$newCategory); Button("Add") { let value = newCategory.trimmingCharacters(in:.whitespacesAndNewlines); if !value.isEmpty && !group.categories.contains(value) { group.categories.append(value) }; newCategory = "" } } }; if let error { Text(error).foregroundStyle(.red) }; Button("Delete group",role:.destructive,action:onDelete) }.navigationTitle("Group settings").toolbar { ToolbarItem(placement:.cancellationAction) { Button("Cancel") { dismiss() } }; ToolbarItem(placement:.confirmationAction) { Button("Save") { do { let cents = target.isEmpty ? 0 : try Money.cents(target); guard cents >= 0 else { throw BudgetError.invalidAmount }; group.targets[key] = cents; if group.categories.isEmpty { group.categories = [group.name] }; onSave(group) } catch { self.error = error.localizedDescription } }.disabled(group.name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty) } }.onAppear { target = NSDecimalNumber(decimal:Decimal(group.target(key))/100).stringValue; group.colorIndex = abs(group.colorIndex % palette.count) } } }
}
private struct WorkspaceFlow: View {
    let parts: [RingPart]
    let source: String
    let income: Int64
    let theme: WorkspaceTheme
    var body: some View {
        if parts.isEmpty { Text("Set your income and group budgets to see your money flow.").font(.caption).foregroundStyle(theme.muted).frame(maxWidth:.infinity,minHeight:100) }
        else { HStack(spacing:4) { VStack(alignment:.leading,spacing:4) { Text(source).font(.caption2.weight(.semibold)); Text(Money.format(income)).font(.caption2.weight(.bold)); if parts.reduce(Int64(0),{$0+$1.value}) > income { Text("Funding gap").font(.caption2).foregroundStyle(theme.negative); Text(Money.format(parts.reduce(Int64(0),{$0+$1.value})-income)).font(.caption2.weight(.bold)).foregroundStyle(theme.negative) } }.frame(width:70,alignment:.leading); Canvas { ctx,size in let total = max(Int64(1),parts.reduce(0){$0+$1.value}); let h = max(1,size.height-8); let rowHeight = size.height/CGFloat(parts.count); var offset:CGFloat = 4; for (index,part) in parts.enumerated() { let width = h*CGFloat(part.value)/CGFloat(total); let endY = rowHeight*(CGFloat(index)+0.5); let endWidth = min(width,rowHeight*0.7); var path=Path(); path.move(to:CGPoint(x:0,y:offset)); path.addCurve(to:CGPoint(x:size.width,y:endY-endWidth/2),control1:CGPoint(x:size.width*0.48,y:offset),control2:CGPoint(x:size.width*0.52,y:endY-endWidth/2)); path.addLine(to:CGPoint(x:size.width,y:endY+endWidth/2)); path.addCurve(to:CGPoint(x:0,y:offset+width),control1:CGPoint(x:size.width*0.52,y:endY+endWidth/2),control2:CGPoint(x:size.width*0.48,y:offset+width)); path.closeSubpath(); ctx.fill(path,with:.color(part.color.opacity(0.55))); offset += width } }; VStack(spacing:0) { ForEach(parts) { part in VStack(alignment:.leading,spacing:2) { Text(part.name).font(.caption2).lineLimit(2); Text(Money.format(part.value)).font(.caption2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.5) }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.leading) } }.frame(width:100) } }
    }
}
struct EntryRow: View {
    let entry: StoredEntry
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: entry.kindRaw == "income" ? "arrow.down.left" : ["savings", "investment"].contains(entry.kindRaw) ? "banknote" : "arrow.up.right").font(.subheadline.weight(.semibold)).frame(width: 38, height: 38).background(Color.secondary.opacity(0.10), in: Circle())
            VStack(alignment: .leading, spacing: 4) { Text(entry.merchant).font(.subheadline.weight(.medium)); Text("\(entry.category) • \(entry.date.formatted(.dateTime.day().month(.abbreviated)))").font(.caption).foregroundStyle(.secondary) }
            Spacer(minLength: 4); Text((entry.kindRaw == "income" ? "+" : "−") + Money.format(entry.cents)).font(.subheadline.weight(.medium)).monospacedDigit().foregroundStyle(entry.kindRaw == "income" ? Color.green : Color.primary)
        }.padding(.vertical, 3)
    }
}
struct EntryEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    var existing: StoredEntry?
    @State private var date: Date
    @State private var merchant: String
    @State private var amount: String
    @State private var category: String
    @State private var kind: EntryKind
    @State private var error: String?
    init(date: Date, existing: StoredEntry? = nil, initialKind: EntryKind = .expense) {
        self.existing = existing; _date = State(initialValue: existing?.date ?? date); _merchant = State(initialValue: existing?.merchant ?? ""); _amount = State(initialValue: existing.map { NSDecimalNumber(decimal: Decimal($0.cents) / 100).stringValue } ?? ""); _category = State(initialValue: existing?.category ?? ""); _kind = State(initialValue: existing.flatMap { EntryKind(rawValue: $0.kindRaw) } ?? initialKind)
    }
    var body: some View {
        NavigationStack { Form {
            Picker("Type", selection: $kind) { ForEach(EntryKind.allCases) { Text($0.title).tag($0) } }.pickerStyle(.menu)
            TextField("Name / merchant", text: $merchant); TextField("Amount (EUR)", text: $amount).keyboardType(.decimalPad); TextField("Category", text: $category); DatePicker("Date", selection: $date)
            if let error { Text(error).foregroundStyle(.red) }
        }.navigationTitle(existing == nil ? "New transaction" : "Edit transaction").navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }; ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(merchant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) } } }
    }
    private func save() {
        do {
            let value = try Money.positive(amount); let name = merchant.trimmingCharacters(in: .whitespacesAndNewlines); let cat = category.trimmingCharacters(in: .whitespacesAndNewlines); let normalized = cat.isEmpty ? (kind == .expense ? "Uncategorized" : kind.title) : cat
            if let existing { existing.date = date; existing.merchant = name; existing.cents = value; existing.category = normalized; existing.kindRaw = kind.rawValue; try context.save(); WidgetCenter.shared.reloadAllTimelines() }
            else { try BudgetStore.add(LedgerEntry(date: date, merchant: name, cents: value, category: normalized, kind: kind), into: context) }
            dismiss()
        } catch { context.rollback(); self.error = error.localizedDescription }
    }
}
struct RuleEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var name = ""
    @State private var amount = ""
    @State private var category = ""
    @State private var kind: EntryKind
    @State private var day = 1
    @State private var error: String?
    init(initialKind: EntryKind = .expense) { _kind = State(initialValue: initialKind) }
    var body: some View {
        NavigationStack { Form {
            TextField("Name", text: $name); TextField("Amount (EUR)", text: $amount).keyboardType(.decimalPad); TextField("Category", text: $category)
            Picker("Type", selection: $kind) { ForEach(EntryKind.allCases) { Text($0.title).tag($0) } }
            Stepper("Day of month: \(day)", value: $day, in: 1...31)
            if let error { Text(error).foregroundStyle(.red) }
        }.navigationTitle("Scheduled entry").navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }; ToolbarItem(placement: .confirmationAction) { Button("Save") { do { let cents = try Money.positive(amount); context.insert(RecurringRule(name: name, cents: cents, category: category.isEmpty ? "Uncategorized" : category, kind: kind, day: day)); try context.save(); dismiss() } catch { context.rollback(); self.error = error.localizedDescription } }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) } } }
    }
}
