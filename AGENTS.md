# Claw Media (`claw_media`) — Agent Instructions

## Release & Version Naming Convention

When bumping versions or building release artifacts, **always** follow these rules:

1. **Version Sync**:
   - Update `version: <X.Y.Z>+<build>` in `pubspec.yaml`.
   - Keep the fallback `currentVersion = '<X.Y.Z>'` in `lib/app/providers.dart` (`appUpdateCheckProvider`) in sync with `pubspec.yaml`.

2. **Rename Release Artifacts by Version**:
   - Never leave or upload release binaries with generic names like `app-release.apk`.
   - After running `flutter build apk --release`, copy/rename the APK using the `<X.Y.Z>` version from `pubspec.yaml`:
     - Source: `build/app/outputs/flutter-apk/app-release.apk`
     - Renamed artifact: `build/app/outputs/flutter-apk/claw-media-v<X.Y.Z>.apk` (e.g. `claw-media-v1.0.1.apk`).
   - When creating a GitHub Release via `gh`, use tag `v<X.Y.Z>` and attach the versioned filename:
     ```bash
     VERSION=$(grep '^version:' pubspec.yaml | awk '{print $2}' | cut -d'+' -f1)
     cp build/app/outputs/flutter-apk/app-release.apk "build/app/outputs/flutter-apk/claw-media-v${VERSION}.apk"
     gh release create "v${VERSION}" "build/app/outputs/flutter-apk/claw-media-v${VERSION}.apk" \
       --title "Claw Media v${VERSION}"
     ```

## Version Update & `app_config.json` Management

- **`app_config.json` location**: Keep `app_config.json` on the app development branch (`feat/claw-media-v1`), **not** on the `sources` branch (`sources` is strictly for hosted media plugins/manifests).
- **Default config URL**: `defaultAppConfigUrl` in `lib/app/providers.dart` points to `https://raw.githubusercontent.com/transonnd1511-cloud/claw-player/feat/claw-media-v1/app_config.json` (overridable via `--dart-define=APP_CONFIG_URL=...` or `.env`).
- **Never advertise an unreleased version**: `appUpdate.latestVersion` in `app_config.json` must **only** be updated **after** the corresponding `v<X.Y.Z>` GitHub Release and `claw-media-v<X.Y.Z>.apk` asset are published.
- **Release workflow order**:
  1. Bump `pubspec.yaml` (`version: <X.Y.Z>+<build>`) and `currentVersion` fallback in `lib/app/providers.dart`, then commit & push.
  2. Build and rename the APK to `build/app/outputs/flutter-apk/claw-media-v<X.Y.Z>.apk`.
  3. Publish GitHub Release `v<X.Y.Z>` with `claw-media-v<X.Y.Z>.apk` attached.
  4. Update `app_config.json` (`latestVersion`, `changelog`, `downloads.android` / `downloads.androidTv` pointing to the published release asset URL) and push to `feat/claw-media-v1`.
- **Rollback rule**: If a release is deleted or version is reverted, always revert `app_config.json` (`latestVersion` and `downloads`) to match the actual latest published version.

## Verification Commands

- **Static analysis**: `flutter analyze`
- **Unit & widget tests**: `flutter test`
- **Plugin JS CLI test**: `node devtools/cli/claw-test.mjs <path/to/plugin.js> <functionName> [args...]`

## Key Repo Notes

- **Source repositories**: `source_repo*.json` manifests require `schemaVersion: 1` (`lib/core/repo_manager/source_repo_model.dart`, `devtools/schemas/source_repo.schema.json`).
- **Branches / Worktrees**: App code lives on `feat/claw-media-v1`; hosted plugin sources live on the `sources` branch (`claw-player-sources` worktree).
