/**
 * GaVang TV Football Live Plugin for Claw Media
 * Site: https://gavangz.pro (fallback from gavangvip.biz)
 * Match list & metadata: HTML from https://gavangz.pro/ (or alpro API when accessible)
 */

function getConfig() {
  const cfg = (typeof Claw !== 'undefined' && Claw.config) ? Claw.config : {};
  return {
    baseUrl: String(cfg.baseUrl || 'https://gavangz.pro').replace(/\/+$/, ''),
    apiBase: String(cfg.apiBase || 'https://seo.alpro-api-service.com').replace(/\/+$/, ''),
    playbackBase: String(cfg.playbackBase || 'https://playback.livetl005.com').replace(/\/+$/, ''),
    playerReferer: String(cfg.playerReferer || 'https://playyyz5.cc/'),
    playerOrigin: String(cfg.playerOrigin || 'https://playyyz5.cc'),
    userAgent: String(
      cfg.userAgent ||
        'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36'
    ),
    brandParam: String(cfg.brandParam || 'gavangz.pro'),
  };
}

function cleanText(text) {
  return String(text || '')
    .replace(/<[^>]*>/g, ' ')
    .replace(/&amp;/g, '&')
    .replace(/&quot;/g, '"')
    .replace(/&#039;/g, "'")
    .replace(/&#39;/g, "'")
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/\s+/g, ' ')
    .trim();
}

async function fetchText(url, headers) {
  const { userAgent } = getConfig();
  const res = await Claw.http.get(url, Object.assign({
    'User-Agent': userAgent,
  }, headers || {}));
  if (res.status < 200 || res.status >= 300) {
    throw new Error(`HTTP ${res.status} when requesting ${url}`);
  }
  return typeof res.body === 'string' ? res.body : String(res.body || '');
}

async function fetchJson(url) {
  const { baseUrl } = getConfig();
  const body = await fetchText(url, {
    Accept: 'application/json, */*',
    Origin: baseUrl,
    Referer: `${baseUrl}/`,
  });
  return JSON.parse(body);
}

function parseMatchesFromHtml(html, baseUrl) {
  const results = [];
  const seen = Object.create(null);

  // Split by match card anchor links pointing to /truc-tiep/<slug>/
  const anchorRe = /<a[^>]+href=["'](https?:\/\/[^"']+\/truc-tiep\/[^"']+|\/truc-tiep\/[^"']+)["'][^>]*>/gi;
  const positions = [];
  let am;
  while ((am = anchorRe.exec(html)) !== null) {
    positions.push({ url: am[1], index: am.index });
  }

  for (let i = 0; i < positions.length; i++) {
    const start = positions[i].index;
    const end = i + 1 < positions.length ? Math.min(start + 7000, positions[i + 1].index) : start + 7000;
    const block = html.slice(start, end);

    const rawUrl = positions[i].url;
    const fullUrl = rawUrl.startsWith('http') ? rawUrl : `${baseUrl}${rawUrl.startsWith('/') ? '' : '/'}${rawUrl}`;
    const slug = fullUrl.replace(/^https?:\/\/[^/]+/i, '').replace(/^\/+/, '').replace(/\/+$/, '');
    if (!slug || seen[slug]) continue;

    const compM = block.match(/bals-competition-name[^>]*>([\s\S]*?)<\/span>/i);
    const homeM = block.match(/bals-home-team-name[^>]*>([\s\S]*?)<\/div>/i);
    const awayM = block.match(/bals-away-team-name[^>]*>([\s\S]*?)<\/div>/i);
    if (!homeM || !awayM) continue;

    seen[slug] = true;
    const homeName = cleanText(homeM[1]);
    const awayName = cleanText(awayM[1]);
    const compName = compM ? cleanText(compM[1]) : 'Bóng đá';

    const logoMatches = [];
    const logoRe = /card-team-logo[^>]+data-src=["']([^"']+)["']|data-src=["']([^"']+)["'][^>]+card-team-logo/gi;
    let lm;
    while ((lm = logoRe.exec(block)) !== null) {
      logoMatches.push(lm[1] || lm[2]);
    }
    const homeLogo = logoMatches[0] || null;
    const awayLogo = logoMatches[1] || null;

    const timeSpans = [];
    const timeBlockM = block.match(/bals-match-time[^>]*>([\s\S]*?)<\/div>/i);
    if (timeBlockM) {
      const spanRe = /<span[^>]*>([\s\S]*?)<\/span>/gi;
      let sm;
      while ((sm = spanRe.exec(timeBlockM[1])) !== null) {
        const t = cleanText(sm[1]);
        if (t && t !== '•') timeSpans.push(t);
      }
    }

    const isLive = /bals-live-pill[^>]*>\s*Live\s*</i.test(block) &&
      !/bals-live-pill[^>]*style=["'][^"']*display:\s*none/i.test(block);
    const statusNameM = block.match(/bals-status-name[^>]*>([\s\S]*?)<\/span>/i);
    const statusText = statusNameM ? cleanText(statusNameM[1]) : '';
    const isFinished = /^(FT|Kết thúc|Ended)$/i.test(statusText);

    const hScoreM = block.match(/bals-home-score[^>]*>([\s\S]*?)<\/span>/i);
    const aScoreM = block.match(/bals-away-score[^>]*>([\s\S]*?)<\/span>/i);
    const hScore = hScoreM ? cleanText(hScoreM[1]) : '';
    const aScore = aScoreM ? cleanText(aScoreM[1]) : '';

    const bucket = isLive ? 'live' : (isFinished ? 'finished' : 'upcoming');
    const scoreStr = (isLive || isFinished) && hScore !== '' && aScore !== ''
      ? `${hScore} - ${aScore}`
      : (timeSpans.slice(0, 2).join(' ') || 'Sắp đá');

    const subtitleParts = [compName, scoreStr];
    if (statusText && !isFinished) subtitleParts.push(statusText);

    results.push({
      id: slug,
      title: `${homeName} vs ${awayName}`,
      posterUrl: homeLogo || awayLogo,
      subtitle: subtitleParts.filter(Boolean).join(' • '),
      type: 'sports',
      rating: null,
      ratingSource: null,
      badge: isLive ? 'LIVE' : (isFinished ? 'FT' : (timeSpans[0] || 'LIVE')),
      _bucket: bucket,
      _homeLogo: homeLogo,
      _awayLogo: awayLogo,
    });
  }

  return results;
}

async function loadMatches() {
  const { baseUrl } = getConfig();
  const html = await fetchText(`${baseUrl}/`, {
    Accept: 'text/html,application/xhtml+xml,*/*',
    Referer: `${baseUrl}/`,
  });
  return parseMatchesFromHtml(html, baseUrl);
}

function stripInternal(item) {
  return {
    id: item.id,
    title: item.title,
    posterUrl: item.posterUrl,
    subtitle: item.subtitle,
    type: item.type,
    rating: item.rating,
    ratingSource: item.ratingSource,
    badge: item.badge,
  };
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

async function getDetail(id) {
  const { baseUrl, apiBase, brandParam } = getConfig();
  const rawId = String(id || '').trim().replace(/^\/+/, '');
  if (!rawId) {
    throw new Error('Match id is required');
  }

  const matchUrl = rawId.startsWith('http') ? rawId : `${baseUrl}/${rawId}/`;
  const html = await fetchText(matchUrl, {
    Accept: 'text/html,application/xhtml+xml,*/*',
    Referer: `${baseUrl}/`,
  });

  const titleM = html.match(/<title>([^<]+)<\/title>/i);
  const h1M = html.match(/<h1[^>]*>([\s\S]*?)<\/h1>/i);
  const title = cleanText(h1M ? h1M[1] : (titleM ? titleM[1].split('|')[0] : rawId));

  const uuidM = html.match(/"match"\s*:\s*"([^"]+)"/) || html.match(/data-match-uuid=["']([^"']+)["']/i);
  const uuid = uuidM ? uuidM[1] : '';

  const logoM = html.match(/https:\/\/static\.sportsfeed\.pro\/football\/team\/[a-f0-9]+\.png/i);
  const posterUrl = logoM ? logoM[0] : null;

  const episodes = [];
  if (uuid) {
    try {
      const streamsRes = await fetchJson(
        `${apiBase}/v2/match-streams?match=${encodeURIComponent(uuid)}&sport=football&b=${encodeURIComponent(brandParam)}`
      );
      const sources = Array.isArray(streamsRes && streamsRes.sources)
        ? streamsRes.sources.filter((s) => s && s.streamId)
        : [];
      for (const s of sources) {
        episodes.push({
          id: `${uuid}::${s.streamId}`,
          name: `BLV ${s.name || 'Live'}`,
        });
      }
    } catch (_) {
      // API blocked by Cloudflare; fall back to WebView embed below.
    }
  }

  const servers = [];
  if (episodes.length > 0) {
    servers.push({ name: 'Trực tiếp HLS', episodes });
  }
  servers.push({
    name: 'Trực tiếp (WebView)',
    episodes: [
      { id: `embed::${matchUrl}`, name: 'Xem trực tiếp' },
    ],
  });

  return {
    id: rawId,
    title,
    posterUrl,
    description: title,
    tags: ['Football', 'Live'],
    servers,
    chapters: [],
  };
}

async function getStream(episodeId) {
  const { apiBase, playbackBase, playerReferer, playerOrigin, userAgent, brandParam } =
    getConfig();
  const raw = String(episodeId || '').trim();
  if (raw.startsWith('embed::')) {
    const embedUrl = raw.slice(7);
    return {
      streams: [
        {
          url: embedUrl,
          quality: 'WebView Live',
          type: 'embed',
          headers: {
            'User-Agent': userAgent,
            Referer: `${getConfig().baseUrl}/`,
          },
        },
      ],
    };
  }

  const parts = raw.split('::');
  const uuid = parts[0];
  const preferredStreamId = parts[1] || '';

  const streamsRes = await fetchJson(
    `${apiBase}/v2/match-streams?match=${encodeURIComponent(uuid)}&sport=football&b=${encodeURIComponent(brandParam)}`
  );
  const sources = Array.isArray(streamsRes && streamsRes.sources)
    ? streamsRes.sources.filter((s) => s && s.streamId)
    : [];

  if (sources.length === 0) {
    throw new Error(`No live streams available for match ${uuid}`);
  }

  const ordered = [
    ...sources.filter((s) => s.streamId === preferredStreamId),
    ...sources.filter((s) => s.streamId !== preferredStreamId),
  ];

  const streams = ordered.map((s) => ({
    url: `${playbackBase}/live/${s.streamId}.m3u8`,
    quality: `BLV ${s.name || 'Live'}`,
    type: 'hls',
    headers: {
      'User-Agent': userAgent,
      Referer: playerReferer,
      Origin: playerOrigin,
    },
  }));

  return { streams };
}

module.exports = {
  getCategories,
  getHomeSections,
  getHome,
  search,
  getDetail,
  getStream,
};
