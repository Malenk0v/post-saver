import AppKit
import WebKit

// Exercise the injected script in WebKit with Safari's messaging bridge stubbed.
@MainActor
final class Fixture: NSObject, WKNavigationDelegate {
    let view: WKWebView
    let script: String
    private var navigation: CheckedContinuation<Void, Error>?

    init(script: String) {
        self.script = script
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        self.view = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: configuration)
        super.init()
        view.navigationDelegate = self
    }

    func load(_ html: String, url: String) async throws {
        try await withCheckedThrowingContinuation { continuation in
            navigation = continuation
            view.loadHTMLString("<meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'\">" + html,
                                baseURL: URL(string: url)!)
        }
        _ = try await view.evaluateJavaScript("""
            window.safari = {
                extension: {
                    setContextMenuEventUserInfo: (_, info) => window.menu = info,
                    dispatchMessage: (name, post) => { if (name === "write-post") window.post = post }
                },
                self: { addEventListener: (_, callback) => window.receive = callback }
            };
            """ + "\n" + script)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        self.navigation?.resume()
        self.navigation = nil
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        self.navigation?.resume(throwing: error)
        self.navigation = nil
    }

    func capture(_ id: String) async throws -> Post {
        let result = try await view.evaluateJavaScript("""
            window.post = window.menu = null;
            document.getElementById('\(id)').dispatchEvent(new MouseEvent('contextmenu', {bubbles:true}));
            if (window.menu) window.receive({name: 'capture', message: window.menu});
            window.post
            """)
        guard let data = result as? [String: Any] else { throw SaveError("No post from \(id)") }
        return try Post(message: data)
    }
}

@main
struct CaptureSmoke {
    @MainActor static func main() async throws {
        _ = NSApplication.shared
        let fixture = Fixture(script: try String(contentsOfFile: "Extension/capture.js", encoding: .utf8))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = NoteStore(root: root)
        defer { try? FileManager.default.removeItem(at: root) }

        try await fixture.load("""
            <article><a href="/first/status/11"><time>1</time></a><div data-testid="tweetText">Другой пост</div></article>
            <article><a href="/second/status/22?s=20"><time>2</time></a>
            <div data-testid="tweetText" id="second">Пример <img alt="🍏"><br>Вторая строка</div>
            <div data-testid="tweetPhoto"><img src="https://pbs.twimg.com/media/photo?format=jpg"></div></article>
            """, url: "https://x.com/home")
        let tweet = try await fixture.capture("second")
        precondition(tweet.source.absoluteString == "https://x.com/second/status/22")
        precondition(tweet.body == "Пример 🍏\nВторая строка" && tweet.images.count == 1)
        let first = try store.save(tweet)
        precondition(first.created && first.path == "X/Пример 🍏.md")
        let markdown = try String(contentsOf: root.appendingPathComponent(first.path), encoding: .utf8)
        precondition(markdown.contains(tweet.body) && markdown.contains("![Image]") && !markdown.contains("Другой пост"))
        let repeatSave = try store.save(tweet)
        precondition(!repeatSave.created && repeatSave.path == first.path)

        try await fixture.load("""
            <article><h2><a href="/posts/two">Тема / #2</a></h2>
            <p id="quote">Цитата</p><p>Продолжение</p></article><article>Соседний пост</article>
            """, url: "https://www.example.org/feed")
        let article = try await fixture.capture("quote")
        precondition(article.body.contains("Продолжение") && !article.body.contains("Соседний пост"))
        precondition(article.source.absoluteString == "https://www.example.org/posts/two")
        let full = try store.save(article)
        precondition(full.path == "example.org/Тема 2.md")
        _ = try await fixture.view.evaluateJavaScript("getSelection().selectAllChildren(document.getElementById('quote')); void 0")
        let selected = try await fixture.capture("quote")
        precondition(selected.body == "Цитата")
        let collision = try store.save(selected)
        precondition(collision.path == "example.org/Тема 2 (2).md")
        let original = try String(contentsOf: root.appendingPathComponent(full.path), encoding: .utf8)
        precondition(original.contains("Продолжение"))
        print("OK — X feed, permalink, image, article, selection, site folders, duplicate and filename collision")
    }
}
