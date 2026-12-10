import AppKit
import SafariServices
import SwiftUI

@main
struct PostSaverApp: App {
    var body: some Scene {
        Window("Post Saver", id: "settings") {
            RootView()
        }
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)
    }
}

/// Shared state for the tour and the settings screen.
@MainActor
final class SetupModel: ObservableObject {
    @Published var folder: String?
    @Published var enabled = false
    @Published var problem: String?
    let extensionID = Bundle.main.bundleIdentifier! + ".SafariExtension"

    func choose() {
        let picker = NSOpenPanel()
        picker.canChooseDirectories = true
        picker.canChooseFiles = false
        picker.canCreateDirectories = true
        picker.prompt = Localized.string("Choose")
        picker.message = Localized.string("Where should Post Saver keep your Markdown files?")
        if let folder { picker.directoryURL = URL(fileURLWithPath: folder) }
        guard picker.runModal() == .OK, let url = picker.url else { return }
        do {
            try Destination().choose(url)
            folder = url.path
            problem = nil
            notifyExtension()
        } catch { problem = error.localizedDescription }
    }

    func openSafariSettings() {
        SFSafariApplication.showPreferencesForExtension(withIdentifier: extensionID) { error in
            if error != nil {
                DispatchQueue.main.async { self.problem = Localized.string("Open Safari → Settings → Extensions and select Post Saver.") }
            }
        }
    }

    private func notifyExtension() {
        SFSafariApplication.dispatchMessage(withName: "destination-changed", toExtensionWithIdentifier: extensionID,
                                            userInfo: nil) { _ in }
    }

    func refresh() {
        do {
            let destination = try Destination()
            folder = destination.selectedPath
            if folder != nil {
                try destination.refreshFromPicker()
                notifyExtension()
                problem = nil
            }
        } catch { problem = error.localizedDescription }
        refreshState()
    }

    func refreshState() {
        SFSafariExtensionManager.getStateOfSafariExtension(withIdentifier: extensionID) { state, _ in
            DispatchQueue.main.async { self.enabled = state?.isEnabled == true }
        }
    }
}

/// English / Русский switch shown on the first tour page and in settings.
struct LanguagePicker: View {
    @AppStorage("PostSaver.language") private var language = "en"
    var body: some View {
        Picker(selection: $language) {
            Text(verbatim: "English").tag("en")
            Text(verbatim: "Русский").tag("ru")
        } label: { EmptyView() }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
    }
}

private struct RootView: View {
    @StateObject private var model = SetupModel()
    @AppStorage("PostSaver.tourDone") private var tourDone = false
    @AppStorage("PostSaver.language") private var language = "en"

    var body: some View {
        Group {
            if tourDone && model.folder != nil {
                SetupView(model: model) { withAnimation(.easeInOut(duration: 0.35)) { tourDone = false } }
                    .transition(.opacity)
            } else {
                OnboardingView(model: model) { withAnimation(.easeInOut(duration: 0.35)) { tourDone = true } }
                    .transition(.opacity)
            }
        }
        .environment(\.locale, Locale(identifier: language))
        .id(language)
        .onAppear { applyLanguage(); model.refresh() }
        .onChange(of: language) { _ in applyLanguage(); model.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in model.refresh() }
    }
}

extension RootView {
    private func applyLanguage() {
        Localized.language = Localized.languages.contains(language) ? language : "en"
        try? Destination().language = Localized.language
    }
}

// MARK: - Settings

private struct SetupView: View {
    @ObservedObject var model: SetupModel
    var showTour: () -> Void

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
            LanguagePicker()
            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    Label("Destination folder", systemImage: "folder").font(.headline)
                    if let folder = model.folder {
                        Text(verbatim: folder).font(.callout).textSelection(.enabled)
                    } else {
                        Text("Choose where to keep your Markdown files. Each site gets its own subfolder.")
                            .foregroundStyle(.secondary)
                    }
                    Button(model.folder == nil ? "Choose folder…" : "Change folder…", action: model.choose)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
            }
            VStack(alignment: .leading, spacing: 8) {
                Label(model.enabled ? "Extension enabled" : "Safari extension",
                      systemImage: model.enabled ? "checkmark.circle" : "safari")
                    .font(.headline)
                Text(model.enabled ? "Right-click a post, photo, video or selection on any site and choose “Save with Post Saver”."
                                   : "Enable Post Saver and grant access to the sites you want to save from.")
                Button("Open Safari Extensions", action: model.openSafariSettings)
            }
            if let problem = model.problem {
                Text(verbatim: problem).font(.callout).foregroundStyle(.red).textSelection(.enabled)
            }
            Button("Show the welcome tour again", action: showTour).buttonStyle(.link)
        }
        .padding(28)
        .padding(.top, 8)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }
}
