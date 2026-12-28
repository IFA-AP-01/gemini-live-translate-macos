# Releasing Live Translate

The app updates itself with [Sparkle](https://sparkle-project.org). It reads `appcast.xml` from the latest GitHub release.

## One-time setup

1. Build the app once, then create the signing key:

   ```bash
   "$(find ~/Library/Developer/Xcode/DerivedData -path '*/LiveBuddy-*/Sparkle/bin/generate_keys' -print -quit)" --account livebuddy
   ```

   The private key stays in the login Keychain. Back it up: without it, installed apps cannot be updated.
2. Put the printed public key in the `LIVEBUDDY_SU_PUBLIC_ED_KEY` build setting of the LiveBuddy target, for Debug and
   Release. While it is empty, the updater stays off.

## Each release

1. Raise `MARKETING_VERSION`, and **always raise `CURRENT_PROJECT_VERSION`**: Sparkle compares the build number.
2. Archive, export with Developer ID, and create a notarized, stapled DMG.
3. Run `scripts/make-appcast.sh <DMG> <tag>`.
4. Attach the DMG and `appcast.xml` to the GitHub release. Every latest release needs both, or update checks fail.

Versions up to 1.0.3 have no updater, so their users install the first Sparkle release by hand.
