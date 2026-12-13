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

## Thimlet 1.2.0

The visible app is renamed Thimlet, with the original bundle/preferences identity
retained. Sparkle 2.10.1 is the sole third-party runtime dependency.

- The complete local suite passes, including 28 file fixtures, cancellation,
  preferences, Services, fresh-profile Settings, screenshot retries and timer modes.
- New regressions cover branded Settings/update controls, frozen new Services,
  deferred update restart, asynchronous QR/Shortcut lifetimes and completion dialogs.
- Real Sparkle integration rejects an altered signed feed and altered archive,
  preserves the old app on cancellation, and installs/relaunches a valid newer
  disposable app. Test identities/keys are isolated from the installed application.
- Packaging preserves only validated internal framework links; signing is inside
  out and verification includes nested code. Archive extraction/checksums and
  license/version/updater metadata are checked.
- One fresh independent final review identified the Service lifetime gap; failing
  regressions reproduced it and the full suite passed after the fix.
- The installed PersonalBoost bundle and saved settings match their original
  content fingerprints. Release preparation and verification did not install an
  upgrade or change repository visibility.

Apple Silicon is built and exercised natively on the local Mac. Intel is cross-built
and checked structurally; native Intel execution of 1.2.0 is not yet verified.
The earlier hosted Intel run validated 1.1.0, not these new changes. The builds
remain ad-hoc signed and unnotarized. Artwork was visually inspected as rendered
PNG; native Settings behavior was exercised by tests. An isolated Apple Silicon
preview was also visually inspected in dark appearance across Tweaks, Services,
Setup, and About & Updates, including scrolling through the full Services list.
Background features stayed paused; no permissions or system preferences were
changed. Light appearance and minimum-size window layout were not manually verified.

The private [1.2.0 prerelease](https://github.com/WhyLisaWhy/Thimlet/releases/tag/v1.2.0)
contains both ZIPs and their SHA-256 sidecars. Each uploaded archive was downloaded
back and rechecked for its checksum, extracted bundle, code signature, and Sparkle
update signature before the corresponding signed feed was published. The clean
repository and the archived original history remain private. Online anonymous
updates remain unavailable while the repository is private; the disposable
loopback update test above verifies the updater's install/relaunch behavior.

## Thimlet 1.2.1 GPL transition

The complete local suite passed again, including nine packaging checks and the
real Sparkle rejection, cancellation, and disposable install/relaunch checks.
A new packaging regression first failed when the app omitted its copyright and
license grant, then passed after NOTICE was bundled. Both release archives were
checked for the exact GPLv3 text, project notice, FAQ, and new repository endpoints.
Apple Silicon passed native executable checks; Intel passed cross-build structural
and signature checks. Native Intel execution remains unverified.

Release notes provide the exact Thimlet source commit/archive and Sparkle 2.10.1
source/build-file links. The Sparkle archive was downloaded and checked, including
its vendored Ed25519 source and matching upstream notices. The existing manual
UI/hardware limits and ad-hoc signing/notarization limits above still apply.

The private 1.2.1 installer downloads were verified against their original hashes,
extracted bundle checks, and signed feed enclosures. Its exact Thimlet source ZIP
was downloaded and matched all 78 committed files. New feeds were published only
after those checks. Both repositories remain private; no installed app or saved
settings were changed.

## Thimlet 0.9.0 preview numbering

The displayed version is 0.9.0 and the internal updater build is 2. This preview
succeeds 1.2.1; the lower displayed version reflects pre-1.0 status. A real
Sparkle regression using production-packaged version metadata first reported
"no update" when both version fields were lowered. After separating the build
number, the disposable 1.2.1 app was replaced and relaunched with display version
0.9.0 and build 2. The complete local suite passed, including all five real
Sparkle scenarios, native Settings, file/Services checks, and packaging guards.

Both CPU archives passed extraction, signature, GPL notice, version, and minimum
OS checks. Apple Silicon also passed native executable checks; native Intel
execution remains unverified. These builds remain ad-hoc signed and unnotarized.

## macOS 27.2.1 compatibility

The full automated suite passed on Apple Silicon with Xcode 27.2 and Swift
6.4.2, including isolated Settings, Services, screenshot retries, and all five
Sparkle scenarios. These checks do not exercise live Accessibility permissions.

The existing 0.9.0 Apple Silicon download passed native startup and catalog
checks, but reported 14.0 as both its SDK and minimum OS. The updated build
passes the SDK path to Clang at link time. Both freshly built ZIPs passed
extraction, checksum, signature, and binary checks with SDK 27.2 and minimum
macOS 14.0. Intel verification here was structural only. Xcode 27.2 warns
that x86_64 is deprecated. The published 0.9.0 files are unchanged.
