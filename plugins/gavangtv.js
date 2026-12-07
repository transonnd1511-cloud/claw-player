/**
 * GaVang TV Football Live Plugin for Claw Media
 * Match list & metadata: https://seo.alpro-api-service.com/v1/match-list
 * Match streams: https://seo.alpro-api-service.com/v2/match-streams
 * HLS playback: https://playback.livetl005.com/live/{streamId}.m3u8
 */

function getConfig() {
  const cfg = (typeof Claw !== 'undefined' && Claw.config) ? Claw.config : {};
  return {
    baseUrl: String(cfg.baseUrl || 'https://gavangvip.biz').replace(/\/+$/, ''),
    apiBase: String(cfg.apiBase || 'https://seo.alpro-api-service.com').replace(/\/+$/, ''),
    playbackBase: String(cfg.playbackBase || 'https://playback.livetl005.com').replace(/\/+$/, ''),
    playerReferer: String(cfg.playerReferer || 'https://playyyz5.cc/'),
    playerOrigin: String(cfg.playerOrigin || 'https://playyyz5.cc'),
    userAgent: String(
      cfg.userAgent ||
        'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36'
    ),
    brandParam: String(cfg.brandParam || 'gavangvip.biz'),
  };
}

async function fetchJson(url) {
  const { baseUrl, userAgent } = getConfig();
  const res = await Claw.http.get(url, {
    Accept: 'application/json, */*',
    'User-Agent': userAgent,
    Origin: baseUrl,
    Referer: `${baseUrl}/`,
  });
  if (res.status < 200 || res.status >= 300) {
    throw new Error(`HTTP ${res.status} when requesting ${url}`);
  }
  return typeof res.body === 'string' ? JSON.parse(res.body) : res.body;
}

function isoDateOffset(daysOffset) {
  const d = new Date(Date.now() + daysOffset * 86400 * 1000);
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, '0');
  const day = String(d.getDate()).padStart(2, '0');
  return `${y}-${m}-${day}`;
}

function formatKickoff(unixSeconds) {
  const ts = Number(unixSeconds);
  if (!Number.isFinite(ts) || ts <= 0) return '';
  const d = new Date(ts * 1000);
  const hh = String(d.getHours()).padStart(2, '0');
  const mm = String(d.getMinutes()).padStart(2, '0');
  const dd = String(d.getDate()).padStart(2, '0');
  const mo = String(d.getMonth() + 1).padStart(2, '0');
  return `${hh}:${mm} ${dd}/${mo}`;
}

function classifyStatus(detail) {
  const statusId = Number(detail.status_id != null ? detail.status_id : detail.status);
  const statusName = String(detail.status_name || '').toUpperCase();

  if (
    (statusId >= 2 && statusId <= 7) ||
    statusName === '1H' ||
    statusName === '2H' ||
    statusName === 'HT' ||
    statusName === 'ET' ||
    statusName === 'PEN' ||
    statusName === 'LIVE'
  ) {
    return 'live';
  }
  if (statusId === 8 || statusName === 'FT' || Boolean(detail.finished)) {
    return 'finished';
  }
  if (statusId === 1 || statusName === 'NS') {
    return 'upcoming';
  }
  return 'other'; // PS (9), INT (10), Cut in half (11), TBD (13), etc.
}

function mapMatchItem(detail) {
  const home = detail.home_team || {};
  const away = detail.away_team || {};
  const comp = detail.competition || {};
  const homeName = String(home.name || 'Home');
  const awayName = String(away.name || 'Away');
  const bucket = classifyStatus(detail);

  const hScore = Array.isArray(detail.home_scores) ? detail.home_scores[0] : 0;
  const aScore = Array.isArray(detail.away_scores) ? detail.away_scores[0] : 0;
  const scoreText =
    bucket === 'live' || bucket === 'finished'
      ? `${hScore ?? 0} - ${aScore ?? 0}`
      : formatKickoff(detail.match_time);

  const statusLabel =
    bucket === 'live'
      ? `LIVE ${detail.status_name || ''}`.trim()
      : bucket === 'finished'
        ? 'FT'
        : bucket === 'upcoming'
          ? 'Sắp đá'
          : String(detail.status_name || 'Hoãn');
  const compName = comp.name ? String(comp.name) : '';

  return {
    id: String(detail.uuid),
    title: `${homeName} vs ${awayName}`,
    posterUrl: home.logo || away.logo || comp.logo || null,
    secondaryPosterUrl: away.logo || null,
    subtitle: [statusLabel, scoreText, compName].filter(Boolean).join(' • '),
    type: 'sports',
    badge:
      bucket === 'live'
        ? 'LIVE'
        : (detail.status_name ? String(detail.status_name) : 'FOOTBALL'),
    _bucket: bucket,
    _matchTime: Number(detail.match_time || 0),
    _sort: Number(comp.sort || 999),
  };
}

function stripInternal(item) {
  return {
    id: item.id,
    title: item.title,
    posterUrl: item.posterUrl,
    secondaryPosterUrl: item.secondaryPosterUrl,
    subtitle: item.subtitle,
    type: item.type,
    badge: item.badge,
  };
}

async function fetchDayMatches(dateStr) {
  const { apiBase } = getConfig();
  const raw = await fetchJson(
    `${apiBase}/v1/match-list?date=${encodeURIComponent(dateStr)}&sport_id=1`
  );
  return Array.isArray(raw)
    ? raw
    : (raw && Array.isArray(raw.data) ? raw.data : []);
}

async function loadMatches() {
  const dates = [isoDateOffset(0), isoDateOffset(-1)];
  const settled = await Promise.allSettled(dates.map(fetchDayMatches));

  const byUuid = Object.create(null);
  for (const res of settled) {
    if (res.status !== 'fulfilled') continue;
    for (const m of res.value) {
      if (!m || !m.uuid || !m.home_team || !m.away_team) continue;
      if (!byUuid[m.uuid]) {
        byUuid[m.uuid] = m;
      }
    }
  }

  const bucketRank = { live: 0, upcoming: 1, finished: 2, other: 3 };
  const mapped = Object.keys(byUuid).map((id) => mapMatchItem(byUuid[id]));

  mapped.sort((a, b) => {
    const ra = bucketRank[a._bucket];
    const rb = bucketRank[b._bucket];
    if (ra !== rb) return ra - rb;
    if (a._bucket === 'finished') {
      return b._matchTime - a._matchTime;
    }
    return a._matchTime - b._matchTime;
  });

  return mapped;
}

async function getCategories() {
  return [
    { id: 'all', name: 'Tất cả trận' },
    { id: 'live', name: 'Đang trực tiếp' },
    { id: 'upcoming', name: 'Sắp diễn ra' },
    { id: 'finished', name: 'Đã kết thúc' },
  ];
}

async function getHomeSections() {
  Claw.log('info', 'GaVangTV getHomeSections');
  const matches = await loadMatches();
  const live = matches.filter((m) => m._bucket === 'live').map(stripInternal);
  const upcoming = matches.filter((m) => m._bucket === 'upcoming').map(stripInternal);
  const all = matches.map(stripInternal);

  const sections = [];
  if (live.length > 0) {
    sections.push({
      id: 'live-now',
      title: 'Đang Trực Tiếp',
      categoryId: 'live',
      layout: 'hero',
      items: live.slice(0, 8),
    });
  } else if (all.length > 0) {
    sections.push({
      id: 'featured-matches',
      title: 'Trận Đấu Hôm Nay',
      categoryId: 'all',
      layout: 'hero',
      items: all.slice(0, 8),
    });
  }

  if (upcoming.length > 0) {
    sections.push({
      id: 'upcoming-matches',
      title: 'Sắp Diễn Ra',
      categoryId: 'upcoming',
      layout: 'horizontal',
      items: upcoming.slice(0, 20),
    });
  }

  return sections;
}

async function getHome(page = 1, categoryId = null) {
  const pageNum = Math.max(1, Number(page) || 1);
  const pageSize = 40;
  const matches = await loadMatches();
  const cat = String(categoryId || 'all').trim();
  let filtered = matches;
  if (cat === 'live') {
    filtered = matches.filter((m) => m._bucket === 'live');
  } else if (cat === 'upcoming') {
    filtered = matches.filter((m) => m._bucket === 'upcoming');
  } else if (cat === 'finished') {
    filtered = matches.filter((m) => m._bucket === 'finished');
  }
  const start = (pageNum - 1) * pageSize;
  const slice = filtered.slice(start, start + pageSize).map(stripInternal);
  return {
    items: slice,
    hasNextPage: start + pageSize < filtered.length,
  };
}

async function search(query, page = 1) {
  const pageNum = Math.max(1, Number(page) || 1);
  const pageSize = 30;
  const q = String(query || '').trim().toLowerCase();
  if (!q) {
    return { items: [], hasNextPage: false };
  }
  const matches = await loadMatches();
  const hits = matches.filter(
    (m) =>
      m.title.toLowerCase().includes(q) ||
      (m.subtitle && m.subtitle.toLowerCase().includes(q))
  );
  const start = (pageNum - 1) * pageSize;
  return {
    items: hits.slice(start, start + pageSize).map(stripInternal),
    hasNextPage: start + pageSize < hits.length,
  };
}

function ifNonEmpty(v) {
  const s = v == null ? '' : String(v).trim();
  return s.length > 0 ? s : null;
}

async function getDetail(id) {
  const { apiBase, brandParam } = getConfig();
  const uuid = String(id || '').trim();
  if (!uuid) {
    throw new Error('Match uuid is required');
  }

  const [detail, streamsRes] = await Promise.all([
    fetchJson(`${apiBase}/v1/match-details?uuid=${encodeURIComponent(uuid)}&lang=en`),
    fetchJson(
      `${apiBase}/v2/match-streams?match=${encodeURIComponent(uuid)}&sport=football&b=${encodeURIComponent(brandParam)}`
    ).catch(() => ({ sources: [] })),
  ]);

  const home = detail.home_team || {};
  const away = detail.away_team || {};
  const title = `${home.name || 'Home'} vs ${away.name || 'Away'}`;
  const roundName = detail.round && detail.round.name ? String(detail.round.name) : '';
  const kickoff = formatKickoff(detail.match_time);
  const sources = Array.isArray(streamsRes && streamsRes.sources)
    ? streamsRes.sources.filter((s) => s && s.streamId)
    : [];

  const episodes = sources.map((s) => ({
    id: `${uuid}::${s.streamId}`,
    name: `BLV ${s.name || 'Live'}`,
  }));

  return {
    id: uuid,
    title,
    posterUrl: home.logo || away.logo || null,
    description: [roundName, kickoff, detail.status_name].filter(Boolean).join(' • '),
    tags: ['Football', ifNonEmpty(roundName), ifNonEmpty(detail.status_name)].filter(Boolean),
    servers: episodes.length > 0
      ? [{ name: 'Trực tiếp HLS', episodes }]
      : [],
    chapters: [],
  };
}

async function getStream(episodeId) {
  const { apiBase, playbackBase, playerReferer, playerOrigin, userAgent, brandParam } =
    getConfig();
  const raw = String(episodeId || '').trim();
  const parts = raw.split('::');
  const uuid = parts[0];
  const preferredStreamId = parts[1] || '';

  const streamsRes = await fetchJson(
    `${apiBase}/v2/match-streams?match=${encodeURIComponent(uuid)}&sport=football&b=${encodeURIComponent(brandParam)}`
  );
  const sources = Array.isArray(streamsRes && streamsRes.sources)
    ? streamsRes.sources.filter((s) => s && s.streamId)
    : [];

  const streams = [];
  for (const s of sources) {
    const streamObj = {
      url: `${playbackBase}/live/${s.streamId}.m3u8`,
      quality: `BLV ${s.name || 'HLS'}`,
      headers: {
        Origin: playerOrigin,
        Referer: playerReferer,
        'User-Agent': userAgent,
      },
    };
    if (s.streamId === preferredStreamId) {
      streams.unshift(streamObj);
    } else {
      streams.push(streamObj);
    }
  }

  if (streams.length === 0 && preferredStreamId) {
    streams.push({
      url: `${playbackBase}/live/${preferredStreamId}.m3u8`,
      quality: 'Live HLS',
      headers: {
        Origin: playerOrigin,
        Referer: playerReferer,
        'User-Agent': userAgent,
      },
    });
  }

  if (streams.length === 0) {
    throw new Error('Trận đấu hiện chưa có luồng phát trực tiếp.');
  }

  return { streams };
}

module.exports = {
  getHomeSections,
  getCategories,
  getHome,
  search,
  getDetail,
  getStream,
};
