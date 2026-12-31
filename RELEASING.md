# Releasing

This app ships **signed APKs** to GitHub Releases automatically via the
[`Release`](.github/workflows/release.yml) workflow.

## Cut a release

1. Bump the version in `pubspec.yaml` (e.g. `version: 1.3.0+6`), describe the
   release as the newest section of `assets/whats_new.md` with the same words in
   the fastlane changelog, and commit it (via a PR, since `main` is protected).
2. Create and push a matching tag:

   ```sh
   git tag v1.3.0
   git push origin v1.3.0
   ```

3. The workflow builds signed APKs, checks their permissions and publishes a
   **GitHub Release** for the tag, with that section as its "What's new".

You can also run it manually: **Actions → Release → Run workflow** (with an
optional version label).

## Release files

| File | What it is for |
| --- | --- |
| `dosewise-<tag>-arm64-v8a.apk` | Most phones |
| `dosewise-<tag>-armeabi-v7a.apk` | Older 32-bit phones |
| `dosewise-<tag>-universal.apk` | Any of the above, if unsure |
| `dosewise-<tag>-x86_64.apk` | Emulators and x86 devices |
| `dosewise-<tag>-store.apk` | The build without the in-app updater |
| `dosewise-<tag>-update-arm64.apk` | Downloaded by the in-app updater |
| `dosewise-<tag>-update-arm32.apk` | Downloaded by the in-app updater |

The `update` files are byte-identical copies of the two arm APKs, so that
per-file download counts tell updates from new installs.
`.github/scripts/verify-apk-permissions.sh` fails the build when an APK asks for
shared storage or media access.

## Signing

Release builds are signed with the shared Secure Suite keystore, stored as
**encrypted repository secrets** (never in the repo, never printed in logs):

| Secret | Purpose |
| --- | --- |
| `KEYSTORE_BASE64` | The base64-encoded release keystore |
| `KEYSTORE_PASSWORD` | Keystore password |
| `KEY_PASSWORD` | Key password |
| `KEY_ALIAS` | Key alias |

At build time the workflow decodes the keystore, writes `android/key.properties`,
builds, and then deletes both. Locally, `flutter build apk --release` falls back
to debug signing unless you create your own `android/key.properties`.

> ⚠️ Keep the keystore and its password backed up somewhere safe. Losing them
> means you can never ship an update that installs over an existing release build.

## Versioning

Tags are `vMAJOR.MINOR.PATCH` and should match the `version:` in `pubspec.yaml`.

## Store builds (F-Droid / IzzyOnDroid)

Store builds pass `--dart-define=OFFLYNE_STORE=fdroid`. That removes the
**Check for updates** Settings row, the home update banner and all automatic
update requests (see `lib/src/core/store_build.dart`); the stores handle
updates. A build without the flag is the GitHub build and keeps the in-app updater.

- The [`Release`](.github/workflows/release.yml) workflow also builds a universal
  store APK and attaches it to the GitHub Release as `dosewise-<tag>-store.apk`. That is the
  asset IzzyOnDroid picks up.
- CI runs `test/store_build_test.dart` both with and without the flag.
- F-Droid builds from source at the release tag with the same flag; its metadata
  draft is kept outside the repo (submitted to `fdroiddata`).
- Listing text, icon, feature graphic, screenshots and per-release changelogs are
  in `fastlane/metadata/android/en-US/`. Each release needs a
  `changelogs/<versionCode>.txt` (the `+N` in `pubspec.yaml`), at most 500 bytes.
