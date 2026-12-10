import AppKit
import Combine
import SwiftUI

// First-run tour: welcome, how it works, what you get, folder, Safari, done.

private enum Palette {
    static let blue = dynamic(light: (0.11, 0.31, 0.85), dark: (0.43, 0.55, 1.0))
    static let lilac = dynamic(light: (0.91, 0.92, 0.99), dark: (0.14, 0.16, 0.27))
    static let card = dynamic(light: (1, 1, 1), dark: (0.11, 0.12, 0.16))
    static let line = dynamic(light: (0.89, 0.89, 0.86), dark: (0.17, 0.19, 0.25))
    static let ok = Color(red: 0.07, green: 0.6, blue: 0.36)

    static func dynamic(light: (Double, Double, Double), dark: (Double, Double, Double)) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let c = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(red: c.0, green: c.1, blue: c.2, alpha: 1)
        })
    }
}

private enum Page: Int, CaseIterable {
    case welcome, how, what, folder, safari, done
}

struct OnboardingView: View {
    @ObservedObject var model: SetupModel
    var finish: () -> Void
    @State private var page = Page.welcome
    @State private var forward = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let poll = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(nsImage: NSApplication.shared.applicationIconImage).resizable().frame(width: 26, height: 26)
                Text("Post Saver").font(.headline)
                Spacer()
                HStack(spacing: 6) {
                    ForEach(Page.allCases, id: \.self) { item in
                        Capsule().fill(item.rawValue <= page.rawValue ? Palette.blue : Palette.line)
                            .frame(width: 22, height: 4)
                    }
                }
                .animation(.easeInOut(duration: 0.3), value: page)
            }
            .padding(.horizontal, 28).padding(.top, 22)

            ZStack {
                pageView(page)
                    .id(page)
                    .transition(reduceMotion ? .opacity : .asymmetric(
                        insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                        removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()

            HStack {
                if page != .welcome {
                    Button("Back") { go(-1) }.buttonStyle(.borderless).keyboardShortcut(.leftArrow, modifiers: [])
                }
                Spacer()
                if page.rawValue < Page.folder.rawValue {
                    Button("Skip tour") { jump(to: .folder) }.buttonStyle(.borderless).foregroundStyle(.secondary)
                }
                Button(action: primary) {
                    Text(primaryTitle).frame(minWidth: 120)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .disabled(page == .folder && model.folder == nil)
            }
            .padding(.horizontal, 28).padding(.bottom, 24)
        }
        .frame(width: 780, height: 520)
        .tint(Palette.blue)
        .onReceive(poll) { _ in if page == .safari { model.refreshState() } }
    }

    private var primaryTitle: LocalizedStringKey {
        switch page {
        case .welcome: return "Get started"
        case .folder: return model.folder == nil ? "Choose a folder to continue" : "Continue"
        case .safari: return model.enabled ? "Continue" : "I’ll do it later"
        case .done: return "Start saving"
        default: return "Continue"
        }
    }

    private func primary() { page == .done ? finish() : go(1) }

    private func go(_ step: Int) {
        guard let next = Page(rawValue: page.rawValue + step) else { return }
        jump(to: next)
    }

    private func jump(to next: Page) {
        forward = next.rawValue > page.rawValue
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.5, dampingFraction: 0.86)) { page = next }
    }

    @ViewBuilder private func pageView(_ page: Page) -> some View {
        switch page {
        case .welcome:
            Layout(eyebrow: "Post Saver · welcome", title: "Save anything worth keeping — in one click.",
                   text: "Posts, photos and videos from Instagram, X, Reddit, LinkedIn, Facebook, YouTube and any other site become plain Markdown notes in a folder you own. Let’s set it up — it takes about a minute.") {
                LanguagePicker().padding(.top, 4)
            } art: { WelcomeArt() }
        case .how:
            Layout(eyebrow: "Step 1 · how it works", title: "Right-click, then “Save with Post Saver”",
                   text: "Click on a post, a photo, a video or highlighted text. Post Saver figures out which post you meant and saves just that one.") {
                Chips(items: ["Instagram", "X", "Reddit", "LinkedIn", "Facebook", "YouTube", Localized.string("any site")])
            } art: { RightClickArt() }
        case .what:
            Layout(eyebrow: "Step 2 · what you get", title: "Ordinary files you can open anywhere", text: nil) {
                VStack(alignment: .leading, spacing: 10) {
                    Fact(title: "Text and link", text: "A .md note with the post’s text and its permalink. Works great in Obsidian.")
                    Fact(title: "Photos and videos", text: "Downloaded next to the note in attachments/, so nothing disappears when the post does.")
                    Fact(title: "Streamed video", text: "YouTube and most Instagram, X and Facebook videos are streamed in pieces, so you get the cover and a link instead.")
                }
            } art: { TreeArt() }
        case .folder:
            Layout(eyebrow: "Step 3 · your folder", title: "Where should notes go?",
                   text: "Pick any folder — your Obsidian vault, Documents, or a synced iCloud folder. Each site gets its own subfolder.") {
                FolderCard(model: model)
            } art: { PulseArt(symbol: "folder.fill", done: model.folder != nil) }
        case .safari:
            Layout(eyebrow: "Step 4 · Safari", title: "Turn on the extension",
                   text: "Safari keeps new extensions off until you allow them. Open Safari’s settings, tick Post Saver, then allow it on the sites you want to save from.") {
                SafariCard(model: model)
            } art: { PulseArt(symbol: "safari.fill", done: model.enabled) }
        case .done:
            Layout(eyebrow: "All set", title: "You’re ready to save", text: nil) {
                VStack(alignment: .leading, spacing: 12) {
                    Tip(number: 1, text: "Reload Safari tabs that were open before.")
                    Tip(number: 2, text: "Open any post, right-click it and choose “Save with Post Saver”.")
                    Tip(number: 3, text: "Open this app any time to change the folder.")
                }
            } art: { CheckArt() }
        }
    }
}

// MARK: - Layout pieces

private struct Layout<Extra: View, Art: View>: View {
    let eyebrow: LocalizedStringKey
    let title: LocalizedStringKey
    let text: LocalizedStringKey?
    @ViewBuilder var extra: Extra
    @ViewBuilder var art: Art
    @State private var shown = false

    var body: some View {
        HStack(spacing: 32) {
            VStack(alignment: .leading, spacing: 14) {
                Text(eyebrow).font(.system(size: 12, weight: .semibold, design: .monospaced)).foregroundStyle(Palette.blue)
                Text(title).font(.system(size: 30, weight: .bold)).fixedSize(horizontal: false, vertical: true)
                if let text {
                    Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                extra
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 12)
            art
                .frame(width: 330, height: 330)
                .background(DotPanel())
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .padding(.horizontal, 36)
        .onAppear { withAnimation(.easeOut(duration: 0.5).delay(0.08)) { shown = true } }
    }
}

private struct DotPanel: View {
    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Palette.lilac))
            for x in stride(from: 9.0, to: size.width, by: 18) {
                for y in stride(from: 9.0, to: size.height, by: 18) {
                    context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 2.2, height: 2.2)), with: .color(Palette.blue.opacity(0.14)))
                }
            }
        }
    }
}

private struct Chips: View {
    let items: [String]
    var body: some View {
        // Two rows keep the chips readable at this window width.
        VStack(alignment: .leading, spacing: 8) {
            ForEach([Array(items.prefix(4)), Array(items.dropFirst(4))], id: \.self) { row in
                HStack(spacing: 8) {
                    ForEach(row, id: \.self) { item in
                        Text(verbatim: item).font(.callout.weight(.medium)).foregroundStyle(Palette.blue)
                            .padding(.horizontal, 11).padding(.vertical, 5)
                            .background(Capsule().fill(Palette.lilac))
                    }
                }
            }
        }
    }
}

private struct Fact: View {
    let title: LocalizedStringKey
    let text: LocalizedStringKey
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.callout.weight(.semibold))
            Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Palette.line))
    }
}

private struct Tip: View {
    let number: Int
    let text: LocalizedStringKey
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(verbatim: "\(number)").font(.system(size: 12, weight: .bold, design: .monospaced)).foregroundStyle(Palette.blue)
                .frame(width: 24, height: 24).background(Circle().fill(Palette.lilac))
            Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct FolderCard: View {
    @ObservedObject var model: SetupModel
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: model.folder == nil ? "folder" : "checkmark.circle.fill")
                    .foregroundStyle(model.folder == nil ? Color.secondary : Palette.ok)
                if let folder = model.folder {
                    Text(verbatim: (folder as NSString).abbreviatingWithTildeInPath).font(.callout.weight(.semibold)).lineLimit(2)
                } else {
                    Text("No folder yet").foregroundStyle(.secondary)
                }
            }
            Button(model.folder == nil ? "Choose folder…" : "Change folder…", action: model.choose)
            if let problem = model.problem {
                Text(verbatim: problem).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(model.folder == nil ? Color.clear : Palette.ok.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(model.folder == nil ? Palette.line : Palette.ok.opacity(0.5)))
        .animation(.easeInOut, value: model.folder)
    }
}

private struct SafariCard: View {
    @ObservedObject var model: SetupModel
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: model.enabled ? "checkmark.circle.fill" : "circle.dashed")
                    .foregroundStyle(model.enabled ? Palette.ok : Color.secondary)
                Text(model.enabled ? "Post Saver is enabled in Safari" : "Waiting for Safari…")
                    .font(.callout.weight(.semibold))
            }
            if !model.enabled {
                Button("Open Safari Extensions", action: model.openSafariSettings)
                Text("Don’t see Post Saver? Quit Safari, open this app from Applications, then try again.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(model.enabled ? Palette.ok.opacity(0.08) : Color.clear))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(model.enabled ? Palette.ok.opacity(0.5) : Palette.line))
        .animation(.easeInOut, value: model.enabled)
    }
}

// MARK: - Illustrations

private struct MiniCard: View {
    var photo = false
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            RoundedRectangle(cornerRadius: 3).fill(Palette.blue.opacity(0.8)).frame(width: 64, height: 8)
            if photo {
                RoundedRectangle(cornerRadius: 7)
                    .fill(LinearGradient(colors: [.orange, .pink, .purple], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(height: 62)
            } else {
                RoundedRectangle(cornerRadius: 3).fill(Palette.line).frame(height: 6)
                RoundedRectangle(cornerRadius: 3).fill(Palette.line).frame(width: 80, height: 6)
            }
        }
        .padding(11)
        .frame(width: 120)
        .background(RoundedRectangle(cornerRadius: 12).fill(Palette.card).shadow(color: .black.opacity(0.15), radius: 12, y: 8))
    }
}

private struct WelcomeArt: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            ZStack {
                MiniCard().rotationEffect(.degrees(-8 + sin(t * 0.9) * 3)).offset(x: -88, y: -92 + sin(t * 1.1) * 7)
                MiniCard(photo: true).rotationEffect(.degrees(7 - sin(t * 0.8) * 3)).offset(x: 92, y: -64 + sin(t * 0.9 + 1.5) * 8)
                MiniCard().rotationEffect(.degrees(5 + sin(t) * 2)).offset(x: -70, y: 104 + sin(t * 1.2 + 3) * 6)
                Image(nsImage: NSApplication.shared.applicationIconImage)
                    .resizable().frame(width: 150, height: 150)
                    .shadow(color: Palette.blue.opacity(0.35), radius: 18, y: 12)
                    .offset(y: sin(t * 1.3) * 6)
            }
        }
    }
}

/// A looping right-click demo: cursor arrives, menu opens, item highlights, toast confirms.
private struct RightClickArt: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { timeline in
            let p = reduceMotion ? 0.6 : timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 6) / 6
            let ease = { (x: Double) in x * x * (3 - 2 * x) }
            let arrive = ease(min(1, p / 0.18))
            let menu = p > 0.22 && p < 0.66
            let hot = p > 0.48
            let toast = p > 0.68 && p < 0.96
            ZStack {
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 8) {
                        Circle().fill(LinearGradient(colors: [.purple, .pink], startPoint: .topLeading, endPoint: .bottomTrailing)).frame(width: 20, height: 20)
                        RoundedRectangle(cornerRadius: 3).fill(Color.primary.opacity(0.6)).frame(width: 74, height: 7)
                    }
                    RoundedRectangle(cornerRadius: 3).fill(Palette.line).frame(height: 6)
                    RoundedRectangle(cornerRadius: 3).fill(Palette.line).frame(width: 120, height: 6)
                    RoundedRectangle(cornerRadius: 9)
                        .fill(LinearGradient(colors: [.cyan, .blue, .purple], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(height: 86)
                }
                .padding(13)
                .frame(width: 200)
                .background(RoundedRectangle(cornerRadius: 14).fill(Palette.card).shadow(color: .black.opacity(0.15), radius: 14, y: 8))
                .offset(x: -36, y: -14)

                VStack(alignment: .leading, spacing: 3) {
                    ForEach(0..<4) { index in
                        if index == 2 {
                            HStack(spacing: 6) {
                                Image(nsImage: NSApplication.shared.applicationIconImage).resizable().frame(width: 13, height: 13)
                                Text("Save with Post Saver").font(.system(size: 11, weight: .semibold)).lineLimit(1)
                            }
                            .foregroundStyle(hot ? Color.white : Color.primary)
                            .padding(.horizontal, 8).frame(height: 22).frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 5).fill(hot ? Palette.blue : Color.clear))
                        } else {
                            RoundedRectangle(cornerRadius: 3).fill(Palette.line).frame(width: 90, height: 6)
                                .padding(.horizontal, 8).frame(height: 22)
                        }
                    }
                }
                .padding(5)
                .frame(width: 190)
                .background(RoundedRectangle(cornerRadius: 9).fill(Palette.card).shadow(color: .black.opacity(0.2), radius: 12, y: 6))
                .scaleEffect(menu ? 1 : 0.88, anchor: .topLeading)
                .opacity(menu ? 1 : 0)
                .offset(x: 70, y: 52)
                .animation(.easeOut(duration: 0.18), value: menu)

                Image(systemName: "cursorarrow").font(.system(size: 20)).foregroundStyle(.primary)
                    .offset(x: -24 + (1 - arrive) * -70 + (hot ? 34 : 0), y: 2 + (1 - arrive) * 80 + (hot ? 76 : 0))
                    .animation(.easeInOut(duration: 0.3), value: hot)

                HStack(spacing: 6) {
                    Image(systemName: "checkmark").foregroundStyle(.green).font(.system(size: 11, weight: .bold))
                    Text("Saved · Instagram/…").font(.system(size: 12)).foregroundStyle(.white)
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 9).fill(Color(white: 0.15)))
                .opacity(toast ? 1 : 0).offset(x: 64, y: toast ? 132 : 144)
                .animation(.easeOut(duration: 0.25), value: toast)
            }
        }
    }
}

private struct TreeArt: View {
    @State private var visible = 0
    private let rows: [(Int, String, LocalizedStringKey)] = [
        (0, "folder.fill", "Saved posts"), (1, "folder.fill", "Instagram"), (2, "folder.fill", "attachments"),
        (3, "photo", "3f9a1c0b7e2d.jpg"), (3, "film", "a81c44d09e11.mp4"), (2, "doc.text", "Morning at the lake.md"),
        (1, "folder.fill", "YouTube"), (1, "folder.fill", "example.org")
    ]
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                HStack(spacing: 7) {
                    Image(systemName: row.1).foregroundStyle(row.1 == "folder.fill" ? Palette.blue : Color.secondary).frame(width: 16)
                    Text(row.2).font(.system(size: 12.5, design: .monospaced))
                }
                .padding(.leading, CGFloat(row.0) * 16)
                .opacity(index < visible ? 1 : 0)
                .offset(x: index < visible ? 0 : -8)
            }
        }
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 14).fill(Palette.card).shadow(color: .black.opacity(0.12), radius: 14, y: 8))
        .onAppear {
            for index in rows.indices {
                withAnimation(.easeOut(duration: 0.35).delay(0.15 + Double(index) * 0.12)) { visible = index + 1 }
            }
        }
    }
}

private struct PulseArt: View {
    let symbol: String
    let done: Bool
    @State private var pulse = false
    var body: some View {
        ZStack {
            Circle().stroke(Palette.blue.opacity(0.5), lineWidth: 2).frame(width: 170, height: 170)
                .scaleEffect(pulse ? 1.45 : 0.7).opacity(pulse ? 0 : 0.7)
            Circle().fill(Palette.card).frame(width: 150, height: 150).shadow(color: Palette.blue.opacity(0.25), radius: 18, y: 10)
            Image(systemName: symbol).font(.system(size: 64)).foregroundStyle(Palette.blue)
            Image(systemName: "checkmark.circle.fill").font(.system(size: 40)).foregroundStyle(.white, Palette.ok)
                .offset(x: 52, y: 52).scaleEffect(done ? 1 : 0.2).opacity(done ? 1 : 0)
                .animation(.spring(response: 0.4, dampingFraction: 0.6), value: done)
        }
        .onAppear { withAnimation(.easeOut(duration: 2.4).repeatForever(autoreverses: false)) { pulse = true } }
    }
}

private struct CheckArt: View {
    @State private var drawn: CGFloat = 0
    var body: some View {
        ZStack {
            Circle().trim(from: 0, to: drawn).stroke(Palette.ok, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                .rotationEffect(.degrees(-90)).frame(width: 140, height: 140)
            Path { path in
                path.move(to: CGPoint(x: 44, y: 74)); path.addLine(to: CGPoint(x: 62, y: 92)); path.addLine(to: CGPoint(x: 98, y: 52))
            }
            .trim(from: 0, to: max(0, drawn * 2 - 1))
            .stroke(Palette.ok, style: StrokeStyle(lineWidth: 9, lineCap: .round, lineJoin: .round))
            .frame(width: 140, height: 140)
        }
        .onAppear { withAnimation(.easeInOut(duration: 1.0).delay(0.2)) { drawn = 1 } }
    }
}
