**English** · [Русский](README.ru.md)

# Post Saver

![Post Saver for Safari and Chrome. From browser to Markdown.](docs/cover.png)

[Install in one command](#install) · [Install guide](INSTALL.md) · [Benchmarks](#benchmarks)

Right-click a post, photo or video on almost any site and choose **Save with Post Saver**. It works on Instagram, X, Reddit, LinkedIn, Facebook and YouTube, and falls back to a generic mode everywhere else. Post Saver keeps the text, its original link, and downloaded photos and videos together in a folder you choose. Open the resulting `.md` files in any text editor, point the extension at your Obsidian vault, or use a folder you already sync.

## What gets saved

| In the browser | In your folder |
| --- | --- |
| A post on Instagram, X, Reddit, LinkedIn, Facebook, Threads, Bluesky… | The clicked post’s text, its permalink, and its photos and videos downloaded into `attachments/` |
| A YouTube video (watch page or a video in a list) | Title, channel, description, link and the thumbnail |
| A photo or video on any page | The file itself plus a link to the page |
| An article | The article text and source URL. On pages without article markup, Post Saver uses the main content or page text |
| A selection | The highlighted passage and a link back to its source |

Each website gets a subfolder. Well-known platforms get readable names (**X**, **Instagram**, **Reddit**, **LinkedIn**, **Facebook**, **YouTube**…); other sites use their domain. Media files are named after a hash of their URL, so saving the same post twice does not download it again.

```text
Saved posts/
├── Instagram/
│   ├── attachments/
│   │   └── 3f9a1c0b7e2d45a8c6f1.jpg
│   └── Morning at the lake.md
├── X/
│   └── Cover illustration.md
└── example.org/
    └── Working with color.md
```

Inside **Working with color.md**, the link stays with the passage you saved.

```markdown
<https://example.org/articles/color>

Before exporting, check the palette against both light and dark backgrounds.
```

Saving identical content under the same name reuses the existing note. When the content differs, Post Saver adds a numbered suffix such as `(2)`, keeping your earlier edits.

## Install

**Quickest — one command in Terminal (macOS):**

```bash
curl -fsSL https://raw.githubusercontent.com/Malenk0v/post-saver/main/scripts/install.sh | bash
```

**Homebrew (Chrome):**

```bash
brew tap malenk0v/post-saver https://github.com/Malenk0v/post-saver && brew trust malenk0v/post-saver && brew install --cask post-saver-chrome
```

**With an AI agent** — tell Claude Code, Codex or Cursor:

> Install Post Saver on this Mac by following https://github.com/Malenk0v/post-saver/blob/main/INSTALL.md, section “For AI agents”.

After installing, Post Saver opens an animated welcome tour: choose **English or Russian**, see how saving works, pick a folder (your Obsidian vault works great) and, in Safari, turn the extension on. Chrome still asks you to click **Load unpacked** once — it allows nothing else for extensions outside the Web Store.

Manual steps for both browsers, uninstalling and what each command touches are in **[INSTALL.md](INSTALL.md)**.

### Chrome

Download the [Chrome ZIP](https://github.com/Malenk0v/post-saver/releases/latest/download/post-saver-chrome.zip), extract it, open `chrome://extensions`, enable **Developer mode**, click **Load unpacked** and select **Post Saver for Chrome**. Works in desktop Chrome, Edge, Brave and Arc on any OS.

### Safari

Requires macOS 13+, Xcode and a free Apple ID in Xcode → Settings → Accounts: Safari only loads extensions signed with a developer certificate. Run `scripts/build-safari.sh` (or the one-command installer) and open **Post Saver.app**. The app remembers the folder with security-scoped bookmarks. [Apple’s Safari extension guide](https://developer.apple.com/documentation/safariservices/building-a-safari-app-extension).

## Benchmarks

Local file-write time for the **Safari native writer**, in milliseconds per operation.

| Operation | Median | p95 |
| --- | ---: | ---: |
| Create a new note | 0.239 | 0.324 |
| Recognize an exact repeat | 0.231 | 0.322 |

One run on an **M3 Max MacBook Pro, macOS 27.2.1**, with Swift optimization enabled. Each scenario had 25 warmups and 1,000 measured operations using a 4 KiB text body. The timer covers formatting, filename checks and disk operations inside `NoteStore.save`. Browser capture, permission checks and cloud sync fall outside that interval. [Benchmark source](Tests/Benchmark.swift).

```sh
mkdir -p .build
xcrun swiftc -O Extension/NoteStore.swift Shared/Localized.swift Tests/Benchmark.swift -o .build/benchmark
.build/benchmark
```

## Privacy and capture limits

Capture and saving run locally. A folder in iCloud Drive or another sync service follows that service’s settings. Photos and videos are downloaded by the extension itself, without your cookies, and capped at 40 MB per photo and 500 MB per video. Addresses on your local network are never fetched unless the page itself lives there. If a download fails, the note keeps a remote link instead.

Streamed video (YouTube, most X, Instagram and Facebook videos) is delivered in encrypted or fragmented chunks rather than as one file, so Post Saver saves its thumbnail and a link to the original post. Direct video files, such as X GIFs, LinkedIn and many Reddit videos, are downloaded. Only the carousel slides already loaded by the page are captured. Full discussion threads and text hidden behind a “Show more” control are outside the capture.

## Development

Safari and Chrome share [the capture script](Extension/capture.js). Safari uses SwiftUI and SafariServices. Chrome uses Manifest V3 and a service worker. The Xcode project is checked in. Run `xcodegen generate` after editing `project.yml`.

**Releasing.** Push a tag such as `v1.2.0`: [the release workflow](.github/workflows/release.yml) tests and publishes the Chrome ZIP and tarball used by the installer and Homebrew. With the `DEVELOPER_ID_P12`, `DEVELOPER_ID_P12_PASSWORD`, `APPLE_TEAM_ID`, `APPLE_ID` and `APPLE_APP_PASSWORD` secrets set (Apple Developer Program), it also publishes a notarized Safari app for `brew install --cask post-saver`. Locally the same is `scripts/package-safari.sh`.

| Check | Run |
| --- | --- |
| Package Chrome | `scripts/package-chrome.sh` produces `.build/post-saver-chrome.zip` |
| Chrome capture and writing | Extract the ZIP, then run `node Tests/chrome-smoke.mjs "/path/to/chrome" ".build/unpacked/Post Saver for Chrome"` with Node 22+ and desktop Chrome |
| WebKit capture and writing | `mkdir -p .build && xcrun swiftc Tests/CaptureSmoke.swift Extension/NoteStore.swift Shared/Localized.swift -o .build/capture-smoke && .build/capture-smoke` |
| Sandboxed folder handoff and restart | `Tests/test-folder-access.sh YOUR_TEAM_ID` on a Mac with an Apple Development identity |

The browser tests use local fixture pages. The Chrome test uses an isolated profile and origin-private directory handles. The WebKit test simulates Safari’s messaging bridge. Reports and patches are welcome. Include your browser version and a minimal example in [Issues](https://github.com/Malenk0v/post-saver/issues).

[MIT license](LICENSE)
