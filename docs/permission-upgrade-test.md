# Thimlet permission retention test

Use a separate Mac or macOS VM with a disposable user account. Keep the main
installation untouched. Both ZIPs are local fixtures, not public releases.
The test uses the real app identifier, so do not run it in your everyday account.
No private signing key, backup passphrase or certificate trust change is needed.

## Before starting

1. Pick the matching architecture (arm64 for Apple Silicon or x86_64 for Intel).
   Copy the two matching ZIPs and their checksum files to the test Mac.
   Keep the app in the same location for both steps. Leave automatic updates off.
2. In the test folder run one of these commands.

   ```sh
   shasum -a 256 -c Thimlet-0.10.{1,2}-arm64.zip.sha256
   shasum -a 256 -c Thimlet-0.10.{1,2}-x86_64.zip.sha256
   ```

   Stop if either checksum fails. Use only the expected locally built copies.
   These fixtures are self-signed and unnotarized. Do not disable Gatekeeper.
3. Record the macOS version, processor, installation path and starting permissions.
   Quit Supercharge first. Start from a clean test account without a Thimlet grant.

## Exercise the upgrade

1. Extract 0.10.1 (build 5) and place Thimlet.app in the test user's Applications
   folder. Launch it. Select the green-button window tool and screenshot copying,
   choose a disposable screenshots folder and turn off the other background tools.
2. Enable Thimlet before granting Accessibility. Check that the switch stays on,
   screenshot copying shows Running, and the window tool identifies Accessibility.
   Click Review Permissions and use Open Accessibility Settings. Approve only the
   test app. Return to Thimlet. Confirm the green button fills and restores a
   TextEdit window. Note any additional approval required before proceeding.
3. Quit Thimlet and replace that exact app with 0.10.2 (build 6). Launch it.
   Record whether any prompt appears **before** approving or changing anything.
   Check About & Updates, Setup, and the green button again. A pass requires the
   new version, the switch still on, access allowed and both window actions working
   without a new approval. A checked entry in System Settings alone is insufficient.
4. Separately test recovery. Revoke Accessibility in the test account, return to
   Thimlet, and confirm that screenshot copying remains active. Restore access and
   verify automatic recovery. Pause Thimlet manually and verify it stays paused
   after changing focus and relaunching.
5. Record pass or fail for each step. This manual in-place upgrade tests macOS
   permissions independently of Sparkle's disposable install and relaunch tests.
   A successful signature or updater test alone does not establish retention.
   Remove the test app and its permission entry from the disposable account.
