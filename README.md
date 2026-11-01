# Thimlet

<img src="assets/branding/Thimlet-icon.png" width="112" alt="Thimlet app icon">

**Everyday tools for your Mac.**

Thimlet adds handy tools for files, windows, and screenshots. Choose the ones you
find useful and leave the rest off. Free to use at home or at work, with no
Thimlet account or subscription.

**Version 0.9.0 is a preview, still in development.** It needs **macOS 14 or later**.
Downloads are currently private and require access to this GitHub repository.

## A few things you can do

- **Work with files:** copy a file's path, compare files, organize folders,
  and read QR codes from images. There are 36 file and text actions to choose from.
- **Save clicks in Finder:** create a text file with **Option+N** or show hidden files.
- **Control windows:** use the green button to fill the screen or restore a
  window, and click the active app's Dock icon to minimize it.
- **Clear your clipboard:** after 60 seconds without a new copy,
  or when your Mac sleeps or locks.
- **Copy screenshots automatically:** have new screenshots ready to paste.
- **Make small tweaks:** remove the Dock's reveal delay or hide
  Messages from the Share menu.

## Download and install

1. Open the [**Thimlet 0.9.0 preview downloads**](https://github.com/WhyLisaWhy/Thimlet/releases/tag/v0.9.0).
2. Download the ZIP for your Mac and its matching `.sha256` file.
3. Check the download using the instructions below, then double-click the ZIP.
4. Drag **Thimlet.app** into **Applications** and open it.

| Your Mac | ZIP to download |
| --- | --- |
| Apple Silicon — an Apple chip | `Thimlet-0.9.0-arm64.zip` |
| Intel | `Thimlet-0.9.0-x86_64.zip` |

Find your chip in **Apple menu → About This Mac**. See [what has been tested](docs/verification.md)
for compatibility details.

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

**macOS may block this preview because it is not notarized by Apple.** If you trust
the download, follow [Apple's instructions for opening it](https://support.apple.com/en-us/102445).
Some work-managed Macs will not allow this.

## Your first few minutes

1. **Setup:** grant the permissions your tools need and choose your screenshots folder.
   Window controls need Accessibility; Finder actions need Finder Automation.
   macOS may also request Input Monitoring.
2. **Tweaks:** choose your background features, then turn on **Enable Thimlet**.
   They start paused. Switches that change macOS settings work separately.
3. **Services:** try a file action. To add these actions to macOS menus, enable them
   in **System Settings → Keyboard → Keyboard Shortcuts → Services**.

Launch at login is optional. If you hide the menu bar icon, reopen Thimlet from Applications.

Avoid overlapping features in other window or keyboard utilities. Thimlet pauses
its background features while Supercharge is running.

## Your files and privacy

Thimlet does not upload your files or collect usage analytics. Update checks connect
to GitHub. Sharing, opening links, and running Shortcuts involve other apps.

Comparisons leave files unchanged. Copy and move actions will not overwrite
existing files. Folder actions can stop partway through on an error; check the
result before trying again.

## Getting updates

**For now, download updates from [GitHub releases](https://github.com/WhyLisaWhy/Thimlet/releases).**
The built-in updater cannot download from this private repository.

Once public downloads are available, use **About & Updates → Check for Updates…**.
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
