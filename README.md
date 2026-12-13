# Thimlet

<img src="assets/branding/Thimlet-icon.png" width="112" alt="Thimlet app icon">

Thimlet is a free Mac menu bar app for everyday tasks. Compare two files,
copy a Finder path, paste your latest screenshot, or fill a window without
entering full screen. Choose the tools you want. No account or subscription required.

**[Download the 0.9.0 preview](https://github.com/WhyLisaWhy/Thimlet/releases/tag/v0.9.0)** · **macOS 14 or later** · Apple Silicon and Intel

## Install the preview

Open **Apple menu → About This Mac**. If you see **Chip** with an Apple M-series
name, choose Apple Silicon. If you see **Processor** with an Intel name, choose Intel.

| Your Mac | Download | Verify |
| --- | --- | --- |
| Apple Silicon | [Thimlet 0.9.0 ZIP (arm64)](https://github.com/WhyLisaWhy/Thimlet/releases/download/v0.9.0/Thimlet-0.9.0-arm64.zip) | [SHA-256 file](https://github.com/WhyLisaWhy/Thimlet/releases/download/v0.9.0/Thimlet-0.9.0-arm64.zip.sha256) |
| Intel | [Thimlet 0.9.0 ZIP (x86_64)](https://github.com/WhyLisaWhy/Thimlet/releases/download/v0.9.0/Thimlet-0.9.0-x86_64.zip) | [SHA-256 file](https://github.com/WhyLisaWhy/Thimlet/releases/download/v0.9.0/Thimlet-0.9.0-x86_64.zip.sha256) |

1. Save the ZIP and its matching SHA-256 file in **Downloads**.
2. Check the ZIP using the instructions below, then double-click it to extract the app.
3. Drag **Thimlet.app** to **Applications** and open it from there.

**This preview is not notarized by Apple.** A matching checksum confirms that
the ZIP matches the published file. It does not verify the developer’s identity.
If macOS blocks the app, review [Apple’s guidance](https://support.apple.com/en-us/102445)
before deciding whether to open it. A managed Mac may prevent installation.

<details>
<summary>How to check your download</summary>

To check that the ZIP downloaded correctly, save both files in Downloads, open
Terminal, and paste the two lines for your Mac:

**Apple Silicon:**

```sh
cd ~/Downloads
shasum -a 256 -c Thimlet-0.9.0-arm64.zip.sha256
```

**Intel:**

```sh
cd ~/Downloads
shasum -a 256 -c Thimlet-0.9.0-x86_64.zip.sha256
```

For another download folder, replace `~/Downloads` with its path. The result
should say **OK**. Otherwise, download both files again before installing.

</details>

## Try a file action first

You can use the 36 file and text actions while background features are paused.

1. Open **Services** in Thimlet and select **Copy Path**.
2. Click **Run selected action…** and choose a file.
3. Paste into a text editor. You should see the file’s full path.

To run actions from other apps, enable the ones you want in **System Settings →
Keyboard → Keyboard Shortcuts → Services**. The actions you see depend on
what you select.

| What you want to do | Try this in Services |
| --- | --- |
| Check two files before deleting a duplicate | **Are Files Identical? (Interactive)** |
| Share a list of files without sending them | **Copy Folder Tree** |
| Get a link or text from a QR code in an image | **Scan QR Code** |
| Check a download against a published hash | **Copy SHA-256 Checksum** |
| Collect files in one folder and keep the originals | **Combine Contents of Folders** |

## Set up background tools

Background tools start paused. In **Tweaks**, choose your tools and turn on
**Enable Thimlet**. Use **Setup** to grant only the permissions you need.

| Tool | What it does | What to set up |
| --- | --- | --- |
| Finder shortcut | Press **Option+N** to create a text file in the current folder. | Accessibility and Finder Automation |
| Window controls | Click the green button to fill or restore a window. Click the active app’s Dock icon to minimize its windows. | Accessibility |
| Screenshot copying | Put new screenshots on the clipboard, ready to paste. | Choose your screenshots folder in **Setup** |
| Screenshot Markup | Open Markup tools in the floating screenshot preview. | Accessibility and a visible floating preview |
| Clipboard clearing | Clear the clipboard 60 seconds after the last copy, or when the Mac sleeps or locks. | Turn on **Automatically clear clipboard** |

If a shortcut or click does nothing, open **Setup → Refresh permission status**.
For Finder, try **Check Finder Automation**. macOS may also ask for Input Monitoring.
Thimlet pauses background tools while Supercharge is running.

System tweaks such as removing the Dock reveal delay work independently of
**Enable Thimlet**. Launch at login is optional. If you hide the menu bar icon,
reopen Thimlet from **Applications** to get back to Settings.

## Your files and privacy

Thimlet does not upload your files or collect usage analytics. Update checks connect
to GitHub. Sharing, opening links, and running Shortcuts involve other apps.

Comparisons leave files unchanged. Copy and move actions will not overwrite
existing files. Folder actions can stop partway through on an error; check the
result before trying again.

## Getting updates

Use **About & Updates → Check for Updates…** or download the preview from
[GitHub releases](https://github.com/WhyLisaWhy/Thimlet/releases).
Automatic checks are optional, and Thimlet asks before installing an update.

<details>
<summary>Already using PersonalBoost or an earlier Thimlet preview?</summary>

Version 0.9.0 replaces the earlier 1.2.x previews. The lower number reflects that
Thimlet is still in development.

PersonalBoost 1.1.0 needs a manual replacement to gain the updater. Quit it first
and keep only one installed copy. Settings carry over; permissions may need
granting again. See [update details](docs/updating.md).

</details>

## Removing Thimlet

To undo its changes to macOS settings, first click **Restore system changes made
by Thimlet** in **Tweaks**. Then turn off launch at login, quit the app, and delete
it from Applications. Deleting the app alone does not undo those settings.

## License

Thimlet uses the **GNU GPLv3 license** (`GPL-3.0-only`). You can use it, change it,
share it, or sell it. If you distribute a modified version, you must keep it under
GPLv3 and provide access to its source code. Your own files and work remain yours.

See the [license FAQ](LICENSE-FAQ.md) for private changes and older previews,
or read the [full license](LICENSE).

## For developers

The source on `main` includes a build fix that is newer than the 0.9.0 download.
It was tested on macOS 27.2.1 with Apple Silicon. The build checks the linked
SDK and keeps the macOS 14 minimum. See [verification details](docs/verification.md)
and [GitHub Actions](https://github.com/WhyLisaWhy/Thimlet/actions/workflows/validate.yml).

<details>
<summary>Build Thimlet from source</summary>

Install Xcode or Apple's Command Line Tools with Swift 6 or later. From the
project folder, run:

```sh
bash scripts/test-all.sh
bash scripts/build.sh
```

Tests need a logged-in Mac desktop. The build downloads Sparkle and creates a ZIP
and checksum in `dist/`. Existing apps and build outputs are left alone.

See [build instructions](docs/releasing.md) for CPU options and signing.

</details>

[Contributing](CONTRIBUTING.md) · [How Thimlet works](docs/architecture.md) · [Report a security issue](SECURITY.md)
