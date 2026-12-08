// =============================================================================
// MangaDex (VI/EN) - VAX Plugin
// =============================================================================

function getManifest() {
  return JSON.stringify({
    "id": "mangadex_vax",
    "name": "MangaDex (VI/EN)",
    "version": "1.0.0",
    "baseUrl": "https://api.mangadex.org",
    "iconUrl": "https://raw.githubusercontent.com/transonnd1511-cloud/claw-player/sources/icons/mangadex.png",
    "isEnabled": true,
    "type": "MANGA",
    "layoutType": "VERTICAL"
  });
}

function getHomeSections() {
  return JSON.stringify([
    { slug: "latest", title: "Mới Cập Nhật", type: "Horizontal", path: "list" },
    { slug: "followedCount", title: "Phổ Biến Nhất", type: "Grid", path: "list" }
  ]);
}

function getPrimaryCategories() {
  return JSON.stringify([
    { name: "Mới cập nhật", slug: "latest" },
    { name: "Phổ biến", slug: "followedCount" },
    { name: "Đánh giá cao", slug: "rating" }
  ]);
}

function getFilterConfig() {
  return JSON.stringify({
    sort: [
      { name: "Mới cập nhật", value: "latestUploadedChapter" },
      { name: "Theo dõi nhiều", value: "followedCount" },
      { name: "Đánh giá cao", value: "rating" }
    ]
  });
}

function getUrlList(slug, filtersJson) {
  var filters = JSON.parse(filtersJson || "{}");
  var page = Number(filters.page) > 0 ? Number(filters.page) : 1;
  var limit = 24;
  var offset = (page - 1) * limit;
  var orderField = filters.sort || (slug === "followedCount" ? "followedCount" : (slug === "rating" ? "rating" : "latestUploadedChapter"));
  return "https://api.mangadex.org/manga?limit=" + limit + "&offset=" + offset +
    "&includes[]=cover_art&availableTranslatedLanguage[]=vi&availableTranslatedLanguage[]=en" +
    "&contentRating[]=safe&contentRating[]=suggestive" +
    "&order[" + orderField + "]=desc";
}

function getUrlSearch(keyword, filtersJson) {
  var filters = JSON.parse(filtersJson || "{}");
  var page = Number(filters.page) > 0 ? Number(filters.page) : 1;
  var limit = 24;
  var offset = (page - 1) * limit;
  return "https://api.mangadex.org/manga?title=" + encodeURIComponent(keyword || "") +
    "&limit=" + limit + "&offset=" + offset +
    "&includes[]=cover_art&contentRating[]=safe&contentRating[]=suggestive&order[relevance]=desc";
}

function getUrlDetail(slug) {
  var raw = String(slug || "").trim();
  if (!raw) return "";
  if (raw.indexOf("chap::") === 0) {
    var chId = raw.slice(6);
    return "https://api.mangadex.org/at-home/server/" + encodeURIComponent(chId);
  }
  return "https://api.mangadex.org/manga/" + encodeURIComponent(raw) +
    "/feed?translatedLanguage[]=vi&translatedLanguage[]=en&limit=200&order[chapter]=asc&includes[]=scanlation_group";
}

function getUrlCategories() { return ""; }
function getUrlCountries() { return ""; }
function getUrlYears() { return ""; }

function _pickTitle(attrs) {
  var titleObj = (attrs && attrs.title) || {};
  if (titleObj.vi || titleObj.en || titleObj["ja-ro"] || titleObj.ja) return titleObj.vi || titleObj.en || titleObj["ja-ro"] || titleObj.ja; for (var k in titleObj) { if (titleObj[k]) return titleObj[k]; } return "Untitled";
}

function _coverUrl(manga) {
  var rels = Array.isArray(manga && manga.relationships) ? manga.relationships : [];
  for (var i = 0; i < rels.length; i++) {
    if (rels[i] && rels[i].type === "cover_art" && rels[i].attributes && rels[i].attributes.fileName) {
      return "https://uploads.mangadex.org/covers/" + manga.id + "/" + rels[i].attributes.fileName + ".256.jpg";
    }
  }
  return "";
}

function parseListResponse(apiResponseJson) {
  try {
    var json = JSON.parse(apiResponseJson);
    var data = Array.isArray(json.data) ? json.data : [];
    var items = data.map(function (m) {
      var attrs = m.attributes || {};
      return {
        id: String(m.id),
        title: _pickTitle(attrs),
        posterUrl: _coverUrl(m),
        backdropUrl: _coverUrl(m),
        year: Number(attrs.year) || 0,
        quality: attrs.status || ""
      };
    });
    var total = Number(json.total) || items.length;
    var limit = Number(json.limit) || 24;
    var offset = Number(json.offset) || 0;
    var currentPage = Math.floor(offset / limit) + 1;
    var totalPages = Math.max(1, Math.ceil(total / limit));
    return JSON.stringify({
      items: items,
      pagination: {
        currentPage: currentPage,
        totalPages: totalPages,
        totalItems: total,
        itemsPerPage: limit
      }
    });
  } catch (e) {
    return JSON.stringify({ items: [], pagination: { currentPage: 1, totalPages: 1 } });
  }
}

function parseSearchResponse(apiResponseJson) {
  return parseListResponse(apiResponseJson);
}

function parseMovieDetail(apiResponseJson, apiUrl) {
  try {
    var json = JSON.parse(apiResponseJson);
    var feed = Array.isArray(json.data) ? json.data : [];
    var episodes = [];
    for (var i = 0; i < feed.length; i++) {
      var ch = feed[i];
      var attrs = ch.attributes || {};
      var chNum = attrs.chapter ? "Ch. " + attrs.chapter : "Oneshot";
      var chTitle = attrs.title ? " - " + attrs.title : "";
      var lang = attrs.translatedLanguage ? " [" + String(attrs.translatedLanguage).toUpperCase() + "]" : "";
      episodes.push({
        id: "chap::" + ch.id,
        name: chNum + chTitle + lang,
        slug: String(ch.id)
      });
    }
    return JSON.stringify({
      title: "",
      description: "",
      posterUrl: "",
      servers: episodes.length > 0 ? [{ name: "MangaDex", episodes: episodes }] : []
    });
  } catch (e) {
    return JSON.stringify({ title: "", servers: [] });
  }
}

function parseDetailResponse(apiResponseJson) {
  try {
    var json = JSON.parse(apiResponseJson);
    var baseUrl = String(json.baseUrl || "").replace(/\/+$/, "");
    var chapter = json.chapter || {};
    var hash = String(chapter.hash || "");
    var files = Array.isArray(chapter.data) ? chapter.data : [];
    var images = [];
    if (baseUrl && hash) {
      for (var i = 0; i < files.length; i++) {
        images.push(baseUrl + "/data/" + hash + "/" + files[i]);
      }
    }
    return JSON.stringify({
      images: images,
      headers: {
        "User-Agent": "ClawMedia-VAX/1.0",
        "Referer": "https://mangadex.org/"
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
