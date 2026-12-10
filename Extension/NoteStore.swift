import CryptoKit
import Darwin
import Foundation

struct MediaItem {
    let url: URL
    let isVideo: Bool
}

struct Post {
    let source: URL
    let title: String
    let body: String
    let media: [MediaItem]
    /// The post has a streamed video that cannot be saved as one file.
    let hasStreamVideo: Bool

    init(message: [String: Any]) throws {
        guard let raw = message["source"] as? String, let url = Self.webURL(raw),
              let title = message["title"] as? String, let body = message["body"] as? String,
              body.utf8.count <= 2_000_000 else {
            throw SaveError("Could not read this post. Reload the page and try again.")
        }
        self.source = url
        self.title = title.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
        self.body = body.trimmingCharacters(in: .whitespacesAndNewlines)
        var media: [MediaItem] = []
        if let items = message["media"] as? [[String: Any]] {
            for item in items.prefix(NoteStore.maxMedia) {
                guard let raw = item["url"] as? String, let url = Self.webURL(raw) else { continue }
                media.append(MediaItem(url: url, isVideo: item["type"] as? String == "video"))
            }
        } else {
            media = (message["images"] as? [String] ?? []).prefix(NoteStore.maxMedia).compactMap(Self.webURL).map { MediaItem(url: $0, isVideo: false) }
        }
        self.media = media
        self.hasStreamVideo = message["video"] as? Bool ?? false
    }

    private static func webURL(_ string: String) -> URL? {
        guard let url = URL(string: string), ["http", "https"].contains(url.scheme?.lowercased()),
              let host = url.host, !host.isEmpty, url.user == nil, url.password == nil else { return nil }
        return url
    }
}

struct SaveError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = NSLocalizedString(message, comment: "") }
}

struct NoteStore {
    /// Downloads a URL to a temporary file and reports its MIME type.
    typealias Downloader = (_ url: URL, _ isVideo: Bool) throws -> (file: URL, mimeType: String?)

    static let maxMedia = 30
    private static let types = ["image/jpeg": "jpg", "image/jpg": "jpg", "image/png": "png", "image/gif": "gif",
                                "image/webp": "webp", "image/avif": "avif", "image/heic": "heic",
                                "video/mp4": "mp4", "video/webm": "webm", "video/quicktime": "mov"]
    private static let extensions = ["jpg", "png", "gif", "webp", "avif", "heic", "mp4", "webm", "mov"]
    private static let sites: [(domains: [String], name: String)] = [
        (["x.com", "twitter.com"], "X"), (["instagram.com"], "Instagram"), (["reddit.com"], "Reddit"),
        (["linkedin.com"], "LinkedIn"), (["facebook.com", "fb.com", "fb.watch"], "Facebook"),
        (["youtube.com", "youtu.be"], "YouTube"), (["threads.net", "threads.com"], "Threads"), (["bsky.app"], "Bluesky"),
        (["tiktok.com"], "TikTok"), (["vk.com"], "VK"), (["t.me"], "Telegram")
    ]

    let root: URL
    var download: Downloader

    init(root: URL, download: @escaping Downloader = NoteStore.networkDownload) {
        self.root = root
        self.download = download
    }

    func save(_ post: Post) throws -> (path: String, created: Bool, failedMedia: Int) {
        let files = FileManager.default
        var host = post.source.host!.lowercased()
        if host.hasPrefix("www.") { host.removeFirst(4) }
        let folderName = Self.sites.first { site in site.domains.contains { host == $0 || host.hasSuffix("." + $0) } }?.name
            ?? Self.filename(host)
        guard !folderName.isEmpty, !folderName.hasPrefix("."), !folderName.contains("/"),
              !folderName.contains("\\") else { throw SaveError("Could not determine the site's folder.") }
        let folder = root.appendingPathComponent(folderName, isDirectory: true)
        try Self.ensureInside(folder, parent: root)
        try files.createDirectory(at: folder, withIntermediateDirectories: true)

        let name = Self.filename(post.title)
        var parts = ["<" + post.source.absoluteString + ">"]
        if !post.body.isEmpty { parts.append(Self.escapeMarkup(post.body)) }
        var failed = 0
        if !post.media.isEmpty {
            let attachments = folder.appendingPathComponent("attachments", isDirectory: true)
            try Self.ensureInside(attachments, parent: folder)
            try files.createDirectory(at: attachments, withIntermediateDirectories: true)
            var stored = [String?](repeating: nil, count: post.media.count)
            let lock = NSLock()
            DispatchQueue.concurrentPerform(iterations: post.media.count) { index in
                let result = try? storeMedia(post.media[index], in: attachments, source: post.source)
                lock.lock()
                stored[index] = result
                lock.unlock()
            }
            for (item, file) in zip(post.media, stored) {
                if let file {
                    parts.append("![](attachments/" + file + ")")
                } else {
                    failed += 1
                    parts.append(item.isVideo ? "[▶ " + NSLocalizedString("Video", comment: "") + "](<" + item.url.absoluteString + ">)"
                                              : "![](<" + item.url.absoluteString + ">)")
                }
            }
        }
        if post.hasStreamVideo {
            parts.append("[▶ " + NSLocalizedString("Video: open the original post", comment: "") + "](<" + post.source.absoluteString + ">)")
        }
        let data = Data((parts.joined(separator: "\n\n") + "\n").utf8)
        let staging = folder.appendingPathComponent(".postsaver-\(UUID().uuidString).tmp")
        try data.write(to: staging, options: .withoutOverwriting)
        defer { try? files.removeItem(at: staging) }

        // Publish the complete file in one step. RENAME_EXCL also protects notes
        // created in parallel by another Safari window or edited in Obsidian.
        var index = 1
        while true {
            let suffix = index == 1 ? "" : " (\(index))"
            let filename = name + suffix + ".md"
            let destination = folder.appendingPathComponent(filename)
            if renamex_np(staging.path, destination.path, UInt32(RENAME_EXCL)) == 0 {
                return (folderName + "/" + filename, true, failed)
            }
            let code = errno
            guard code == EEXIST else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(code)) }
            let values = try? destination.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
            if values?.isRegularFile == true, values?.isSymbolicLink == false, values?.fileSize == data.count,
               (try? Data(contentsOf: destination)) == data {
                return (folderName + "/" + filename, false, failed)
            }
            index += 1
        }
    }

    /// Media files are named after a hash of their URL, so saving the same post twice reuses them.
    private func storeMedia(_ item: MediaItem, in directory: URL, source: URL) throws -> String {
        guard !Self.isPrivate(item.url) || (item.url.host == source.host && item.url.scheme == source.scheme) else {
            throw SaveError("Blocked address")
        }
        let base = SHA256.hash(data: Data(item.url.absoluteString.utf8)).prefix(10).map { String(format: "%02x", $0) }.joined()
        for ext in Self.extensions {
            let values = try? directory.appendingPathComponent(base + "." + ext).resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            if values?.isRegularFile == true, (values?.fileSize ?? 0) > 0 { return base + "." + ext }
        }
        let (file, mimeType) = try download(item.url, item.isVideo)
        defer { try? FileManager.default.removeItem(at: file) }
        let type = mimeType?.lowercased() ?? ""
        guard type.hasPrefix("image/") || type.hasPrefix("video/") || type.hasSuffix("/octet-stream"), type != "image/svg+xml" else {
            throw SaveError("Not a photo or video")
        }
        let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        let limit = item.isVideo || type.hasPrefix("video/") ? 500 << 20 : 40 << 20
        guard size > 0, size <= limit else { throw SaveError("Too large") }
        let name = base + "." + (Self.types[type] ?? Self.extensionOf(item.url) ?? (item.isVideo ? "mp4" : "jpg"))
        let staging = directory.appendingPathComponent(".postsaver-\(UUID().uuidString).tmp")
        try FileManager.default.copyItem(at: file, to: staging)
        defer { try? FileManager.default.removeItem(at: staging) }
        if renamex_np(staging.path, directory.appendingPathComponent(name).path, UInt32(RENAME_EXCL)) != 0, errno != EEXIST {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        return name
    }

    static func networkDownload(_ url: URL, isVideo: Bool) throws -> (file: URL, mimeType: String?) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.timeoutIntervalForResource = isVideo ? 240 : 60
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        let done = DispatchSemaphore(value: 0)
        var outcome: Result<(file: URL, mimeType: String?), Error> = .failure(SaveError("Download failed"))
        session.downloadTask(with: url) { location, response, error in
            defer { done.signal() }
            guard let location, let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                outcome = .failure(error ?? SaveError("Download failed"))
                return
            }
            if let final = http.url, isPrivate(final), final.host != url.host {
                outcome = .failure(SaveError("Blocked address"))
                return
            }
            // The system deletes the download as soon as this handler returns.
            let kept = FileManager.default.temporaryDirectory.appendingPathComponent("postsaver-" + UUID().uuidString)
            do {
                try FileManager.default.moveItem(at: location, to: kept)
                outcome = .success((kept, http.mimeType))
            } catch {
                outcome = .failure(error)
            }
        }.resume()
        done.wait()
        return try outcome.get()
    }

    /// Pages choose the media URLs, so the extension must not be pointed at the local network.
    static func isPrivate(_ url: URL) -> Bool {
        guard var host = url.host?.lowercased() else { return true }
        host = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if host == "localhost" || [".localhost", ".local", ".internal", ".home.arpa"].contains(where: host.hasSuffix) { return true }
        if !host.contains(".") && !host.contains(":") { return true }
        let octets = host.split(separator: ".").compactMap { Int($0) }
        if octets.count == 4, host.split(separator: ".").count == 4 {
            let (a, b) = (octets[0], octets[1])
            return a == 0 || a == 10 || a == 127 || (a == 169 && b == 254) || (a == 172 && (16...31).contains(b)) ||
                (a == 192 && b == 168) || (a == 100 && (64...127).contains(b))
        }
        if host.contains(":") {
            return host == "::1" || host == "::" || host.hasPrefix("fc") || host.hasPrefix("fd") ||
                ["fe8", "fe9", "fea", "feb"].contains(where: host.hasPrefix) || host.hasPrefix("::ffff:")
        }
        return false
    }

    private static func ensureInside(_ folder: URL, parent: URL) throws {
        guard folder.resolvingSymlinksInPath().deletingLastPathComponent().standardizedFileURL.path ==
                parent.resolvingSymlinksInPath().standardizedFileURL.path else {
            throw SaveError("The site folder points outside the chosen destination.")
        }
    }

    private static func extensionOf(_ url: URL) -> String? {
        let ext = url.pathExtension.lowercased().replacingOccurrences(of: "jpeg", with: "jpg")
        if extensions.contains(ext) { return ext }
        let format = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "format" }?.value?.lowercased()
        return format.flatMap { ["jpg", "jpeg", "png", "gif", "webp"].contains($0) ? $0.replacingOccurrences(of: "jpeg", with: "jpg") : nil }
    }

    /// Text from a page is not markup: keep tags from rendering as live HTML in Obsidian.
    private static func escapeMarkup(_ text: String) -> String {
        text.replacingOccurrences(of: "<(?=[A-Za-z!/?])", with: "&lt;", options: .regularExpression)
    }

    private static func filename(_ text: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/\\:*?\"<>|#[]^").union(.controlCharacters)
        let words = text.components(separatedBy: forbidden).joined(separator: " ").split(whereSeparator: \.isWhitespace)
        var result = ""
        for character in words.joined(separator: " ").precomposedStringWithCanonicalMapping {
            if result.utf8.count + String(character).utf8.count > 160 { break }
            result.append(character)
        }
        result = result.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        return result.isEmpty ? "Post" : result
    }
}
