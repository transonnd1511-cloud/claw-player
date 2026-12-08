// =============================================================================
// Toomva (Học Tiếng Anh) - VAX Plugin
// =============================================================================

function getManifest() {
  return JSON.stringify({
    "id": "toomva_vax",
    "name": "Toomva (Học Tiếng Anh)",
    "version": "1.0.0",
    "baseUrl": "https://toomva.com",
    "iconUrl": "https://raw.githubusercontent.com/transonnd1511-cloud/claw-player/sources/icons/toomva.png",
    "isEnabled": true,
    "type": "MOVIE",
    "layoutType": "HORIZONTAL",
    "playerType": "embed"
  });
}

function getHomeSections() {
  return JSON.stringify([
    { slug: "Video-Hoc-Tieng-Anh/c=45", title: "Video Học Tiếng Anh", type: "Grid", path: "list" }
  ]);
}

function getPrimaryCategories() {
  return JSON.stringify([
    { name: "Học Tiếng Anh", slug: "Video-Hoc-Tieng-Anh/c=45" },
    { name: "Qua Bài Hát", slug: "Hoc-tieng-Anh-qua-bai-hat/c=16" },
    { name: "Luyện Nghe", slug: "Luyen-nghe-tieng-Anh/c=46" },
    { name: "Giao Tiếp", slug: "Tieng-Anh-giao-tiep/c=31" }
  ]);
}

function getFilterConfig() {
  return JSON.stringify({});
}

function getUrlList(slug, filtersJson) {
  var filters = JSON.parse(filtersJson || "{}");
  var page = Number(filters.page) > 0 ? Number(filters.page) : 1;
  var s = String(slug || "Video-Hoc-Tieng-Anh/c=45").replace(/^\/+/, "");
  return "https://toomva.com/" + s + "?page=" + page;
}

function getUrlSearch(keyword, filtersJson) {
  return "https://toomva.com/tim-kiem?q=" + encodeURIComponent(keyword || "");
}

function getUrlDetail(slug) {
  var s = String(slug || "").trim();
  if (!s) return "";
  if (s.indexOf("http") === 0) return s;
  return "https://toomva.com/" + s.replace(/^\/+/, "");
}

function getUrlCategories() { return ""; }
function getUrlCountries() { return ""; }
function getUrlYears() { return ""; }

function _toomvaClean(t) {
  return String(t || "").replace(/<[^>]*>/g, " ").replace(/\s+/g, " ").trim();
}

function _toomvaUrl(u) {
  var v = String(u || "").trim();
  if (!v) return "";
  if (v.indexOf("http") === 0) return v;
  if (v.indexOf("//") === 0) return "https:" + v;
  return "https://toomva.com/" + v.replace(/^\/+/, "");
}

function parseListResponse(html) {
  try {
    var items = [];
    var seen = {};
    var linkRe = /<a[^>]+href=["']([^"']*\/video\/[^"']+)["'][^>]*>([\s\S]*?)<\/a>/gi;
    var m;
    while ((m = linkRe.exec(html)) !== null) {
      var fullUrl = _toomvaUrl(m[1]);
      if (!fullUrl || seen[fullUrl]) continue;
      seen[fullUrl] = true;
      var inner = m[2];
      var imgM = inner.match(/<img[^>]+(?:data-src|src)=["']([^"']+)["']/i);
      var altM = inner.match(/alt=["']([^"']+)["']/i);
      items.push({
        id: fullUrl,
        title: altM ? _toomvaClean(altM[1]) : (_toomvaClean(inner) || "Video"),
        posterUrl: imgM ? _toomvaUrl(imgM[1]) : ""
      });
    }
    return JSON.stringify({
      items: items,
      pagination: { currentPage: 1, totalPages: items.length >= 12 ? 5 : 1 }
    });
  } catch (e) {
    return JSON.stringify({ items: [], pagination: { currentPage: 1, totalPages: 1 } });
  }
}

function parseSearchResponse(html) {
  return parseListResponse(html);
}

function parseMovieDetail(html, apiUrl) {
  var titleM = html.match(/<h1[^>]*>([\s\S]*?)<\/h1>/i);
  return JSON.stringify({
    title: titleM ? _toomvaClean(titleM[1]) : "",
    servers: [{ name: "Toomva", episodes: [{ id: String(apiUrl || ""), name: "Xem Video", slug: "play" }] }]
  });
}

function parseDetailResponse(html, apiUrl) {
  var mp4M = String(html || "").match(/https?:\/\/[^\s"'<>]+\.(?:mp4|m3u8)[^\s"'<>]*/i);
  if (mp4M) {
    return JSON.stringify({
      isEmbed: false,
      url: mp4M[0],
      headers: { "Referer": "https://toomva.com/" }
    });
  }
  return JSON.stringify({
    isEmbed: false,
    playerType: "embed",
    url: String(apiUrl || ""),
    headers: { "Referer": "https://toomva.com/" }
  });
}


function parseEmbedResponse(html, sourceUrl) { return JSON.stringify({ url: "", isEmbed: false }); }
function parseCategoriesResponse(html) { return "[]"; }
function parseCountriesResponse(html) { return "[]"; }
function parseYearsResponse(html) { return "[]"; }
