// Daily schedule: fun-video hours and YouTube-off (bedtime) hours, in the phone's local time.
import Foundation

public struct Schedule {
    public var settings: Settings
    public var calendar: Calendar
    public init(_ settings: Settings, calendar: Calendar = .current) { self.settings = settings; self.calendar = calendar }

    public func minutes(_ date: Date) -> Int {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }
    public func isWeekend(_ date: Date) -> Bool { calendar.isDateInWeekend(date) }

    /// In the fun window (weekdays) or a weekend day. Bedtime still applies on top.
    public func inFunWindow(_ date: Date) -> Bool {
        if isWeekend(date) && settings.weekendFunAllDay { return true }
        let m = minutes(date); return m >= settings.funStart && m < settings.funEnd
    }
    public func inOffHours(_ date: Date) -> Bool {
        let m = minutes(date), s = settings.offStart, e = settings.offEnd
        if s == e { return false }
        return s > e ? (m >= s || m < e) : (m >= s && m < e)
    }
    /// When the YouTube-off hours end next.
    public func offHoursEnd(_ date: Date) -> Date {
        var end = calendar.date(bySettingHour: settings.offEnd / 60, minute: settings.offEnd % 60, second: 0, of: date)!
        if end <= date { end = calendar.date(byAdding: .day, value: 1, to: end)! }
        return end
    }
    public func nextMidnight(_ date: Date) -> Date {
        calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date))!
    }
    public func dayKey(_ date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
    /// "4:00 PM" from minutes after midnight.
    public static func timeText(_ m: Int) -> String {
        let h = (m / 60) % 24, x = m % 60
        return String(format: "%d:%02d %@", h % 12 == 0 ? 12 : h % 12, x, h < 12 ? "AM" : "PM")
    }
    public var funWindowText: String { "\(Self.timeText(settings.funStart))–\(Self.timeText(settings.funEnd))" }
    public var offHoursText: String { "\(Self.timeText(settings.offStart))–\(Self.timeText(settings.offEnd))" }
}

public func fmt(_ secs: Double) -> String {
    let s = Int(max(0, secs.rounded())), h = s / 3600, m = (s % 3600) / 60, x = s % 60
    if h > 0 { return "\(h)h \(m)m" }
    return m >= 10 ? "\(m)m" : "\(m)m \(x)s"
}

/// Countdown style: "23:41" or "1:02:03".
public func clockStr(_ secs: Double) -> String {
    let s = Int(max(0, secs.rounded())), h = s / 3600, m = (s % 3600) / 60, x = s % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, x) : String(format: "%d:%02d", m, x)
}
