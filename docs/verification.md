# Verification scope

## Local 0.10.0 build 4 — December 13, 2026

On Apple Silicon with macOS 27.2.1 and SDK 27.2, the full suite passed, including
isolated Settings and Services, file fixtures, updater tampering and cancellation
checks, and a disposable upgrade from 0.9.1. Both architecture archives passed
extraction, checksum and bundle checks. Intel was cross-built only.

To reproduce the additional isolated UI probes, run
`THIMLET_BENCHMARK=1 THIMLET_TEST_HOTKEY=1 bash scripts/test-ui.sh`.
The test registered a temporary shortcut, rejected a collision and removed it.
In one 10.10-second sample with Settings hidden, background tools paused and
history off, process CPU averaged 0.031%, resident memory was 115.1 MiB and
physical footprint was 41.9 MiB. The harness recorded zero package wakes,
eight interrupt wakes and a billed energy delta of 19,385,598 in raw system units.
A scan of 2,000 small fixture files found 1,000 groups in 0.152 seconds.
These short local observations cannot predict battery life or large-media performance.

AppKit captures use disposable preferences. The static site was checked at desktop
and phone widths. See the [roadmap](../ROADMAP.md) for outstanding manual checks.

## Timed Keep Awake — November 2, 2026

- The complete local suite passed with the new Keep Awake checks included.
- Real IOKit assertions verify idle-system-only sleep prevention, all three
  timed durations and native release timeouts, countdown boundaries, session
  replacement, until-stopped sessions, common-mode expiry, Stop, and cleanup.
- Native Settings/menu checks exercise Start, Restart, Stop, live countdowns,
  operation while background features are paused, unchanged saved icon
  preference, duration synchronization, and application-termination cleanup.
- The UI check runner now owns an AppKit application event loop and the script
  requires its final success marker, rejecting premature successful exits.
- The local Apple Silicon archive passed native executable, signature,
  36-Service catalog, version/license, extraction, and SHA-256 checks.
- Manual Computer Use preview timed out. Native menu presentation and physical
  display sleep, locking, lid-close sleep, and wake behavior were not manually
  verified. Assertion-type checks establish the requested OS contract, rather
  than a physical sleep test. No installed app or saved user preferences were
  replaced by the build and isolated checks.

## Automated checks

Run `bash scripts/test-all.sh` on a logged-in Mac. The suite covers real file
operations, cancellation, preference ownership, native Settings, Services,
screenshot retries, timers, packaging, release guards, and signed updates.
The updater uses disposable apps to test tampering, cancellation, installation,
and upgrades from both earlier numbering schemes. The installed app is untouched.

## Limits

No notarization or Developer ID identity is claimed for the initial ad-hoc assets.
Automated checks do not establish every macOS 14–27 combination, managed-Mac
policy, Accessibility permission flow, real multi-display layout, or screenshot
preview UI. Verify those workflows on your own Mac after granting permissions.
The release preparation does not install over an existing user app or enable its
background features.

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
