# Verification scope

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
