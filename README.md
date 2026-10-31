# PersonalBoost

A local Mac utility with window, clipboard, screenshot, Finder, and file actions.
No account, subscription, telemetry, or licensing server. Background features
are opt-in; file actions run only when requested.

**Free for personal and internal business use. Free to modify and share.
Selling original or modified covered software is prohibited.** This is a custom
[source-available license](LICENSE), not OSI open source. See the [license FAQ](LICENSE-FAQ.md).

## Install

1. Open [Releases](https://github.com/WhyLisaWhy/PersonalBoost/releases) and choose
   the latest **prerelease**. Download the ZIP matching your Mac: `arm64` for
   Apple Silicon or `x86_64` for Intel, plus its `.zip.sha256` file. While this
   repository is private, only people with access can download it.
2. With both files in the same folder, check the download in Terminal:
   `shasum -a 256 -c PersonalBoost-1.1.0-arm64.zip.sha256`
   (Use the actual filename for your version and architecture.) It must say `OK`.
3. Unzip and move `PersonalBoost.app` into `/Applications` or your home
   `Applications` folder, then open it. Keep only one installed copy registered
   with macOS Services.
4. The initial prerelease is **ad-hoc signed, not notarized**. macOS may block
   opening a downloaded copy. If you trust the source, follow Apple's per-app
   [Open Anyway instructions](https://support.apple.com/en-us/102445) under
   Privacy & Security. Managed Macs may prohibit this. Do not disable Gatekeeper
   globally. Building from source is also supported below.

Requirements: macOS 14 or later; Apple Silicon or Intel. This is a deployment
target, not a claim that every supported OS/hardware combination has been tested.
Local native checks were run on macOS 27.0.1 / Apple Silicon. See
[verification scope](docs/verification.md) for the release validation and limits.

## First launch

Open PersonalBoost to show Settings. Background features start paused on a new
profile; launch at login starts off. Individual background features are initially
selected but do nothing until you enable the master switch. System preferences
are read as they are and change only when you use their controls.

- In **Setup**, grant Accessibility for window/mouse features and Finder Automation
  when a Finder action prompts. Some macOS versions also require Input Monitoring.
  Use **Refresh permission status** after changing permissions.
- Choose your screenshots folder and grant access if you want screenshot copying.
- Choose the features you want in **Tweaks**, then enable PersonalBoost. Avoid
  running competing input/window utilities at the same time. PersonalBoost pauses
  if it detects Supercharge; it does not remove or reconfigure other apps.
- Enable Services in **System Settings → Keyboard → Keyboard Shortcuts → Services**.
  They appear under PersonalBoost when the selected file/text input is supported.
  The **Services** tab also runs actions on files you select yourself.
- Launch at login and the menu-bar icon are optional. When the icon is hidden,
  reopen PersonalBoost from Finder to return to Settings.

A new build can require renewed macOS privacy approval. If a stale permission
entry remains enabled but access fails, remove only PersonalBoost's entry and
add your updated installed app again.

## Features

- Clear the clipboard after 60 seconds without a new copy, and on sleep/lock.
- Fill/restore windows with the green button and minimize the active app from its
  Dock icon, respecting application constraints and display geometry.
- Create a file in Finder with Option+N, preserving normal text-entry shortcuts.
- Copy new screenshots and handle screenshot-preview markup via Accessibility.
- Control Finder hidden files, auto-hidden Dock reveal delay, and Messages in the
  Share menu; restore system changes owned by PersonalBoost.
- 36 file/text Services: paths and links, hashes, comparisons, folder operations,
  QR scanning, sharing, and Shortcuts. Actions that invoke other applications
  follow those applications' networking and privacy behavior.

## File safeguards

Creation, copy, and move refuse existing destinations. Failed copies preserve
the source; cross-volume moves are declined. Flatten moves nested files, links,
and intact app/document packages to the chosen ordinary folder, leaving empty
folders. Package roots are rejected. Combine validates all sources and the
destination before copying direct contents; it preserves sources. Later file
conflicts can still produce a partial result and are reported.

Comparison reads files without changing them. Interactive comparison cancels
obsolete work when replaced, cleared, or closed. Heavy file operations use a
background queue, with completion and errors reported in Settings.

## Build and test

Install Apple's Command Line Tools or Xcode with Swift 6+ and a macOS SDK.
The package compiles in Swift 5 language mode and downloads no runtime packages.
Use a logged-in GUI session for AppKit/pasteboard tests.

```sh
bash scripts/test-all.sh
bash scripts/build.sh
# Or choose a CPU explicitly:
ARCH=x86_64 bash scripts/build.sh
```

Builds use an isolated temporary source snapshot and produce
`dist/PersonalBoost-<version>-<arch>.zip` plus a SHA-256 sidecar. They never replace
existing outputs. You can also pass an unused `.zip` or `.app` destination, for
example `bash scripts/build.sh dist/MyTest.app`. Builds are ad-hoc signed by
default; no Apple account is required for that build mode. Build signing and
notarization options are documented in [releasing](docs/releasing.md).

## Update and uninstall

There is no automatic updater. Quit PersonalBoost before replacing your installed
copy with a verified new version. The stable bundle identifier preserves settings.

To uninstall, restore system changes from **Tweaks** if desired, disable launch
at login, and quit with Command+Q from Settings (or the menu-bar menu). Remove the
app and any PersonalBoost privacy entries you no longer want. Stored preferences
may remain for future installation; deleting the app alone does not restore system
preferences you deliberately changed.

See [architecture](docs/architecture.md), [contributing](CONTRIBUTING.md), and
[security reporting](SECURITY.md).
