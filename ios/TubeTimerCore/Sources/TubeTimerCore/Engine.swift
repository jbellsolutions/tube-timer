// The timer engine: counts real watching, ends sittings, enforces the daily limit, fun time and bedtime.
// Pure logic (no UI), so it can be tested. Ported from Limiter.tick() in app/main.swift.
import Foundation

public let kGapSec: Double = 5 * 60     // this long away from YouTube starts a fresh sitting
public let kWarnSec: Double = 60        // "1 minute left" warning
public let kExtraSec: Double = 10 * 60
public let kEarnMinutes = 20            // fun minutes earned per video + quiz
public let kMaxEarnsPerDay = 2
public let kPartyMusicSeconds = 60

public enum BlockMode: String, Equatable { case nope, funover, notnow, ask }

public enum Event: Equatable {
    case locked              // a sitting or the day just ended: show the dance party
    case warning             // 1 minute of YouTube left
    case funWarning          // 1 minute of fun time left
    case block(BlockMode)    // stop the current fun video
}

/// What to do with a video once we know what it is.
public enum Decision: Equatable { case allow, block(BlockMode) }

public struct Engine {
    public var settings: Settings
    public var state: DayState
    public var calendar: Calendar

    public init(settings: Settings = Settings(), state: DayState = DayState(), calendar: Calendar = .current) {
        self.settings = settings; self.state = state; self.calendar = calendar
    }

    public var schedule: Schedule { Schedule(settings, calendar: calendar) }

    public func dailyMinToday(_ now: Date) -> Int { schedule.isWeekend(now) ? settings.weekendDailyMin : settings.dailyMin }
    public func sessionMinToday(_ now: Date) -> Int { schedule.isWeekend(now) ? settings.weekendSessionMin : settings.sessionMin }
    public func funMinToday(_ now: Date) -> Int { schedule.isWeekend(now) ? settings.weekendFunMin : settings.funMin }
    public func dailyLimit(_ now: Date) -> Double { Double(dailyMinToday(now) * 60) + state.dailyBonus }
    public func sessionLimit(_ now: Date) -> Double { Double(sessionMinToday(now) * 60) + state.sessionBonus }
    public func timeLeft(_ now: Date) -> Double {
        max(0, min(dailyLimit(now) - state.dailySec, sessionLimit(now) - state.sessionSec))
    }
    public func funLimit(_ now: Date) -> Double { Double((funMinToday(now) + state.earnedToday * kEarnMinutes) * 60) }
    public func funLeft(_ now: Date) -> Double { max(0, funLimit(now) - state.funSec) }
    public func isLocked(_ now: Date) -> Bool { now.timeIntervalSince1970 < state.lockedUntil }
    public var canEarn: Bool { state.earnedToday < kMaxEarnsPerDay }

    /// New day: today's counters start over. A "done for today" lock ends.
    public mutating func rollDay(_ now: Date) {
        let today = schedule.dayKey(now)
        guard state.day != today else { return }
        state.day = today; state.dailySec = 0; state.dailyBonus = 0
        state.funSec = 0; state.approvedFun = []; state.funWarned = false; state.earnedToday = 0
        if state.lockIsDaily { state.lockedUntil = 0; state.lockReason = ""; state.lockIsDaily = false }
    }

    /// Bedtime: lock until the off hours end.
    public mutating func applyBedtime(_ now: Date) {
        guard settings.enabled, schedule.inOffHours(now), now.timeIntervalSince1970 >= state.bedtimeOffUntil else { return }
        let end = schedule.offHoursEnd(now).timeIntervalSince1970
        if state.lockedUntil < end {
            state.lockedUntil = end; state.lockIsDaily = false; state.partyUntil = 0
            state.lockReason = "YouTube is off from \(schedule.offHoursText). Good night! 🌙"
        }
    }

    /// Call about once a second. `playing` = a video is actually playing; `videoID` = the one on screen.
    public mutating func tick(now: Date, dt rawDt: Double, playing: Bool, videoID: String?) -> [Event] {
        let t = now.timeIntervalSince1970
        let dt = min(max(rawDt, 0), 15)   // cap so sleep/backgrounding doesn't count as watching
        rollDay(now)
        guard settings.enabled else { return [] }
        applyBedtime(now)
        if isLocked(now) { return [] }
        if !state.lockReason.isEmpty { state.lockReason = ""; state.lockIsDaily = false }   // lock just expired
        guard playing else { return [] }

        var events: [Event] = []
        if state.lastWatch > 0 && t - state.lastWatch > kGapSec { state.sessionSec = 0; state.sessionBonus = 0; state.warned = false }
        state.lastWatch = t
        state.sessionSec += dt
        state.dailySec += dt

        let dayLeft = dailyLimit(now) - state.dailySec, sessLeft = sessionLimit(now) - state.sessionSec
        if dayLeft <= 0 {
            lock(now, until: schedule.nextMidnight(now).timeIntervalSince1970, daily: true,
                 reason: "You used all \(dailyMinToday(now)) minutes of YouTube for today. See you tomorrow!")
            return [.locked]
        } else if sessLeft <= 0 {
            lock(now, until: t + Double(settings.lockoutMin * 60), daily: false,
                 reason: "That's \(sessionMinToday(now)) minutes in a row. Take a \(settings.lockoutMin) minute break!")
            return [.locked]
        } else if min(dayLeft, sessLeft) <= kWarnSec && !state.warned {
            state.warned = true
            events.append(.warning)
        }

        // Fun (entertainment) time, only while an approved fun video plays.
        guard settings.filterOn, let id = videoID, state.approvedFun.contains(id) else { return events }
        if !schedule.inFunWindow(now) { return events + [.block(.notnow)] }
        state.funSec += dt
        if funLeft(now) <= 0 {
            events.append(.block(.funover))
        } else if funLeft(now) <= kWarnSec && !state.funWarned {
            state.funWarned = true
            events.append(.funWarning)
        }
        return events
    }

    public func isWatchingFun(_ videoID: String?) -> Bool {
        settings.filterOn && videoID.map { state.approvedFun.contains($0) } == true
    }

    public mutating func lock(_ now: Date, until: Double, daily: Bool, reason: String) {
        state.lockedUntil = until; state.lockIsDaily = daily; state.lockReason = reason
        state.sessionSec = 0; state.sessionBonus = 0; state.warned = false
        state.partyUntil = min(until, now.timeIntervalSince1970 + Double(settings.lockoutMin * 60))
    }

    /// What to do with a video now that we know what it is.
    public func decide(_ v: VideoInfo, now: Date, context: ClassifyContext) -> Decision {
        guard settings.enabled, settings.filterOn else { return .allow }
        switch kind(v, settings, context) {
        case .learning: return .allow
        case .blocked: return .block(.nope)
        case .fun:
            if !schedule.inFunWindow(now) { return .block(.notnow) }
            if funLeft(now) <= 0 { return .block(.funover) }
            return state.approvedFun.contains(v.id) ? .allow : .block(.ask)
        }
    }

    /// He said "yes, use my fun time".
    public mutating func approveFun(_ id: String) {
        if !state.approvedFun.contains(id) { state.approvedFun.append(id) }
    }

    /// He watched the video and passed the questions.
    public mutating func completeEarn(title: String, explanation: String, stamp: String) {
        state.earnIndex += 1
        state.earnedToday += 1
        state.funWarned = false
        state.earnLog.insert("\(stamp) · \(title)\n“\(explanation)”", at: 0)
        if state.earnLog.count > 20 { state.earnLog.removeLast() }
    }

    public mutating func recordBlock(_ line: String) {
        state.recentBlocks.insert(line, at: 0)
        if state.recentBlocks.count > 8 { state.recentBlocks.removeLast() }
    }

    /// Unlocks and guarantees at least 10 more minutes in both the sitting and the day.
    public mutating func addExtra(_ now: Date) {
        endLock(now)
        state.warned = false
        if state.dailySec + kExtraSec > dailyLimit(now) { state.dailyBonus += state.dailySec + kExtraSec - dailyLimit(now) }
        if state.sessionSec + kExtraSec > sessionLimit(now) { state.sessionBonus += state.sessionSec + kExtraSec - sessionLimit(now) }
    }

    /// Ends the current lock. During bedtime this also lets YouTube back on until bedtime ends.
    public mutating func endLock(_ now: Date) {
        state.lockedUntil = 0; state.lockReason = ""; state.lockIsDaily = false; state.partyUntil = 0
        if schedule.inOffHours(now) { state.bedtimeOffUntil = schedule.offHoursEnd(now).timeIntervalSince1970 }
    }

    public mutating func resetToday(_ now: Date) {
        state.dailySec = 0; state.sessionSec = 0; state.dailyBonus = 0; state.sessionBonus = 0
        state.funSec = 0; state.approvedFun = []; state.funWarned = false; state.earnedToday = 0; state.warned = false
        endLock(now)
    }
}
