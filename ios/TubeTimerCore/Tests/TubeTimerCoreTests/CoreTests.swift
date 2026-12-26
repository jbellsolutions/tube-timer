import XCTest
@testable import TubeTimerCore

final class CoreTests: XCTestCase {
    var cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()

    /// Monday 2026-12-21 (weekday) or Saturday 2026-12-26 at hh:mm UTC.
    func at(_ h: Int, _ m: Int = 0, weekend: Bool = false) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 12, day: weekend ? 26 : 21, hour: h, minute: m))!
    }

    func engine() -> Engine { Engine(settings: Settings(), state: DayState(), calendar: cal) }

    /// Plays `seconds` of video one second at a time, collecting events.
    func play(_ e: inout Engine, from start: Date, seconds: Int, video: String? = nil) -> [Event] {
        var out: [Event] = []
        for i in 0..<seconds { out += e.tick(now: start.addingTimeInterval(Double(i)), dt: 1, playing: true, videoID: video) }
        return out
    }

    // MARK: rules

    func testVideoIDs() {
        XCTAssertEqual(videoID("https://m.youtube.com/watch?v=dQw4w9WgXcQ&t=1"), "dQw4w9WgXcQ")
        XCTAssertEqual(videoID("https://www.youtube.com/shorts/Sw-pRuuV1us"), "Sw-pRuuV1us")
        XCTAssertEqual(videoID("https://youtu.be/abcdefghijk"), "abcdefghijk")
        XCTAssertNil(videoID("https://m.youtube.com/"))
        XCTAssertNil(videoID("https://example.com/watch?v=dQw4w9WgXcQ"))
    }

    func testMatchesWholeWordsAndPlurals() {
        XCTAssertTrue(matchesAny("Top 10 Planets", ["planet"]))
        XCTAssertFalse(matchesAny("Startup ideas", ["star"]))
        XCTAssertTrue(matchesAny("Guess the 18+ thing", ["18+"]))
    }

    func testClassification() {
        let s = Settings(), ctx = ClassifyContext()
        func k(_ title: String, _ cat: String = "Entertainment", channel: String = "Someone") -> VideoKind {
            kind(VideoInfo(id: "x", title: title, channel: channel, category: cat), s, ctx)
        }
        XCTAssertEqual(k("Anything", "Education"), .learning)
        XCTAssertEqual(k("Minecraft Quiz: can you name every mob?"), .learning)   // strong learning beats brain-rot
        XCTAssertEqual(k("Noob vs Pro secret room in Minecraft"), .fun)
        XCTAssertEqual(k("How to fold a paper airplane"), .learning)
        XCTAssertEqual(k("My crush said yes", "Education"), .blocked)            // never-allow topics win
        XCTAssertEqual(k("Totally random vlog"), .fun)
        XCTAssertEqual(kind(VideoInfo(id: "x", title: "Fine", channel: "A", category: "Education", familySafe: false), s, ctx), .blocked)
        var s2 = s; s2.blockChannels = "bad channel"; s2.allowChannels = "good channel"
        XCTAssertEqual(kind(VideoInfo(id: "x", title: "Science!", channel: "Bad Channel", category: "Education"), s2, ctx), .blocked)
        XCTAssertEqual(kind(VideoInfo(id: "x", title: "noob vs pro", channel: "Good Channel TV", category: "Gaming"), s2, ctx), .learning)
        let ai = ClassifyContext(aiVerdicts: ["x": "blocked"])
        XCTAssertEqual(kind(VideoInfo(id: "x", title: "random", channel: "A", category: "Comedy"), s, ai), .blocked)
    }

    func testBuiltInContentIsAlwaysAllowed() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../../app/content").standardized
        let c = Content(suggestions: try Data(contentsOf: root.appendingPathComponent("suggestions.json")),
                        songs: try Data(contentsOf: root.appendingPathComponent("party-songs.json")),
                        challenges: try Data(contentsOf: root.appendingPathComponent("challenges.json")))
        XCTAssertFalse(c.slots.isEmpty); XCTAssertFalse(c.songs.isEmpty); XCTAssertFalse(c.challenges.isEmpty)
        let song = c.songs[0]["id"] as! String
        XCTAssertEqual(kind(VideoInfo(id: song, title: "x", channel: "x", category: "Comedy"), Settings(), ClassifyContext(content: c)), .learning)
    }

    func testParseWatchPage() {
        let html = #"..."videoDetails":{"videoId":"abcdefghijk","title":"Why Is Mars Red?","lengthSeconds":"60","keywords":["mars","space"],"shortDescription":"Line\nTwo"..."category":"Education","ownerChannelName":"Kurz \u0026 Co","isFamilySafe":true"#
        let v = parseWatchPage(html, id: "abcdefghijk")
        XCTAssertEqual(v?.title, "Why Is Mars Red?")
        XCTAssertEqual(v?.channel, "Kurz & Co")
        XCTAssertEqual(v?.category, "Education")
        XCTAssertEqual(v?.tags, "mars, space")
        XCTAssertEqual(v?.description, "Line\nTwo")
        XCTAssertEqual(v?.familySafe, true)
        XCTAssertNil(parseWatchPage("<html>nothing</html>", id: "x"))
    }

    // MARK: schedule

    func testScheduleWindows() {
        let s = Schedule(Settings(), calendar: cal)
        XCTAssertFalse(s.inFunWindow(at(15, 59)))
        XCTAssertTrue(s.inFunWindow(at(16)))
        XCTAssertFalse(s.inFunWindow(at(20, 30)))
        XCTAssertTrue(s.inFunWindow(at(10, weekend: true)))
        XCTAssertTrue(s.inOffHours(at(21)))
        XCTAssertTrue(s.inOffHours(at(5, 59)))
        XCTAssertFalse(s.inOffHours(at(6)))
        XCTAssertEqual(s.offHoursEnd(at(22)), cal.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 6))!)
        XCTAssertEqual(Schedule.timeText(0), "12:00 AM"); XCTAssertEqual(Schedule.timeText(20 * 60 + 30), "8:30 PM")
        XCTAssertEqual(clockStr(3723), "1:02:03"); XCTAssertEqual(fmt(90), "1m 30s")
    }

    // MARK: engine

    func testOnlyPlayingTimeCounts() {
        var e = engine()
        _ = e.tick(now: at(10), dt: 1, playing: false, videoID: "a")
        XCTAssertEqual(e.state.dailySec, 0)
        _ = play(&e, from: at(10), seconds: 30)
        XCTAssertEqual(e.state.dailySec, 30)
        _ = e.tick(now: at(10, 5), dt: 300, playing: true, videoID: nil)   // backgrounded for 5 min: capped at 15 s
        XCTAssertEqual(e.state.dailySec, 45)
    }

    func testSittingEndsWithPartyAndWarning() {
        var e = engine()
        let ev = play(&e, from: at(10), seconds: 30 * 60)
        XCTAssertEqual(ev.filter { $0 == .warning }.count, 1)
        XCTAssertEqual(ev.last, .locked)
        XCTAssertTrue(e.isLocked(at(10, 31)))
        XCTAssertFalse(e.state.lockIsDaily)
        XCTAssertEqual(e.state.partyUntil, at(10, 30).addingTimeInterval(-1).timeIntervalSince1970 + 30 * 60, accuracy: 2)
        XCTAssertTrue(e.state.lockReason.contains("30 minutes in a row"))
        // Locked: playing doesn't count, and the break ends by itself.
        _ = play(&e, from: at(10, 40), seconds: 10)
        XCTAssertEqual(e.state.sessionSec, 0)
        XCTAssertFalse(e.isLocked(at(11, 1)))
        _ = e.tick(now: at(11, 1), dt: 1, playing: false, videoID: nil)
        XCTAssertEqual(e.state.lockReason, "")
    }

    func testDailyLimitLocksUntilMidnightThenResets() {
        var e = engine()
        e.state.dailySec = 59 * 60 + 50; e.state.day = "2026-12-21"
        let ev = play(&e, from: at(12), seconds: 15)
        XCTAssertEqual(ev.last, .locked)
        XCTAssertTrue(e.state.lockIsDaily)
        XCTAssertTrue(e.isLocked(at(20)))
        _ = e.tick(now: cal.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 7))!, dt: 1, playing: false, videoID: nil)
        XCTAssertEqual(e.state.dailySec, 0)
        XCTAssertEqual(e.state.lockedUntil, 0)
    }

    func testGapStartsFreshSitting() {
        var e = engine()
        _ = play(&e, from: at(10), seconds: 600)
        XCTAssertEqual(e.state.sessionSec, 600)
        _ = play(&e, from: at(10, 20), seconds: 1)   // 10 min later
        XCTAssertEqual(e.state.sessionSec, 1)
        XCTAssertEqual(e.state.dailySec, 601)
    }

    func testBedtimeLocks() {
        var e = engine()
        _ = e.tick(now: at(21, 30), dt: 1, playing: true, videoID: nil)
        XCTAssertTrue(e.isLocked(at(23)))
        XCTAssertTrue(e.state.lockReason.contains("Good night"))
        XCTAssertEqual(e.state.dailySec, 0)
    }

    func testParentCanEndBedtime() {
        var e = engine()
        _ = e.tick(now: at(21, 30), dt: 1, playing: false, videoID: nil)
        XCTAssertTrue(e.isLocked(at(21, 30)))
        e.addExtra(at(21, 31))
        _ = play(&e, from: at(21, 32), seconds: 60)
        XCTAssertFalse(e.isLocked(at(21, 33)))
        XCTAssertEqual(e.state.dailySec, 60)
        // Bedtime comes back the next night.
        _ = e.tick(now: cal.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 21, minute: 5))!, dt: 1, playing: false, videoID: nil)
        XCTAssertTrue(e.isLocked(cal.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 21, minute: 6))!))
    }

    func testWeekendLimits() {
        var e = engine()
        _ = play(&e, from: at(10, weekend: true), seconds: 45 * 60)
        XCTAssertFalse(e.isLocked(at(10, 46, weekend: true)))   // weekend sitting is 60 min
    }

    func testFunDecisionsAndCountdown() {
        var e = engine()
        e.rollDay(at(10))
        let fun = VideoInfo(id: "funfunfun01", title: "noob vs pro", channel: "X", category: "Gaming")
        XCTAssertEqual(e.decide(fun, now: at(10), context: ClassifyContext()), .block(.notnow))
        XCTAssertEqual(e.decide(fun, now: at(17), context: ClassifyContext()), .block(.ask))
        e.approveFun(fun.id)
        XCTAssertEqual(e.decide(fun, now: at(17), context: ClassifyContext()), .allow)
        XCTAssertTrue(e.isWatchingFun(fun.id))
        let ev = play(&e, from: at(17), seconds: 20 * 60, video: fun.id)
        XCTAssertTrue(ev.contains(.funWarning))
        XCTAssertEqual(ev.last, .block(.funover))
        XCTAssertEqual(e.decide(fun, now: at(17, 30), context: ClassifyContext()), .block(.funover))
        // Earning fun time adds 20 minutes, twice a day.
        e.completeEarn(title: "Quiz", explanation: "because", stamp: "now")
        XCTAssertEqual(e.funLeft(at(17, 30)), 20 * 60, accuracy: 1)
        e.completeEarn(title: "Quiz", explanation: "again", stamp: "now")
        XCTAssertFalse(e.canEarn)
        XCTAssertEqual(e.state.earnLog.count, 2)
        // Learning videos don't use fun time.
        let learn = VideoInfo(id: "learn", title: "Solar system quiz", channel: "X", category: "Gaming")
        XCTAssertEqual(e.decide(learn, now: at(10), context: ClassifyContext()), .allow)
    }

    func testParentActions() {
        var e = engine()
        e.rollDay(at(10)); e.state.dailySec = 59 * 60
        _ = play(&e, from: at(10), seconds: 61)
        XCTAssertTrue(e.isLocked(at(10, 31)))
        e.addExtra(at(10, 31))
        XCTAssertFalse(e.isLocked(at(10, 31)))
        XCTAssertEqual(e.timeLeft(at(10, 31)), 10 * 60, accuracy: 1)
        e.resetToday(at(10, 31))
        XCTAssertEqual(e.state.dailySec, 0)
        XCTAssertEqual(e.timeLeft(at(10, 31)), 30 * 60)
        var off = engine(); off.settings.enabled = false
        XCTAssertEqual(play(&off, from: at(22), seconds: 5), [])
        XCTAssertFalse(off.isLocked(at(22)))
    }

    func testSettingsDecodeWithMissingKeys() throws {
        let s = try JSONDecoder().decode(Settings.self, from: Data(#"{"dailyMin": 45}"#.utf8))
        XCTAssertEqual(s.dailyMin, 45)
        XCTAssertEqual(s.sessionMin, 30)
        XCTAssertTrue(s.filterOn)
        let st = try JSONDecoder().decode(DayState.self, from: Data(#"{"dailySec": 12}"#.utf8))
        XCTAssertEqual(st.dailySec, 12)
        let round = try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(round, s)
    }
}
