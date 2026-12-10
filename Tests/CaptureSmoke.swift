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

    func capture(_ id: String, at point: (Int, Int)? = nil) async throws -> Post {
        let position = point.map { ", clientX: \($0.0), clientY: \($0.1)" } ?? ""
        let result = try await view.evaluateJavaScript("""
            window.post = window.menu = null;
            document.getElementById('\(id)').dispatchEvent(new MouseEvent('contextmenu', {bubbles:true\(position)}));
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
        var downloads: [URL] = []
        // Stand-in for the network: every media URL becomes a small JPEG file.
        let store = NoteStore(root: root) { url, _ in
            downloads.append(url)
            if url.host == "fail.example" { throw SaveError("offline") }
            let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try Data([0xFF, 0xD8, 0xFF, 0xD9]).write(to: file)
            return (file, "image/jpeg")
        }
        defer { try? FileManager.default.removeItem(at: root) }

        try await fixture.load("""
            <article><a href="/first/status/11"><time>1</time></a><div data-testid="tweetText">Другой пост</div></article>
            <article><a href="/second/status/22?s=20"><time>2</time></a>
            <div data-testid="tweetText" id="second">Пример <img alt="🍏"><br>Вторая строка</div>
            <div data-testid="UserAvatar-Container-second"><img src="https://pbs.twimg.com/profile_images/1/a.jpg" width="40" height="40"></div>
            <div data-testid="tweetPhoto"><img src="https://pbs.twimg.com/media/photo?format=jpg&name=small" width="300" height="200"></div>
            <div data-testid="tweetPhoto"><img src="https://pbs.twimg.com/media/second?format=png&name=small" width="300" height="200"></div></article>
            """, url: "https://x.com/home")
        let tweet = try await fixture.capture("second")
        precondition(tweet.source.absoluteString == "https://x.com/second/status/22")
        precondition(tweet.body == "Пример 🍏\nВторая строка" && tweet.media.count == 2, "\(tweet.media)")
        precondition(tweet.media.allSatisfy { $0.url.absoluteString.contains("name=orig") })
        let first = try store.save(tweet)
        precondition(first.created && first.path == "X/Пример 🍏.md")
        let markdown = try String(contentsOf: root.appendingPathComponent(first.path), encoding: .utf8)
        precondition(markdown.contains(tweet.body) && markdown.contains("![](attachments/") && !markdown.contains("Другой пост"))
        let saved = try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("X/attachments").path)
        precondition(saved.count == 2 && saved.allSatisfy { $0.hasSuffix(".jpg") }, "\(saved)")
        let repeatSave = try store.save(tweet)
        precondition(!repeatSave.created && repeatSave.path == first.path && downloads.count == 2, "media must be reused")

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

        try await fixture.load("""
            <shreddit-post permalink="/r/test/comments/abc123/hello/" post-title="Reddit title" content-href="https://i.redd.it/pic.png">
            <div slot="text-body" id="reddit">Body &lt;script&gt;alert(1)&lt;/script&gt; text</div></shreddit-post>
            """, url: "https://www.reddit.com/r/test/")
        let reddit = try await fixture.capture("reddit")
        precondition(reddit.source.absoluteString == "https://www.reddit.com/r/test/comments/abc123/hello/")
        precondition(reddit.title == "Reddit title" && reddit.body.contains("Body") && reddit.media.first?.url.host == "i.redd.it")
        let redditNote = try store.save(reddit)
        precondition(redditNote.path == "Reddit/Reddit title.md")
        let redditText = try String(contentsOf: root.appendingPathComponent(redditNote.path), encoding: .utf8)
        precondition(redditText.contains("&lt;script>") && !redditText.contains("<script>"), "page text must not become HTML")

        try await fixture.load("""
            <div data-urn="urn:li:activity:7000000000000000001"><div class="update-components-text" id="li">Hello <span>LinkedIn</span></div>
            <video src="https://dms.licdn.com/playlist/vid/clip.mp4" width="400" height="300"></video>
            <img src="https://fail.example/photo.jpg" width="400" height="300"></div>
            """, url: "https://www.linkedin.com/feed/")
        let linkedin = try await fixture.capture("li")
        precondition(linkedin.source.absoluteString == "https://www.linkedin.com/feed/update/urn:li:activity:7000000000000000001/")
        precondition(linkedin.media.count == 2 && linkedin.media.contains { $0.isVideo })
        let linkedinNote = try store.save(linkedin)
        precondition(linkedinNote.failedMedia == 1 && linkedinNote.path.hasPrefix("LinkedIn/"))

        try await fixture.load("""
            <ytd-rich-item-renderer><a id="thumbnail" href="/watch?v=dQw4w9WgXcQ&pp=abc"><img id="yt" src="https://i.ytimg.com/vi/x/a.jpg" width="320" height="180"></a>
            <a id="video-title-link" href="/watch?v=dQw4w9WgXcQ"><span id="video-title">A video title</span></a></ytd-rich-item-renderer>
            """, url: "https://www.youtube.com/")
        let youtube = try await fixture.capture("yt")
        precondition(youtube.source.absoluteString == "https://www.youtube.com/watch?v=dQw4w9WgXcQ" && youtube.title == "A video title")
        precondition(youtube.hasStreamVideo && youtube.media.contains { $0.url.absoluteString.contains("hqdefault") })

        // A hover preview covers the card: the video underneath is still found.
        try await fixture.load("""
            <style>body{margin:0}</style>
            <div id="chips">Все · Музыка</div>
            <ytd-rich-item-renderer style="display:block;width:320px"><a id="thumbnail" href="/watch?v=abcdefghijk"><img src="https://i.ytimg.com/vi/abcdefghijk/a.jpg" width="320" height="180"></a>
            <a id="video-title-link" href="/watch?v=abcdefghijk"><span id="video-title">Under the preview</span></a></ytd-rich-item-renderer>
            <ytd-video-preview id="preview" style="position:absolute;left:0;top:30px;width:320px;height:180px;display:block"><video></video></ytd-video-preview>
            """, url: "https://www.youtube.com/")
        let preview = try await fixture.capture("preview", at: (100, 100))
        precondition(preview.title == "Under the preview" && preview.source.absoluteString == "https://www.youtube.com/watch?v=abcdefghijk", preview.title)
        // Outside any video the feed is not saved as one giant note.
        let feed = try? await fixture.capture("chips")
        precondition(feed == nil, "a YouTube feed must not be saved whole")

        try await fixture.load("""
            <article class="post"><p id="ig">Caption text</p><a href="/p/Cabc123/"><time>1d</time></a>
            <img alt="someone's profile picture" src="https://scontent.cdninstagram.com/a.jpg" width="32" height="32">
            <img src="https://scontent.cdninstagram.com/b.jpg" srcset="https://scontent.cdninstagram.com/small.jpg 320w, https://scontent.cdninstagram.com/big.jpg 1080w" width="400" height="400"></article>
            """, url: "https://www.instagram.com/")
        let instagram = try await fixture.capture("ig")
        precondition(instagram.source.absoluteString == "https://www.instagram.com/p/Cabc123/")
        precondition(instagram.media.map(\.url.lastPathComponent) == ["big.jpg"], "\(instagram.media)")

        try await fixture.load("""
            <div><img id="lone" alt="Sunset over the bay" src="https://cdn.example.org/sunset.jpg" width="600" height="400"></div>
            <img src="http://192.168.1.1/router.png" width="300" height="300">
            """, url: "https://blog.example.org/gallery")
        let lone = try await fixture.capture("lone")
        precondition(lone.title == "Sunset over the bay" && lone.media.count == 1)
        precondition(NoteStore.isPrivate(URL(string: "http://192.168.1.1/x")!) && NoteStore.isPrivate(URL(string: "http://[::1]/x")!))
        precondition(!NoteStore.isPrivate(URL(string: "https://pbs.twimg.com/x")!))
        print("OK — X, Reddit, LinkedIn, YouTube, Instagram, lone photo, media download and reuse, HTML escaping, article, selection, duplicate and filename collision")
    }
}
