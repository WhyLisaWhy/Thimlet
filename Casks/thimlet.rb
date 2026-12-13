cask "thimlet" do
  arch arm: "arm64", intel: "x86_64"

  version "0.10.3"
  sha256 arm:   "7bcb1aee5c4f5df61f872e26a1a3493654988651a2eafc380f0483499d8679a6",
         intel: "d14b8665f60983d31d7ef01d74b336e43bef497ee1f389a10b762389d53e39ed"

  url "https://github.com/WhyLisaWhy/Thimlet/releases/download/v#{version}/Thimlet-#{version}-#{arch}.zip"
  name "Thimlet"
  desc "Menu bar tools for files, windows, screenshots and the clipboard"
  homepage "https://github.com/WhyLisaWhy/Thimlet"

  auto_updates true
  depends_on macos: :sonoma

  app "Thimlet.app"

  caveats <<~EOS
    This preview is self-signed and has not been notarized by Apple.
    Before uninstalling, restore system changes in Thimlet and disable login startup.
  EOS
end
