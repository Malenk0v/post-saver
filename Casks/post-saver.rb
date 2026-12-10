# Safari app. Install with:
#   brew tap malenk0v/post-saver https://github.com/Malenk0v/post-saver
#   brew trust malenk0v/post-saver
#   brew install --cask post-saver
#
# Needs a release asset post-saver-safari.tar.gz signed with a Developer ID and notarized
# (see scripts/package-safari.sh). Until one is published, use scripts/install.sh safari.
cask "post-saver" do
  version :latest
  sha256 :no_check

  url "https://github.com/Malenk0v/post-saver/releases/latest/download/post-saver-safari.tar.gz"
  name "Post Saver"
  desc "Safari extension that saves posts, photos and videos as Markdown notes"
  homepage "https://github.com/Malenk0v/post-saver"

  depends_on macos: :ventura

  app "Post Saver.app"

  postflight_steps do
    run "/usr/bin/open", args: ["-a", "Post Saver"], must_succeed: false
  end

  zap trash: [
    "~/Library/Containers/io.github.Malenk0v.PostSaver",
    "~/Library/Containers/io.github.Malenk0v.PostSaver.SafariExtension",
  ]
end
