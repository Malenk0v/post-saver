import AppKit
import SafariServices
import SwiftUI

@main
struct PostSaverApp: App {
    var body: some Scene {
        Window("Post Saver", id: "settings") {
            SetupView()
        }
        .windowResizability(.contentSize)
    }
}

private struct SetupView: View {
    @State private var folder: String?
    @State private var enabled = false
    @State private var problem: String?
    private let extensionID = Bundle.main.bundleIdentifier! + ".SafariExtension"

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                Image(nsImage: NSApplication.shared.applicationIconImage)
                    .resizable().frame(width: 62, height: 62)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Post Saver").font(.title.bold())
                    Text("Save posts, photos and videos from any site").foregroundStyle(.secondary)
                }
            }
            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    Label("Destination folder", systemImage: "folder").font(.headline)
                    if let folder {
                        Text(verbatim: folder).font(.callout).textSelection(.enabled)
                    } else {
                        Text("Choose where to keep your Markdown files. Each site gets its own subfolder.")
                            .foregroundStyle(.secondary)
                    }
                    Button(folder == nil ? "Choose folder…" : "Change folder…", action: choose)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
            }
            VStack(alignment: .leading, spacing: 8) {
                Label(enabled ? "Extension enabled" : "Safari extension", systemImage: enabled ? "checkmark.circle" : "safari")
                    .font(.headline)
                Text(enabled ? "Right-click a post, photo, video or selection on any site and choose “Save with Post Saver”."
                             : "Enable Post Saver and grant access to the sites you want to save from.")
                Button("Open Safari Extensions") {
                    SFSafariApplication.showPreferencesForExtension(withIdentifier: extensionID) { error in
                        if error != nil {
                            DispatchQueue.main.async { problem = String(localized: "Open Safari → Settings → Extensions and select Post Saver.") }
                        }
                    }
                }
            }
            if let problem {
                Text(verbatim: problem).font(.callout).foregroundStyle(.red).textSelection(.enabled)
            }
        }
        .padding(24)
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear(perform: refresh)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
    }

    private func choose() {
        let picker = NSOpenPanel()
        picker.canChooseDirectories = true
        picker.canChooseFiles = false
        picker.canCreateDirectories = true
        picker.prompt = String(localized: "Choose")
        picker.message = String(localized: "Where should Post Saver keep your Markdown files?")
        if let folder { picker.directoryURL = URL(fileURLWithPath: folder) }
        guard picker.runModal() == .OK, let url = picker.url else { return }
        do {
            try Destination().choose(url)
            folder = url.path
            problem = nil
            notifyExtension()
        } catch { problem = error.localizedDescription }
    }

    private func notifyExtension() {
        SFSafariApplication.dispatchMessage(withName: "destination-changed", toExtensionWithIdentifier: extensionID,
                                            userInfo: nil) { _ in }
    }

    private func refresh() {
        do {
            let destination = try Destination()
            folder = destination.selectedPath
            if folder != nil {
                try destination.refreshFromPicker()
                notifyExtension()
                problem = nil
            }
        } catch { problem = error.localizedDescription }
        SFSafariExtensionManager.getStateOfSafariExtension(withIdentifier: extensionID) { state, _ in
            DispatchQueue.main.async { enabled = state?.isEnabled == true }
        }
    }
}
