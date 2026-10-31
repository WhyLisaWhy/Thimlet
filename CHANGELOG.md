# Changelog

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
