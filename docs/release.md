# Releasing Live Translate

The app updates itself with [Sparkle](https://sparkle-project.org). It reads `appcast.xml` from the latest GitHub release.

## Signing key

The public key is in the `LIVEBUDDY_SU_PUBLIC_ED_KEY` build setting. The private key is in the login Keychain of the Mac
that publishes releases, under the account `livebuddy`. Back it up: without it, installed apps cannot be updated.

Do not create a new key. To publish from another Mac, export the key with Sparkle's `generate_keys --account livebuddy -x FILE`,
import it there with `-f FILE`, then delete the file. Never commit it.

## Each release

1. Raise `MARKETING_VERSION`, and **always raise `CURRENT_PROJECT_VERSION`**: Sparkle compares the build number.
2. Archive, export with Developer ID, and create a notarized, stapled DMG.
3. Run `scripts/make-appcast.sh <DMG> <tag>`.
4. Attach the DMG and `appcast.xml` to the GitHub release. Every latest release needs both, or update checks fail.

Versions up to 1.0.3 have no updater, so their users install the first Sparkle release by hand.
