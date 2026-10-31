# Verification scope

## 1.1.0 preparation

Native local checks: macOS 27.0.1, Apple Silicon, Apple Swift 6.4 in Swift 5 mode.
Deployment minimum: macOS 14. No third-party runtime dependencies.

- 28 real-file fixtures, including nested app/document packages, selected package
  roots, collisions, and invalid Combine batches in both input orders and via symlink.
- Behavior and preference-ownership regressions.
- Cancellation during hashing, byte equality, and a real detached comparison worker.
- Fresh-profile native Settings and rapid Compare Again, Remove All, and close
  during active reads, with saved preferences unchanged.
- Native comparison report layout/content, Services clipboard/hash routes,
  completion counts on success/error, main-actor responsiveness, QR processing.
- Screenshot incomplete-write/retry/ordering and runtime timer checks using isolated
  pasteboards and disposable files.
- Packaging version/license, executable permissions, checksums/corruption detection,
  collision refusal, hardened-runtime Apple Events entitlement, and strict clean-export checks.

Build and release commands verify the extracted archive's Services catalog,
version, CPU, executable mode, embedded license, and code signature. Native builds
also execute the CLI catalog and read-only preference probe. Cross-built archives
receive structural/signature checks without assuming the binary can run locally.
Hosted validation is visible in the repository's Actions runs; release notes state
which architectures actually passed. A compiled target is not proof of physical
hardware behavior.

## Limits

No notarization or Developer ID identity is claimed for the initial ad-hoc assets.
Automated checks do not establish every macOS 14–27 combination, managed-Mac
policy, Accessibility permission flow, real multi-display layout, or screenshot
preview UI. Verify those workflows on your own Mac after granting permissions.
The release preparation does not install over an existing user app or enable its
background features.
