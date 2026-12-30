/**
 * PhaLangTV Sports Live Plugin for Claw Media
 * Public API: https://api.plapi202624081158.com/matches/graph
 * Web Player: https://phalang5.tv/truc-tiep/<slug>-<id>
 */

function getConfig() {
  const cfg = (typeof Claw !== 'undefined' && Claw.config) ? Claw.config : {};
  return {
    baseUrl: String(cfg.baseUrl || 'https://phalang.com').replace(/\/+$/, ''),
    apiBase: String(cfg.apiBase || 'https://api.plapi202624081158.com').replace(/\/+$/, ''),
    userAgent: String(
      cfg.userAgent ||
        'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36'
    ),
  };
}

function defaultHeaders() {
  const { baseUrl, userAgent } = getConfig();
  return {
    'User-Agent': userAgent,
    'Content-Type': 'application/json',
    Origin: baseUrl,
    Referer: `${baseUrl}/`,
  };
}

function slugify(text) {
  return String(text || '')
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .replace(/đ/g, 'd')
    .replace(/Đ/g, 'D')
    .toLowerCase()
    .replace(/[*+~.()'"!:@]/g, '')
    .trim()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-+|-+$/g, '');
}

function formatStartTime(iso) {
  if (!iso) return { timeOnly: '', full: '' };
  const s = String(iso);
  const m = s.match(/^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2})/);
  if (!m) return { timeOnly: '', full: s };
  return {
    timeOnly: `${m[4]}:${m[5]}`,
    full: `${m[4]}:${m[5]} ${m[3]}/${m[2]}`,
  };
}

async function queryMatches(payload) {
  const { apiBase } = getConfig();
  const res = await Claw.http.post(
    `${apiBase}/matches/graph`,
    JSON.stringify(payload),
    defaultHeaders()
  );
  if (res.status < 200 || res.status >= 300) {
    throw new Error(`HTTP ${res.status} from PhaLangTV API`);
  }
  const parsed = typeof res.body === 'string' ? JSON.parse(res.body) : res.body;
  return parsed || {};
}

function mapMatchToItem(m) {
  const team1 = String(m.team_1 || '').trim();
  const team2 = String(m.team_2 || '').trim();
  const title = (team1 && team2) ? `${team1} vs ${team2}` : String(m.title || m.id || '');
  const slug = slugify(`${team1}-vs-${team2}`) || slugify(title) || 'match';
  const { timeOnly, full } = formatStartTime(m.start_date);
  const parts = [];
  if (m.league) parts.push(String(m.league).trim());
  if (full) parts.push(full);
  if (m.blv) parts.push(`BLV ${String(m.blv).trim()}`);

  return {
    id: `${m.id}::${slug}`,
    title,
    posterUrl: m.team_1_logo || null,
    secondaryPosterUrl: m.team_2_logo || null,
    subtitle: parts.join(' • '),
    type: 'sports',
    rating: null,
    ratingSource: null,
    badge: m.is_live ? 'LIVE' : (timeOnly || null),
  };
}

async function getCategories() {
  return [
    { id: 'live', name: 'Đang diễn ra' },
    { id: 'hot', name: 'Trận Hot' },
    { id: 'all', name: 'Tất cả lịch' },
  ];
}

async function getHome(page = 1, categoryId = null) {
  const cat = String(categoryId || 'live').trim() || 'live';
  const limit = 30;
  let payload;
  if (cat === 'hot') {
    payload = {
      limit,
      page,
      order_asc: 'start_date',
      queries: [
        { field: 'is_hot', type: 'equal', value: true },
        { field: 'is_top', type: 'equal', value: true },
      ],
      query_or: true,
    };
  } else if (cat === 'all') {
    payload = {
      limit,
      page,
      order_asc: 'start_date',
    };
  } else {
    payload = {
      limit,
      page,
      order_asc: 'start_date',
      queries: [{ field: 'is_live', type: 'equal', value: true }],
    };
  }

  const data = await queryMatches(payload);
  let rows = Array.isArray(data.data) ? data.data : [];
  if (cat === 'live' && page === 1 && rows.length === 0) {
    // Fallback to hot matches when no match is currently live.
    const hot = await queryMatches({
      limit,
      page: 1,
      order_asc: 'start_date',
      queries: [{ field: 'is_hot', type: 'equal', value: true }],
    });
    rows = Array.isArray(hot.data) ? hot.data : [];
  }

  const total = Number(data.total || rows.length);
  return {
    items: rows.map(mapMatchToItem),
    hasNext: page * limit < total,
  };
}

async function search(query, page = 1) {
  const q = String(query || '').trim().toLowerCase();
  if (!q) return { items: [], hasNext: false };
  const data = await queryMatches({
    limit: 80,
    page: 1,
    order_asc: 'start_date',
  });
  const rows = Array.isArray(data.data) ? data.data : [];
  const filtered = rows.filter((m) => {
    const hay = `${m.title || ''} ${m.team_1 || ''} ${m.team_2 || ''} ${m.league || ''}`.toLowerCase();
    return hay.includes(q);
  });
  return {
    items: filtered.map(mapMatchToItem),
    hasNext: false,
  };
}

async function getDetail(id) {
  const raw = String(id || '');
  const parts = raw.split('::');
  const matchId = parts[0];
  const fallbackSlug = parts[1] || 'match';
  const { baseUrl } = getConfig();

  const data = await queryMatches({
    limit: 1,
    page: 1,
    queries: [{ field: 'id', type: 'equal', value: matchId }],
  });
  const m = Array.isArray(data.data) && data.data.length > 0 ? data.data[0] : null;
  const team1 = m ? String(m.team_1 || '').trim() : '';
  const team2 = m ? String(m.team_2 || '').trim() : '';
  const title = (team1 && team2)
    ? `${team1} vs ${team2}`
    : (m && m.title ? String(m.title) : fallbackSlug);
  const slug = slugify(`${team1}-vs-${team2}`) || fallbackSlug;
  const { full } = formatStartTime(m ? m.start_date : null);

  const servers = [];
  try {
    const { apiBase } = getConfig();
    const liveRes = await Claw.http.get(`${apiBase}/match/${encodeURIComponent(matchId)}/live`, defaultHeaders());
    if (liveRes.status >= 200 && liveRes.status < 300) {
      const liveData = typeof liveRes.body === 'string' ? JSON.parse(liveRes.body) : liveRes.body;
      const addedUrls = new Set();
      const addStream = (serverName, rawUrl, epName) => {
        if (typeof rawUrl !== 'string') return;
        const u = rawUrl.trim();
        if (!/^https?:\/\//i.test(u) || addedUrls.has(u)) return;
        addedUrls.add(u);
        servers.push({
          name: serverName,
          episodes: [{ id: u, name: epName }],
        });
      };
      if (liveData && typeof liveData === 'object') {
        addStream('Server Chính', liveData.source, 'Trực tiếp');
        addStream('Server HD 1', liveData.hd_1, 'HD 1');
        addStream('Server HD 2', liveData.hd_2, 'HD 2');
      }
    }
  } catch (_) {
    // Fall back to source_live / WebView embed below.
  }

  if (servers.length === 0 && m && typeof m.source_live === 'string' && /^https?:\/\//i.test(m.source_live.trim())) {
    servers.push({
      name: 'Server Chính',
      episodes: [{ id: m.source_live.trim(), name: 'HD' }],
    });
  }
  servers.push({
    name: 'Trực tiếp (WebView)',
    episodes: [
      {
        id: `embed::${baseUrl}/truc-tiep/${slug}-${matchId}`,
        name: 'Xem trực tiếp',
      },
    ],
  });

  const tags = [];
  if (m && m.league) tags.push(String(m.league));
  tags.push('Football');
  if (m && m.is_live) tags.push('Live');

  return {
    id: raw,
    title,
    posterUrl: m ? (m.team_1_logo || null) : null,
    description: [m ? m.league : null, full, m && m.blv ? `BLV ${m.blv}` : null]
      .filter(Boolean)
      .join(' • '),
    tags,
    servers,
    chapters: [],
  };
}

async function getStream(episodeId) {
  const { baseUrl, userAgent } = getConfig();
  const raw = String(episodeId || '').trim();
  const headers = {
    'User-Agent': userAgent,
    Referer: `${baseUrl}/`,
    Origin: baseUrl,
  };
  if (raw.startsWith('embed::')) {
    return {
      streams: [
        {
          url: raw.slice('embed::'.length),
          quality: 'WebView',
          type: 'embed',
          headers,
        },
      ],
    };
  }
  return {
    streams: [
      {
        url: raw,
        quality: 'HD',
        type: raw.includes('.flv') ? 'mp4' : 'hls',
        headers,
      },
    ],
  };
}

module.exports = {
  getCategories,
  getHome,
  search,
  getDetail,
  getStream,
};
