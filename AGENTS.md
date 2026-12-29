# Claw Media (`claw_media`) — Agent Instructions

## Release & Version Naming Convention

When bumping versions or building release artifacts, **always** follow these rules:

1. **Version Sync**:
   - Update `version: <X.Y.Z>+<build>` in `pubspec.yaml`.
   - Keep the fallback `currentVersion = '<X.Y.Z>'` in `lib/app/providers.dart` (`appUpdateCheckProvider`) in sync with `pubspec.yaml`.

2. **Rename Release Artifacts by Version (Universal + Split-per-ABI)**:
   - Never leave or upload release binaries with generic names like `app-release.apk`.
   - Always build **both** the universal APK (for backward compatibility with `<= v1.0.20` and manual installs) and split-per-ABI APKs (`arm64-v8a`, `armeabi-v7a`), then copy/rename all 3 using `<X.Y.Z>` from `pubspec.yaml`:
     - Universal: `build/app/outputs/flutter-apk/app-release.apk` → `build/app/outputs/flutter-apk/claw-media-v<X.Y.Z>.apk`
     - `arm64-v8a`: `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk` → `build/app/outputs/flutter-apk/claw-media-v<X.Y.Z>-arm64-v8a.apk`
     - `armeabi-v7a`: `build/app/outputs/flutter-apk/app-armeabi-v7a-release.apk` → `build/app/outputs/flutter-apk/claw-media-v<X.Y.Z>-armeabi-v7a.apk`
   - When creating a GitHub Release via `gh`, use tag `v<X.Y.Z>` and attach all 3 versioned filenames:
     ```bash
     VERSION=$(grep '^version:' pubspec.yaml | awk '{print $2}' | cut -d'+' -f1)
     flutter build apk --release
     cp build/app/outputs/flutter-apk/app-release.apk "build/app/outputs/flutter-apk/claw-media-v${VERSION}.apk"
     flutter build apk --release --split-per-abi
     cp build/app/outputs/flutter-apk/app-arm64-v8a-release.apk "build/app/outputs/flutter-apk/claw-media-v${VERSION}-arm64-v8a.apk"
     cp build/app/outputs/flutter-apk/app-armeabi-v7a-release.apk "build/app/outputs/flutter-apk/claw-media-v${VERSION}-armeabi-v7a.apk"
     gh release create "v${VERSION}" \
       "build/app/outputs/flutter-apk/claw-media-v${VERSION}.apk" \
       "build/app/outputs/flutter-apk/claw-media-v${VERSION}-arm64-v8a.apk" \
       "build/app/outputs/flutter-apk/claw-media-v${VERSION}-armeabi-v7a.apk" \
       --title "Claw Media v${VERSION}"
     ```

## Version Update & `app_config.json` Management

- **`app_config.json` location**: Keep `app_config.json` on the app development branch (`feat/claw-media-v1`), **not** on the `sources` branch (`sources` is strictly for hosted media plugins/manifests).
- **Default config URL**: `defaultAppConfigUrl` in `lib/app/providers.dart` points to `https://raw.githubusercontent.com/transonnd1511-cloud/claw-player/feat/claw-media-v1/app_config.json` (overridable via `--dart-define=APP_CONFIG_URL=...` or `.env`).
- **Never advertise an unreleased version**: `appUpdate.latestVersion` in `app_config.json` must **only** be updated **after** the corresponding `v<X.Y.Z>` GitHub Release and all 3 versioned APK assets are published.
- **Release workflow order**:
  1. Bump `pubspec.yaml` (`version: <X.Y.Z>+<build>`) and `fallbackAppVersion` in `lib/app/providers.dart`, then commit & push.
  2. Build and rename all 3 APKs (`claw-media-v<X.Y.Z>.apk`, `claw-media-v<X.Y.Z>-arm64-v8a.apk`, `claw-media-v<X.Y.Z>-armeabi-v7a.apk`).
  3. Publish GitHub Release `v<X.Y.Z>` with all 3 APKs attached.
  4. Update `app_config.json` (`latestVersion`, `changelog`, and all 6 `downloads` keys: `android`, `androidTv` pointing to universal APK; `android_arm64-v8a`, `androidTv_arm64-v8a` pointing to `arm64-v8a` APK; `android_armeabi-v7a`, `androidTv_armeabi-v7a` pointing to `armeabi-v7a` APK) and push to `feat/claw-media-v1`.
- **Rollback rule**: If a release is deleted or version is reverted, always revert `app_config.json` (`latestVersion` and `downloads`) to match the actual latest published version.

## Verification Commands

- **Static analysis**: `flutter analyze`
- **Unit & widget tests**: `flutter test`
- **Plugin JS CLI test**: `node devtools/cli/claw-test.mjs <path/to/plugin.js> <functionName> [args...]`

## Key Repo Notes

- **Source repositories**: `source_repo*.json` manifests require `schemaVersion: 1` (`lib/core/repo_manager/source_repo_model.dart`, `devtools/schemas/source_repo.schema.json`).
- **Branches / Worktrees**: App code lives on `feat/claw-media-v1`; hosted plugin sources live on the `sources` branch (`claw-player-sources` worktree).

## Android Build & Signing Parameters

- **Application ID / Namespace**: `com.clawmedia.claw_media` (`android/app/build.gradle.kts`)
- **Toolchain & SDK**:
  - Flutter `3.50.1` (stable) / Dart `3.14.0`
  - `compileSdk`, `minSdk`, `targetSdk`, `ndkVersion`: `flutter.*` defaults
  - Java / Kotlin JVM target: `JavaVersion.VERSION_17` / `JvmTarget.JVM_17`
- **Release ABI Filters**: `arm64-v8a`, `armeabi-v7a` (`x86_64` excluded)
- **Build Command**: `flutter build apk --release`
- **Signing Keystore (CRITICAL)**:
  - `android/app/build.gradle.kts` currently signs `release` with `signingConfigs.getByName("debug")` (`~/.android/debug.keystore`, alias `androiddebugkey`).
  - Published APKs (through `v1.0.12`) are signed with the canonical build machine's debug keystore:
    - **SHA-1**: `7D:44:94:27:10:39:31:A0:39:CA:A3:7A:84:36:20:30:CE:1C:2A:C4`
    - **SHA-256**: `F4:B2:3D:06:EA:F2:B5:41:63:F8:CA:F3:A0:30:78:9A:96:21:23:07:65:B6:2D:6B:8B:80:79:2D:4F:5D:E5:8F`
  - **Rule for AI Agents**: Every machine generates a different `~/.android/debug.keystore`. **Never** build and publish a GitHub Release APK from a different machine without verifying the signing fingerprint matches the SHA-1/SHA-256 above — otherwise in-app updates will fail with a signature mismatch (`INSTALL_FAILED_UPDATE_INCOMPATIBLE`).
