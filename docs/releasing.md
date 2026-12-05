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
7. Builds the Mac, Windows and Linux apps and adds them to the published release (see below).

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
2. That is all. Merging a change to `pubspec.yaml` starts the Release workflow by itself. Its
   `plan` job reads the version there and stops, green and quietly, if `v0.9.1` already has a
   published release or a tag; otherwise the build, checks and publishing below run. So a merge
   that touches `pubspec.yaml` for another reason, such as a dependency, does nothing, and a
   release already made by hand is never made twice. Runs go one at a time, so a merge during a
   release waits for it and then sees its result.
3. Wait for the run to go green (the build and tests take the longest). The release page then has
   `berea-android-arm64.apk`, `berea-0.9.1-android-arm64.apk`, and a `.sha256` file for each.

The workflow can still be started by hand: GitHub, Actions, Release, Run workflow (also from the
GitHub mobile app), branch `main`, version `0.9.1`; or push a tag `v0.9.1`. Use it for a
pre-release such as `0.9.1-rc1`, which no merge starts.

Use a plain version such as `0.9.1` for a release that phones should pick up. A version with a
dash (`0.9.1-rc1`) is published as a pre-release, which the in-app update does not look at, and
it does not need the pubspec to match.

### When a run fails

A failed run started by a merge opens (or adds to) an issue called "Release 0.9.1 failed" with the
run's link. Nothing is published until every check has passed, so a failure before the last step
leaves only a draft release, which nobody sees and the next run removes by itself.

- **Maven, a package download or PDFium was rate limited or timed out**: open the run and press
  Re-run failed jobs. This is the usual cause and the usual fix.
- **A pinned checksum no longer matches** (a data file the Bible database build downloads, or the
  PDFium pins in `tool/pin_pdfium.sh`, changed upstream): re-running will not help. Check that the
  new file is genuine, update the pin in a pull request, and merge it. A re-run
  builds the same old commit, so after merging the fix use Run workflow on `main` with the version.
- **The CHANGELOG section or the `+BUILD` number was wrong**: fix it on `main`, then Run workflow.
- **Only the `desktop` job failed**: Android is already published. Re-run failed jobs adds the
  computer apps; the release is unaffected meanwhile.
- **Signing**: a missing secret or a different key stops the run before anything is published.
  See "One-time setup".

Close the issue when the release is out. To start over from a published release you do not want,
delete the release and its tag on GitHub, then Run workflow; an automatic run will not redo a
version whose tag exists.

The workflow publishes with its own `GITHUB_TOKEN`, so the tag it creates starts no further
workflow, which is what keeps one merge from releasing twice. Do not switch it to a personal access
token without removing the tag trigger: a token's tag push would start a second run.

## Data packs (topics, lexicon, commentary)

The optional downloads are data-only releases, each pinned in the app by tag and SHA-256:
`lexicon-1`, `lexicon-2`, `topics-N` in `lib/app_state.dart` and `commentary-1` in
`lib/commentary_packs.dart`. Nobody publishes them by hand. The **Data packs** workflow
(`.github/workflows/data-packs.yml`, script `tool/data_packs.py`) makes GitHub agree with those pins:

1. A change to a pin (a new tag and hash in `lib/app_state.dart`) is a pull request like any other.
   Its Data packs run builds the pack, checks the bytes are the pinned SHA-256 and publishes
   nothing. A wrong pin fails here, before the merge, and the run prints the hash CI built.
2. Merging to `main` runs it again. A tag with no release gets one: built, checked against the pin,
   made as a draft, checked against GitHub's own SHA-256 of the file, published as a data release
   (never "latest", so `releases/latest` stays the app), and downloaded the way the app does. A tag
   that is already published with the pinned bytes is left alone, so re-running changes nothing.
3. A published pack is never overwritten. If its bytes differ from the pin the run fails and says
   so; publish the new file under a new tag (`topics-3`) and point the app at that.

Ordering: until the merge's run finishes (minutes), `main` names a pack that is not there yet. No
phone sees that, because phones get pins only from an app release, and the Release workflow runs
`tool/data_packs.py status --require-published` first and stops if a pin is unpublished. If that
stops a release, wait for the Data packs run on `main` to go green and re-run the release.

CI can build the topics pack (`bin/build_topics_pack.dart`, which reads the full Bible database CI
builds with `bin/build_db.dart`). The lexicon packs and the commentary packs are checked but not
rebuilt: the lexicon builds read an upstream branch that moves, and the commentary packs are eight
files built together. To add a pack, build it once, publish it to a data release by hand
(`--latest=false`), and put its pin in the app; from then on this workflow guards it. Teaching CI to
build it is a `BUILDERS` entry in `tool/data_packs.py`.

If a run fails, a "Data pack publish failed" issue is opened with its link. Re-run failed jobs, or
Run workflow on `main`; a half-made draft is removed by the next run.

## Checking a download by hand

```bash
shasum -a 256 -c berea-android-arm64.apk.sha256        # macOS; sha256sum -c on Linux
```

The in-app update does this itself with the hash GitHub shows for the file, and installs nothing
that does not match.

## The Mac, Windows and Linux apps

After the Android release is published, the workflow's `desktop` job builds the three computer apps
on GitHub's own runners, one each, and adds them to that release:

| System | File | The app offers it to |
|---|---|---|
| Mac | `berea-VERSION-macos.zip` (also copied over `berea-macos.zip`, which the site's Mac link uses) | Berea on a Mac |
| Windows | `berea-VERSION-windows-x64.zip` | Berea on Windows |
| Linux | `berea-VERSION-linux-x64.tar.gz` | Berea on Linux |

Each is checked after upload: GitHub must list a SHA-256 for it that equals the hash of the file
that was built. The in-app update downloads only a file with such a checksum, so a file that fails
this check is never installed from inside Berea. The `desktop` job runs after Android is published
and cannot hold it back; a red `desktop` job means that system is not offered this version, and
Android is unaffected.

How the in-app update behaves on a computer: it finds the newest release, looks for the file named
with that exact version (the Mac zip carried forward from an older release has no version in its
name, so it is never offered as an update), downloads it with resume and retries, checks the
SHA-256, saves it in Downloads and shows it in the Finder, File Explorer or file manager. It never
installs or runs anything. If there is no file for the system, or the download fails, the bar or the
Check now button says so and offers the release page.

What is and is not signed:

- **Mac**: signed ad hoc, not with a Developer ID and not notarized. A browser download needs
  System Settings, Privacy & Security, Open Anyway the first time. The same is likely for a file
  Berea saves itself, because macOS marks files a sandboxed app writes; this has not been tried
  on a Mac yet. Notarizing needs an Apple Developer ID and `notarytool`; add them as secrets
  and a step before the zip is made, then Berea could replace itself in place.
- **Windows**: unsigned. A browser download shows SmartScreen; a file Berea saves itself should not, since only browsers
  mark files, but this has not been tried on Windows yet.
- **Linux**: a plain tarball. It needs GTK 3 and SQLite from the distribution.

To ship a Mac build by hand instead (for example when the `desktop` job is red), run
`tool/release.sh` on a Mac and upload both zips: `gh release upload v0.9.1
build/berea-0.9.1-macos.zip build/berea-macos.zip --clobber`. The versioned name is the one the
app looks for.

## The first time on a phone

The Berea on a phone today (0.8.0, or the hand-built 0.9.0-rc1) predates the repaired update bar,
so install the first CI release by hand: open the release page on the phone, tap
`berea-android-arm64.apk`, and allow the install. It installs over the old one (same key, higher
build number) and keeps its data. From then on the bar does it.
