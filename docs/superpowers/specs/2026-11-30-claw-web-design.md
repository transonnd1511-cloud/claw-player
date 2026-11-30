# Claw Media — Cross-Platform Plugin-Based Media & Reader App Design

**Date:** 2026-11-30  
**Target Platforms:** iOS, macOS, Android, Android TV (e.g., Sony Bravia Smart TV)  
**Framework:** Flutter (single codebase, adaptive Mobile / Desktop / TV UI)

---

## 1. Overview & Goals

Claw Media is a clean, extensible client shell that lets external developers/users plug in custom crawl/streaming sources for **Movies**, **Comics/Novels**, and **IPTV** without modifying or rebuilding the app.

Key separation of responsibilities:
1. **App Config & Self-Update (Developer-managed):** Configured via build-time `.env` / `--dart-define` (`APP_CONFIG_URL` pointing to the developer's private/public Git repo). Handles app version update checks per platform, default branding assets, and global app settings.
2. **External Source Repositories (User-managed):** Users can add **any** valid URL (GitHub raw, Gist, GitLab, personal server) that conforms to the `source_repo.json` schema. Each repository distributes plugin metadata, icons, custom default configs, and plugin scripts (`.js`, `.m3u`, `.json`).
3. **In-App Developer Toolkit:** Built-in Plugin Playground with local/URL hot-reload, step-by-step function runner, automatic schema validation, and live console/network logs so plugin authors can verify their work immediately.

---

## 2. System Architecture

The Flutter application follows a **Modular Monolith** layout under `lib/`:

```text
lib/
├── core/
│   ├── app_config/        # Reads .env APP_CONFIG_URL, checks appUpdate per platform
│   ├── network/           # Shared Dio HTTP client, custom headers, User-Agent, caching
│   ├── plugin_engine/     # QuickJS runtime (flutter_js), Host Bridge, M3U/JSON IPTV parser, Schema Validator
│   ├── repo_manager/      # External source_repo.json fetcher, ETag cache, multi-repo management
│   └── storage/           # SQLite (drift) for repos, plugin cache, history, favorites, config overrides
├── features/
│   ├── home/              # Unified home feed, content-type tabs (Movie / Comic / Novel / IPTV), source switcher
│   ├── search/            # Search within active plugin or across enabled plugins of a type
│   ├── movie/             # Movie detail, server/episode selector, media_kit video player
│   ├── reader/            # Comic/Novel detail, chapter list, Webtoon/Paged image reader & customizable text reader
│   ├── iptv/              # Channel groups, EPG metadata, quick channel-switch player (media_kit)
│   ├── library/           # Watch/read history (resume position) and favorites
│   ├── repositories/      # Add/remove/toggle/refresh external Source Repo URLs, plugin config overrides
│   └── playground/        # Developer Mode: local/URL hot reload, function tester, schema validator, console
└── shared/
    ├── adaptive_ui/       # Responsive breakpoints, TV detection (Leanback), D-pad Focus/Shortcut wrappers
    └── models/            # Canonical domain models (MediaItem, MediaDetail, StreamResult, ChapterContent, Channel)
```

### Data Flow
1. **Startup:** `app_config` reads `APP_CONFIG_URL` from `.env`/`--dart-define` silently in the background. If `latestVersion > currentVersion`, a non-blocking update banner/dialog appears with the platform-specific download link. Offline/timeout failures are ignored silently.
2. **Source Sync:** `repo_manager` fetches each enabled external `source_repo.json` (using `ETag` / `If-None-Match` when supported) and caches both the manifest and plugin scripts locally in SQLite/app files.
3. **Content Execution:** Feature modules call a unified `PluginRepository` which dispatches to either the **QuickJS Sandbox** (`.js` plugins) or the **Native IPTV Parser** (`.m3u` / `.json`). Results are validated against canonical models before reaching the UI.

---

## 3. Remote Configuration Schemas

### 3.1 App Config (`app_config.json` — from `.env` `APP_CONFIG_URL`)
```json
{
  "schemaVersion": 1,
  "branding": {
    "appName": "Claw Media",
    "logoUrl": "https://raw.githubusercontent.com/.../logo.png",
    "accentColor": "#E50914"
  },
  "appUpdate": {
    "latestVersion": "1.2.0",
    "minSupportedVersion": "1.0.0",
    "changelog": "Improved Android TV D-pad focus and HLS buffering.",
    "downloads": {
      "android": "https://github.com/.../app-android.apk",
      "androidTv": "https://github.com/.../app-tv.apk",
      "macos": "https://github.com/.../app-macos.dmg",
      "ios": "https://apps.apple.com/..."
    }
  }
}
```

### 3.2 External Source Repository (`source_repo.json` — any user-provided URL)
```json
{
  "schemaVersion": 1,
  "repoId": "community-vn-sources",
  "repoName": "Community Sources",
  "author": "dev-name",
  "plugins": [
    {
      "id": "ophim-movie",
      "name": "OPhim",
      "type": "movie",
      "version": "1.0.3",
      "iconUrl": "https://raw.githubusercontent.com/.../icons/ophim.png",
      "format": "js",
      "entryUrl": "https://raw.githubusercontent.com/.../plugins/ophim.js",
      "config": {
        "baseUrl": "https://ophim1.com",
        "timeoutMs": 10000
      }
    },
    {
      "id": "vn-iptv",
      "name": "VN Channels",
      "type": "iptv",
      "version": "1.0.0",
      "iconUrl": "https://raw.githubusercontent.com/.../icons/iptv.png",
      "format": "m3u",
      "entryUrl": "https://raw.githubusercontent.com/.../plugins/vn.m3u"
    }
  ]
}
```
Supported `type` values: `"movie"`, `"comic"`, `"novel"`, `"iptv"`.  
Supported `format` values: `"js"` (all types), `"m3u"` / `"json"` (`"iptv"` only).

---

## 4. Plugin Engine & Host Bridge API

### 4.1 Execution Sandbox
- **Runtime:** Embedded QuickJS via `flutter_js` (works consistently on iOS, macOS, Android, Android TV).
- **Isolation & Limits:** Each plugin runs in an isolated JS context with a configurable execution timeout (default `15000ms`) so faulty scripts cannot freeze or crash the app.
- **Configuration Injection:** Effective plugin config (`source_repo.json` defaults merged with user overrides) is injected as `Claw.config`.

### 4.2 Host Bridge API (`globalThis.Claw`)
Plugins have access to native-backed helpers without needing external npm packages:
- `Claw.http.get(url, headers?)` / `Claw.http.post(url, body?, headers?)` → `Promise<{ status, headers, body }>` (executed via Dart `Dio`, bypassing browser CORS).
- `Claw.html.select(html, cssSelector)` / `Claw.html.selectFirst(html, cssSelector)` → `Array<{ text, html, attrs }>` (powered by Dart `html` parser).
- `Claw.crypto.md5(str)`, `Claw.crypto.base64Encode(str)`, `Claw.crypto.base64Decode(str)`, `Claw.crypto.aesDecrypt(cipherText, key, iv, mode?)`.
- `Claw.log(level, message)` → Streams logs to the in-app Plugin Playground console.

### 4.3 Standard Plugin Exports (`module.exports` / `exports`)
- **`movie`**:
  - `getHome(page)` → `{ items: MediaItem[], hasNext: boolean }`
  - `search(query, page)` → `{ items: MediaItem[], hasNext: boolean }`
  - `getDetail(id)` → `{ id, title, posterUrl, description, tags, servers: [{ name, episodes: [{ id, name }] }] }`
  - `getStream(episodeId)` → `{ streams: [{ url, quality, headers?, subtitles?: [{ url, label, lang }] }] }`
- **`comic` / `novel`**:
  - `getHome(page)`, `search(query, page)` → `{ items: MediaItem[], hasNext: boolean }`
  - `getDetail(id)` → `{ id, title, posterUrl, author, description, tags, chapters: [{ id, name, updatedAt? }] }`
  - `getChapter(chapterId)` → `{ type: "comic", images: [{ url, headers? }] }` or `{ type: "novel", content: string, isHtml: boolean }`
- **`iptv` (`format: "js"`)**:
  - `getChannels()` → `{ channels: [{ id, name, group, logoUrl?, streamUrl, headers?, epgUrl? }] }`

---

## 5. Developer Experience & Plugin Verification

To ensure external developers can verify their plugins accurately before publishing:
1. **In-App Plugin Playground (Developer Mode):**
   - **Local / URL Hot Reload:** Load a `.js` file from local disk (macOS/Android/iOS) or raw URL and re-run with a single **Reload** button.
   - **Per-Function Test Runner:** Dedicated triggers for `getHome`, `search(query)`, `getDetail(id)`, `getStream(epId)`, `getChapter(chapId)`, and `getChannels()`.
   - **Automatic Schema Validator:** Validates returned objects against the expected Dart schema and pinpoints missing fields, wrong types, or empty arrays with actionable error messages.
   - **Live Console & HTTP Inspector:** Displays `Claw.log` output, execution duration (ms), and HTTP request status/errors.
2. **Local CLI Test Harness & Templates:**
   - Provide sample templates (`movie_template.js`, `comic_template.js`, `novel_template.js`, `iptv_template.m3u`), JSON Schema (`source_repo.schema.json`) for editor autocomplete, and a lightweight Node.js/QuickJS test runner mocking the `Claw` Host Bridge for rapid terminal testing.

---

## 6. Adaptive UI/UX & Players

### 6.1 Platform-Adaptive Navigation (`shared/adaptive_ui`)
- **Mobile (iOS / Android):** Bottom navigation bar (`Home`, `Search`, `Library`, `Sources/Settings`), content-type filter pills, and quick source switcher sheet.
- **Desktop / Tablet (macOS / iPad):** Collapsible left `NavigationRail`, multi-column grid, keyboard shortcuts.
- **Smart TV (Sony Android TV):**
  - Automatically detects `AndroidUiMode.typeTelevision` (Leanback) to activate **TV Mode**.
  - Left navigation rail + large poster cards with clear high-contrast focus rings and scale animation.
  - All interactive widgets, search inputs, and player OSD controls are wrapped in explicit `Focus` / `Shortcuts` / `Actions` handlers for reliable D-pad (`Up/Down/Left/Right/Select/Back`) traversal with zero focus traps.
  - Android TV manifest includes `LEANBACK_LAUNCHER` intent filter and `touchscreen` `required="false"`.

### 6.2 Players & Readers
- **Video & IPTV Player (`media_kit` / `libmpv`):** Supports HLS (`.m3u8`), MP4, MKV, embedded/external subtitles, custom HTTP `headers` (`Referer`, `User-Agent`) per stream, quality/server switching, and TV D-pad OSD (OK for controls, Left/Right seek, Up/Down channel/episode switch).
- **Comic Reader:** Vertical Webtoon scroll mode and horizontal paged mode, pinch/double-tap zoom, next-chapter image preloading.
- **Novel Reader:** Configurable font family, font size, line height, Light/Dark/Sepia themes, and automatic scroll/chapter progress persistence.

---

## 7. Local Storage, Error Handling & Testing

### 7.1 Local Storage (`drift` / SQLite)
- `repositories`: Added external repo URLs, ETag, last sync timestamp, enabled flag.
- `plugins_cache`: Cached plugin metadata, local JS/M3U payload, version, and user config overrides.
- `history`: `(pluginId, itemId, title, posterUrl, lastEpisodeOrChapterId, positionSeconds, updatedAt)`.
- `favorites`: `(pluginId, itemId, type, title, posterUrl, addedAt)`.

### 7.2 Error Handling
- **Fault Isolation:** Syntax/runtime errors in a plugin never crash the app; the UI shows a clear error state with **Retry** and **Open in Playground** actions.
- **Timeouts & Cancellation:** All `Claw.http` calls and QuickJS evaluations enforce timeouts and cancel cleanly on navigation away.

### 7.3 Testing Strategy
- **Unit Tests:** Schema validators (`app_config.json`, `source_repo.json`), M3U parser, QuickJS Host Bridge (`http`, `html.select`, `crypto`, timeout enforcement).
- **Widget & TV Focus Tests:** Responsive layout switching and simulated D-pad key event traversal across Home, Detail, and Player OSD.
- **Integration Tests:** End-to-end plugin execution tests using sample plugins against a local mock HTTP server.
