# Claw Media Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a cross-platform Flutter media & reader shell (iOS, macOS, Android, Android TV) powered by external `source_repo.json` plugin repositories, an embedded QuickJS sandbox, `media_kit` playback, an adaptive TV/Desktop/Mobile UI, and an in-app + CLI plugin developer toolkit.

**Architecture:** Modular Monolith under `lib/` separating `core/` (`app_config`, `network`, `plugin_engine`, `repo_manager`, `storage`), `features/` (`home`, `search`, `movie`, `reader`, `iptv`, `library`, `repositories`, `playground`), and `shared/` (`adaptive_ui`, `models`), plus `devtools/` for external plugin authors (JSON Schema, templates, Node.js CLI test runner).

**Tech Stack:** Flutter (Dart), `flutter_js` (QuickJS), `dio`, `html`, `crypto`, `encrypt`, `media_kit` (`libmpv`), `drift` (SQLite), `flutter_riverpod`, `go_router`, `flutter_dotenv`, `package_info_plus`, Node.js (for `devtools/cli`).

## Global Constraints

- Target platforms: iOS, macOS, Android, Android TV (Sony Bravia / Leanback D-pad navigation).
- App config & self-update URL comes strictly from build-time `.env` / `--dart-define` (`APP_CONFIG_URL`).
- External source repositories can come from **any** URL conforming to `source_repo.json` (`schemaVersion: 1`).
- Supported plugin `type` values: `"movie"`, `"comic"`, `"novel"`, `"iptv"`.
- Supported plugin `format` values: `"js"` (all types), `"m3u"` / `"json"` (`"iptv"` only).
- Plugin execution timeout default: `15000ms`; plugin errors must never crash the app.
- Every task must follow TDD where applicable and end with a clean commit.

---

## File Structure

- `pubspec.yaml`, `.env.example`, `android/app/src/main/AndroidManifest.xml` — Project scaffolding, dependencies, Android TV Leanback config.
- `lib/shared/models/media_models.dart` — Canonical domain models (`MediaItem`, `PagedMediaResult`, `MediaDetail`, `StreamResult`, `ChapterContent`, `IptvChannel`).
- `lib/core/app_config/app_config_model.dart` & `app_config_service.dart` — `.env` `APP_CONFIG_URL` loader, version comparison, platform download resolver.
- `lib/core/repo_manager/source_repo_model.dart` & `repo_manager_service.dart` — External `source_repo.json` parser, validator, `ETag` sync, config overrides.
- `lib/core/storage/app_database.dart` — `drift` SQLite schema (`repositories`, `plugins_cache`, `history`, `favorites`).
- `lib/core/plugin_engine/iptv_parser.dart` — `.m3u` / `.m3u8` / `.json` IPTV parser.
- `lib/core/plugin_engine/js_plugin_runtime.dart` — `flutter_js` QuickJS sandbox + `Claw` Host Bridge (`http`, `html`, `crypto`, `log`, `config`) + output schema validator.
- `lib/core/plugin_engine/plugin_repository.dart` — Unified dispatcher with fault isolation.
- `lib/shared/adaptive_ui/device_layout.dart`, `adaptive_scaffold.dart`, `tv_focus_card.dart` — Responsive Mobile/Desktop/TV shell & D-pad focus wrappers.
- `lib/features/home/`, `search/`, `repositories/`, `library/` — Core browsing, search, repo management, and history/favorites UI.
- `lib/features/movie/`, `iptv/`, `player/` — `media_kit` video & IPTV player with TV D-pad OSD.
- `lib/features/reader/` — Comic (Webtoon/Paged) and Novel (customizable typography/theme) readers.
- `lib/features/playground/` — In-app Developer Mode plugin tester, hot-reload, schema validator, and console.
- `devtools/` — `schemas/source_repo.schema.json`, `templates/*.js|m3u`, and `cli/claw-test.mjs`.

---

### Task 1: Project Scaffolding & Platform Configuration

**Files:**
- Create: `pubspec.yaml`
- Create: `.env.example`
- Modify: `android/app/src/main/AndroidManifest.xml`
- Create: `test/smoke_test.dart`

**Interfaces:**
- Produces: Configured Flutter workspace with `ios`, `macos`, `android` (including Android TV Leanback).

- [ ] **Step 1: Initialize Flutter project & create `.env.example`**

Run:
```bash
flutter create --org com.clawmedia --project-name claw_media --platforms=ios,macos,android .
```
Create `.env.example`:
```env
APP_CONFIG_URL=https://raw.githubusercontent.com/your-org/claw-app-config/main/app_config.json
```

- [ ] **Step 2: Configure `pubspec.yaml` dependencies**

Add core dependencies to `pubspec.yaml`:
```yaml
dependencies:
  flutter:
    sdk: flutter
  flutter_riverpod: ^2.6.1
  go_router: ^14.6.2
  dio: ^5.7.0
  flutter_js: ^0.8.1
  html: ^0.15.4
  crypto: ^3.0.6
  encrypt: ^5.0.3
  media_kit: ^1.1.11
  media_kit_video: ^1.2.5
  media_kit_libs_video: ^1.0.5
  drift: ^2.22.1
  sqlite3_flutter_libs: ^0.5.26
  path_provider: ^2.1.5
  path: ^1.9.0
  flutter_dotenv: ^5.2.1
  package_info_plus: ^8.1.1
  file_picker: ^8.1.4

dev_dependencies:
  flutter_test:
    sdk: flutter
  flutter_lints: ^5.0.0
  drift_dev: ^2.22.1
  build_runner: ^2.4.13
```
Run: `flutter pub get`

- [ ] **Step 3: Configure Android TV Leanback in `android/app/src/main/AndroidManifest.xml`**

Ensure `<uses-feature android:name="android.hardware.touchscreen" android:required="false"/>`, `<uses-feature android:name="android.software.leanback" android:required="false"/>`, and add `<category android:name="android.intent.category.LEANBACK_LAUNCHER"/>` inside the main `<intent-filter>`.

- [ ] **Step 4: Write & run smoke test**

Create `test/smoke_test.dart`:
```dart
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('workspace boots test runner', () {
    expect(1 + 1, 2);
  });
}
```
Run: `flutter test test/smoke_test.dart`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add .
git commit -m "chore: scaffold Flutter app with Android TV Leanback and core dependencies"
```

---

### Task 2: Canonical Domain Models & Repo Schemas

**Files:**
- Create: `lib/shared/models/media_models.dart`
- Create: `lib/core/app_config/app_config_model.dart`
- Create: `lib/core/repo_manager/source_repo_model.dart`
- Test: `test/models/schema_models_test.dart`

**Interfaces:**
- Produces: `MediaItem`, `PagedMediaResult`, `MediaDetail`, `StreamResult`, `ChapterContent`, `IptvChannel`, `AppConfig`, `SourceRepo`, `PluginManifest`, `SchemaValidationException`.

- [ ] **Step 1: Write failing tests for schema parsing and validation**

Create `test/models/schema_models_test.dart`:
```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:claw_media/core/repo_manager/source_repo_model.dart';
import 'package:claw_media/shared/models/media_models.dart';

void main() {
  test('SourceRepo.fromJson parses valid movie and m3u iptv plugins', () {
    final json = {
      'schemaVersion': 1,
      'repoId': 'community',
      'repoName': 'Community',
      'author': 'dev',
      'plugins': [
        {
          'id': 'ophim',
          'name': 'OPhim',
          'type': 'movie',
          'version': '1.0.0',
          'format': 'js',
          'entryUrl': 'https://example.com/ophim.js',
          'config': {'baseUrl': 'https://ophim1.com'},
        },
        {
          'id': 'vn-tv',
          'name': 'VN TV',
          'type': 'iptv',
          'version': '1.0.0',
          'format': 'm3u',
          'entryUrl': 'https://example.com/vn.m3u',
        },
      ],
    };

    final repo = SourceRepo.fromJson(json, sourceUrl: 'https://example.com/repo.json');
    expect(repo.plugins.length, 2);
    expect(repo.plugins.first.type, PluginType.movie);
    expect(repo.plugins.last.format, PluginFormat.m3u);
  });

  test('SourceRepo.fromJson throws SchemaValidationException on invalid plugin type', () {
    final json = {
      'schemaVersion': 1,
      'repoId': 'bad',
      'repoName': 'Bad',
      'plugins': [
        {
          'id': 'x',
          'name': 'X',
          'type': 'music',
          'version': '1.0.0',
          'format': 'js',
          'entryUrl': 'https://example.com/x.js',
        },
      ],
    };

    expect(
      () => SourceRepo.fromJson(json, sourceUrl: 'https://example.com/repo.json'),
      throwsA(isA<SchemaValidationException>()),
    );
  });

  test('StreamResult.fromJson validates non-empty streams list', () {
    expect(
      () => StreamResult.fromJson({'streams': []}),
      throwsA(isA<SchemaValidationException>()),
    );
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/models/schema_models_test.dart`
Expected: FAIL (files not found).

- [ ] **Step 3: Implement `media_models.dart`, `app_config_model.dart`, `source_repo_model.dart`**

Implement strict `fromJson` factories that throw `SchemaValidationException(String field, String message)` when required fields are missing, have wrong types, or violate enum/non-empty constraints. Include:
- `PluginType { movie, comic, novel, iptv }`
- `PluginFormat { js, m3u, json }` (reject `m3u`/`json` if `type != iptv`)
- `MediaItem`, `PagedMediaResult`, `Episode`, `EpisodeServer`, `Chapter`, `MediaDetail`, `SubtitleTrack`, `StreamSource`, `StreamResult`, `ComicImage`, `ChapterContent`, `IptvChannel`
- `AppConfig`, `AppBranding`, `AppUpdateInfo`

- [ ] **Step 4: Run tests to verify pass**

Run: `flutter test test/models/schema_models_test.dart`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add lib/shared/models/ lib/core/app_config/app_config_model.dart lib/core/repo_manager/source_repo_model.dart test/models/
git commit -m "feat: add canonical media models and repo schema validators"
```

---

### Task 3: App Config & Self-Update Service (`.env` `APP_CONFIG_URL`)

**Files:**
- Create: `lib/core/app_config/app_config_service.dart`
- Test: `test/core/app_config_service_test.dart`

**Interfaces:**
- Consumes: `AppConfig`
- Produces: `AppConfigService.fetchIfConfigured()`, `AppConfigService.isNewerVersion(String latest, String current)`, `AppConfigService.resolvePlatformDownloadUrl(AppUpdateInfo info, TargetPlatform platform, {bool isAndroidTv = false})`

- [ ] **Step 1: Write failing tests for semver comparison, platform URL selection, and silent offline fallback**

Create `test/core/app_config_service_test.dart` testing:
1. `isNewerVersion('1.2.0', '1.1.9') == true` and `isNewerVersion('1.0.0', '1.0.0') == false`.
2. `resolvePlatformDownloadUrl` returns `androidTv` when `TargetPlatform.android && isAndroidTv == true`.
3. `fetchIfConfigured` returns `null` (does not throw) when `APP_CONFIG_URL` is empty or Dio throws a network error.

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/core/app_config_service_test.dart`
Expected: FAIL

- [ ] **Step 3: Implement `AppConfigService`**

Implement `AppConfigService(Dio dio, {String? configUrl})` using `const String.fromEnvironment('APP_CONFIG_URL')` fallback to `dotenv.env['APP_CONFIG_URL']`.

- [ ] **Step 4: Run tests to verify pass**

Run: `flutter test test/core/app_config_service_test.dart`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add lib/core/app_config/ test/core/app_config_service_test.dart
git commit -m "feat: add env-driven AppConfigService with silent offline fallback"
```

---

### Task 4: Local Storage (`drift` SQLite) & Repository Manager

**Files:**
- Create: `lib/core/storage/app_database.dart`
- Create: `lib/core/repo_manager/repo_manager_service.dart`
- Test: `test/core/repo_manager_test.dart`

**Interfaces:**
- Consumes: `SourceRepo`, `PluginManifest`
- Produces: `AppDatabase` (`repositories`, `pluginsCache`, `history`, `favorites`), `RepoManagerService` (`addRepository`, `syncRepository`, `removeRepository`, `toggleRepository`, `saveConfigOverride`, `getEffectivePluginConfig`).

- [ ] **Step 1: Write failing tests for repo sync (with `ETag` 304 handling) and config override merging**

Use `drift`'s in-memory `NativeDatabase.memory()` and a mocked `Dio` adapter to test:
1. Adding a repo URL fetches `source_repo.json` and plugin scripts, storing them in `pluginsCache`.
2. Re-syncing sends `If-None-Match` with stored `ETag` and preserves cache on `304 Not Modified`.
3. `getEffectivePluginConfig` merges `manifest.config` with user overrides.

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/core/repo_manager_test.dart`
Expected: FAIL

- [ ] **Step 3: Implement `app_database.dart` (run `build_runner` if using drift codegen) and `repo_manager_service.dart`**

Run: `dart run build_runner build --delete-conflicting-outputs`

- [ ] **Step 4: Run tests to verify pass**

Run: `flutter test test/core/repo_manager_test.dart`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add lib/core/storage/ lib/core/repo_manager/ test/core/repo_manager_test.dart
git commit -m "feat: add drift SQLite storage and ETag-cached RepoManagerService"
```

---

### Task 5: Native IPTV Parser (`.m3u` / `.m3u8` / `.json`)

**Files:**
- Create: `lib/core/plugin_engine/iptv_parser.dart`
- Test: `test/core/iptv_parser_test.dart`

**Interfaces:**
- Consumes: `IptvChannel`
- Produces: `IptvParser.parseM3u(String content)` and `IptvParser.parseJson(String content)`.

- [ ] **Step 1: Write failing tests for M3U attributes, `#EXTVLCOPT` headers, and JSON format**

Test parsing `#EXTINF:-1 tvg-id="vtv1" tvg-logo="https://..." group-title="VTV",VTV1 HD`, `#EXTVLCOPT:http-user-agent=CustomUA`, `#EXTVLCOPT:http-referrer=https://ref.example`, and stream URL on the following line.

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/core/iptv_parser_test.dart`
Expected: FAIL

- [ ] **Step 3: Implement `IptvParser`**

Handle `\r\n` and `\n`, regex extraction for quoted attributes, `#EXTVLCOPT` header accumulation per entry, and JSON array/object parsing.

- [ ] **Step 4: Run tests to verify pass**

Run: `flutter test test/core/iptv_parser_test.dart`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add lib/core/plugin_engine/iptv_parser.dart test/core/iptv_parser_test.dart
git commit -m "feat: add M3U and JSON IPTV playlist parser"
```

---

### Task 6: QuickJS Plugin Engine, Host Bridge & Schema Validator

**Files:**
- Create: `lib/core/plugin_engine/js_plugin_runtime.dart`
- Create: `lib/core/plugin_engine/host_bridge.dart`
- Test: `test/core/js_plugin_runtime_test.dart`

**Interfaces:**
- Consumes: `Dio`, `package:html/parser.dart`, `crypto`, `encrypt`, `flutter_js`, `MediaModels`
- Produces: `JsPluginRuntime` with `execute({ required String script, required Map<String, dynamic> config, required String functionName, List<dynamic> args = const [], Duration timeout = const Duration(seconds: 15) })` returning `PluginCallResult<dynamic>` (`data`, `logs`, `httpTraces`, `durationMs`).

- [ ] **Step 1: Write failing tests for `Claw.html.select`, `Claw.crypto`, `Claw.http.get`, `Claw.log`, and timeout enforcement**

Write unit tests for `HostBridge` (HTML CSS selector extraction, MD5/Base64/AES-CBC decryption, mocked HTTP GET/POST trace recording) and `JsPluginRuntime` timeout cancellation.

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/core/js_plugin_runtime_test.dart`
Expected: FAIL

- [ ] **Step 3: Implement `host_bridge.dart` and `js_plugin_runtime.dart`**

Register Dart channels on `JavascriptRuntime` for `__clawHttp`, `__clawHtmlSelect`, `__clawCrypto`, `__clawLog`, and inject a thin JS bootstrap defining `globalThis.Claw = { config, http, html, crypto, log }` and wrapping `module.exports[fn](...args)` in a Promise resolved via `handlePromise` with `Future.timeout`.

- [ ] **Step 4: Run tests to verify pass**

Run: `flutter test test/core/js_plugin_runtime_test.dart`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add lib/core/plugin_engine/host_bridge.dart lib/core/plugin_engine/js_plugin_runtime.dart test/core/js_plugin_runtime_test.dart
git commit -m "feat: implement QuickJS plugin runtime and Claw Host Bridge"
```

---

### Task 7: Unified `PluginRepository` Dispatcher & Fault Isolation

**Files:**
- Create: `lib/core/plugin_engine/plugin_repository.dart`
- Test: `test/core/plugin_repository_test.dart`

**Interfaces:**
- Consumes: `JsPluginRuntime`, `IptvParser`, `RepoManagerService`, `MediaModels`
- Produces: `PluginRepository` (`getHome`, `search`, `getDetail`, `getStream`, `getChapter`, `getChannels`), `PluginExecutionException`.

- [ ] **Step 1: Write failing tests for dispatching Movie/Comic/Novel/IPTV and wrapping runtime/schema errors into `PluginExecutionException`**
- [ ] **Step 2: Run test to verify it fails** (`flutter test test/core/plugin_repository_test.dart`)
- [ ] **Step 3: Implement `PluginRepository`** — dispatches to `JsPluginRuntime` or `IptvParser`, validates JSON with `MediaModels` factories, and catches JS/timeout/schema errors into `PluginExecutionException`.
- [ ] **Step 4: Run tests to verify pass**
- [ ] **Step 5: Commit**

```bash
git add lib/core/plugin_engine/plugin_repository.dart test/core/plugin_repository_test.dart
git commit -m "feat: add unified PluginRepository dispatcher with fault isolation"
```

---

### Task 8: Adaptive UI Shell & Android TV D-Pad Navigation

**Files:**
- Create: `lib/shared/adaptive_ui/device_layout.dart`
- Create: `lib/shared/adaptive_ui/adaptive_scaffold.dart`
- Create: `lib/shared/adaptive_ui/tv_focus_card.dart`
- Test: `test/ui/adaptive_tv_focus_test.dart`

**Interfaces:**
- Produces: `DeviceLayoutMode { mobile, desktop, tv }`, `AdaptiveScaffold`, `TvFocusCard` (with focus ring, scale, `LogicalKeyboardKey.select`/`enter` activation).

- [ ] **Step 1: Write failing widget test for D-pad arrow key navigation between `TvFocusCard`s and `NavigationRail`/`BottomNavigationBar` switching**
- [ ] **Step 2: Run test to verify it fails** (`flutter test test/ui/adaptive_tv_focus_test.dart`)
- [ ] **Step 3: Implement `device_layout.dart`, `adaptive_scaffold.dart`, `tv_focus_card.dart`**
- [ ] **Step 4: Run tests to verify pass**
- [ ] **Step 5: Commit**

```bash
git add lib/shared/adaptive_ui/ test/ui/adaptive_tv_focus_test.dart
git commit -m "feat: add adaptive Mobile/Desktop/TV shell and D-pad focus cards"
```

---

### Task 9: Home, Search, Repositories & Library Screens

**Files:**
- Create: `lib/features/home/home_screen.dart`
- Create: `lib/features/search/search_screen.dart`
- Create: `lib/features/repositories/repositories_screen.dart`
- Create: `lib/features/library/library_screen.dart`
- Create: `lib/app/router.dart` & `lib/main.dart`
- Test: `test/ui/repositories_screen_test.dart`

**Interfaces:**
- Consumes: `PluginRepository`, `RepoManagerService`, `AppDatabase`, `AdaptiveScaffold`, `TvFocusCard`
- Produces: Full navigation graph (`go_router`) connecting Home, Search, Library, Repositories, Movie/Reader/IPTV, and Playground.

- [ ] **Step 1: Write failing widget test for adding a `source_repo.json` URL in `RepositoriesScreen`**
- [ ] **Step 2: Run test to verify it fails** (`flutter test test/ui/repositories_screen_test.dart`)
- [ ] **Step 3: Implement `home_screen.dart`, `search_screen.dart`, `repositories_screen.dart`, `library_screen.dart`, `router.dart`, `main.dart`**
- [ ] **Step 4: Run tests to verify pass**
- [ ] **Step 5: Commit**

```bash
git add lib/features/home/ lib/features/search/ lib/features/repositories/ lib/features/library/ lib/app/ lib/main.dart test/ui/repositories_screen_test.dart
git commit -m "feat: add Home, Search, Repositories, and Library screens with router"
```

---

### Task 10: Movie & IPTV Player (`media_kit`) + TV D-Pad OSD

**Files:**
- Create: `lib/features/movie/movie_detail_screen.dart`
- Create: `lib/features/iptv/iptv_screen.dart`
- Create: `lib/features/player/video_player_screen.dart`
- Test: `test/ui/movie_detail_test.dart`

**Interfaces:**
- Consumes: `PluginRepository`, `AppDatabase` (history resume position), `media_kit`, `TvFocusCard`
- Produces: `MovieDetailScreen`, `IptvScreen`, `VideoPlayerScreen` (custom HTTP headers, subtitle tracks, quality/server switcher, TV D-pad OSD).

- [ ] **Step 1: Write failing widget test for `MovieDetailScreen` rendering servers, episodes, and error retry state**
- [ ] **Step 2: Run test to verify it fails** (`flutter test test/ui/movie_detail_test.dart`)
- [ ] **Step 3: Implement `movie_detail_screen.dart`, `iptv_screen.dart`, `video_player_screen.dart`**
- [ ] **Step 4: Run tests to verify pass**
- [ ] **Step 5: Commit**

```bash
git add lib/features/movie/ lib/features/iptv/ lib/features/player/ test/ui/movie_detail_test.dart
git commit -m "feat: add Movie detail, IPTV channel browser, and media_kit player with TV OSD"
```

---

### Task 11: Comic & Novel Reader

**Files:**
- Create: `lib/features/reader/media_reader_detail_screen.dart`
- Create: `lib/features/reader/comic_reader_screen.dart`
- Create: `lib/features/reader/novel_reader_screen.dart`
- Test: `test/ui/reader_screens_test.dart`

**Interfaces:**
- Consumes: `PluginRepository`, `AppDatabase` (chapter progress), `ChapterContent`
- Produces: `MediaReaderDetailScreen`, `ComicReaderScreen` (Webtoon vertical + Paged horizontal, zoom, preload), `NovelReaderScreen` (font size, family, Light/Dark/Sepia theme).

- [ ] **Step 1: Write failing widget tests for Comic mode toggle (Webtoon/Paged) and Novel theme/font-size controls**
- [ ] **Step 2: Run test to verify it fails** (`flutter test test/ui/reader_screens_test.dart`)
- [ ] **Step 3: Implement `media_reader_detail_screen.dart`, `comic_reader_screen.dart`, `novel_reader_screen.dart`**
- [ ] **Step 4: Run tests to verify pass**
- [ ] **Step 5: Commit**

```bash
git add lib/features/reader/ test/ui/reader_screens_test.dart
git commit -m "feat: add Comic (Webtoon/Paged) and Novel readers"
```

---

### Task 12: In-App Plugin Playground (Developer Mode)

**Files:**
- Create: `lib/features/playground/playground_screen.dart`
- Test: `test/ui/playground_screen_test.dart`

**Interfaces:**
- Consumes: `JsPluginRuntime`, `PluginRepository`, `file_picker`
- Produces: `PlaygroundScreen` with local file / URL loader, Hot Reload, per-function test buttons, Schema Validator error/pass banner, and live `Claw.log` + HTTP trace panel.

- [ ] **Step 1: Write failing widget test for running a plugin function in `PlaygroundScreen` and displaying schema validation feedback + logs**
- [ ] **Step 2: Run test to verify it fails** (`flutter test test/ui/playground_screen_test.dart`)
- [ ] **Step 3: Implement `playground_screen.dart`**
- [ ] **Step 4: Run tests to verify pass**
- [ ] **Step 5: Commit**

```bash
git add lib/features/playground/ test/ui/playground_screen_test.dart
git commit -m "feat: add in-app Plugin Playground with hot reload and schema validator"
```

---

### Task 13: External Developer Kit (Templates, JSON Schema & Node.js CLI Runner)

**Files:**
- Create: `devtools/schemas/source_repo.schema.json`
- Create: `devtools/templates/movie_template.js`
- Create: `devtools/templates/comic_template.js`
- Create: `devtools/templates/novel_template.js`
- Create: `devtools/templates/iptv_template.m3u`
- Create: `devtools/cli/claw-test.mjs`
- Test: `devtools/cli/claw-test.test.mjs`

**Interfaces:**
- Produces: Standalone Node.js v22+ CLI (`node devtools/cli/claw-test.mjs <plugin.js> <fn> [args...]`) that injects `globalThis.Claw` (`http`, `html`, `crypto`, `log`, `config`) and validates output against the exact same schema rules as the Flutter app.

- [ ] **Step 1: Write failing Node.js test (`devtools/cli/claw-test.test.mjs`) running `movie_template.js` `getHome` through `claw-test.mjs`**

Run: `node --test devtools/cli/claw-test.test.mjs`
Expected: FAIL (files not found).

- [ ] **Step 2: Create `source_repo.schema.json`, all 4 templates, and `devtools/cli/claw-test.mjs`**
- [ ] **Step 3: Run Node.js test to verify pass**

Run: `node --test devtools/cli/claw-test.test.mjs`
Expected: PASS

- [ ] **Step 4: Commit**

```bash
git add devtools/
git commit -m "feat: add external plugin developer kit, templates, JSON schema, and CLI runner"
```

---

## Self-Review Checklist

1. **Spec coverage:**
   - App Config from `.env` (`APP_CONFIG_URL`) + platform update check → Task 3.
   - Any external `source_repo.json` URL + ETag caching + config overrides → Task 2, Task 4, Task 9.
   - QuickJS sandbox + `Claw` Host Bridge (`http`, `html`, `crypto`, `log`, `config`) + timeout → Task 6.
   - Native IPTV `.m3u`/`.json` parser → Task 5.
   - Adaptive UI (Mobile/Desktop/Sony Android TV Leanback + D-pad focus) → Task 1, Task 8.
   - `media_kit` Video/IPTV player + TV OSD → Task 10.
   - Comic (Webtoon/Paged) & Novel readers → Task 11.
   - In-app Playground + external CLI test runner & templates → Task 12, Task 13.
2. **Placeholder scan:** No `TBD`/`TODO` or vague steps; every task lists exact files, interfaces, test commands, and commit messages.
3. **Type consistency:** `PluginType`, `PluginFormat`, `SourceRepo`, `PluginManifest`, `MediaModels`, `JsPluginRuntime`, `PluginRepository`, `AppConfigService`, `RepoManagerService`, `AppDatabase` match across all tasks.
