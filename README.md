# Thimlet

<img src="assets/branding/Thimlet-icon.png" width="112" alt="Thimlet app icon">

**Everyday tools for your Mac.**

Thimlet brings useful file actions, window controls, and everyday shortcuts into
one small app. Choose the features you want and leave the rest off.

**Pre-1.0 preview:** Thimlet is still in development.

Free for personal and internal business use. No account, subscription, or analytics.

**Requires macOS 14 or later.** Apple Silicon and Intel builds are supported;
see [what has been tested](docs/verification.md).

## What it does

- **Files:** copy paths and links, compare files, organize folders, and scan QR codes.
- **Finder:** create a text file with **Option+N** and show hidden files.
- **Windows:** fill or restore windows with the green button; minimize the active
  app by clicking its Dock icon.
- **Clipboard:** clear copied content after 60 seconds without a new copy, or on sleep/lock.
- **Screenshots:** automatically copy new screenshots to the clipboard.
- **Small tweaks:** remove the Dock's reveal delay and hide Messages from the Share menu.

There are **36 file and text actions** in the app's **Services** tab and macOS Services.

## Install

**Private preview:** Download **Thimlet 0.9.0** from GitHub. Downloads require
repository access. You can also [build from source](#build-from-source).

1. Open the [Thimlet 0.9.0 preview](https://github.com/WhyLisaWhy/Thimlet/releases/tag/v0.9.0).
   Download the ZIP and its matching `.sha256` file: **arm64** for Apple Silicon
   (M-series), or **x86_64** for Intel.
2. Check the download using the command below.
3. Unzip it, move **Thimlet.app** into **Applications**, and open it.

In Terminal, from the folder containing both files, run:

```sh
shasum -a 256 -c Thimlet-0.9.0-arm64.zip.sha256
```

Use your downloaded checksum filename. The result must say **OK**.

Preview builds are **not notarized by Apple**, so macOS may block them. If you
trust the download, follow [Apple's Open Anyway instructions](https://support.apple.com/en-us/102445).
Some work-managed Macs may not allow this.

## Get started

1. In **Setup**, grant the permissions needed for your features and choose your
   screenshots folder. Window controls need Accessibility; Finder actions need
   Finder Automation. macOS may also request Input Monitoring.
2. In **Tweaks**, choose your background features, then turn on **Enable Thimlet**.
   Background features start paused. System preference switches take effect separately.
3. Use **Services** to run a file action. To enable actions in macOS menus, go to
   **System Settings → Keyboard → Keyboard Shortcuts → Services**.

Launch at login is optional. If you hide the menu bar icon, reopen the app from
Applications. Avoid running competing window or input utilities together;
Thimlet pauses its background features when Supercharge is running.

## Files and privacy

Thimlet does not collect analytics or upload your files. Update checks connect to
GitHub; sharing, links, and Shortcuts use other apps.

Copy and move actions refuse to overwrite existing files. Comparisons leave files
unchanged. Folder operations can stop partway through on an error, so review the
result. See [file safeguards](docs/architecture.md) for details.

## Updates and removal

In Thimlet, use **About & Updates → Check for Updates…**. Automatic checks are
optional, and installation asks first. While the repository is private, use
GitHub releases for manual downloads; online updates are unavailable.

The 0.9.0 preview succeeds the earlier 1.2.x previews. Its version number now
reflects that Thimlet has not reached its first full release.

PersonalBoost 1.1.0 needs one manual replacement to gain the updater. Quit it
first and keep only one installed copy. Saved settings carry over; macOS may
ask for permissions again. See [update details](docs/updating.md).

To uninstall, use **Restore system changes made by Thimlet** in **Tweaks** if you
want to undo its changes. Turn off launch at login, quit, then delete the app.
Deleting it alone does not undo system changes.

## Build from source

Install Xcode or Apple's Command Line Tools with Swift 6 or later. From the
project folder, run:

```sh
bash scripts/test-all.sh
bash scripts/build.sh
```

Run tests while logged into your Mac's desktop. The build downloads the Sparkle
updater and creates a ZIP plus checksum in `dist/`. Existing outputs are preserved.
See [build instructions](docs/releasing.md) for CPU options and signing.

## License

Thimlet is **open-source software under GNU GPLv3** (`GPL-3.0-only`). You may use,
modify, share, and sell it. Distributed derivative versions must remain under
GPLv3 and provide access to their corresponding source. Your own files and work
remain yours; private modifications do not generally need to be published.

Read the [license](LICENSE) and [plain-language FAQ](LICENSE-FAQ.md). Versions
1.1.0 and 1.2.0 are historical previews under the earlier custom license.

[Contributing](CONTRIBUTING.md) · [Report a security issue](SECURITY.md)
