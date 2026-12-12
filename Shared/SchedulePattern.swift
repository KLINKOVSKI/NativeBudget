import Foundation

struct SchedulePattern: Codable, Equatable {
    enum Frequency: String, CaseIterable, Identifiable, Codable {
        case daily, weekly, monthly, twiceMonthly = "twice-monthly", yearly
        var id: String { rawValue }
        var title: String { self == .twiceMonthly ? "Twice monthly" : rawValue.capitalized }
    }

    var frequency: Frequency = .monthly
    var active = true
    var start: String?
    var end: String?
    var every = 1
    var secondDay = 15
    var weekdays: [Int]?
    var months: [Int]?
    var yearMonth: Int?

    func occurs(on date: Date, day: Int, calendar: Calendar) -> Bool {
        guard active, (1...365).contains(every),
              let last = calendar.range(of: .day, in: .month, for: date)?.count else { return false }
        let key = FinanceBackup.dateKey(date, calendar: calendar)
        let first = start ?? "0001-01-01"
        guard key >= first, key <= (end ?? "9999-12-31") else { return false }
        let actual = calendar.dateComponents([.year, .month, .day], from: date)
        guard let year = actual.year, let month = actual.month, let currentDay = actual.day else { return false }
        let anchorYear = Int(first.prefix(4)) ?? 1
        let anchorMonth = Int(first.dropFirst(5).prefix(2)) ?? 1
        let clampedDay = min(max(1, day), last)
        switch frequency {
        case .monthly, .twiceMonthly:
            let elapsed = 12 * (year - anchorYear) + month - anchorMonth
            guard elapsed % every == 0, months?.contains(month) ?? true else { return false }
            return currentDay == clampedDay || (frequency == .twiceMonthly && currentDay == min(max(1, secondDay), last))
        case .yearly:
            return (year - anchorYear) % every == 0 && month == (yearMonth ?? anchorMonth) && currentDay == clampedDay
        case .weekly, .daily:
            let anchorDay = Int(first.suffix(2)) ?? 1
            guard let anchor = calendar.date(from: DateComponents(year: anchorYear, month: anchorMonth, day: anchorDay)),
                  let elapsed = calendar.dateComponents([.day], from: anchor, to: calendar.startOfDay(for: date)).day else { return false }
            if frequency == .daily { return elapsed % every == 0 }
            let anchorWeekday = (calendar.component(.weekday, from: anchor) + 5) % 7
            let weekday = (calendar.component(.weekday, from: date) + 5) % 7
            return ((elapsed + anchorWeekday) / 7) % every == 0 && (weekdays ?? [anchorWeekday]).contains(weekday)
        }
    }

    init() {}

    init(pwa: [String: Any]) {
        frequency = (pwa["frequency"] as? String).flatMap(Frequency.init(rawValue:)) ?? .monthly
        active = pwa["active"] as? Bool ?? false
        start = pwa["start"] as? String
        end = (pwa["end"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        every = (pwa["every"] as? NSNumber)?.intValue ?? 1
        secondDay = (pwa["secondDay"] as? NSNumber)?.intValue ?? 15
        weekdays = pwa["weekdays"] as? [Int]
        months = pwa["months"] as? [Int]
        yearMonth = (pwa["yearMonth"] as? NSNumber)?.intValue
    }

    var pwaFields: [String: Any] {
        var fields: [String: Any] = ["frequency": frequency.rawValue, "active": active, "every": every, "secondDay": secondDay]
        fields["start"] = start
        fields["end"] = end
        fields["weekdays"] = weekdays
        fields["months"] = months
        fields["yearMonth"] = yearMonth
        return fields
    }
}
