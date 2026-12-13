# Changelog

## 0.9.1 — Preview

- Build with the selected macOS SDK and verify the linked SDK and macOS 14 minimum in each archive.
- Update About & Updates and error messages for public GitHub downloads.
- Test upgrades from the 0.9.0 preview and the earlier 1.2.1 numbering scheme.

## 0.9.0 — Preview

- Reset the displayed version to pre-1.0 and label it Preview in About & Updates.
- Keep a separate, increasing internal build number so existing 1.2.x previews can update to this newer build.
- Continue GPLv3 licensing, signed updates, and private prerelease distribution.

## 1.2.1

- Adopt GNU GPL version 3 only (GPL-3.0-only), permitting commercial redistribution with GPL source obligations.
- Update the app's legal notice, bundled license, README, contribution terms, and license FAQ.
- Link each release to its exact corresponding source and Sparkle's source/build files.
- Use the renamed Thimlet repository for new build update and release URLs.

## 1.2.0

- Rename the visible app to Thimlet and add shared woven branding, a menu symbol, and an About & Updates page.
- Add Sparkle with signed feeds/archives, optional automatic checks, and user-approved installation.
- Wait for active file actions before an update restart and refuse new actions during installation.
- Preserve existing preference, bundle and Services port identifiers.
- Keep private downloads manual; prepare public update feeds without changing visibility.


## 1.1.0

First source-available prerelease preparation; no stable release is implied.

- Explicitly reject embedded NUL paths before filesystem calls on older macOS.
- Preserve nested app/document packages during Flatten; reject package roots.
- Preflight every Combine source and destination before copying any contents.
- Cancel obsolete comparison workers during streaming reads and byte comparison.
- Update pending-job counts before completion reports refresh Settings.
- General onboarding text with opt-in background features and launch at login.
- Custom license permitting personal/internal business use and free sharing,
  while prohibiting sale of covered original or modified software.
- Versioned Apple Silicon/Intel builds, checksums, bundled license, isolated
  build snapshots, and CI guarded against automatic private-repository runs.

All 36 Services and the existing app preference identity are retained.
