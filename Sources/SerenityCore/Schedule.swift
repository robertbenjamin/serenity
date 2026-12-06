import Foundation

public struct Schedule: Codable, Identifiable, Sendable, Equatable {
    public var id = UUID()
    public var isEnabled = true
    public var days: Set<Int> = [2, 3, 4, 5, 6]
    public var start = 9 * 60
    public var end = 17 * 60
    public var listID: UUID

    public init(listID: UUID) {
        self.listID = listID
    }

    public func end(containing date: Date, calendar: Calendar = .current) -> Date? {
        guard isEnabled else { return nil }
        let midnight = calendar.startOfDay(for: date)
        let minute = calendar.dateComponents([.minute], from: midnight, to: date).minute ?? 0
        let weekday = calendar.component(.weekday, from: date)
        let yesterday = weekday == 1 ? 7 : weekday - 1
        func at(_ minutes: Int, dayOffset: Int = 0) -> Date? {
            calendar.date(byAdding: .minute, value: minutes + dayOffset * 24 * 60, to: midnight)
        }
        if start < end {
            return days.contains(weekday) && minute >= start && minute < end ? at(end) : nil
        }
        if days.contains(weekday), minute >= start { return at(end, dayOffset: 1) }
        if days.contains(yesterday), minute < end { return at(end) }
        return nil
    }
}
