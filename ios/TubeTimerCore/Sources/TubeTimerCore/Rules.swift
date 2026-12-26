// Video rules: which YouTube videos count as learning, fun (entertainment) or blocked.
// Same rules as the Mac app (app/main.swift).
import Foundation

public struct VideoInfo: Codable, Equatable {
    public var id, title, channel, category: String
    public var tags = ""
    public var description = ""
    public var familySafe = true
    public init(id: String, title: String, channel: String, category: String, tags: String = "", description: String = "", familySafe: Bool = true) {
        self.id = id; self.title = title; self.channel = channel; self.category = category
        self.tags = tags; self.description = description; self.familySafe = familySafe
    }
}

public enum VideoKind: String, Codable { case learning, fun, blocked }

public let allCategories = ["Education", "Science & Technology", "Music", "Howto & Style", "Pets & Animals", "Autos & Vehicles", "Travel & Events",
                            "Film & Animation", "Gaming", "Entertainment", "People & Blogs", "Comedy", "Sports", "News & Politics"]
/// Learning / creative / music words. A title or tag with one of these counts as learning (unless it's brain-rot, below).
public let learningTopics = [
    // space
    "space", "planet", "solar system", "galaxy", "galaxies", "universe", "star", "moon", "mars", "jupiter", "saturn", "venus",
    "mercury", "neptune", "uranus", "pluto", "earth", "sun", "comet", "asteroid", "meteor", "black hole", "nebula", "rocket",
    "nasa", "spacex", "astronaut", "telescope", "satellite", "orbit", "gravity", "rocketry", "starship", "particle",
    // science + nature
    "science", "scientific", "experiment", "physics", "chemistry", "biology", "geology", "volcano", "earthquake", "tornado",
    "hurricane", "weather", "climate", "dinosaur", "fossil", "rock", "mineral", "crystal", "ocean", "animal", "wildlife",
    "nature", "insect", "shark", "whale", "plant", "human body", "brain", "atom", "molecule", "electricity", "magnet",
    "energy", "engine", "engineering", "invention", "machine", "robot", "coding", "programming", "technology",
    "airplane", "jet", "aircraft", "helicopter", "car", "train", "submarine", "bridge",
    // learning
    "how it works", "how does", "how do", "why do", "why does", "what if", "what happens", "explained", "fact", "quiz",
    "trivia", "riddle", "puzzle", "brain teaser", "learn", "learning", "lesson", "tutorial", "how to", "educational",
    "math", "maths", "multiplication", "division", "fraction", "geometry", "algebra", "counting", "reading", "read aloud",
    "story", "storytime", "book", "spelling", "phonics", "alphabet", "history", "geography", "map", "country", "countries", "flag",
    // art + making things
    "art", "drawing", "draw", "paint", "painting", "sketch", "doodle", "coloring", "colouring", "craft", "diy", "origami",
    "paper airplane", "paper plane", "sculpture", "clay", "lego", "folding surprise",
    // music
    "music", "song", "piano", "guitar", "drum", "violin", "instrument", "sing", "singing", "dance", "dancing", "shuffle",
    "phonk", "beat", "melody", "chord", "orchestra", "band", "cover", "remix",
]
/// A clear learning angle in the title. These win even over brain-rot words ("Minecraft Quiz" is fine).
public let strongLearningTopics = [
    "quiz", "trivia", "learn", "learning", "lesson", "educational", "education", "science", "scientific", "experiment",
    "math", "maths", "explained", "how it works", "how does", "why do", "why does", "fact", "tutorial", "history",
    "geography", "physics", "chemistry", "biology", "geology", "engineering", "spelling", "phonics", "multiplication",
    "fraction", "geometry", "algebra", "can you name", "test your", "guess the", "how to draw", "documentary",
]
/// Passive "brain-rot" signals. These count as fun time even if a learning word shows up too.
public let junkTopics = [
    "minecraft", "roblox", "fortnite", "among us", "skibidi", "sigma", "rizz", "gyatt", "ohio", "fanum", "brainrot",
    "brain rot", "prank", "pranked", "gone wrong", "secret room", "secret base", "hide and seek", "last to leave",
    "24 hours", "100 days", "noob", "hacker", "pro vs", "poor vs rich", "rich vs poor", "$1 vs", "millionaire", "mukbang",
    "reaction", "reacts", "try not to laugh", "funny moments", "troll", "trolling", "squid game", "build challenge",
    "seconds vs", "minute vs", "$10,000", "$100,000", "$1,000,000", "wins $",
]

/// True if any term appears in `text` as a whole word/phrase (plural "s"/"es" allowed). Terms with symbols use plain contains.
public func matchesAny(_ text: String, _ terms: [String]) -> Bool {
    let lower = text.lowercased()
    return terms.contains { t in
        guard !t.isEmpty else { return false }
        if t.allSatisfy({ $0.isLetter || $0.isNumber || $0 == " " }) {
            let p = "\\b" + NSRegularExpression.escapedPattern(for: t) + "(?:s|es)?\\b"
            return lower.range(of: p, options: .regularExpression) != nil
        }
        return lower.contains(t)
    }
}

/// Splits a comma-separated list into lowercase, trimmed terms.
public func list(_ s: String) -> [String] {
    s.lowercased().split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
}

/// Everything the classifier needs besides the parent's settings.
public struct ClassifyContext {
    public var content: Content
    public var suggestionChannels: Set<String>   // lowercased channel names from the suggestion feeds
    public var aiVerdicts: [String: String]       // video ID -> learning / fun / blocked
    public init(content: Content = Content(), suggestionChannels: Set<String> = [], aiVerdicts: [String: String] = [:]) {
        self.content = content; self.suggestionChannels = suggestionChannels; self.aiVerdicts = aiVerdicts
    }
}

/// Hard rules that always win (allow/block lists, family-safe flag). nil = rules don't decide.
public func ruleKind(_ v: VideoInfo, _ s: Settings, _ ctx: ClassifyContext) -> VideoKind? {
    let ch = v.channel.lowercased()
    if ctx.content.allowedVideoIDs.contains(v.id) { return .learning }
    if list(s.blockChannels).contains(where: { ch.contains($0) }) { return .blocked }
    // Title only: creators stuff tags with other people's names, which isn't the video.
    if !v.familySafe || matchesAny(v.title, list(s.blockTopics)) { return .blocked }
    if list(s.allowChannels).contains(where: { ch.contains($0) }) || ctx.suggestionChannels.contains(ch)
        || ctx.content.alwaysAllowedChannels.contains(ch) { return .learning }
    return nil
}

public func kind(_ v: VideoInfo, _ s: Settings, _ ctx: ClassifyContext) -> VideoKind {
    if let k = ruleKind(v, s, ctx) { return k }
    if let ai = ctx.aiVerdicts[v.id], let k = VideoKind(rawValue: ai) { return k }
    // Learning-ish categories, then a clear learning angle in the title, then brain-rot words, then any learning topic.
    if s.allowedCats.contains(v.category) { return .learning }
    if matchesAny(v.title, strongLearningTopics) { return .learning }
    if matchesAny(v.title + " | " + v.channel, junkTopics) { return .fun }
    if matchesAny(v.title + " | " + v.tags, learningTopics + list(s.allowTopics)) { return .learning }
    return .fun
}
