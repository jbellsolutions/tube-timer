// The in-app YouTube player and the full-screen kid screens (HTML pages shared with the Mac app).
import SwiftUI
import WebKit

/// Drives the in-app mobile YouTube page. A small script on the page reports the video on screen and whether
/// it's playing, and pauses any video Tube Timer hasn't approved yet.
@MainActor
final class YouTubeController: NSObject, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
    static let home = URL(string: "https://m.youtube.com/")!
    var onReport: ((String, String?, Bool) -> Void)?
    private(set) lazy var webView: WKWebView = makeWebView()
    private var allowed = ""

    private static let script = """
    (function(){
      if (window.__tt) return; window.__tt = true;
      window.__ttOK = window.__ttOK || '';
      function vid(){ var m = location.href.match(/(?:[?&]v=|\\/shorts\\/|\\/live\\/|\\/embed\\/)([A-Za-z0-9_-]{11})/); return m ? m[1] : ''; }
      function ok(){ var id = vid(); return window.__ttOK === '*' || (id !== '' && window.__ttOK === id); }
      function report(){
        var playing = false, allowed = ok();
        document.querySelectorAll('video').forEach(function(v){
          if (!allowed && !v.paused) v.pause();
          if (!v.paused && !v.ended && v.readyState > 2) playing = true;
        });
        try { window.webkit.messageHandlers.tt.postMessage({url: location.href, id: vid(), playing: playing}); } catch(e) {}
      }
      document.addEventListener('play', function(e){ if (!ok() && e.target.pause) e.target.pause(); report(); }, true);
      document.addEventListener('playing', report, true);
      document.addEventListener('pause', report, true);
      setInterval(report, 500);
      var st = document.createElement('style');
      st.textContent = 'ytm-mealbar-promo-renderer,.mealbar-promo-renderer,ytm-statement-banner-renderer,ytm-promoted-sparkles-web-renderer,ytm-companion-ad-renderer,ytm-promoted-video-renderer,.open-app-button,ytm-app-promo-renderer{display:none!important}';
      (document.head || document.documentElement).appendChild(st);
    })();
    """

    private func makeWebView() -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.userContentController.add(WeakHandler(self), name: "tt")
        cfg.userContentController.addUserScript(WKUserScript(source: Self.script, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        let w = WKWebView(frame: .zero, configuration: cfg)
        w.navigationDelegate = self
        w.uiDelegate = self
        w.allowsBackForwardNavigationGestures = true
        w.allowsLinkPreview = false
        w.accessibilityIdentifier = "youtube"
        // UI tests that don't need YouTube skip loading it (keeps slow simulators responsive).
        if !ProcessInfo.processInfo.arguments.contains("-noYouTube") { w.load(URLRequest(url: Self.home)) }
        return w
    }

    /// "" = no video may play, "*" = any video, otherwise the one video ID that may play.
    func setAllowed(_ id: String) {
        guard id != allowed else { return }
        allowed = id
        webView.evaluateJavaScript("window.__ttOK = '\(id)';")
        if id == "" { pause() }
    }
    func pause() { webView.evaluateJavaScript("document.querySelectorAll('video').forEach(function(v){v.pause()})") }
    func play() { webView.evaluateJavaScript("document.querySelectorAll('video').forEach(function(v){v.play()})") }
    func load(_ url: URL) { webView.load(URLRequest(url: url)) }
    func goHome() { load(Self.home) }
    /// Leaves full-screen video, so warnings and kid screens aren't hidden behind the player.
    func exitFullScreen() { webView.closeAllMediaPresentations(completionHandler: nil) }

    /// (url, title, channel) read from the page on screen.
    func pageInfo(_ done: @escaping (String, String, String) -> Void) {
        let js = """
        (function(){
          var t = document.title.replace(/ - YouTube$/, '').trim();
          var a = document.querySelector('ytm-slim-owner-renderer a[href*="/@"], a.slim-owner-icon-and-title') || document.querySelector('a[href^="/@"], a[href*="youtube.com/@"]');
          var c = '';
          if (a) {
            var name = (a.getAttribute('aria-label') || a.textContent || '').replace(/\\s+[\\d.,]+[KMB]?\\s+subscribers?.*$/i, '').trim();
            var h = (a.getAttribute('href') || '').match(/@([^/?]+)/);
            name = name.replace(/^go to channel\\s*/i, '').trim();
            var handle = h ? h[1] : '';
            var same = handle && name.replace(/\\s+/g, '').toLowerCase() === handle.toLowerCase();
            c = same || !handle ? (name || handle) : name + ' (@' + handle + ')';
          }
          return JSON.stringify({u: location.href, t: t, c: c});
        })()
        """
        webView.evaluateJavaScript(js) { result, _ in
            let o = (result as? String).flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: String] } ?? [:]
            done(o["u"] ?? "", o["t"] ?? "", o["c"] ?? "")
        }
    }

    nonisolated func userContentController(_ u: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any] else { return }
        let url = body["url"] as? String ?? "", id = (body["id"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let playing = body["playing"] as? Bool ?? false
        MainActor.assumeIsolated { onReport?(url, id, playing) }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        webView.evaluateJavaScript("window.__ttOK = '\(allowed)';")
    }

    /// Stay on YouTube: links to other sites in descriptions or comments don't open.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        guard action.targetFrame?.isMainFrame ?? true, let host = action.request.url?.host?.lowercased() else { return decisionHandler(.allow) }
        // Only YouTube (plus Google's consent and sign-in pages). No Google Search or Images.
        let ok = ["youtube.com", "youtu.be", "youtube-nocookie.com"].contains { host == $0 || host.hasSuffix("." + $0) }
            || host == "consent.google.com" || host == "accounts.google.com"
        if ok, action.targetFrame == nil { webView.load(action.request); return decisionHandler(.cancel) }  // target=_blank
        decisionHandler(ok ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url, let host = url.host, host.contains("youtube") { webView.load(URLRequest(url: url)) }
        return nil
    }
}

/// WKUserContentController keeps a strong reference to its handlers; this breaks the cycle.
final class WeakHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ t: WKScriptMessageHandler) { target = t }
    func userContentController(_ u: WKUserContentController, didReceive m: WKScriptMessage) { target?.userContentController(u, didReceive: m) }
}

struct YouTubeView: UIViewRepresentable {
    let controller: YouTubeController
    func makeUIView(context: Context) -> WKWebView { controller.webView }
    func updateUIView(_ v: WKWebView, context: Context) {}
}

/// A full-screen kid screen: party.html, nope.html or earn.html with its parameters.
struct HTMLScreen: UIViewRepresentable {
    let page: String
    let params: [String: Any]
    let onMessage: (String, String) -> Void
    let setEval: (((String) -> Void)?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onMessage) }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.userContentController.add(WeakHandler(context.coordinator), name: "msg")
        let json = (try? JSONSerialization.data(withJSONObject: params)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        cfg.userContentController.addUserScript(WKUserScript(source: "window.PARAMS=\(json);", injectionTime: .atDocumentStart, forMainFrameOnly: true))
        // Tells the app the page is up (its headline), once the page's own script has run.
        let ready = "setTimeout(function(){ var h = document.querySelector('h1'); window.webkit.messageHandlers.msg.postMessage({kind: 'ready', value: h ? h.textContent : ''}); }, 300);"
        cfg.userContentController.addUserScript(WKUserScript(source: ready, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        let w = WKWebView(frame: .zero, configuration: cfg)
        w.isOpaque = false
        w.backgroundColor = .black
        w.scrollView.contentInsetAdjustmentBehavior = .never
        w.accessibilityIdentifier = "screen-\(page)"
        // UI tests on slow simulators time out reading the animated pages; they check the "ready" marker instead.
        if ProcessInfo.processInfo.arguments.contains("-preview") { w.accessibilityElementsHidden = true }
        if let url = Bundle.main.url(forResource: page, withExtension: "html"), let html = try? String(contentsOf: url) {
            // An https base URL (instead of file://) lets the embedded YouTube player work.
            w.loadHTMLString(html, baseURL: URL(string: "https://youtubelimit.local/"))
        }
        setEval { [weak w] js in w?.evaluateJavaScript(js) }
        return w
    }

    func updateUIView(_ v: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKScriptMessageHandler {
        let onMessage: (String, String) -> Void
        init(_ f: @escaping (String, String) -> Void) { onMessage = f }
        func userContentController(_ u: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any], let kind = body["kind"] as? String else { return }
            onMessage(kind, body["value"] as? String ?? "")
        }
    }
}
