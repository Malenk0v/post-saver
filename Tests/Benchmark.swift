import Foundation

@main
struct Benchmark {
    static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = NoteStore(root: root)
        let body = String(repeating: "a", count: 4096)
        let samples = 1000
        let posts = try (0..<(samples + 25)).map { index in
            try Post(message: ["title": "Post \(index)", "source": "https://example.org/\(index)", "body": body])
        }
        func time(_ post: Post, isNew: Bool) throws -> Double {
            let start = DispatchTime.now().uptimeNanoseconds
            let result = try store.save(post)
            let delta = DispatchTime.now().uptimeNanoseconds - start
            precondition(result.created == isNew)
            return Double(delta) / 1_000_000
        }
        for post in posts.prefix(25) {
            _ = try time(post, isNew: true)
            _ = try time(post, isNew: false)
        }
        for isNew in [true, false] {
            let measurements = try posts.dropFirst(25).map { try time($0, isNew: isNew) }.sorted()
            print(String(format: "%@: N=%d  median=%.3f ms  p95=%.3f ms",
                         isNew ? "New file" : "Exact repeat", samples,
                         (measurements[499] + measurements[500]) / 2, measurements[949]))
        }
    }
}
