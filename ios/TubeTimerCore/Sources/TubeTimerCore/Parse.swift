// Reading YouTube URLs and public pages.
import Foundation

public func isYouTube(_ url: String) -> Bool { url.contains("youtube.com") || url.contains("youtu.be") }

public func firstMatch(_ pattern: String, _ s: String) -> String? {
    guard let re = try? NSRegularExpression(pattern: pattern),
          let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), m.numberOfRanges > 1,
          let r = Range(m.range(at: 1), in: s) else { return nil }
    return String(s[r])
}

public func videoID(_ url: String) -> String? {
    guard isYouTube(url) else { return nil }
    return firstMatch(#"(?:[?&]v=|/shorts/|youtu\.be/|/live/|/embed/)([A-Za-z0-9_-]{11})"#, url)
}

public func unescapeJSON(_ s: String) -> String {
    (try? JSONSerialization.jsonObject(with: Data("\"\(s)\"".utf8), options: .fragmentsAllowed)) as? String ?? s
}

/// Title, channel, category, tags and family-safe flag from a video's public watch page. nil if it can't tell.
public func parseWatchPage(_ html: String, id: String) -> VideoInfo? {
    let str = #""((?:[^"\\]|\\.)*)""#
    guard let category = firstMatch(#""category":"# + str, html).map(unescapeJSON),
          let channel = firstMatch(#""ownerChannelName":"# + str, html).map(unescapeJSON) else { return nil }
    let title = firstMatch(#""videoDetails":\{"videoId":"[^"]+","title":"# + str, html).map(unescapeJSON) ?? ""
    var v = VideoInfo(id: id, title: title, channel: channel, category: category)
    if let kw = firstMatch(#""keywords":\[([^\]]*)\]"#, html),
       let arr = try? JSONSerialization.jsonObject(with: Data("[\(kw)]".utf8)) as? [String] {
        v.tags = arr.joined(separator: ", ")
    }
    v.description = String((firstMatch(#""shortDescription":"# + str, html).map(unescapeJSON) ?? "").prefix(600))
    v.familySafe = firstMatch(#""isFamilySafe":(true|false)"#, html) != "false"
    return v
}

/// (channel name, [(videoId, title)]) from a channel's /videos page.
public func parseChannelPage(_ html: String) -> (String?, [(String, String)]) {
    guard let a = html.range(of: "var ytInitialData = "),
          let b = html.range(of: ";</script>", range: a.upperBound..<html.endIndex),
          let obj = try? JSONSerialization.jsonObject(with: Data(html[a.upperBound..<b.lowerBound].utf8)) else { return (nil, []) }
    var vids: [(String, String)] = []
    func walk(_ o: Any) {
        if let d = o as? [String: Any] {
            if let l = d["lockupViewModel"] as? [String: Any],
               l["contentType"] as? String == "LOCKUP_CONTENT_TYPE_VIDEO", let id = l["contentId"] as? String,
               let meta = (l["metadata"] as? [String: Any])?["lockupMetadataViewModel"] as? [String: Any],
               let title = (meta["title"] as? [String: Any])?["content"] as? String {
                vids.append((id, title))
            }
            d.values.forEach(walk)
        } else if let arr = o as? [Any] {
            arr.forEach(walk)
        }
    }
    walk(obj)
    let name = (((obj as? [String: Any])?["metadata"] as? [String: Any])?["channelMetadataRenderer"] as? [String: Any])?["title"] as? String
    return (name, vids)
}
