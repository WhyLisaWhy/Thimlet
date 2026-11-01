# Contributing

Small, focused changes with real behavior checks are welcome. Describe the
problem and expected behavior before proposing a broad redesign.

By submitting a contribution, you confirm you have the right to provide it and
license it under [PersonalBoost Source-Available License 1.0](LICENSE), without
additional restrictions. Do not include third-party code without compatible
permission and its required notices. Contributions do not transfer copyright.

Use Swift 6 or newer in Swift 5 language mode and the macOS SDK. Sparkle is the
only third-party runtime dependency. Run `bash scripts/test-all.sh`, build with
`bash scripts/build.sh`, and record your macOS version and CPU architecture.
AppKit/pasteboard tests require a logged-in macOS GUI session. Document permission
and hardware limits; do not claim UI behavior from compilation alone.

Preserve file-operation safeguards, opt-in background behavior, and all Services.
Use disposable fixtures and isolated pasteboards. Never include personal paths,
clipboard contents, screenshots of private data, credentials, or local app state
in an issue, pull request, test fixture, or artifact.

See [architecture](docs/architecture.md) and [release instructions](docs/releasing.md).
