cask "thimlet" do
  arch arm: "arm64", intel: "x86_64"

  version "0.10.0"
  sha256 arm:   "21d4e51cb4a87631c61f28deb969565dc7f454e3596e8d6db03ad7a7b2f4a1ea",
         intel: "3cc5981aae8508df03e35e1af20d084315dde1f1029d19c227dc04cc7de01033"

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
