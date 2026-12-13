# Build and release maintenance

## Website and Homebrew

The static [website](../site/index.html) and [cask](../Casks/thimlet.rb) target
the public 0.9.1 archives. They are staged for review. Publishing the site or a
Homebrew tap is a separate step. For a new release, verify the public ZIPs,
replace both architecture hashes and the cask version, and update download links
and preview labels together. Test both cask resolutions and a clean installation
before advertising a tap. Keep the installation warning visible.

`VERSION` controls the displayed version, archive names, and GitHub tag.
`BUILD_NUMBER` is a positive integer used for updater ordering. Increment it for
every released build, including when the displayed version changes. Update
`CHANGELOG.md` too. The 0.9.0 preview uses build 2, which sorts after the previous
1.2.1 build. Never reset the build number when moving to 1.0 or another version.
The built-in updater uses deliberately prepared signed feeds; there is no
automatic publishing workflow.

## Local validation

```sh
bash scripts/test-all.sh
ARCH=arm64 bash scripts/build.sh
ARCH=x86_64 bash scripts/build.sh
```

Default outputs are under ignored `dist/`. Existing archives, checksum files,
and app destinations are refused. Move previous outputs somewhere safe or choose
another destination. Build inputs are copied through `scripts/release-files.txt`
into a temporary snapshot. No Git metadata or historical development notes enter
the snapshot or clean export. Review additions to the explicit allowlist.

The build compiles natively or for the requested CPU and creates the Services
catalog from a native helper compiled from the same source. Cross-build validation
is structural; native validation additionally executes the app's CLI probes.
Each ZIP is extracted with `ditto`, its modes and bundle signature are checked,
and its SHA-256 sidecar is verified. No installed app is replaced.

## Signing

Default: `codesign --sign -` (ad-hoc). Label these assets **not notarized**.
An ad-hoc signature verifies integrity, not developer identity. See Apple's
[Developer ID overview](https://developer.apple.com/developer-id/).

If you already have a suitable Developer ID Application identity and a saved
`notarytool` keychain profile, explicitly supply them:

```sh
SIGN_IDENTITY='Developer ID Application: Your Name (TEAMID)' \
NOTARY_PROFILE='your-existing-profile' ARCH=arm64 bash scripts/build.sh
```

With `SIGN_IDENTITY` alone, signing uses the hardened runtime and secure timestamp;
the minimal Apple Events entitlement preserves Finder Automation prompts, and
notarization is performed only with `NOTARY_PROFILE`. A profile with default ad-hoc
signing is rejected. Notarization failure aborts before delivery. Successful
notarization is stapled and validated before final ZIP/checksum generation.
These options do not purchase a membership, create credentials, or imply that
any checked-in release has been notarized.

## CI

The `Validate` workflow uses pinned official checkout/upload actions and separate
`xcode-27` (Apple Silicon, macOS 27 with Xcode 27.2) and `macos-26-intel`
runners. It verifies the architecture and checks the Apple Silicon SDK before
running tests and native builds. Each build checks the SDK recorded in the
executable against the selected macOS SDK and verifies the macOS 14 minimum.
CI stores short-lived artifacts. The job condition skips automatic runs while
the repository is private; an explicit **Run workflow** dispatch enables a bounded
validation run. Private runs can consume included Actions minutes. A public repo
runs on pushes to `main` and pull requests. No signing secrets or release-write
permissions are provided to CI.

## Clean export

```sh
python3 scripts/export_source.py --source . --output /tmp/Thimlet-clean
```

The output path must not exist. Export rejects links/special files and copies
only explicitly allowlisted files. Inspect the exported tree before using it for
a new root history. Do not push private historical branches to a clean repository.
A visibility change exposes the repository's history, releases, and other GitHub
surfaces; only a reviewed clean repository is suitable for that choice.

## Deliberate private prerelease

This helper only publishes to a **private** repository whose full name, numeric
GitHub ID, default-branch commit, and local `HEAD` match the explicit inputs.
It verifies all artifacts before creating a prerelease. It cannot change visibility
or overwrite a release. Use a logged-in `gh` CLI and a clean source checkout:

```sh
python3 scripts/private_prerelease.py \
  --repo OWNER/REPO --expected-repo-id NUMERIC_ID --commit FULL_COMMIT_SHA \
  dist/Thimlet-0.9.0-arm64.zip dist/Thimlet-0.9.0-x86_64.zip
```

Use only validated architectures. Download the release assets afterwards and run
`python3 scripts/check_archive.py path/to/asset.zip --arch arm64` (or `x86_64`).
Keep the adjacent checksum file. Record actual native/hosted verification in the
release notes. The helper always labels artifacts ad-hoc/not notarized unless
separately verified and released through a deliberately reviewed signing process.

Making the reviewed repository public later exposes its prepared source and
prerelease downloads. This document and tooling do not authorize a visibility
change. Creating a new release after such a change requires a deliberate public
release procedure; the private helper intentionally refuses public repositories.

## Thimlet releases

Follow [signed updater preparation](updating.md) for Thimlet releases;
ZIP checksums alone do not authenticate automatic updates. The updater requires
its own Ed25519 key in addition to any Apple signing identity.

## GPL source distribution

Current Thimlet releases use GPL-3.0-only. Keep the exact source commit and build
scripts available alongside every binary release, with direct source download
links in its release notes. Include the pinned Sparkle source/build-file links
from NOTICE; do not remove its upstream notices. Verify those source downloads
before delivery. Private recipients must have access to both source and binaries.
Preserve prior license terms when referring to historical versions.
