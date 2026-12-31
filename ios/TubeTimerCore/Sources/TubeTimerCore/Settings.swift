// The parent's settings. Missing keys (older saves) fall back to the defaults.
import Foundation

public struct Settings: Codable, Equatable {
    public var enabled = true
    public var dailyMin = 60
    public var sessionMin = 30
    public var lockoutMin = 30
    public var funMin = 20
    public var weekendDailyMin = 120
    public var weekendSessionMin = 60
    public var weekendFunMin = 120
    public var filterOn = true
    public var allowedCats = ["Education", "Science & Technology", "Music", "Howto & Style", "Pets & Animals",
                              "Autos & Vehicles", "Travel & Events"]
    public var allowChannels = ""
    public var blockChannels = ""
    public var allowTopics = "paper airplane, paper plane, paper jet, origami, how to draw, drawing, coloring, colouring, folding surprise, arts and crafts, craft"
    public var blockTopics = "kiss, kissed, kissing, crush, dating, girlfriend, boyfriend, sexy, twerk, nsfw, 18+, horror, jumpscare, gore"
    public var funStart = 16 * 60        // fun videos from 4:00 PM...
    public var funEnd = 20 * 60 + 30     // ...until 8:30 PM on weekdays
    public var weekendFunAllDay = true
    public var offStart = 21 * 60        // YouTube off from 9:00 PM...
    public var offEnd = 6 * 60           // ...until 6:00 AM
    public var apiKey = ""               // optional Anthropic key for the AI filter

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Settings()
        func v<T: Decodable>(_ k: CodingKeys, _ def: T) -> T { (try? c.decodeIfPresent(T.self, forKey: k)) ?? nil ?? def }
        enabled = v(.enabled, d.enabled); dailyMin = v(.dailyMin, d.dailyMin); sessionMin = v(.sessionMin, d.sessionMin)
        lockoutMin = v(.lockoutMin, d.lockoutMin); funMin = v(.funMin, d.funMin)
        weekendDailyMin = v(.weekendDailyMin, d.weekendDailyMin); weekendSessionMin = v(.weekendSessionMin, d.weekendSessionMin)
        weekendFunMin = v(.weekendFunMin, d.weekendFunMin); filterOn = v(.filterOn, d.filterOn)
        allowedCats = v(.allowedCats, d.allowedCats); allowChannels = v(.allowChannels, d.allowChannels)
        blockChannels = v(.blockChannels, d.blockChannels); allowTopics = v(.allowTopics, d.allowTopics)
        blockTopics = v(.blockTopics, d.blockTopics); funStart = v(.funStart, d.funStart); funEnd = v(.funEnd, d.funEnd)
        weekendFunAllDay = v(.weekendFunAllDay, d.weekendFunAllDay); offStart = v(.offStart, d.offStart)
        offEnd = v(.offEnd, d.offEnd); apiKey = v(.apiKey, d.apiKey)
    }
}

/// Today's counters. Reset at midnight (except the history fields at the bottom).
public struct DayState: Codable, Equatable {
    public var day = ""
    public var dailySec: Double = 0
    public var sessionSec: Double = 0
    public var dailyBonus: Double = 0
    public var sessionBonus: Double = 0
    public var lastWatch: Double = 0
    public var warned = false
    public var lockedUntil: Double = 0
    public var lockReason = ""
    public var lockIsDaily = false
    public var partyUntil: Double = 0
    public var bedtimeOffUntil: Double = 0   // a parent ended tonight's bedtime early
    public var funSec: Double = 0
    public var approvedFun: [String] = []
    public var funWarned = false
    public var earnedToday = 0
    // History (kept across days)
    public var earnIndex = 0
    public var skin = 0
    public var earnLog: [String] = []
    public var recentBlocks: [String] = []

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func v<T: Decodable>(_ k: CodingKeys, _ def: T) -> T { (try? c.decodeIfPresent(T.self, forKey: k)) ?? nil ?? def }
        day = v(.day, ""); dailySec = v(.dailySec, 0); sessionSec = v(.sessionSec, 0); dailyBonus = v(.dailyBonus, 0)
        sessionBonus = v(.sessionBonus, 0); lastWatch = v(.lastWatch, 0); warned = v(.warned, false)
        lockedUntil = v(.lockedUntil, 0); lockReason = v(.lockReason, ""); lockIsDaily = v(.lockIsDaily, false)
        partyUntil = v(.partyUntil, 0); bedtimeOffUntil = v(.bedtimeOffUntil, 0); funSec = v(.funSec, 0); approvedFun = v(.approvedFun, [])
        funWarned = v(.funWarned, false); earnedToday = v(.earnedToday, 0); earnIndex = v(.earnIndex, 0)
        skin = v(.skin, 0); earnLog = v(.earnLog, []); recentBlocks = v(.recentBlocks, [])
    }
}
