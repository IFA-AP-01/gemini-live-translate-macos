# Releasing Live Translate

The app updates itself with [Sparkle](https://sparkle-project.org). It reads `appcast.xml` from the latest GitHub release.

## Signing key

The public key is in the `LIVEBUDDY_SU_PUBLIC_ED_KEY` build setting. The private key is in the login Keychain of the Mac
that publishes releases, under the account `livebuddy`. Back it up: without it, installed apps cannot be updated.

Do not create a new key. To publish from another Mac, export the key with Sparkle's `generate_keys --account livebuddy -x FILE`,
import it there with `-f FILE`, then delete the file. Never commit it.

## One-time setup on the release Mac

1. Install the tools: `brew install create-dmg gh`, then `gh auth login`.
2. Have the `Developer ID Application` certificate of team `43W6X55RFR` in the login Keychain.
3. Save the notarization login in the Keychain as `livebuddy`. It needs an App Store Connect API key of the same team
   (App Store Connect > Users and Access > Integrations): the `.p8` file, its Key ID and the Issuer ID.

   ```bash
   xcrun notarytool store-credentials livebuddy --key AuthKey_XXXX.p8 --key-id KEY_ID --issuer ISSUER_ID
   ```

   Never commit the `.p8` file. To use another saved profile, set `NOTARY_PROFILE`.

4. Build TinyASR for Apple silicon and Intel: `rustup target add x86_64-apple-darwin`, then `scripts/build-tinyasr.sh`.
   Run the script again whenever its `COMMIT` changes.

## Each release

1. Raise `MARKETING_VERSION`, and **always raise `CURRENT_PROJECT_VERSION`**: Sparkle compares the build number.
   Commit and push to `main`.
2. Write the release notes in a Markdown file outside the repository or under `build/`, which git ignores.
3. Build the release:

   ```bash
   scripts/release.sh build/NOTES.md
   ```

   It archives, signs, notarizes the app and the DMG, creates `appcast.xml`, and uploads everything as a GitHub draft.
   Add `--no-upload` to stop before GitHub.
4. Install the DMG from `build/release/VERSION` and test it.
5. Publish the draft with the command the script prints.

Every latest release needs both the DMG and `appcast.xml`, or update checks fail. Keep `LiveBuddy.xcarchive` from
`build/release/VERSION`: it holds the symbols needed to read crash reports.

## Notarizing by hand

`release.sh` already does this. For a single file:

```bash
xcrun notarytool submit FILE.dmg --keychain-profile livebuddy --wait
xcrun stapler staple FILE.dmg
```

If the status is `Invalid`, read the reason with `xcrun notarytool log SUBMISSION_ID --keychain-profile livebuddy`.
To notarize an app, submit a zip of it, then staple the `.app` itself. `scripts/make-appcast.sh DMG TAG` recreates only
`appcast.xml`.

Versions up to 1.0.3 have no updater, so their users must install a newer version by hand.
