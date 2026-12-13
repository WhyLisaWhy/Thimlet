# Thimlet

**Everyday tools for your Mac.**

Thimlet is a quiet collection of Mac conveniences: useful file actions, everyday
shortcuts, and optional background controls. The name is inspired by a thimble:
a small, useful tool that makes everyday work easier. Pronounce it "THIM-lit."
The woven mark carries that craft connection into the app's identity. Mint and
ivory ribbons sit on a midnight-blue rounded tile.

- Midnight: `#101D32`
- Upper tile: `#263E63`
- Mint: `#77F4CE`
- Ivory: `#F0F5FA`
- Native UI: the macOS system font, semibold wordmark, semantic text colors.

`Sources/Thimlet/Brand.swift` is the original vector source for the bundled
icon, Settings header, and monochrome menu-bar template. `scripts/MakeIcon.swift`
renders the iconset at exact pixel sizes; `assets/branding/Thimlet-icon.png` is the
1024px transparent export. App artwork is included under the project's license.
Sparkle retains its separate third-party license.

The menu bar uses a template image so macOS supplies contrast in light/dark mode.
Settings keeps system-native controls and colors; the brand does not replace
accessibility labels or any existing features.

The Swift modules are Thimlet and ThimletCore. The bundle identifier,
Services port, and update-signing account stay stable across upgrades.
