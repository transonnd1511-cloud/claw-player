// =============================================================================
// TED Talks - VAX Plugin
// =============================================================================

function getManifest() {
  return JSON.stringify({
    "id": "ted_talks_vax",
    "name": "TED Talks",
    "version": "1.0.0",
    "baseUrl": "https://www.ted.com",
    "iconUrl": "https://raw.githubusercontent.com/transonnd1511-cloud/claw-player/sources/icons/ted.png",
    "isEnabled": true,
    "type": "MOVIE",
    "layoutType": "HORIZONTAL",
    "playerType": "exoplayer"
  });
}

function getHomeSections() {
  return JSON.stringify([
    { slug: "newest", title: "TED Talks Mới Nhất", type: "Grid", path: "talks" }
  ]);
}

function getPrimaryCategories() {
  return JSON.stringify([
    { name: "Mới nhất", slug: "newest" },
    { name: "Phổ biến", slug: "popular" }
  ]);
}

function getFilterConfig() {
  return JSON.stringify({});
}

function getUrlList(slug, filtersJson) {
  var filters = JSON.parse(filtersJson || "{}");
  var page = Number(filters.page) > 0 ? Number(filters.page) : 1;
  var sort = slug === "popular" ? "popular" : "newest";
  return "https://www.ted.com/talks?language=vi&sort=" + sort + "&page=" + page;
}

function getUrlSearch(keyword, filtersJson) {
  var filters = JSON.parse(filtersJson || "{}");
  var page = Number(filters.page) > 0 ? Number(filters.page) : 1;
  return "https://www.ted.com/talks?q=" + encodeURIComponent(keyword || "") + "&page=" + page;
}

function getUrlDetail(slug) {
  var s = String(slug || "").trim();
  if (!s) return "";
  if (s.indexOf("http") === 0) return s;
  return "https://www.ted.com/talks/" + s.replace(/^\/+/, "");
}

function getUrlCategories() { return ""; }
function getUrlCountries() { return ""; }
function getUrlYears() { return ""; }

function _extractNextData(html) {
  var m = String(html || "").match(/<script id="__NEXT_DATA__"[^>]*>([\s\S]*?)<\/script>/i);
  if (!m) return null;
  try { return JSON.parse(m[1]); } catch (e) { return null; }
}

function parseListResponse(html) {
  try {
    var next = _extractNextData(html);
    var pp = (next && next.props && next.props.pageProps) || {};
    var list = (pp.initialNewest && pp.initialNewest.videos && pp.initialNewest.videos.nodes) ||
      (pp.initial && pp.initial.videos && pp.initial.videos.nodes) || [];
    var items = list.map(function (v) {
      var slug = v.slug || v.id || "";
      var img = (v.primaryImageSet && v.primaryImageSet[0] && v.primaryImageSet[0].url) || v.heroImage || "";
      return {
        id: String(slug),
        title: String(v.title || slug),
        posterUrl: String(img),
        backdropUrl: String(img),
        quality: v.presenterDisplayName || "TED"
      };
    }).filter(function (x) { return !!x.id; });
    return JSON.stringify({
      items: items,
      pagination: { currentPage: 1, totalPages: items.length >= 12 ? 10 : 1 }
    });
  } catch (e) {
    return JSON.stringify({ items: [], pagination: { currentPage: 1, totalPages: 1 } });
  }
}

function parseSearchResponse(html) {
  return parseListResponse(html);
}

function parseMovieDetail(html, apiUrl) {
  try {
    var next = _extractNextData(html);
    var pp = (next && next.props && next.props.pageProps) || {};
    var video = pp.videoData || {};
    var slug = String(video.slug || apiUrl || "");
    return JSON.stringify({
      title: String(video.title || ""),
      description: String(video.description || ""),
      posterUrl: String(video.heroImage || ""),
      servers: [{ name: "TED", episodes: [{ id: slug, name: "Full Talk", slug: "full" }] }]
    });
  } catch (e) {
    return JSON.stringify({ title: "", servers: [] });
  }
}

function parseDetailResponse(html) {
  try {
    var next = _extractNextData(html);
    var pp = (next && next.props && next.props.pageProps) || {};
    var video = pp.videoData || {};
    var playerData = typeof video.playerData === "string" ? JSON.parse(video.playerData) : (video.playerData || {});
    var resources = playerData.resources || {};
    var hls = (resources.hls && resources.hls.stream) || "";
    var mp4 = (resources.h264 && resources.h264[0] && resources.h264[0].file) || "";
    return JSON.stringify({
      isEmbed: false,
      url: hls || mp4 || "",
      headers: { "Referer": "https://www.ted.com/" }
    });
  } catch (e) {
    return JSON.stringify({ isEmbed: false, url: "" });
  }
}


function parseEmbedResponse(html, sourceUrl) { return JSON.stringify({ url: "", isEmbed: false }); }
function parseCategoriesResponse(html) { return "[]"; }
function parseCountriesResponse(html) { return "[]"; }
function parseYearsResponse(html) { return "[]"; }
