# Claw Media — Plugin Developer Kit (`devtools/`)

Bộ công cụ hỗ trợ viết, kiểm thử và validate plugin nguồn (**Movie**, **Comic**, **Novel**, **IPTV**) cho Claw Media.

## Cấu trúc thư mục
- `schemas/source_repo.schema.json` — JSON Schema cho `source_repo.json` (hỗ trợ autocomplete & kiểm lỗi trên VS Code).
- `templates/` — Bộ plugin mẫu cho cả 4 loại: `movie_template.js`, `comic_template.js`, `novel_template.js`, `iptv_template.m3u`.
- `cli/claw-test.mjs` — Node.js CLI runner giả lập `Claw` Host Bridge (`http`, `html`, `crypto`, `log`, `config`) và kiểm tra schema đầu ra giống hệt runtime QuickJS trong app.

---

## 1. Chạy CLI Test Runner
Yêu cầu **Node.js v22+**:

```bash
node devtools/cli/claw-test.mjs <path/to/plugin.js> <functionName> [args...] [--config path/to/config.json]
```

Ví dụ:
```bash
node devtools/cli/claw-test.mjs devtools/templates/movie_template.js getHome 1
node devtools/cli/claw-test.mjs devtools/templates/movie_template.js search "avatar" 1
node devtools/cli/claw-test.mjs devtools/templates/comic_template.js getChapter "chap-1"
```

Chạy bộ test nội bộ của CLI:
```bash
node --test devtools/cli/claw-test.test.mjs
```

---

## 2. Host Bridge API (`globalThis.Claw`)
- `Claw.config` — Object config từ `source_repo.json` (có thể bị user override trong app).
- `Claw.http.get(url, headers?)` / `Claw.http.post(url, body?, headers?)` → `Promise<{ status, headers, body }>`
- `Claw.html.select(html, cssSelector)` / `Claw.html.selectFirst(html, cssSelector)` → `{ text, html, attrs }`
- `Claw.crypto`: `md5(str)`, `base64Encode(str)`, `base64Decode(str)`, `aesDecrypt(cipherBase64, key, iv, mode?)` (`'cbc'` | `'ecb'`)
- `Claw.log(level, message)` — `'info'` | `'warn'` | `'error'`

---

## 3. Contract Export (`module.exports`)
- **Bắt buộc (`movie`, `comic`, `novel`)**: `getHome(page, categoryId?)`, `search(query, page)`, `getDetail(id)` + `getStream(episodeId)` (Movie) hoặc `getChapter(chapterId)` (Comic/Novel).
- **Tùy chọn nâng cao (tương thích ngược)**:
  - `getHomeSections()` → `MediaSection[]` (`{ id, title, categoryId?, layout: 'hero' | 'horizontal', items }`) hiển thị ở tab **Khám phá**.
  - `getCategories()` → `MediaCategory[]` (`{ id, name }`) hiển thị thành các chip danh mục.
- **IPTV**: Dùng trực tiếp file `.m3u` / `.json` (`format: "m3u" | "json"`), hoặc `format: "js"` export `getChannels()`.

---

## 4. Tip khi phát triển nguồn trên GitHub
- Thêm `"lockVersion": true` vào root của `source_repo.json` (hoặc `LOCK_PLUGIN_VERSION=true` trong `.env`) để app luôn tải lại script mới khi bấm **Sync** mà không cần nâng `version` mỗi lần sửa.
- Chi tiết đầy đủ về schema & ví dụ thực tế xem tại nhánh `sources` (`README.md`) hoặc `plugins/kkphim.js` & `plugins/mangadex.js`.
