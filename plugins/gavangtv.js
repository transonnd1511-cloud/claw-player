/**
 * GaVang TV Football Live Plugin for Claw Media
 * Match list: SSR HTML from baseUrl (data-match-uuid)
 * Match metadata & streams: https://seo.alpro-api-service.com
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

async function fetchText(url, extraHeaders = {}) {
  const { baseUrl, userAgent } = getConfig();
  const res = await Claw.http.get(url, {
    Accept: 'text/html,application/json,*/*',
    'User-Agent': userAgent,
    Origin: baseUrl,
    Referer: `${baseUrl}/`,
    ...extraHeaders,
  });
  if (res.status < 200 || res.status >= 300) {
    throw new Error(`HTTP ${res.status} when requesting ${url}`);
  }
  return typeof res.body === 'string' ? res.body : JSON.stringify(res.body);
}

async function fetchJson(url) {
  const body = await fetchText(url, { Accept: 'application/json' });
  return JSON.parse(body);
}

function extractMatchUuids(html) {
  const uuids = [];
  const seen = Object.create(null);
  const regex = /data-match-uuid=["']([a-zA-Z0-9_-]+)["']/gi;
  let m;
  while ((m = regex.exec(html)) !== null) {
    const id = m[1].trim();
    if (id && !seen[id]) {
      seen[id] = true;
      uuids.push(id);
    }
  }
  return uuids;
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

function isLiveStatus(status, statusName) {
  const s = Number(status);
  if (s >= 2 && s <= 7) return true;
  const name = String(statusName || '').toUpperCase();
  return name === '1H' || name === '2H' || name === 'HT' || name === 'ET' || name === 'LIVE';
}

function mapMatchItem(detail) {
  const home = detail.home_team || {};
  const away = detail.away_team || {};
  const homeName = String(home.name || 'Home');
  const awayName = String(away.name || 'Away');
  const live = isLiveStatus(detail.status, detail.status_name);
  const finished = Boolean(detail.finished) || Number(detail.status) === 8;

  const hScore = Array.isArray(detail.home_scores) ? detail.home_scores[0] : 0;
  const aScore = Array.isArray(detail.away_scores) ? detail.away_scores[0] : 0;
  const scoreText = live || finished ? `${hScore ?? 0} - ${aScore ?? 0}` : formatKickoff(detail.match_time);
  const statusLabel = live
    ? `LIVE ${detail.status_name || ''}`.trim()
    : finished
      ? 'FT'
      : 'Sắp đá';

  return {
    id: String(detail.uuid),
    title: `${homeName} vs ${awayName}`,
    posterUrl: home.logo || away.logo || null,
    subtitle: [statusLabel, scoreText].filter(Boolean).join(' • '),
    type: 'movie',
    badge: live ? 'LIVE' : (detail.status_name ? String(detail.status_name) : 'FOOTBALL'),
    _isLive: live,
    _isFinished: finished,
    _matchTime: Number(detail.match_time || 0),
  };
}

function stripInternal(item) {
  return {
    id: item.id,
    title: item.title,
    posterUrl: item.posterUrl,
    subtitle: item.subtitle,
    type: item.type,
    badge: item.badge,
  };
}

async function loadMatches(limit = 30) {
  const { baseUrl, apiBase } = getConfig();
  const html = await fetchText(`${baseUrl}/`);
  const uuids = extractMatchUuids(html).slice(0, limit);
  if (uuids.length === 0) {
    return [];
  }

  const settled = await Promise.allSettled(
    uuids.map((uuid) =>
      fetchJson(`${apiBase}/v1/match-details?uuid=${encodeURIComponent(uuid)}&lang=en`)
    )
  );

  return settled
    .filter((r) => r.status === 'fulfilled' && r.value && r.value.uuid)
    .map((r) => mapMatchItem(r.value));
}

async function getCategories() {
  return [
    { id: 'all', name: 'Tất cả trận' },
    { id: 'live', name: 'Đang trực tiếp' },
    { id: 'upcoming', name: 'Sắp diễn ra' },
  ];
}

async function getHomeSections() {
  Claw.log('info', 'GaVangTV getHomeSections');
  const matches = await loadMatches(28);
  const live = matches.filter((m) => m._isLive).map(stripInternal);
  const upcoming = matches.filter((m) => !m._isLive && !m._isFinished).map(stripInternal);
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
      title: 'Trận Đấu Nổi Bật',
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
      items: upcoming.slice(0, 16),
    });
  }

  return sections;
}

async function getHome(page = 1, categoryId = null) {
  if (Number(page) > 1) {
    return { items: [], hasNextPage: false };
  }
  const matches = await loadMatches(36);
  const cat = String(categoryId || 'all').trim();
  let filtered = matches;
  if (cat === 'live') {
    filtered = matches.filter((m) => m._isLive);
  } else if (cat === 'upcoming') {
    filtered = matches.filter((m) => !m._isLive && !m._isFinished);
  }
  return {
    items: filtered.map(stripInternal),
    hasNextPage: false,
  };
}

async function search(query, page = 1) {
  if (Number(page) > 1) {
    return { items: [], hasNextPage: false };
  }
  const q = String(query || '').trim().toLowerCase();
  if (!q) {
    return { items: [], hasNextPage: false };
  }
  const matches = await loadMatches(36);
  return {
    items: matches
      .filter((m) => m.title.toLowerCase().includes(q))
      .map(stripInternal),
    hasNextPage: false,
  };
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

function ifNonEmpty(v) {
  const s = v == null ? '' : String(v).trim();
  return s.length > 0 ? s : null;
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
