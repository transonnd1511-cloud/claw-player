// =============================================================================
// TruyenQQ - VAX Plugin
// =============================================================================

function getManifest() {
  return JSON.stringify({
    "id": "truyenqq_vax",
    "name": "TruyenQQ",
    "version": "1.0.0",
    "baseUrl": "https://truyenqqko.com",
    "iconUrl": "https://raw.githubusercontent.com/transonnd1511-cloud/claw-player/sources/icons/truyenqq.png",
    "isEnabled": true,
    "type": "MANGA",
    "layoutType": "VERTICAL"
  });
}

function getHomeSections() {
  return JSON.stringify([
    { slug: "truyen-moi-cap-nhat", title: "Truyện Mới Cập Nhật", type: "Grid", path: "danh-sach" }
  ]);
}

function getPrimaryCategories() {
  return JSON.stringify([
    { name: "Mới cập nhật", slug: "truyen-moi-cap-nhat" },
    { name: "Top Tháng", slug: "top-thang" },
    { name: "Top Tuần", slug: "top-tuan" },
    { name: "Truyện Full", slug: "truyen-hoan-thanh" },
    { name: "Action", slug: "the-loai/action-26" },
    { name: "Manhwa", slug: "the-loai/manhwa-49" }
  ]);
}

function getFilterConfig() {
  return JSON.stringify({});
}

function _tqqHeaders() {
  return "|User-Agent=" + encodeURIComponent("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36") +
    "&Referer=" + encodeURIComponent("https://truyenqqko.com/");
}

function getUrlList(slug, filtersJson) {
  var filters = JSON.parse(filtersJson || "{}");
  var page = Number(filters.page) > 0 ? Number(filters.page) : 1;
  var base = "https://truyenqqko.com";
  var s = String(slug || "truyen-moi-cap-nhat").trim();
  if (s.indexOf("the-loai/") === 0) {
    return base + "/" + s + "/trang-" + page + ".html" + _tqqHeaders();
  }
  return base + "/" + s + "/trang-" + page + ".html" + _tqqHeaders();
}

function getUrlSearch(keyword, filtersJson) {
  var filters = JSON.parse(filtersJson || "{}");
  var page = Number(filters.page) > 0 ? Number(filters.page) : 1;
  return "https://truyenqqko.com/tim-kiem/trang-" + page + ".html?q=" + encodeURIComponent(keyword || "") + _tqqHeaders();
}

function getUrlDetail(slug) {
  var s = String(slug || "").trim();
  if (!s) return "";
  if (s.indexOf("http") === 0) return s + _tqqHeaders();
  return "https://truyenqqko.com/" + s.replace(/^\/+/, "") + _tqqHeaders();
}

function getUrlCategories() { return ""; }
function getUrlCountries() { return ""; }
function getUrlYears() { return ""; }

function _clean(t) {
  return String(t || "").replace(/<[^>]*>/g, " ").replace(/\s+/g, " ").trim();
}

function _normImg(url) {
  var u = String(url || "").trim();
  if (!u) return "";
  if (u.indexOf("//") === 0) return "https:" + u;
  if (u.indexOf("http") === 0) return u;
  return "https://truyenqqko.com/" + u.replace(/^\/+/, "");
}

function parseListResponse(html) {
  try {
    var items = [];
    var seen = {};
    var liRe = /<li[^>]*>([\s\S]*?)<\/li>/gi;
    var m;
    while ((m = liRe.exec(html)) !== null) {
      var block = m[1];
      if (block.indexOf("book_avatar") === -1) continue;
      var hrefM = block.match(/<a[^>]+href=["']([^"']*\/truyen-tranh\/[^"']+)["']/i);
      if (!hrefM) continue;
      var id = hrefM[1].replace(/^https?:\/\/[^/]+/i, "").replace(/^\/+/, "");
      if (!id || seen[id]) continue;
      seen[id] = true;
      var titleM = block.match(/<div[^>]*class=["'][^"']*book_name[^"']*["'][^>]*>[\s\S]*?<a[^>]*>([\s\S]*?)<\/a>/i) ||
        block.match(/alt=["']([^"']+)["']/i);
      var imgM = block.match(/<img[^>]+(?:data-original|data-src|src)=["']([^"']+)["']/i);
      var chapM = block.match(/<div[^>]*class=["'][^"']*last_chapter[^"']*["'][^>]*>[\s\S]*?<a[^>]*>([\s\S]*?)<\/a>/i);
      items.push({
        id: id,
        title: titleM ? _clean(titleM[1]) : "Untitled",
        posterUrl: imgM ? _normImg(imgM[1]) : "",
        episode_current: chapM ? _clean(chapM[1]) : ""
      });
    }
    var hasNext = /next|trang-\d+\.html[^>]*>\s*&rsaquo;/i.test(html);
    return JSON.stringify({
      items: items,
      pagination: { currentPage: 1, totalPages: hasNext ? 10 : 1 }
    });
  } catch (e) {
    return JSON.stringify({ items: [], pagination: { currentPage: 1, totalPages: 1 } });
  }
}

function parseSearchResponse(html) {
  return parseListResponse(html);
}

function parseMovieDetail(html) {
  try {
    var titleM = html.match(/<h1[^>]*>([\s\S]*?)<\/h1>/i);
    var descM = html.match(/<div[^>]*class=["'][^"']*story-detail-info[^"']*["'][^>]*>([\s\S]*?)<\/div>/i);
    var imgM = html.match(/<div[^>]*class=["'][^"']*book_avatar[^"']*["'][^>]*>[\s\S]*?<img[^>]+src=["']([^"']+)["']/i);
    var episodes = [];
    var chapRe = /<a[^>]+href=["']([^"']*-chap-[^"']+\.html)["'][^>]*>([\s\S]*?)<\/a>/gi;
    var cm;
    var seen = {};
    while ((cm = chapRe.exec(html)) !== null) {
      var slug = cm[1].replace(/^https?:\/\/[^/]+/i, "").replace(/^\/+/, "");
      if (!slug || seen[slug]) continue;
      seen[slug] = true;
      episodes.push({ id: slug, name: _clean(cm[2]) || "Chapter", slug: slug });
    }
    episodes.reverse();
    return JSON.stringify({
      title: titleM ? _clean(titleM[1]) : "",
      description: descM ? _clean(descM[1]) : "",
      posterUrl: imgM ? _normImg(imgM[1]) : "",
      servers: episodes.length > 0 ? [{ name: "TruyenQQ", episodes: episodes }] : []
    });
  } catch (e) {
    return JSON.stringify({ title: "", servers: [] });
  }
}

function parseDetailResponse(html) {
  try {
    var images = [];
    var pageRe = /<div[^>]*class=["'][^"']*page-chapter[^"']*["'][^>]*>[\s\S]*?<img[^>]+(?:data-original|data-src|src)=["']([^"']+)["']/gi;
    var m;
    while ((m = pageRe.exec(html)) !== null) {
      var u = _normImg(m[1]);
      if (u) images.push(u);
    }
    return JSON.stringify({
      images: images,
      headers: {
        "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36",
        "Referer": "https://truyenqqko.com/"
      }
    });
  } catch (e) {
    return JSON.stringify({ images: [] });
  }
}


function parseEmbedResponse(html, sourceUrl) { return JSON.stringify({ url: "", isEmbed: false }); }
function parseCategoriesResponse(html) { return "[]"; }
function parseCountriesResponse(html) { return "[]"; }
function parseYearsResponse(html) { return "[]"; }
