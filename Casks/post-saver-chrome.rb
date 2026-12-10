# Install with:
#   brew tap malenk0v/post-saver https://github.com/Malenk0v/post-saver
#   brew trust malenk0v/post-saver
#   brew install --cask post-saver-chrome
cask "post-saver-chrome" do
  version :latest
  sha256 :no_check

  url "https://github.com/Malenk0v/post-saver/releases/latest/download/post-saver-chrome.tar.gz"
  name "Post Saver for Chrome"
  desc "Save posts, photos and videos from any site as Markdown notes"
  homepage "https://github.com/Malenk0v/post-saver"

  artifact "Post Saver for Chrome", target: "#{Dir.home}/Library/Application Support/Post Saver/Chrome"

  postflight_steps do
    run "/usr/bin/open", args: ["-a", "Google Chrome", "chrome://extensions"], must_succeed: false
  end

  zap trash: "~/Library/Application Support/Post Saver/Chrome"

  caveats <<~EOS
    Chrome needs one confirmation from you:
      1. In chrome://extensions turn on "Developer mode".
      2. Click "Load unpacked", press Cmd+Shift+G, paste this path:
           ~/Library/Application Support/Post Saver/Chrome
         and click "Select". After `brew upgrade`, click Post Saver's reload button instead.
      3. The welcome tour opens: pick a language and a folder for your notes.
  EOS
end
