# Releasing Berea from GitHub

Releases are built and signed in CI, so nothing needs a laptop or a cable. Berea on Android then
finds the release by itself and offers a bar to install it.

What one run of the Release workflow does, in order:

1. Refuses a version with no `## x.y.z` section in `CHANGELOG.md`, or when `pubspec.yaml` does not
   say `version: x.y.z+BUILD` (BUILD is `major*10000 + minor*100 + patch`: 0.9.0 is 900, 0.9.1 is
   901, 0.10.0 is 1000; Android only installs an update with a higher number).
2. Builds the Bible database, runs the guards, `flutter analyze` and `flutter test`.
3. Builds the arm64 APK and signs it with the release keystore.
4. Checks the APK: not debug-signed, signed by the Berea release certificate
   (`00f60d2f…0e14`, the one the 0.9.0-rc1 APK carries), and says the right version and build.
5. Makes a **draft** release with the APK, its `.sha256` file and the CHANGELOG notes, waits until
   GitHub has published the APK's SHA-256 (the in-app update refuses a file without one), and
   compares it with the hash of the file it built.
6. Publishes the draft as the latest release, then downloads `releases/latest/download/` the way
   the site does and checks the bytes. If any check fails the release stays a draft or is never
   made, and phones are never pointed at it.

## One-time setup: the signing key

An update only installs over the Berea already on the phone if it is signed with the **same key**.
So CI must use the keystore your release builds use: the file named in `android/key.properties` on
the machine that built your phone's app. Step 4 above fails the run if CI's key is a different one.

1. On that machine, make a base64 copy of the keystore:
   `base64 -i ~/berea-release.jks | pbcopy` (macOS) or `base64 -w0 ~/berea-release.jks` (Linux).
2. In GitHub: Settings, Secrets and variables, Actions, New repository secret. Add four:

   | Secret | Value |
   |---|---|
   | `ANDROID_KEYSTORE_BASE64` | the base64 text from step 1 |
   | `ANDROID_STORE_PASSWORD` | `storePassword` from `key.properties` |
   | `ANDROID_KEY_ALIAS` | `keyAlias` from `key.properties` |
   | `ANDROID_KEY_PASSWORD` | `keyPassword` from `key.properties` |

3. Keep the keystore file backed up somewhere safe. Lose it and no phone can ever update in place.

To check you have the right keystore before the first run:
`keytool -list -v -keystore ~/berea-release.jks -alias berea | grep SHA256` should print
`00:F6:0D:2F:…:0E:14`. If it does not, that file is not the key your phone's Berea was signed with.

If a phone's Berea was built with no `key.properties`, it was signed with the debug key and CI's
release cannot replace it. Make a Berea backup (Settings, Back up), uninstall, install the CI
release, and restore. That is the only time it costs anything.

## Cutting a release

Example: 0.9.1. (The first one, 0.9.0, is the same with the numbers changed.)

1. In one pull request to `main`: set `version: 0.9.1+901` in `pubspec.yaml` and add a `## 0.9.1`
   section to `CHANGELOG.md`. Merge it once the CI checks are green.
2. GitHub, Actions, Release, Run workflow (also possible from the GitHub mobile app). Leave the
   branch on `main`, type `0.9.1`, and run it. Or push a tag `v0.9.1` on that commit instead.
3. Wait for the run to go green (the build and tests take the longest). The release page then has
   `berea-android-arm64.apk`, `berea-0.9.1-android-arm64.apk`, and a `.sha256` file for each.

Use a plain version such as `0.9.1` for a release that phones should pick up. A version with a
dash (`0.9.1-rc1`) is published as a pre-release, which the in-app update does not look at, and
it does not need the pubspec to match.

If the run fails after the draft was made, delete the draft on the Releases page and run again.
If it fails before that, nothing was published and you can simply run again.

## Checking a download by hand

```bash
shasum -a 256 -c berea-android-arm64.apk.sha256        # macOS; sha256sum -c on Linux
```

The in-app update does this itself with the hash GitHub shows for the file, and installs nothing
that does not match.

## The Mac download

CI builds Android only. The site's Mac link is `releases/latest/download/berea-macos.zip`, so the
workflow copies the previous release's `berea-macos.zip` onto the new one and says so in the notes.
To ship a new Mac build, run `tool/release.sh` on a Mac and upload the zip over the old one:
`gh release upload v0.9.1 build/berea-macos.zip --clobber`.

## The first time on a phone

The Berea on a phone today (0.8.0, or the hand-built 0.9.0-rc1) predates the repaired update bar,
so install the first CI release by hand: open the release page on the phone, tap
`berea-android-arm64.apk`, and allow the install. It installs over the old one (same key, higher
build number) and keeps its data. From then on the bar does it.
