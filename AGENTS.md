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

## Verification Commands

- **Static analysis**: `flutter analyze`
- **Unit & widget tests**: `flutter test`
- **Plugin JS CLI test**: `node devtools/cli/claw-test.mjs <path/to/plugin.js> <functionName> [args...]`

## Key Repo Notes

- **Source repositories**: `source_repo*.json` manifests require `schemaVersion: 1` (`lib/core/repo_manager/source_repo_model.dart`, `devtools/schemas/source_repo.schema.json`).
- **Branches / Worktrees**: App code lives on `feat/claw-media-v1`; hosted plugin sources live on the `sources` branch (`claw-player-sources` worktree).
