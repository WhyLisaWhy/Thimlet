# Built-in updates

Thimlet uses Sparkle 2.10.1. **About & Updates → Check for Updates…** checks
for a newer compatible version, downloads it after the user's choice, verifies
its signature, then offers installation and relaunch. Automatic checks start off;
the user may opt into daily checks. Silent automatic installation is disabled.
Active file actions finish before restart; new Services are refused during that
transition. The original PersonalBoost 1.1 release has no built-in updater and
requires one manual replacement to start using this feature.

The app uses HTTPS architecture-specific feeds under `updates/` on this repository's
`main` branch. The feeds and archives must have Ed25519 signatures matching the
embedded public key. Verification happens before extraction. Signed-feed failures
never expire into an unsigned fallback. Release-note web content and system
profiling are disabled. GitHub sees ordinary connection metadata, including the
app/OS user agent; the app sends no file contents, account tokens, or usage analytics.

While the repository is private, anonymous feed/download requests cannot succeed.
The updater reports this and offers **View releases on GitHub** for authenticated
manual downloads in the browser. No GitHub token is embedded in the app. Once the
repository and prepared release are public, the same endpoints work without an
app rebuild. There is no separate hosting service or paid subscription.

## Repository name

The repository is now `WhyLisaWhy/Thimlet`. New builds use its URLs from
`updates/config.json`. The existing 1.2.0 installers retain the
former `WhyLisaWhy/PersonalBoost` URLs; both old and new feed URLs were checked
after the rename and serve the same signed files. GitHub preserves
[redirects after a repository rename](https://docs.github.com/en/repositories/creating-and-managing-repositories/renaming-a-repository).
Do not reuse the old repository name: doing so would remove those redirects.
The 1.2.0 installers are preserved unchanged. New 1.2.1 installers and the
current signed feeds use the Thimlet repository URLs.

## Preparing a release locally

1. Update `VERSION`, increment `BUILD_NUMBER`, run `bash scripts/test-all.sh`, and build both native CPU
   variants. The private workflow can be dispatched manually when explicitly
   desired; pushes do not run private jobs automatically.
2. Preserve the update signing key in the macOS login Keychain. The project's
   account is `PersonalBoost` (a stable technical identifier retained through the
   Thimlet rename). Only its public key is in `updates/config.json`. Do not rotate
   or regenerate it casually: ad-hoc signed installations depend on this key.
   Back it up securely using Sparkle's `generate_keys` instructions before changing Macs.
3. Prepare new signed feeds without publishing anything:

   ```sh
   bash scripts/prepare-sparkle.sh
   tools=$(python3 scripts/locate_sparkle.py .build-deps --tools)
   python3 scripts/prepare_updates.py --tools "$tools" --output dist/update-feeds-0.9.0 \
     dist/Thimlet-0.9.0-arm64.zip dist/Thimlet-0.9.0-x86_64.zip
   ```

   The helper verifies the archives and checks that the Keychain public key matches
   the app's key, then signs a separate feed per CPU. It does not upload, commit,
   tag, publish a release, or alter repository visibility. Supply a fresh output
   path each time. Never edit a signed XML file after generation.
4. For an explicitly authorized release, upload those exact ZIPs and checksums to
   tag `v<VERSION>`. Then replace `updates/appcast-arm64.xml` and
   `updates/appcast-x86_64.xml` with the corresponding signed files and commit/push
   them to `main`. Upload binaries before advertising them in the feed.
   A prerelease enters the updater only when deliberately put into these feeds;
   the app does not scrape GitHub's “latest release” or ingest every prerelease.
5. Verify actual feed and asset downloads, then test updating an older disposable
   installation. Repository visibility changes require their own explicit decision.

The checked-in feeds advertise the Thimlet 1.2.1 GPLv3 prerelease. Its ZIPs and checksums
were uploaded and downloaded back for verification before these feeds were
published. Both feeds are signed with the existing update key; editing the XML
without re-signing would invalidate its signature. The repository and downloads
remain private, so use authenticated GitHub downloads until a public release is
explicitly chosen.
A visibility flip alone exposes whatever feed/release was already prepared; it
does not create a new release or sign an archive.

## Preview version numbering

The visible version was reset to 0.9.0 to indicate pre-1.0 status. It succeeds
the earlier 1.2.x previews. Sparkle compares the increasing `BUILD_NUMBER`
(`CFBundleVersion`, currently 2), while `VERSION` supplies the displayed
`CFBundleShortVersionString`. Generated feeds carry both fields. A real update
regression exercises replacement of a disposable 1.2.1 app with the current
production-packaged version metadata, so a displayed-version reset cannot
silently strand earlier installations. See [Sparkle's versioning documentation](https://sparkle-project.org/documentation/publishing/#internal-build-numbers).

## Forks and trust

Forks should change the repository URLs and public key in `updates/config.json`,
use their own signing key, and choose their own bundle identifier to avoid
replacing upstream installations. Sparkle's license is separate from Thimlet's
GPLv3 license; see [its complete notices](Sparkle-LICENSE.txt).
Ed25519 update signing does not make the app Developer ID signed or notarized.

## Verification

`scripts/test-updates.sh` starts a loopback-only HTTP fixture server and uses unique,
disposable app identities and keys. Real Sparkle checks reject a modified signed
feed and modified archive, honor cancellation, and replace/relaunch version 1 as
version 2. The test uses the production restart delegate. No installed Thimlet or
PersonalBoost app is targeted. The HTTP exception belongs only to the test bundle;
production feeds remain HTTPS.
