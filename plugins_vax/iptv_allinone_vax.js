// =============================================================================
// All-In-One IPTV - VAX Plugin
// =============================================================================

function getManifest() {
  return JSON.stringify({
    "id": "all_in_one_iptv_vax",
    "name": "All-In-One IPTV",
    "version": "1.0.0",
    "baseUrl": "https://raw.githubusercontent.com",
    "iconUrl": "https://raw.githubusercontent.com/transonnd1511-cloud/claw-player/feat/claw-media-v1/assets/logo/claw-media-logo.png",
    "isEnabled": true,
    "type": "IPTV",
    "layoutType": "HORIZONTAL",
    "playerType": "exoplayer"
  });
}

function getHomeSections() {
  return JSON.stringify([
    { slug: "all", title: "Kênh Truyền Hình", type: "Grid", path: "list" }
  ]);
}

function getPrimaryCategories() {
  return JSON.stringify([
    { name: "Tất cả kênh", slug: "all" }
  ]);
}

function getFilterConfig() {
  return JSON.stringify({});
}

function getUrlList(slug, filtersJson) {
  return "https://raw.githubusercontent.com/khanh71/All-In-One-IPTV/main/http-iptv.m3u";
}

function getUrlSearch(keyword, filtersJson) {
  return "https://raw.githubusercontent.com/khanh71/All-In-One-IPTV/main/http-iptv.m3u|data:" + encodeURIComponent(keyword || "");
}

function getUrlDetail(id) {
  var raw = String(id || "").trim();
  if (!raw) return "";
  return "https://raw.githubusercontent.com/khanh71/All-In-One-IPTV/main/http-iptv.m3u|data:" + encodeURIComponent(raw);
}

function getUrlCategories() { return ""; }
function getUrlCountries() { return ""; }
function getUrlYears() { return ""; }

function _parseM3u(m3uText) {
  var lines = String(m3uText || "").split(/\r?\n/);
  var channels = [];
  var currentMeta = null;
  for (var i = 0; i < lines.length; i++) {
    var line = lines[i].trim();
    if (!line) continue;
    if (line.indexOf("#EXTINF:") === 0) {
      var logoM = line.match(/tvg-logo="([^"]*)"/i);
      var groupM = line.match(/group-title="([^"]*)"/i);
      var commaIdx = line.lastIndexOf(",");
      var name = commaIdx >= 0 ? line.slice(commaIdx + 1).trim() : "Channel";
      currentMeta = {
        name: name || "Channel",
        logo: logoM ? logoM[1] : "",
        group: groupM ? groupM[1] : "IPTV"
      };
    } else if (line.charAt(0) !== "#" && /^https?:\/\//i.test(line)) {
      channels.push({
        id: line,
        title: currentMeta ? currentMeta.name : line,
        posterUrl: currentMeta ? currentMeta.logo : "",
        quality: currentMeta ? currentMeta.group : "IPTV"
      });
      currentMeta = null;
    }
  }
  return channels;
}

function parseListResponse(m3uText) {
  var items = _parseM3u(m3uText);
  return JSON.stringify({
    items: items,
    pagination: { currentPage: 1, totalPages: 1, totalItems: items.length }
  });
}

function parseSearchResponse(m3uText, apiUrl) {
  var items = _parseM3u(m3uText);
  var idx = String(apiUrl || "").indexOf("|data:");
  var kw = idx >= 0 ? decodeURIComponent(apiUrl.slice(idx + 6)).toLowerCase().trim() : "";
  if (kw) {
    items = items.filter(function (c) {
      return c.title.toLowerCase().indexOf(kw) !== -1 ||
        String(c.quality || "").toLowerCase().indexOf(kw) !== -1;
    });
  }
  return JSON.stringify({
    items: items,
    pagination: { currentPage: 1, totalPages: 1, totalItems: items.length }
  });
}

function parseMovieDetail(m3uText, apiUrl) {
  var idx = String(apiUrl || "").indexOf("|data:");
  var streamUrl = idx >= 0 ? decodeURIComponent(apiUrl.slice(idx + 6)) : "";
  return JSON.stringify({
    title: "Live Channel",
    servers: streamUrl ? [{ name: "Live", episodes: [{ id: streamUrl, name: "Live", slug: "live" }] }] : []
  });
}

function parseDetailResponse(m3uText, apiUrl) {
  var idx = String(apiUrl || "").indexOf("|data:");
  var streamUrl = idx >= 0 ? decodeURIComponent(apiUrl.slice(idx + 6)) : "";
  return JSON.stringify({
    isEmbed: false,
    url: streamUrl,
    headers: { "User-Agent": "Lavf/58.76.100" }
  });
}


function parseEmbedResponse(html, sourceUrl) { return JSON.stringify({ url: "", isEmbed: false }); }
function parseCategoriesResponse(html) { return "[]"; }
function parseCountriesResponse(html) { return "[]"; }
function parseYearsResponse(html) { return "[]"; }
