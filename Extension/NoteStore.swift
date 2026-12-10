import Darwin
import Foundation

struct Post {
    let source: URL
    let title: String
    let body: String
    let images: [URL]

    init(message: [String: Any]) throws {
        guard let raw = message["source"] as? String, let url = Self.webURL(raw),
              let title = message["title"] as? String, let body = message["body"] as? String,
              body.utf8.count <= 2_000_000 else {
            throw SaveError("Could not read this post. Reload the page and try again.")
        }
        self.source = url
        self.title = title.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
        self.body = body.trimmingCharacters(in: .whitespacesAndNewlines)
        self.images = (message["images"] as? [String] ?? []).compactMap(Self.webURL)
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
    let root: URL

    func save(_ post: Post) throws -> (path: String, created: Bool) {
        let files = FileManager.default
        var host = post.source.host!.lowercased()
        if host.hasPrefix("www.") { host.removeFirst(4) }
        let isX = ["x.com", "twitter.com"].contains { host == $0 || host.hasSuffix("." + $0) }
        let folderName = isX ? "X" : host
        guard !folderName.isEmpty, !folderName.hasPrefix("."), !folderName.contains("/"),
              !folderName.contains("\\") else { throw SaveError("Could not determine the site's folder.") }
        let folder = root.appendingPathComponent(folderName, isDirectory: true)
        guard folder.resolvingSymlinksInPath().deletingLastPathComponent().standardizedFileURL.path ==
                root.resolvingSymlinksInPath().standardizedFileURL.path else {
            throw SaveError("The site folder points outside the chosen destination.")
        }
        try files.createDirectory(at: folder, withIntermediateDirectories: true)

        let name = Self.filename(post.title)
        var parts = ["<" + post.source.absoluteString + ">"]
        if !post.body.isEmpty { parts.append(post.body) }
        for image in post.images {
            parts.append("![Image](<" + image.absoluteString + ">)")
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
                return (folderName + "/" + filename, true)
            }
            let code = errno
            guard code == EEXIST else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(code)) }
            let values = try? destination.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
            if values?.isRegularFile == true, values?.isSymbolicLink == false, values?.fileSize == data.count,
               (try? Data(contentsOf: destination)) == data {
                return (folderName + "/" + filename, false)
            }
            index += 1
        }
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
