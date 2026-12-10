import Foundation
import Security

struct DestinationError: LocalizedError {
    var errorDescription: String?
    init(_ message: String) { errorDescription = Localized.string(message) }
}

/// App-scoped bookmarks belong to the process identity that created them.
/// The picker sends an implicit grant. The Safari extension keeps its own persistent bookmark.
struct Destination {
    private struct Choice: Codable {
        let id: UUID
        let path: String
        let pickerBookmark: Data
        let transferBookmark: Data
    }

    private struct LocalGrant: Codable {
        let id: UUID
        let bookmark: Data
    }

    private let localKey = "PostSaver.destinationGrant"
    private let configuration: URL

    init() throws {
        guard let task = SecTaskCreateFromSelf(nil),
              let groups = SecTaskCopyValueForEntitlement(task, "com.apple.security.application-groups" as CFString, nil) as? [String],
              let group = groups.first,
              let directory = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else {
            throw DestinationError("Could not open shared settings. Check the app and extension signing configuration.")
        }
        configuration = directory.appendingPathComponent("destination.json")
    }

    private func choice() throws -> Choice {
        do {
            return try JSONDecoder().decode(Choice.self, from: Data(contentsOf: configuration))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            throw DestinationError("Open Post Saver and choose a destination folder.")
        }
    }

    var selectedPath: String? { try? choice().path }

    private var languageFile: URL { configuration.deletingLastPathComponent().appendingPathComponent("language") }

    /// Language picked in the app, read by the extension before every save.
    var language: String {
        get {
            let value = (try? String(contentsOf: languageFile, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
            return value.flatMap { Localized.languages.contains($0) ? $0 : nil } ?? "en"
        }
        nonmutating set { try? Data(newValue.utf8).write(to: languageFile, options: .atomic) }
    }

    func choose(_ url: URL) throws {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        try publish(url, id: UUID())
    }

    private func publish(_ url: URL, id: UUID) throws {
        let choice = Choice(id: id, path: url.path,
                            pickerBookmark: try url.bookmarkData(options: .withSecurityScope),
                            transferBookmark: try url.bookmarkData(options: []))
        try JSONEncoder().encode(choice).write(to: configuration, options: .atomic)
    }

    /// Refreshes the handoff if Safari was first enabled after a restart.
    func refreshFromPicker() throws {
        let selection = try choice()
        var stale = false
        // A bookmark made by another build or copy of the app cannot be resolved here.
        guard let url = try? URL(resolvingBookmarkData: selection.pickerBookmark, options: [.withSecurityScope, .withoutUI],
                                 relativeTo: nil, bookmarkDataIsStale: &stale),
              url.startAccessingSecurityScopedResource() else { throw Self.reselect }
        defer { url.stopAccessingSecurityScopedResource() }
        try publish(url, id: selection.id)
    }

    func withFolder<T>(_ operation: (URL) throws -> T) throws -> T {
        let selection = try choice()
        let defaults = UserDefaults.standard
        let local = defaults.data(forKey: localKey).flatMap { try? JSONDecoder().decode(LocalGrant.self, from: $0) }
        var stale = false
        let existing = local.flatMap { grant in
            grant.id == selection.id ? try? URL(resolvingBookmarkData: grant.bookmark,
                options: [.withSecurityScope, .withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale) : nil
        }
        let url: URL
        let renew: Bool
        if let existing, existing.startAccessingSecurityScopedResource() {
            url = existing
            renew = stale
        } else {
            // Resolving an implicit grant starts access in the receiving process.
            guard let transferred = try? URL(resolvingBookmarkData: selection.transferBookmark, options: .withoutUI,
                                             relativeTo: nil, bookmarkDataIsStale: &stale) else { throw Self.reselect }
            url = transferred
            renew = true
        }
        defer { url.stopAccessingSecurityScopedResource() }
        guard (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { throw Self.reselect }
        if renew {
            let grant = LocalGrant(id: selection.id, bookmark: try url.bookmarkData(options: .withSecurityScope))
            defaults.set(try JSONEncoder().encode(grant), forKey: localKey)
        }
        return try operation(url)
    }

    private static var reselect: DestinationError {
        DestinationError("The folder is unavailable. Reconnect the drive or choose a folder again in Post Saver.")
    }
}
