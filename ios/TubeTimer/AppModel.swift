// The app's brain: wraps the shared timer engine, watches the in-app YouTube player, decides what to show.
import AVFoundation
import SwiftUI
import TubeTimerCore
import WebKit

/// Full-screen kid screens (the HTML pages shared with the Mac app).
enum KidScreen: Equatable {
    case party, nope(BlockMode), earn
    var page: String {
        switch self {
        case .party: return "party"
        case .nope: return "nope"
        case .earn: return "earn"
        }
    }
}

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    @Published var engine: Engine
    @Published var pin: String { didSet { defaults.set(pin, forKey: "pin") } }
    @Published private(set) var screen: KidScreen?
    @Published private(set) var screenID = UUID()
    @Published var banner: String?
    @Published var playing = false
    @Published var currentID: String?
    @Published var now = Date()
    @Published var parentOpen = false
    @Published var screenReady = ""   // headline the kid screen reported once it loaded
    @Published var setupDone: Bool { didSet { defaults.set(setupDone, forKey: "setupDone") } }

    private(set) var screenParams: [String: Any] = [:]
    var screenEval: ((String) -> Void)?   // runs JavaScript on the kid screen that's showing
    let youtube = YouTubeController()
    let content: Content
    private let defaults = UserDefaults.standard
    private var preview = false
    private var verdicts: [String: VideoInfo] = [:]
    private var pending: Set<String> = []
    private var failedAt: [String: Date] = [:]
    private var aiVerdicts: [String: String]
    private var aiReasons: [String: String] = [:]
    private var suggestionChannels: Set<String> = []
    private var handledID: String?           // the video on screen we've already decided about
    private var pendingFun: VideoInfo?
    private var lastTick = Date()
    private var lastReport = Date.distantPast
    private var timer: Timer?
    private var lastPageRead = ""   // title|channel of the last video read from the page
    // Saved, so force-quitting the app doesn't reset the wrong-PIN pause.
    private var pinFails: Int {
        get { defaults.integer(forKey: "pinFails") } set { defaults.set(newValue, forKey: "pinFails") }
    }
    private var pinBlockedUntil: Date {
        get { Date(timeIntervalSince1970: defaults.double(forKey: "pinBlockedUntil")) }
        set { defaults.set(newValue.timeIntervalSince1970, forKey: "pinBlockedUntil") }
    }
    private let speaker = AVSpeechSynthesizer()
    @Published var active = true

    init() {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-uitest-reset"), let id = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: id)
        }
        func data(_ name: String) -> Data? {
            Bundle.main.url(forResource: name, withExtension: "json").flatMap { try? Data(contentsOf: $0) }
        }
        content = Content(suggestions: data("suggestions"), songs: data("party-songs"), challenges: data("challenges"))
        let d = UserDefaults.standard
        let settings = d.data(forKey: "settings").flatMap { try? JSONDecoder().decode(Settings.self, from: $0) } ?? Settings()
        let state = d.data(forKey: "state").flatMap { try? JSONDecoder().decode(DayState.self, from: $0) } ?? DayState()
        engine = Engine(settings: settings, state: state)
        pin = d.string(forKey: "pin") ?? ""
        setupDone = d.bool(forKey: "setupDone")
        aiVerdicts = d.dictionary(forKey: "aiVerdicts") as? [String: String] ?? [:]

        // Test hooks: preset a PIN and skip setup, shorten the sitting.
        if let i = args.firstIndex(of: "-pin"), i + 1 < args.count { pin = args[i + 1]; setupDone = true }
        if let i = args.firstIndex(of: "-sessionMin"), i + 1 < args.count, let m = Int(args[i + 1]) { engine.settings.sessionMin = m; engine.settings.weekendSessionMin = m }
        if args.contains("-noBedtime") { engine.settings.offStart = 0; engine.settings.offEnd = 0 }
        if let i = args.firstIndex(of: "-blockChannels"), i + 1 < args.count { engine.settings.blockChannels = args[i + 1] }

        youtube.onReport = { [weak self] url, id, playing in self?.report(url: url, id: id, playing: playing) }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
    }

    func start() {
        guard timer == nil else { return }
        lastTick = Date()
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)   // keeps counting while a finger is scrolling
        timer = t
        refreshSuggestions()
        tick()
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-preview"), i + 1 < args.count { showPreview(args[i + 1]) }
        if let i = args.firstIndex(of: "-open"), i + 1 < args.count, let url = URL(string: args[i + 1]) { youtube.load(url) }
    }

    // MARK: derived values for the UI

    var settings: Settings { engine.settings }
    var schedule: Schedule { engine.schedule }
    var isLocked: Bool { engine.isLocked(now) }
    var timeLeft: Double { engine.timeLeft(now) }
    var funLeft: Double { engine.funLeft(now) }
    var inFunWindow: Bool { schedule.inFunWindow(now) }
    var watchingFun: Bool { playing && engine.isWatchingFun(currentID) }

    // MARK: the clock

    func tick() {
        let t = Date()
        let dt = active ? t.timeIntervalSince(lastTick) : 0
        lastTick = t
        now = t
        let fresh = t.timeIntervalSince(lastReport) < 3          // the page is alive and reporting
        let counting = active && fresh && playing && screen == nil && !parentOpen
        let wasLocked = engine.isLocked(t)
        let events = engine.tick(now: t, dt: dt, playing: counting, videoID: currentID)
        for e in events {
            switch e {
            case .locked:
                youtube.setAllowed("")
                showParty()
            case .warning:
                say("⏰ 1 minute of YouTube left!", "Hey! You've got one minute left for YouTube.")
            case .funWarning:
                say("🎉 1 minute of fun time left!", "One minute of fun time left!")
            case .block(let mode):
                if let id = currentID, let v = verdicts[id] { block(v, mode: mode) }
            }
        }
        let locked = settings.enabled && engine.isLocked(t)
        if locked {
            youtube.setAllowed("")
            if screen == .party && !preview && t.timeIntervalSince1970 >= engine.state.partyUntil { hideScreen() }
            if case .nope = screen, !preview { hideScreen() }
            if screen == .earn, !preview { hideScreen() }        // no untimed quiz video during a break or bedtime
        } else {
            if screen == .party && !preview { hideScreen() }
            if wasLocked { handledID = nil }                       // lock just ended: look at the page again
        }
        save()
    }

    // MARK: the YouTube page

    private func report(url: String, id: String?, playing: Bool) {
        lastReport = Date()
        self.playing = playing
        if id != currentID { currentID = id; handledID = nil }
        guard let id = id else { return }
        if !settings.enabled { youtube.setAllowed("*"); return }
        if !settings.filterOn { youtube.setAllowed(isLocked ? "" : "*"); return }
        guard !isLocked, screen == nil, handledID != id else { return }
        if content.allowedVideoIDs.contains(id) { allow(id); return }
        if let v = verdicts[id] { apply(v); return }
        lookUp(id)
    }

    private func allow(_ id: String) {
        handledID = id
        youtube.setAllowed(id)
    }

    private func apply(_ v: VideoInfo) {
        guard v.id == currentID, !isLocked, screen == nil else { return }
        handledID = v.id
        switch engine.decide(v, now: Date(), context: classifyContext) {
        case .allow: youtube.setAllowed(v.id)
        case .block(let mode): block(v, mode: mode)
        }
    }

    private var classifyContext: ClassifyContext {
        ClassifyContext(content: content, suggestionChannels: suggestionChannels, aiVerdicts: aiVerdicts)
    }

    private func block(_ v: VideoInfo, mode: BlockMode) {
        youtube.setAllowed("")
        youtube.pause()
        if mode == .ask {
            pendingFun = v
        } else {
            let f = DateFormatter(); f.dateFormat = "h:mm a"
            let why = aiReasons[v.id].map { "  🤖 " + $0 } ?? ""
            engine.recordBlock("\(f.string(from: Date()))  \(v.channel) (\(v.category))\(v.title.isEmpty ? "" : " – " + v.title)\(why)")
        }
        showNope(v, mode: mode)
    }

    private func lookUp(_ id: String) {
        guard !pending.contains(id), Date().timeIntervalSince(failedAt[id] ?? .distantPast) > 20 else { return }
        pending.insert(id)
        fetchPage("https://www.youtube.com/watch?v=\(id)") { [weak self] html in
            guard let self = self else { return }
            self.pending.remove(id)
            guard let v = parseWatchPage(html, id: id) else {
                self.failedAt[id] = Date()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.readFromPage(id, tries: 10) }   // YouTube didn't answer (or asked "are you a bot?"): read the page itself
                return
            }
            // Ask Claude only when the simple rules can't settle it.
            if !self.settings.apiKey.isEmpty && self.aiVerdicts[id] == nil && ruleKind(v, self.settings, self.classifyContext) == nil {
                aiClassify(v, key: self.settings.apiKey) { kind, reason in
                    if let kind = kind {
                        self.aiVerdicts[id] = kind.rawValue
                        self.aiReasons[id] = reason
                        self.defaults.set(self.aiVerdicts, forKey: "aiVerdicts")
                    }
                    self.verdicts[id] = v
                    self.apply(v)
                }
            } else {
                self.verdicts[id] = v
                self.apply(v)
            }
        }
    }

    /// Fallback: title and channel from the YouTube page on screen (no category). If that fails too, let it play.
    /// YouTube changes the URL before the title and channel, so a read only counts when two in a row agree
    /// and it isn't still showing the previous video.
    private func readFromPage(_ id: String, tries: Int, previous: String? = nil) {
        youtube.pageInfo { [weak self] url, title, channel in
            guard let self = self, self.currentID == id, self.verdicts[id] == nil else { return }
            let read = title + "|" + channel
            let ok = videoID(url) == id && !title.isEmpty && title != "YouTube" && !channel.isEmpty && read != self.lastPageRead
            if ok && read == previous {
                self.lastPageRead = read
                let v = VideoInfo(id: id, title: title, channel: channel, category: "")
                self.verdicts[id] = v
                self.apply(v)
            } else if tries > 1 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.readFromPage(id, tries: tries - 1, previous: ok ? read : nil) }
            } else {
                self.allow(id)   // can't tell what it is: like the Mac app, let it play
            }
        }
    }

    private func refreshSuggestions() {
        for handle in content.channelHandles {
            fetchPage("https://www.youtube.com/@\(handle)/videos") { [weak self] html in
                if let name = parseChannelPage(html).0 { self?.suggestionChannels.insert(name.lowercased()) }
            }
        }
    }

    // MARK: kid screens

    private func present(_ s: KidScreen, _ params: [String: Any]) {
        var p = params
        p["primary"] = true
        p["device"] = "phone"
        screenParams = p
        screenID = UUID()
        screenReady = ""
        screen = s
        youtube.exitFullScreen()
        youtube.pause()
    }

    func hideScreen() {
        screen = nil
        preview = false
    }

    func showParty(preview: Bool = false) {
        let t = Date().timeIntervalSince1970
        self.preview = preview
        present(.party, [
            "until": preview ? t + 60 : engine.state.lockedUntil,
            "partyUntil": preview ? t + 20 : engine.state.partyUntil,
            "reason": preview ? "This is just a preview. It closes by itself in 20 seconds." : engine.state.lockReason,
            "daily": preview ? false : engine.state.lockIsDaily,
            // Tests without YouTube use the built-in chiptune (live YouTube music slows the CI simulator).
            "songs": ProcessInfo.processInfo.arguments.contains("-noYouTube") ? [] : content.songs.shuffled(),
            "musicSeconds": kPartyMusicSeconds,
        ])
        let pinned = ProcessInfo.processInfo.arguments.contains("-preview")   // screenshots/tests: keep it up
        if preview && !pinned { DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in if self?.screen == .party { self?.hideScreen() } } }
    }

    func showNope(_ v: VideoInfo, mode: BlockMode, preview: Bool = false) {
        self.preview = preview
        engine.state.skin += 1
        present(.nope(mode), ["mode": mode.rawValue, "channel": v.channel,
                              "category": v.category.isEmpty ? (mode == .nope ? "not on the OK list" : "an entertainment video") : v.category, "title": v.title,
                              "skin": engine.state.skin, "funLeft": funLeft, "funMin": Int(engine.funLimit(Date()) / 60),
                              "canEarn": engine.canEarn, "earnMinutes": kEarnMinutes,
                              "slots": content.slots, "funWindow": schedule.funWindowText])
        switch mode {
        case .ask: speak("Hold up! That's an entertainment video. Are you sure you want to use your fun time?")
        case .funover: speak("Ah ah ah! Your fun time is all used up for today!")
        case .notnow: speak("Ah ah ah! Fun videos are only from \(Schedule.timeText(settings.funStart)) to \(Schedule.timeText(settings.funEnd)).")
        case .nope: speak("Ah ah ah! Ah ah ah! You didn't say the magic word!")
        }
    }

    func showEarn(preview: Bool = false) {
        let all = content.challenges
        guard engine.canEarn || preview, !all.isEmpty else { return }
        self.preview = preview
        let challenge = all[engine.state.earnIndex % all.count]
        present(.earn, ["challenge": challenge, "earnMinutes": kEarnMinutes, "used": engine.state.earnedToday,
                        "inWindow": inFunWindow, "funWindow": schedule.funWindowText])
    }

    func showPreview(_ which: String) {
        let sample = VideoInfo(id: "previewvid1", title: "NOOB vs PRO: SECRET ROOM", channel: "Some Channel", category: "Gaming")
        switch which {
        case "party": showParty(preview: true)
        case "nope": showNope(sample, mode: .nope, preview: true)
        case "ask": showNope(sample, mode: .ask, preview: true)
        case "funover": showNope(sample, mode: .funover, preview: true)
        case "earn": showEarn(preview: true)
        case "warning": say("⏰ 1 minute of YouTube left!", "Hey! You've got one minute left for YouTube.")
        case "locked":
            engine.lock(Date(), until: Date().timeIntervalSince1970 + 1800, daily: false, reason: "That's 30 minutes in a row. Take a 30 minute break!")
            engine.state.partyUntil = 0
        default: break
        }
    }

    /// Messages from the HTML screens.
    func message(_ kind: String, _ value: String) {
        switch (screen, kind) {
        case (_, "ready"):
            screenReady = value
            // UI tests: close the preview after a while, so the test never has to read the busy animated page.
            if preview, ProcessInfo.processInfo.arguments.contains("-closePreview") {
                let id = screenID
                DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in if self?.screenID == id { self?.hideScreen() } }
            }
            return
        case (_, "parent"): parentAction(value)
        case (.nope?, "fun"):
            guard !preview, let v = pendingFun else { hideScreen(); return }
            pendingFun = nil
            engine.approveFun(v.id)
            hideScreen()
            allow(v.id)
            youtube.play()
        case (.nope?, "earn"): showEarn(preview: preview)
        case (.nope?, "pick"):
            let wasPreview = preview
            hideScreen()
            if !wasPreview, let url = URL(string: "https://m.youtube.com/watch?v=\(value)") { youtube.load(url) }
        case (.nope?, "search"):
            hideScreen()
            if let q = value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
               let url = URL(string: "https://m.youtube.com/results?search_query=\(q)") { youtube.load(url) }
        case (.earn?, "cancel"):
            hideScreen(); handledID = nil
        case (.earn?, "earned"):
            if !preview {
                let all = content.challenges
                let title = all.isEmpty ? "" : all[engine.state.earnIndex % all.count]["title"] as? String ?? ""
                let f = DateFormatter(); f.dateFormat = "MMM d, h:mm a"
                engine.completeEarn(title: title, explanation: value, stamp: f.string(from: Date()))
                speak("You earned \(kEarnMinutes) more minutes of fun time!")
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
                guard self?.screen == .earn else { return }
                self?.hideScreen(); self?.handledID = nil
            }
        default: break
        }
        save()
    }

    /// The 🔒 Parent button on a kid screen.
    private func parentAction(_ value: String) {
        guard let o = (try? JSONSerialization.jsonObject(with: Data(value.utf8))) as? [String: String] else { return }
        guard checkPIN(o["pin"] ?? "") else {
            screenEval?("parentResult(false, '\(Date() < pinBlockedUntil ? "Too many wrong tries. Wait a few minutes." : "Wrong PIN")')")
            return
        }
        if o["action"] == "off" {
            engine.settings.enabled = false
            hideScreen()
        } else if screen == .party {
            engine.endLock(Date()); hideScreen()
        } else {
            let wasPreview = preview
            hideScreen()
            if !wasPreview { pendingFun = nil; youtube.goHome() }   // leave the video that was stopped
        }
    }

    /// Checks the parent PIN, with a 5-minute pause after 3 wrong tries.
    func checkPIN(_ entered: String) -> Bool {
        if Date() < pinBlockedUntil { return false }
        if !pin.isEmpty && entered == pin { pinFails = 0; return true }
        pinFails += 1
        if pinFails >= 3 { pinFails = 0; pinBlockedUntil = Date().addingTimeInterval(5 * 60) }
        return false
    }
    var pinBlocked: Bool { Date() < pinBlockedUntil }

    // MARK: parent actions

    func addExtra() { engine.addExtra(Date()); hideScreen(); handledID = nil; save() }
    func resetToday() { engine.resetToday(Date()); hideScreen(); handledID = nil; save() }
    func endBreak() { engine.endLock(Date()); hideScreen(); handledID = nil; save() }
    func settingsChanged() { verdicts.removeAll(); handledID = nil; save() }

    // MARK: helpers

    private func say(_ text: String, _ spoken: String) {
        youtube.exitFullScreen()
        banner = text
        speak(spoken)
        let shown = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in if self?.banner == shown { self?.banner = nil } }
    }

    private func speak(_ text: String) {
        guard !ProcessInfo.processInfo.arguments.contains("-mute") else { return }
        speaker.stopSpeaking(at: .immediate)
        speaker.speak(AVSpeechUtterance(string: text))
    }

    func becameActive(_ on: Bool) {
        active = on
        lastTick = Date()
        if !on { playing = false; parentOpen = false }   // parent controls close when the app leaves the screen
    }

    private func save() {
        if let s = try? JSONEncoder().encode(engine.settings) { defaults.set(s, forKey: "settings") }
        if let s = try? JSONEncoder().encode(engine.state) { defaults.set(s, forKey: "state") }
    }
}

// MARK: - Network

let kUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"

func fetchPage(_ url: String, _ done: @escaping @MainActor (String) -> Void) {
    guard let u = URL(string: url) else { return }
    var req = URLRequest(url: u, timeoutInterval: 15)
    req.setValue(kUA, forHTTPHeaderField: "User-Agent")
    req.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
    req.setValue("CONSENT=YES+1", forHTTPHeaderField: "Cookie")
    URLSession.shared.dataTask(with: req) { data, _, _ in
        let s = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
        Task { @MainActor in done(s) }
    }.resume()
}

let aiRules = """
You screen YouTube videos for a parent. Their kid is in elementary/middle school. Classify one video.

The parent's goals, in their words: let him be creative, have fun, search and look stuff up. Be open and liberal with \
anything about space, science, earth, geology, math, reading, learning, quizzes, arts, crafts, drawing, paper airplanes, \
creativity, piano, instruments, and really any music (including phonk and dance/shuffle songs). Cut out only two things: \
videos that are inappropriate for his age, and purely passive, flashy entertainment with no value ("brain-rot").

Verdicts:
- "learning": real learning or creative value, even if the delivery is entertaining or YouTube files it under \
Entertainment. Examples: a solar-system quiz, Solar Smash planet videos, "What If" science, Mark Rober, how-to-draw, \
origami, paper airplanes, science experiments, engineering, nature/animals, history, any song or music video, piano covers.
- "fun": purely passive, flashy entertainment with no real value. Examples: Brent Rivera / Ben Azelart / Cash & Nico / \
Ben and Cam style vlogs and challenges, Minecraft or Roblox roleplay and skits ("secret room", "noob vs pro", "poor vs \
rich", "100 days as..."), pranks, "24 hours in...", reaction videos, meme/brain-rot compilations. The kid gets a small \
daily allowance of these.
- "blocked": inappropriate for a young kid: romance/kissing/crush/dating gossip, sexual content, graphic violence or gore, \
horror and jumpscares, strong language, dangerous stunts kids might copy.

Be very relaxed on the learning side: if there is ANY learning, quiz, trivia, educational, or creative angle, choose \
"learning", even if it's about Minecraft or games. Only pure no-value brain-rot is "fun". Give a short, kid-friendly reason (under 15 words).
"""

/// Optional Claude AI judge (only when the parent adds an Anthropic API key). Calls back with nil if anything goes wrong.
func aiClassify(_ v: VideoInfo, key: String, done: @escaping @MainActor (VideoKind?, String) -> Void) {
    let video = "Title: \(v.title)\nChannel: \(v.channel)\nYouTube category: \(v.category)\nTags: \(v.tags.prefix(400))\nDescription: \(v.description)"
    let schema: [String: Any] = [
        "type": "object",
        "properties": ["verdict": ["type": "string", "enum": ["learning", "fun", "blocked"]] as [String: Any], "reason": ["type": "string"]],
        "required": ["verdict", "reason"], "additionalProperties": false,
    ]
    let body: [String: Any] = [
        "model": "claude-haiku-5-5", "max_tokens": 1024, "system": aiRules,
        "messages": [["role": "user", "content": video]],
        "output_config": ["format": ["type": "json_schema", "schema": schema] as [String: Any]] as [String: Any],
    ]
    var req = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!, timeoutInterval: 30)
    req.httpMethod = "POST"
    req.setValue("application/json", forHTTPHeaderField: "content-type")
    req.setValue(key, forHTTPHeaderField: "x-api-key")
    req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
    req.httpBody = try? JSONSerialization.data(withJSONObject: body)
    URLSession.shared.dataTask(with: req) { data, _, _ in
        var kind: VideoKind?, reason = ""
        if let data = data, let resp = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           resp["stop_reason"] as? String != "refusal",
           let content = resp["content"] as? [[String: Any]],
           let text = content.first(where: { $0["type"] as? String == "text" })?["text"] as? String,
           let out = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] {
            reason = out["reason"] as? String ?? ""
            kind = (out["verdict"] as? String).flatMap(VideoKind.init(rawValue:))
        }
        Task { @MainActor in done(kind, reason) }
    }.resume()
}
