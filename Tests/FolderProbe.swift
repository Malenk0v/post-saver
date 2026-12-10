import Foundation

/// Run through test-folder-access.sh so the chooser and writer really have different sandboxes.
@main
struct FolderProbe {
    static func main() throws {
        let action = CommandLine.arguments[1]
        let folder = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
        let destination = try Destination()
        if action == "choose" {
            try destination.choose(folder)
        } else if action == "refresh" {
            try destination.refreshFromPicker()
        } else {
            let marker = folder.appendingPathComponent("fixture.txt")
            precondition((try? Data(contentsOf: marker)) == nil, "Writer already has access before resolving its bookmark")
            try destination.withFolder { url in
                precondition(url.resolvingSymlinksInPath().path == folder.resolvingSymlinksInPath().path)
                let content = try String(contentsOf: url.appendingPathComponent("fixture.txt"), encoding: .utf8)
                precondition(content == "fixture\n")
                try Data("saved\n".utf8).write(to: url.appendingPathComponent("note.md"), options: .atomic)
            }
        }
    }
}
