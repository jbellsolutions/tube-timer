// Built-in content: suggestion cards, earn-time quizzes, party songs (app/content/*.json).
import Foundation

public struct Content {
    public var slots: [[String: Any]] = []           // [{label, videos: [{id, title, channel}]}]
    public var channelHandles: [String] = []         // @handles of always-allowed channels (also feed suggestions)
    public var alwaysAllowedChannels: [String] = []  // lowercase channel names
    public var songs: [[String: Any]] = []           // [{id, start, title}]
    public var challenges: [[String: Any]] = []
    public var allowedVideoIDs: Set<String> = []

    public init() {}

    public init(suggestions: Data?, songs: Data?, challenges: Data?) {
        func obj(_ d: Data?) -> Any? { d.flatMap { try? JSONSerialization.jsonObject(with: $0) } }
        if let s = obj(suggestions) as? [String: Any] {
            slots = s["slots"] as? [[String: Any]] ?? []
            channelHandles = s["channelHandles"] as? [String] ?? []
            alwaysAllowedChannels = (s["alwaysAllowedChannels"] as? [String] ?? []).map { $0.lowercased() }
        }
        self.songs = (obj(songs) as? [String: Any])?["songs"] as? [[String: Any]] ?? []
        self.challenges = obj(challenges) as? [[String: Any]] ?? []
        let slotIDs = slots.flatMap { ($0["videos"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String } }
        let quizIDs = self.challenges.compactMap { $0["id"] as? String }
        allowedVideoIDs = Set(slotIDs + self.songs.compactMap { $0["id"] as? String } + quizIDs)
    }
}
