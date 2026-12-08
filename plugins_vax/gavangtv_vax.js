// =============================================================================
// GaVang TV (Sports / Football Live) - VAX Plugin
// =============================================================================

function getManifest() {
  return JSON.stringify({
    "id": "gavangtv_vax",
    "name": "Gà Vàng TV (Bóng đá)",
    "version": "1.0.0",
    "baseUrl": "https://seo.alpro-api-service.com",
    "iconUrl": "https://raw.githubusercontent.com/transonnd1511-cloud/claw-player/feat/claw-media-v1/assets/logo/claw-media-logo.png",
    "isEnabled": true,
    "type": "MOVIE",
    "layoutType": "HORIZONTAL",
    "playerType": "exoplayer"
  });
}

function getHomeSections() {
  return JSON.stringify([
    { slug: "live", title: "Trận Đấu Hôm Nay", type: "Grid", path: "list" }
  ]);
}

function getPrimaryCategories() {
  return JSON.stringify([
    { name: "Hôm nay", slug: "today" },
    { name: "Ngày mai", slug: "tomorrow" }
  ]);
}

function getFilterConfig() {
  return JSON.stringify({});
}

function _gvDateOffset(days) {
  var d = new Date(Date.now() + days * 86400000);
  var y = d.getFullYear();
  var m = String(d.getMonth() + 1);
  if (m.length < 2) m = "0" + m;
  var day = String(d.getDate());
  if (day.length < 2) day = "0" + day;
  return y + "-" + m + "-" + day;
}

function _gvHeaders() {
  return "|Origin=" + encodeURIComponent("https://gavangvip.biz") +
    "&Referer=" + encodeURIComponent("https://gavangvip.biz/");
}

function getUrlList(slug, filtersJson) {
  var offset = slug === "tomorrow" ? 1 : 0;
  var dateStr = _gvDateOffset(offset);
  return "https://seo.alpro-api-service.com/v1/match-list?begin_date=" + dateStr +
    "&end_date=" + dateStr + "&brand=gavangvip.biz" + _gvHeaders();
}

function getUrlSearch(keyword, filtersJson) {
  var dateStr = _gvDateOffset(0);
  return "https://seo.alpro-api-service.com/v1/match-list?begin_date=" + dateStr +
    "&end_date=" + dateStr + "&brand=gavangvip.biz" + _gvHeaders() +
    "|data:" + encodeURIComponent(keyword || "");
}

function getUrlDetail(slug) {
  var s = String(slug || "").trim();
  if (!s) return "";
  if (s.indexOf("stream::") === 0) {
    var parts = s.split("::");
    var matchId = parts[1] || "";
    var streamId = parts[2] || "";
    return "https://seo.alpro-api-service.com/v2/match-streams/" +
      encodeURIComponent(matchId) + "?brand=gavangvip.biz" + _gvHeaders() +
      "|data:" + encodeURIComponent(streamId);
  }
  return "https://seo.alpro-api-service.com/v2/match-streams/" +
    encodeURIComponent(s) + "?brand=gavangvip.biz" + _gvHeaders();
}

function getUrlCategories() { return ""; }
function getUrlCountries() { return ""; }
function getUrlYears() { return ""; }

function parseListResponse(apiResponseJson) {
  try {
    var json = JSON.parse(apiResponseJson);
    var list = Array.isArray(json.data) ? json.data : (Array.isArray(json) ? json : []);
    var items = list.map(function (m) {
      var home = m.home_team || {};
      var away = m.away_team || {};
      var comp = m.competition || {};
      return {
        id: String(m.id || m.match_id || ""),
        title: (home.name || "Home") + " vs " + (away.name || "Away"),
        posterUrl: home.logo || away.logo || "",
        quality: comp.name || m.status_name || "LIVE"
      };
    }).filter(function (x) { return !!x.id; });
    return JSON.stringify({
      items: items,
      pagination: { currentPage: 1, totalPages: 1, totalItems: items.length }
    });
  } catch (e) {
    return JSON.stringify({ items: [], pagination: { currentPage: 1, totalPages: 1 } });
  }
}

function parseSearchResponse(apiResponseJson, apiUrl) {
  var parsed = JSON.parse(parseListResponse(apiResponseJson));
  var idx = String(apiUrl || "").indexOf("|data:");
  var kw = idx >= 0 ? decodeURIComponent(apiUrl.slice(idx + 6)).toLowerCase().trim() : "";
  if (kw) {
    parsed.items = parsed.items.filter(function (x) {
      return x.title.toLowerCase().indexOf(kw) !== -1;
    });
  }
  return JSON.stringify(parsed);
}

function parseMovieDetail(apiResponseJson, apiUrl) {
  try {
    var json = JSON.parse(apiResponseJson);
    var data = json.data || json;
    var matchId = String(data.match_id || data.id || "");
    var rooms = Array.isArray(data.streams) ? data.streams : (Array.isArray(data) ? data : []);
    var episodes = [];
    for (var i = 0; i < rooms.length; i++) {
      var r = rooms[i] || {};
      var sid = String(r.stream_id || r.id || "");
      if (!sid) continue;
      episodes.push({
        id: "stream::" + matchId + "::" + sid,
        name: r.commentator_name || r.name || ("Phòng " + (i + 1)),
        slug: sid
      });
    }
    return JSON.stringify({
      title: data.title || "Trực tiếp bóng đá",
      servers: episodes.length > 0 ? [{ name: "Bình luận viên", episodes: episodes }] : []
    });
  } catch (e) {
    return JSON.stringify({ title: "", servers: [] });
  }
}

function parseDetailResponse(apiResponseJson, apiUrl) {
  var idx = String(apiUrl || "").indexOf("|data:");
  var streamId = idx >= 0 ? decodeURIComponent(apiUrl.slice(idx + 6)) : "";
  return JSON.stringify({
    isEmbed: false,
    url: streamId ? ("https://playback.livetl005.com/live/" + streamId + ".m3u8") : "",
    headers: {
      "Origin": "https://playyyz5.cc",
      "Referer": "https://playyyz5.cc/",
      "User-Agent": "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36"
    }
  });
}


function parseEmbedResponse(html, sourceUrl) { return JSON.stringify({ url: "", isEmbed: false }); }
function parseCategoriesResponse(html) { return "[]"; }
function parseCountriesResponse(html) { return "[]"; }
function parseYearsResponse(html) { return "[]"; }
