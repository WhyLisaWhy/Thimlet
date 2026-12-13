# Architecture

## Desktop tools in 0.10.0

SettingsWindow builds the sidebar and search index from native controls. QuickActions
shares action IDs between the palette, menu favorites and Carbon hot keys. The
AppController routes commands and owns the optional menu divider. System appearance
comes from AppKit. Keep Awake runs independently of the background feature switch.

Collections holds transient clipboard data and shelf URLs. Clipboard capture is opt-in.
Exclusions are best effort. Never include either collection in diagnostics.
FileTools presents previews and holds a single in-memory undo plan.
WorkspaceTools checks file identity and destination conflicts, compares duplicate
candidates by size, digest and contents, and exports image copies. Undo can skip
conflicts and cannot restore deleted files. There is no persistent undo journal.

## Application structure

Thimlet is a native AppKit application, built with SwiftPM, using Apple's
frameworks and the pinned Sparkle updater. `ThimletCore` owns streaming file operations, the stable
36-action Services catalog, geometry/timing policies, preference ownership, and
cooperative comparison worker cancellation. `Thimlet` adapts that logic to
AppKit, Finder scripting, Accessibility, Vision, and system preferences.

`AppController` owns the lifecycle and Settings. Background runtime is disabled
on a fresh profile, and launch at login requires an explicit user choice.
`BackgroundRuntime` owns event handling, timer work, and conflict detection;
`ScreenshotWatcher` uses bounded retries for incomplete captures.

`KeepAwakeController` separately owns one temporary IOKit
`PreventUserIdleSystemSleep` assertion. A continuous clock includes time spent
asleep; a common-mode timer and wake notification refresh the countdown and
release expired sessions. Timed assertions also have an OS-enforced release
timeout if the UI thread is delayed. Display sleep, locking, and explicit sleep
remain available. Sessions are never persisted. Settings and menus share the
controller; while active the menu icon is temporarily shown without changing
the saved visibility preference. Stop, controller destruction, and termination
release the assertion.

`ServicesProvider` validates inputs and owns a serial I/O queue. Completion and
UI updates return to MainActor after decrementing the queued-job count. Clipboard
tests use named pasteboards; production actions use the user's clipboard only
when the corresponding feature/action is requested.

`ComparisonWindowController` retains an outer task and revision. `ComparisonWorker`
forwards cancellation to its detached synchronous worker; the core checks between
files, hash chunks, and byte-comparison chunks. Cancellation discards partial
reports. Ordinary read failures remain visible alongside singleton and equal groups.
Cancellation is cooperative: it cannot interrupt an individual blocked OS read.

File writes use exclusive creation or rename. Copies stage before publication;
no operation silently overwrites. Flatten treats recognized packages as units,
with known package extensions also protected when Launch Services lacks registration.
Combine preflights all selected roots and destinations before writes. These checks
are not a filesystem transaction: concurrent external changes and later per-item
collisions can still cause reported partial failure.

`SystemPreferences` records values changed by the app and restores only changes
it still owns. An already matching setting is not claimed. The bundle identifier
`local.allen.PersonalBoost` is retained for preference and permission continuity;
it does not bind the app to a particular user or Mac.

The command-line `--list-services` and read-only `--check-preferences` modes support
bundle verification without enabling the background runtime. Standalone Swift
checks exercise real files, AppKit reports, QR images, isolated pasteboards, and
runtime timer modes. Python checks cover packaging/export boundaries.

`Brand.swift` draws Thimlet’s woven icon and menu symbol from shared vector geometry.
`UpdateController` uses Sparkle for signed feeds, archive verification, installation
and relaunch. Services track synchronous invocations (including modal dialogs) as
well as queued I/O; the restart gate freezes new actions and drains existing work.
