# Changelog

## 0.10.3 — Preview

- Keep available background tools running when Accessibility, input access or the screenshots folder is unavailable.
- Show which tools need attention in Setup. Retry blocked tools when Thimlet becomes active and respect a manual pause.
- Use a consistent self-signed identity across releases. The first upgrade from an ad-hoc build may require fresh Accessibility approval. If macOS shows a stale entry, remove it and add the installed Thimlet.app again.
- Check both archives against the pinned certificate before publication and verify the signer before preparing update feeds.

Versions 0.10.1 and 0.10.2 were local test builds.

## 0.10.0 — Preview

- Search Settings and Quick Actions, pin favorites, assign global shortcuts and organize menu bar icons with a divider.
- Add a setup guide, per-category resets, permission status and a local diagnostics export.
- Snap windows to halves, thirds and quarters.
- Add opt-in, memory-only clipboard history with zeroized heap buffers (`memset_s`), expiry, exclusions, lazy thumbnails, and size limits.
- Preview moves and batch renames, undo the last move or rename, find duplicates, export image copies and drag files from a temporary shelf.
- Add independent Keep Awake sessions for 30 minutes, 1 hour, 2 hours, or until stopped, with live countdown and Stop controls in Settings and menus.
- Speed up file hashing (hardware-accelerated `zlib.crc32`), streaming POSIX I/O, component-sorted $O(N \log N)$ overlap detection, and prefix-filtered duplicate scans.
- Harden file and image operations with descriptor-based `O_NOFOLLOW` reads, atomic `RENAME_EXCL` image publishing, full birthtime identity checks, and least-privilege `CGEventTap` masks.
- Shrink single-architecture app bundles by thinning `Sparkle.framework` helpers, stripping unused SDK headers, optimizing release binaries (`-Osize`, `-dead_strip`, `strip -x`), and encoding lossless straight-alpha sRGB `.icns` assets.

## 0.9.1 — Preview

- Use Thimlet names for the executable, source modules, and build tools while keeping existing settings and update identities.
- Build with the selected macOS SDK and verify the linked SDK and macOS 14 minimum in each archive.
- Update About & Updates and error messages for public GitHub downloads.
- Test upgrades from the 0.9.0 preview and the earlier 1.2.1 numbering scheme.

## 0.9.0 — Preview

- Reset the displayed version to pre-1.0 and label it Preview in About & Updates.
- Keep a separate, increasing internal build number so existing 1.2.x previews can update to this newer build.
- Continue GPLv3 licensing, signed updates, and private prerelease distribution.
