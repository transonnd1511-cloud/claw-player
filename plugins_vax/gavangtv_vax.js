// =============================================================================
// GaVang TV (Sports / Football Live) - VAX Plugin (gavang.watch)
// =============================================================================

function getManifest() {
  return JSON.stringify({
    "id": "gavangtv_vax",
    "name": "Gà Vàng TV (Bóng đá)",
    "version": "1.0.2",
    "baseUrl": "https://gavang.watch",
    "iconUrl": "https://raw.githubusercontent.com/transonnd1511-cloud/claw-player/feat/claw-media-v1/assets/logo/claw-media-logo.png",
    "isEnabled": true,
    "type": "MOVIE",
    "layoutType": "HORIZONTAL",
    "playerType": "auto"
  });
}

function getHomeSections() {
  return JSON.stringify([
    { slug: "live", title: "Trận Đấu Hôm Nay", type: "Grid", path: "list" }
  ]);
}

function getPrimaryCategories() {
  return JSON.stringify([
    { name: "Tất cả trận", slug: "all" },
    { name: "Đang trực tiếp", slug: "live" }
  ]);
}

function getFilterConfig() {
  return JSON.stringify({});
}

function getUrlList(slug, filtersJson) {
  return "https://gavang.watch/|data:" + encodeURIComponent(String(slug || "all"));
}

function getUrlSearch(keyword, filtersJson) {
  return "https://gavang.watch/|data:" + encodeURIComponent("search:" + String(keyword || ""));
}

function getUrlDetail(slug) {
  var s = String(slug || "").trim();
  if (!s) return "";
  if (s.indexOf("embed::") === 0) {
    var u = s.slice(7);
    return JSON.stringify({ url: u, isEmbed: false, playerType: "embed", headers: { "Referer": "https://gavang.watch/" } });
  }
  if (s.indexOf("stream::") === 0) {
    var parts = s.split("::");
    var sid = parts[2] || "";
    if (sid) {
      return JSON.stringify({
        url: "https://playback.livetl005.com/live/" + sid + ".m3u8",
        isEmbed: false,
        headers: { "Origin": "https://playyyz5.cc", "Referer": "https://playyyz5.cc/" }
      });
    }
  }
  if (s.indexOf("http") === 0) return s;
  return "https://gavang.watch/" + s.replace(/^\/+/, "") + "/";
}

function getUrlCategories() { return ""; }
function getUrlCountries() { return ""; }
function getUrlYears() { return ""; }

function _gvClean(t) {
  return String(t || "").replace(/<[^>]*>/g, " ").replace(/&amp;/g, "&").replace(/\s+/g, " ").trim();
}

function parseListResponse(html, apiUrl) {
  try {
    var items = [];
    var seen = {};
    var anchorRe = /<a[^>]+href=["'](https?:\/\/[^"']+\/truc-tiep\/[^"']+|\/truc-tiep\/[^"']+)["'][^>]*>/gi;
    var positions = [];
    var am;
    while ((am = anchorRe.exec(html)) !== null) {
      positions.push({ url: am[1], index: am.index });
    }
    for (var i = 0; i < positions.length; i++) {
      var start = positions[i].index;
      var end = i + 1 < positions.length ? Math.min(start + 7000, positions[i + 1].index) : start + 7000;
      var block = html.slice(start, end);
      var rawUrl = positions[i].url;
      var slug = rawUrl.replace(/^https?:\/\/[^/]+/i, "").replace(/^\/+/, "").replace(/\/+$/, "");
      if (!slug || seen[slug]) continue;
      var homeM = block.match(/bals-home-team-name[^>]*>([\s\S]*?)<\/div>/i);
      var awayM = block.match(/bals-away-team-name[^>]*>([\s\S]*?)<\/div>/i);
      if (!homeM || !awayM) continue;
      seen[slug] = true;
      var compM = block.match(/bals-competition-name[^>]*>([\s\S]*?)<\/span>/i);
      var logoM = block.match(/card-team-logo[^>]+data-src=["']([^"']+)["']|data-src=["']([^"']+)["'][^>]+card-team-logo/i);
      var isLive = /bals-live-pill[^>]*>\s*Live\s*</i.test(block) && !/bals-live-pill[^>]*style=["'][^"']*display:\s*none/i.test(block);
      items.push({
        id: slug,
        title: _gvClean(homeM[1]) + " vs " + _gvClean(awayM[1]),
        posterUrl: logoM ? (logoM[1] || logoM[2]) : "",
        quality: isLive ? "LIVE" : (compM ? _gvClean(compM[1]) : "Bóng đá")
      });
    }
    var idx = String(apiUrl || "").indexOf("|data:");
    var data = idx >= 0 ? decodeURIComponent(apiUrl.slice(idx + 6)) : "";
    if (data.indexOf("search:") === 0) {
      var kw = data.slice(7).toLowerCase().trim();
      if (kw) {
        items = items.filter(function (x) {
          return x.title.toLowerCase().indexOf(kw) !== -1 || String(x.quality || "").toLowerCase().indexOf(kw) !== -1;
        });
      }
    }
    return JSON.stringify({
      items: items,
      pagination: { currentPage: 1, totalPages: 1, totalItems: items.length }
    });
  } catch (e) {
    return JSON.stringify({ items: [], pagination: { currentPage: 1, totalPages: 1 } });
  }
}

function parseSearchResponse(html, apiUrl) {
  return parseListResponse(html, apiUrl);
}

function parseMovieDetail(html, apiUrl) {
  var h1M = html.match(/<h1[^>]*>([\s\S]*?)<\/h1>/i);
  var titleM = html.match(/<title>([^<]+)<\/title>/i);
  var title = _gvClean(h1M ? h1M[1] : (titleM ? titleM[1].split("|")[0] : "Trực tiếp bóng đá"));
  var matchUrl = String(apiUrl || "").replace(/\|.*$/, "");
  return JSON.stringify({
    title: title,
    servers: [
      {
        name: "Trực tiếp (WebView)",
        episodes: [{ id: "embed::" + matchUrl, name: "Xem trực tiếp", slug: "live" }]
      }
    ]
  });
}

function parseDetailResponse(html, apiUrl) {
  var matchUrl = String(apiUrl || "").replace(/\|.*$/, "");
  return JSON.stringify({
    isEmbed: false,
    playerType: "embed",
    url: matchUrl,
    headers: { "Referer": "https://gavang.watch/" }
  });
}

function parseEmbedResponse(html, sourceUrl) { return JSON.stringify({ url: "", isEmbed: false }); }
function parseCategoriesResponse(html) { return "[]"; }
function parseCountriesResponse(html) { return "[]"; }
function parseYearsResponse(html) { return "[]"; }
