cask "thimlet" do
  arch arm: "arm64", intel: "x86_64"

  version "0.9.1"
  sha256 arm:   "165873d31c5fb1a340838a8ab825f6c703163c218b721847db18ebd6734e6777",
         intel: "c41651af10b218ac5f69ef9a985ee48b3645313463e83f6605a84afbd20ae02d"

  url "https://github.com/WhyLisaWhy/Thimlet/releases/download/v#{version}/Thimlet-#{version}-#{arch}.zip"
  name "Thimlet"
  desc "Menu bar tools for files, windows, screenshots and the clipboard"
  homepage "https://github.com/WhyLisaWhy/Thimlet"

  auto_updates true
  depends_on macos: :sonoma

  app "Thimlet.app"

  caveats <<~EOS
    This preview is ad-hoc signed and has not been notarized by Apple.
    Before uninstalling, restore system changes in Thimlet and disable login startup.
  EOS
end
