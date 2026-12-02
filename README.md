# Claw Media — Plugin Developer Guide (`sources` branch)

Tài liệu hướng dẫn tạo nguồn (**Movie**, **Comic**, **Novel**, **IPTV**) cho **Claw Media**.  
Nhánh `sources` tách biệt hoàn toàn với mã nguồn app — chỉ cần host 1 file `source_repo.json` (GitHub raw, Gist, GitLab, CDN...) là app tự nạp được toàn bộ plugin, logo và config.

- **URL mẫu chính thức**:
  `https://raw.githubusercontent.com/transonnd1511-cloud/claw-player/sources/source_repo.json`
- **Tham khảo thực tế**: [kkphim.js](plugins/kkphim.js) (Movie) và [mangadex.js](plugins/mangadex.js) (Comic).

---

## 1. Cấu trúc `source_repo.json`

```json
{
  "schemaVersion": 1,
  "repoId": "my-sources",
  "repoName": "My Media Sources",
  "author": "your-name",
  "lockVersion": true,
  "plugins": [
    {
      "id": "kkphim-movie",
      "name": "KKPhim",
      "type": "movie",
      "version": "1.0.0",
      "iconUrl": "https://raw.githubusercontent.com/.../icons/kkphim.png",
      "format": "js",
      "entryUrl": "https://raw.githubusercontent.com/.../plugins/kkphim.js",
      "config": {
        "baseUrl": "https://phimapi.com",
        "timeoutMs": 15000
      }
    }
  ]
}
```

| Trường | Bắt buộc | Mô tả |
| :--- | :---: | :--- |
| `schemaVersion` | Có | Hiện tại là `1` |
| `repoId`, `repoName` | Có | Định danh và tên hiển thị của repo |
| `lockVersion` | Không | Đặt `true` khi đang dev để app bỏ qua cache `ETag`, luôn tải lại script mới khi bấm Sync mà không cần nâng `version` |
| `plugins[].id` | Có | ID duy nhất của plugin |
| `plugins[].type` | Có | `"movie"` \| `"comic"` \| `"novel"` \| `"iptv"` |
| `plugins[].format` | Có | `"js"` (mọi loại) \| `"m3u"` \| `"json"` (chỉ dành cho `"iptv"`) |
| `plugins[].iconUrl` | Không | URL ảnh PNG/WebP/JPG hiển thị làm logo nguồn |
| `plugins[].entryUrl` | Có | URL file `.js` hoặc `.m3u` / `.json` |
| `plugins[].config` | Không | Config mặc định truyền vào `Claw.config` (người dùng có thể override trong app) |

---

## 2. Host Bridge API (`globalThis.Claw`)

Plugin JS chạy trong sandbox **QuickJS** (không có `window`, `document`, `fetch`, `require` npm). App cung cấp sẵn toàn bộ công cụ qua `Claw`:

```js
// 1. Config (gộp từ source_repo.json và override của người dùng)
const { baseUrl } = Claw.config;

// 2. HTTP Client (chạy qua native Dio, không bị CORS)
const res = await Claw.http.get(url, { 'User-Agent': 'ClawMedia/1.0' });
const postRes = await Claw.http.post(url, { key: 'val' }, { 'Content-Type': 'application/json' });
// -> { status: number, headers: Record<string, string>, body: string }

// 3. HTML CSS Selector Parser (khi crawl trang web HTML)
const items = Claw.html.select(res.body, '.movie-list .item a');
const first = Claw.html.selectFirst(res.body, 'h1.title');
// -> { text: string, html: string, attrs: Record<string, string> }

// 4. Crypto Helpers
Claw.crypto.md5('text');
Claw.crypto.base64Encode('text');
Claw.crypto.base64Decode('dGV4dA==');
Claw.crypto.aesDecrypt(cipherBase64, keyStr, ivStr, 'cbc'); // 'cbc' | 'ecb'

// 5. Debug Log (hiển thị trong In-App Playground & CLI)
Claw.log('info', 'Loaded page 1'); // 'info' | 'warn' | 'error'
```

---

## 3. Chuẩn hàm Export (`module.exports`)

### 3.1 Chung cho `movie`, `comic`, `novel`

| Hàm | Bắt buộc | Đầu vào → Đầu ra |
| :--- | :---: | :--- |
| `getHomeSections()` | Không | `() → MediaSection[]` (dùng cho tab **Khám phá** gồm Hero Banner + Carousel ngang) |
| `getCategories()` | Không | `() → MediaCategory[]` (các chip danh mục/thể loại) |
| `getHome(page, categoryId?)` | Có | `(number, string?) → { items: MediaItem[], hasNext: boolean }` |
| `search(query, page)` | Có | `(string, number) → { items: MediaItem[], hasNext: boolean }` |
| `getDetail(id)` | Có | `(string) → MediaDetail` |

#### Schema đối tượng chuẩn:
```js
// MediaItem
{
  id: 'slug-hoac-id',
  title: 'Tên phim / truyện',
  posterUrl: 'https://...',     // nullable
  subtitle: '2025 • Tập 12',    // nullable
  type: 'movie',                // 'movie' | 'comic' | 'novel'
  rating: 8.2,                  // nullable (hiển thị ★ 8.2 trên poster)
  ratingSource: 'IMDb',         // nullable ('IMDb' | 'TMDB')
  badge: 'FHD'                  // nullable (pill góc trái poster)
}

// MediaCategory
{ id: 'v1/api/danh-sach/phim-bo', name: 'Phim Bộ' }

// MediaSection (cho getHomeSections)
{
  id: 'top-movies',
  title: 'Top Phim Lẻ',
  categoryId: 'v1/api/danh-sach/phim-le?sort_field=tmdb.vote_average&sort_type=desc',
  layout: 'hero',               // 'hero' (lấy item đầu làm Hero Banner) | 'horizontal'
  items: [ /* MediaItem[] */ ]
}

// MediaDetail
{
  id: 'slug-hoac-id',
  title: 'Tên đầy đủ',
  posterUrl: 'https://...',
  author: 'Đạo diễn / Tác giả', // nullable
  description: 'Mô tả...',
  tags: ['Hành Động', '2025'],
  rating: 8.2,                  // nullable
  ratingSource: 'IMDb',         // nullable
  servers: [                    // Dùng cho movie
    { name: 'Vietsub', episodes: [{ id: 'ep-1', name: 'Tập 1' }] }
  ],
  chapters: [                   // Dùng cho comic / novel
    { id: 'chap-1', name: 'Chương 1', updatedAt: '2026-01-01' }
  ]
}
```

### 3.2 Hàm lấy nội dung phát / đọc

- **`movie` → `getStream(episodeId)`**:
  ```js
  return {
    streams: [
      {
        url: 'https://.../index.m3u8',
        quality: 'FHD',
        headers: { Referer: 'https://example.com/' },
        subtitles: [{ url: 'https://.../vi.vtt', label: 'Tiếng Việt', lang: 'vi' }],
      },
    ],
  };
  ```
- **`comic` → `getChapter(chapterId)`**:
  ```js
  return {
    type: 'comic',
    images: [{ url: 'https://.../01.jpg', headers: { Referer: 'https://example.com/' } }],
  };
  ```
- **`novel` → `getChapter(chapterId)`**:
  ```js
  return {
    type: 'novel',
    content: '<p>Nội dung chương...</p>',
    isHtml: true,
  };
  ```

### 3.3 Dành cho `iptv`
- **Cách 1 (Khuyên dùng)**: Đặt `"format": "m3u"` hoặc `"json"` trong `source_repo.json` và trỏ `entryUrl` thẳng tới file `.m3u` / `.json`. App tự parse `#EXTINF`, `tvg-logo`, `group-title`, `#EXTVLCOPT`.
- **Cách 2 (`"format": "js"`)**: Export `getChannels()` trả về:
  ```js
  return {
    channels: [
      { id: 'vtv1', name: 'VTV1 HD', group: 'VTV', logoUrl: 'https://...', streamUrl: 'https://...', headers: {} },
    ],
  };
  ```

---

## 4. Kiểm thử & Debug

### 4.1 Test nhanh bằng CLI (Node.js v22+, từ thư mục app)
```bash
node devtools/cli/claw-test.mjs ../claw-player-sources/plugins/kkphim.js getHomeSections
node devtools/cli/claw-test.mjs ../claw-player-sources/plugins/kkphim.js getCategories
node devtools/cli/claw-test.mjs ../claw-player-sources/plugins/kkphim.js getHome 1
node devtools/cli/claw-test.mjs ../claw-player-sources/plugins/kkphim.js search "naruto" 1
node devtools/cli/claw-test.mjs ../claw-player-sources/plugins/kkphim.js getDetail "<id>"
node devtools/cli/claw-test.mjs ../claw-player-sources/plugins/kkphim.js getStream "<episodeId>"
```
CLI sẽ giả lập đúng `Claw` Host Bridge, chạy hàm, kiểm tra schema đầu ra (`[PASS] Schema valid` hoặc báo chính xác field bị sai) và in log.

### 4.2 Debug trực tiếp trong App (Playground)
1. Vào tab **Sources** → bấm **Debug** trên plugin (hoặc load file `.js` từ máy / URL raw).
2. Sửa code trực tiếp hoặc bấm **Hot Reload** sau khi lưu file.
3. Chạy từng hàm (`getHomeSections`, `getHome`, `search`, `getDetail`, `getStream`, `getChapter`) để xem **Schema Validator**, **JSON Output**, **Claw.log**, và **HTTP Traces** (có nút Copy toàn bộ lỗi/log).
