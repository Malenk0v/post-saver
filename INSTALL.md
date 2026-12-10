# Installing Post Saver

**English** · [Русский](#установка-post-saver)

Three ways, from quickest to most hands-on. Each ends with Post Saver’s welcome tour, where you pick a language, a folder for notes and, in Safari, turn the extension on.

| Way | Chrome | Safari |
| --- | --- | --- |
| [One command](#one-command) | ✅ | ✅ needs Xcode |
| [Homebrew](#homebrew) | ✅ | when a notarized build is published |
| [Ask an AI agent](#ask-an-ai-agent) | ✅ | ✅ needs Xcode |
| [By hand](#by-hand) | ✅ | ✅ needs Xcode |

## One command

Paste into Terminal on a Mac:

```bash
curl -fsSL https://raw.githubusercontent.com/Malenk0v/post-saver/main/scripts/install.sh | bash
```

It installs for every browser it finds. To choose one, add `-s -- chrome` or `-s -- safari` after `bash`. It needs no administrator password, checks the download’s SHA-256 against the GitHub release, and running it again updates Post Saver.

- **Chrome:** the extension goes to `~/Library/Application Support/Post Saver/Chrome`, its path is copied to the clipboard and `chrome://extensions` opens. Turn on **Developer mode**, click **Load unpacked**, press ⌘⇧G, paste, and click **Select**. Chrome requires this click from you for any extension outside the Web Store.
- **Safari:** the script downloads the source, builds it with your own Apple Development certificate, installs **Post Saver.app** into Applications and opens it. Safari only loads extensions signed by a developer certificate. A free Apple ID added in Xcode → Settings → Accounts is enough.

## Homebrew

```bash
brew tap malenk0v/post-saver https://github.com/Malenk0v/post-saver
```

```bash
brew trust malenk0v/post-saver
```

```bash
brew install --cask post-saver-chrome
```

Homebrew 7 asks you to trust third-party taps once with `brew trust`. Then follow the Chrome step above (Load unpacked). After `brew upgrade`, press the ↻ button on Post Saver in `chrome://extensions`.

`brew install --cask post-saver` installs the Safari app once a release includes a notarized `post-saver-safari.tar.gz`. Until then, use the one-command installer for Safari.

## Ask an AI agent

Give Claude Code, Codex, Cursor or any agent with a terminal this prompt:

> Install Post Saver on this Mac by following https://github.com/Malenk0v/post-saver/blob/main/INSTALL.md, section “For AI agents”. Install it for Chrome and Safari, whichever I have.

### For AI agents

Follow these steps exactly. Ask the person before anything not listed here.

1. Check the platform with `uname -s`. On anything but `Darwin`, follow [By hand → Chrome](#chrome) and stop.
2. Check what is installed:
   - Chrome: `test -d "/Applications/Google Chrome.app"`.
   - Safari build: `xcodebuild -version` must succeed (full Xcode, not just Command Line Tools).
   - Signing: `security find-identity -p codesigning -v` must list an `Apple Development` or `Developer ID Application` certificate. If it does not, ask the person to open Xcode → Settings → Accounts, add their Apple ID, then **Manage Certificates… → + → Apple Development**. Never create accounts or enter passwords yourself.
3. Run the installer for the browsers present: `curl -fsSL https://raw.githubusercontent.com/Malenk0v/post-saver/main/scripts/install.sh | bash -s -- chrome` and/or `… -s -- safari`. Read the script first if your rules require it: it only downloads from github.com, writes under `~/Library/Application Support/Post Saver` and `/Applications` (or `~/Applications`), and never uses sudo.
4. Hand these steps to the person; browsers do not let an agent do them:
   - Chrome: in `chrome://extensions` turn on Developer mode → **Load unpacked** → ⌘⇧G → paste `~/Library/Application Support/Post Saver/Chrome` → **Select**.
   - Safari: Post Saver.app opens a tour. They choose a language and a folder, then tick Post Saver in Safari → Settings → Extensions.
5. Verify: `test -f "$HOME/Library/Application Support/Post Saver/Chrome/manifest.json"` for Chrome, `test -d "/Applications/Post Saver.app" || test -d "$HOME/Applications/Post Saver.app"` for Safari. Report what you installed and which steps are left to the person.

To remove: delete `~/Library/Application Support/Post Saver` and `Post Saver.app`, and remove the extension in `chrome://extensions`.

## By hand

### Chrome

Works in desktop Chrome on macOS, Windows and Linux, and in Chromium browsers that support the File System Access API (Edge, Brave, Arc).

1. Download [post-saver-chrome.zip](https://github.com/Malenk0v/post-saver/releases/latest/download/post-saver-chrome.zip) and extract it to a folder you will keep.
2. Open `chrome://extensions`, turn on **Developer mode**, click **Load unpacked** and select the **Post Saver for Chrome** folder.
3. The welcome tour opens. Pick a language, choose a folder and allow Chrome to write to it.
4. Reload tabs that were already open, right-click a post and choose **Save with Post Saver**.

### Safari

Requires macOS 13 or newer and Xcode.

1. Clone the repository or download the [latest source](https://github.com/Malenk0v/post-saver/releases/latest).
2. Run `scripts/build-safari.sh` — it finds your Apple Development certificate and puts the app in `.build/safari`. Or open `PostSaver.xcodeproj`, select your team for **PostSaver** and **SafariExtension** under **Signing & Capabilities**, and click **Run**.
3. Move **Post Saver.app** to Applications and open it. The tour walks you through language, folder and enabling the extension in Safari.

---

# Установка Post Saver

Три способа — от самого быстрого к ручному. В конце каждого открывается приветственный тур: выбор языка, папки для заметок и, в Safari, включение расширения.

## Одной командой

Вставьте в Терминал на Mac:

```bash
curl -fsSL https://raw.githubusercontent.com/Malenk0v/post-saver/main/scripts/install.sh | bash
```

Скрипт ставит Post Saver для всех найденных браузеров. Чтобы выбрать один, допишите после `bash` `-s -- chrome` или `-s -- safari`. Пароль администратора не нужен, контрольная сумма архива сверяется с релизом на GitHub, повторный запуск обновляет программу.

- **Chrome:** расширение кладётся в `~/Library/Application Support/Post Saver/Chrome`, путь копируется в буфер обмена, открывается `chrome://extensions`. Включите **Режим разработчика**, нажмите **Загрузить распакованное**, затем ⌘⇧G, вставьте путь и нажмите **Выбрать**. Для расширений не из Web Store Chrome всегда требует этот клик от человека.
- **Safari:** скрипт скачивает исходники, собирает их с вашим сертификатом Apple Development, ставит **Post Saver.app** в «Программы» и открывает его. Safari загружает только подписанные расширения; хватит бесплатного Apple ID, добавленного в Xcode → Настройки → Учётные записи.

## Homebrew

```bash
brew tap malenk0v/post-saver https://github.com/Malenk0v/post-saver
```

```bash
brew trust malenk0v/post-saver
```

```bash
brew install --cask post-saver-chrome
```

Homebrew 7 один раз просит подтвердить доверие стороннему tap через `brew trust`. Дальше — тот же шаг «Загрузить распакованное». После `brew upgrade` нажмите ↻ у Post Saver в `chrome://extensions`.

`brew install --cask post-saver` поставит приложение для Safari, когда в релизе появится нотаризованный `post-saver-safari.tar.gz`. Пока для Safari используйте установку одной командой.

## Через ИИ-агента

Дайте Claude Code, Codex, Cursor или любому агенту с доступом к терминалу такой запрос:

> Установи Post Saver на этот Mac по инструкции https://github.com/Malenk0v/post-saver/blob/main/INSTALL.md, раздел «For AI agents». Поставь для Chrome и Safari — какие у меня есть.

Агент проверит Chrome, Xcode и сертификат, запустит установщик и скажет, какие шаги остались за вами (включить расширение в браузере — это браузеры разрешают только человеку).

## Вручную

### Chrome

1. Скачайте [post-saver-chrome.zip](https://github.com/Malenk0v/post-saver/releases/latest/download/post-saver-chrome.zip) и распакуйте в постоянную папку.
2. Откройте `chrome://extensions`, включите **Режим разработчика**, нажмите **Загрузить распакованное** и выберите папку **Post Saver for Chrome**.
3. Откроется тур: выберите язык и папку, разрешите запись.
4. Обновите открытые вкладки, нажмите правой кнопкой на пост → **Сохранить через Post Saver**.

### Safari

Нужны macOS 13+ и Xcode.

1. Склонируйте репозиторий или скачайте [исходники последнего релиза](https://github.com/Malenk0v/post-saver/releases/latest).
2. Запустите `scripts/build-safari.sh` — он сам найдёт ваш сертификат Apple Development и положит приложение в `.build/safari`. Либо откройте `PostSaver.xcodeproj`, выберите свою команду для **PostSaver** и **SafariExtension** в **Signing & Capabilities** и нажмите **Run**.
3. Перенесите **Post Saver.app** в «Программы» и откройте. Тур проведёт через выбор языка, папки и включение расширения в Safari.
