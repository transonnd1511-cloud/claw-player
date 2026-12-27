/**
 * TopGai Movie Plugin for Claw Media
 */

function getConfig() {
  const cfg = typeof Claw !== 'undefined' && Claw.config ? Claw.config : {};
  return {
    baseUrl: String(cfg.baseUrl || 'https://topgai.net').replace(/\/+$/, ''),
    userAgent: String(
      cfg.userAgent ||
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36'
    ),
    referer: String(cfg.referer || 'https://topgai.net/'),
  };
}

function decodeHtmlAttr(text) {
  if (!text) return '';
  return String(text)
    .replace(/&amp;/g, '&')
    .replace(/&quot;|&#034;|&#34;/g, '"')
    .replace(/&#039;|&#39;|&#8217;/g, "'")
    .replace(/&#8211;/g, '-')
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&nbsp;/g, ' ')
    .replace(/&#(\d+);/g, (_, dec) => String.fromCodePoint(parseInt(dec, 10)))
    .replace(/&#x([0-9a-f]+);/gi, (_, hex) =>
      String.fromCodePoint(parseInt(hex, 16))
    )
    .trim();
}

function cleanText(text) {
  if (!text) return '';
  return decodeHtmlAttr(
    String(text)
      .replace(/<br\s*\/?>/gi, '\n')
      .replace(/<[^>]*>/g, '')
  )
    .replace(/[ \t]+/g, ' ')
    .replace(/\n{3,}/g, '\n\n')
    .trim();
}

function normalizeUrl(rawUrl, baseUrl) {
  if (!rawUrl) return '';
  const trimmed = decodeHtmlAttr(rawUrl);
  if (!trimmed) return '';
  if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
    return trimmed;
  }
  if (trimmed.startsWith('//')) {
    return `https:${trimmed}`;
  }
  const cleanPath = trimmed.replace(/^\/+/, '');
  return `${baseUrl}/${cleanPath}`;
}

function originFromUrl(rawUrl) {
  const match = String(rawUrl || '').match(/^(https?:\/\/[^/]+)/i);
  return match ? match[1] : '';
}

function hostFromUrl(rawUrl) {
  const match = String(rawUrl || '').match(/^https?:\/\/([^/:]+)/i);
  return match ? match[1] : 'topgai.net';
}

function slugFromUrl(rawUrl, baseUrl) {
  const full = normalizeUrl(rawUrl, baseUrl);
  return full.replace(/^https?:\/\/[^/]+\/?/i, '').replace(/\/+$/, '');
}

async function fetchHtml(url, customReferer) {
  const { userAgent, referer } = getConfig();
  const res = await Claw.http.get(url, {
    Accept: 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
    'User-Agent': userAgent,
    Referer: customReferer || referer,
  });
  if (res.status < 200 || res.status >= 300) {
    throw new Error(`HTTP ${res.status} when requesting ${url}`);
  }
  return typeof res.body === 'string' ? res.body : String(res.body || '');
}

function parseListResponse(html, page, baseUrl) {
  const items = [];
  const seen = Object.create(null);

  const linkRegex =
    /<a[^>]+class=["'][^"']*\bvideo-item__thumb\b[^"']*["'][^>]*>([\s\S]*?)<\/a>/gi;
  let match;
  while ((match = linkRegex.exec(html)) !== null) {
    const tag = match[0];
    const inner = match[1];

    const hrefMatch = tag.match(/\bhref=["']([^"']+)["']/i);
    if (!hrefMatch) continue;
    const slug = slugFromUrl(hrefMatch[1], baseUrl);
    if (!slug || !slug.startsWith('phim-sex/') || seen[slug]) continue;

    const imgMatch = inner.match(/<img[^>]*>/i);
    let posterUrl = null;
    let altTitle = '';
    if (imgMatch) {
      const imgTag = imgMatch[0];
      const srcMatch =
        imgTag.match(/\bdata-src=["']([^"']+)["']/i) ||
        imgTag.match(/\bdata-original=["']([^"']+)["']/i) ||
        imgTag.match(/\bdata-lazy-src=["']([^"']+)["']/i) ||
        imgTag.match(/\bsrc=["'](?!data:)([^"']+)["']/i);
      if (srcMatch) {
        posterUrl = normalizeUrl(srcMatch[1], baseUrl);
      }
      const altMatch = imgTag.match(/\balt=["']([^"']+)["']/i);
      if (altMatch) altTitle = cleanText(altMatch[1]);
    }

    const titleAttrMatch = tag.match(/\btitle=["']([^"']+)["']/i);
    const title = titleAttrMatch
      ? cleanText(titleAttrMatch[1])
      : altTitle || slug;

    items.push({
      id: slug,
      title: title || 'Unknown',
      posterUrl,
      type: 'movie',
    });
    seen[slug] = true;
  }

  let hasNext = false;
  const currentPage = Math.max(1, Number(page) || 1);
  const pageRegex = /href=["'][^"']*\bpage=(\d+)[^"']*["']/gi;
  let pm;
  while ((pm = pageRegex.exec(html)) !== null) {
    if (parseInt(pm[1], 10) > currentPage) {
      hasNext = true;
      break;
    }
  }

  return { items, hasNext };
}

async function getCategories() {
  return [
    { id: 'latest', name: 'Mới nhất' },
    { id: 'sex/phim-sex-vietsub', name: 'Phim sex Vietsub' },
    { id: 'sex/khong-che', name: 'Phim sex không che' },
    { id: 'sex/jav-hd', name: 'JAV HD' },
    { id: 'sex/phim-sex-hoc-sinh', name: 'Sex học sinh' },
    { id: 'sex/phim-sex-vung-trom', name: 'Vụng trộm - Ngoại tình' },
    { id: 'sex/phim-sex-hiep-dam', name: 'Sex hiếp dâm' },
    { id: 'sex/phim-sex-loan-luan', name: 'Loạn Luân' },
    { id: 'sex/phim-cap-3', name: 'Phim Cấp 3' },
    { id: 'sex/phim-sex-trung-quoc', name: 'Trung Quốc' },
    { id: 'sex/phim-sex-chau-au', name: 'Sex Mỹ - Châu Âu' },
    { id: 'sex/phim-sex-hd', name: 'Phim sex HD' },
    { id: 'sex/xvideos', name: 'XVIDEOS' },
    { id: 'sex/xnxx', name: 'XNXX' },
    { id: 'sex/sextop1', name: 'Sextop1' },
  ];
}

async function getHome(page = 1, categoryId = 'latest') {
  const { baseUrl } = getConfig();
  const pageNum = Math.max(1, Number(page) || 1);
  const cat = String(categoryId || 'latest').replace(/^\/+|\/+$/g, '');

  let url;
  if (!cat || cat === 'latest') {
    url = pageNum <= 1 ? `${baseUrl}/` : `${baseUrl}/?page=${pageNum}`;
  } else {
    const catPath =
      cat.startsWith('sex/') || cat.startsWith('tag/') || cat.startsWith('trang/')
        ? cat
        : `sex/${cat}`;
    url =
      pageNum <= 1
        ? `${baseUrl}/${catPath}`
        : `${baseUrl}/${catPath}?page=${pageNum}`;
  }

  Claw.log('info', `TopGai getHome url=${url}`);
  const html = await fetchHtml(url);
  return parseListResponse(html, pageNum, baseUrl);
}

async function search(keyword, page = 1) {
  const { baseUrl } = getConfig();
  const q = String(keyword || '').trim();
  if (!q) {
    return { items: [], hasNext: false };
  }
  const pageNum = Math.max(1, Number(page) || 1);
  const url =
    pageNum <= 1
      ? `${baseUrl}/search?k=${encodeURIComponent(q)}`
      : `${baseUrl}/search?k=${encodeURIComponent(q)}&page=${pageNum}`;

  Claw.log('info', `TopGai search url=${url}`);
  const html = await fetchHtml(url);
  return parseListResponse(html, pageNum, baseUrl);
}

async function getDetail(id) {
  const { baseUrl } = getConfig();
  const rawSlug = String(id || '').replace(/^\/+|\/+$/g, '');
  if (!rawSlug) {
    throw new Error('Missing video id');
  }
  const slug = rawSlug.startsWith('phim-sex/')
    ? rawSlug
    : `phim-sex/${rawSlug}`;
  const url = `${baseUrl}/${slug}`;
  Claw.log('info', `TopGai getDetail url=${url}`);

  const html = await fetchHtml(url);

  const h1Match = html.match(/<h1[^>]*>([\s\S]*?)<\/h1>/i);
  const ogTitleMatch = html.match(
    /<meta[^>]+property=["']og:title["'][^>]+content=["']([^"']+)["']/i
  );
  const title = h1Match
    ? cleanText(h1Match[1])
    : ogTitleMatch
      ? cleanText(ogTitleMatch[1])
      : slug;

  const ogImgMatch = html.match(
    /<meta[^>]+property=["']og:image["'][^>]+content=["']([^"']+)["']/i
  );
  const posterUrl = ogImgMatch ? normalizeUrl(ogImgMatch[1], baseUrl) : null;

  const ogDescMatch = html.match(
    /<meta[^>]+property=["']og:description["'][^>]+content=["']([^"']+)["']/i
  );
  const description = ogDescMatch ? cleanText(ogDescMatch[1]) : '';

  const tags = [];
  const seenTags = Object.create(null);
  const tagRegex =
    /<a[^>]+href=["'][^"']*\/(?:sex|tag|dien-vien)\/[^"']+["'][^>]*>([\s\S]*?)<\/a>/gi;
  let tm;
  while ((tm = tagRegex.exec(html)) !== null) {
    const t = cleanText(tm[1]).split('\n')[0].trim();
    if (t && t.length <= 40 && !seenTags[t]) {
      seenTags[t] = true;
      tags.push(t);
    }
  }

  return {
    id: slug,
    title: title || 'Unknown',
    posterUrl,
    description,
    tags: tags.slice(0, 12),
    servers: [
      {
        name: 'Server',
        episodes: [
          {
            id: slug,
            name: 'Full',
          },
        ],
      },
    ],
  };
}

function addResolvedSources(
  sources,
  embedOrigin,
  labelPrefix,
  userAgent,
  hlsStreams,
  seenUrls
) {
  if (!Array.isArray(sources)) return 0;
  let added = 0;
  for (const src of sources) {
    if (!src || !src.file) continue;
    const streamUrl = normalizeUrl(src.file, embedOrigin);
    if (!streamUrl || seenUrls[streamUrl]) continue;
    seenUrls[streamUrl] = true;
    const isHls =
      streamUrl.indexOf('.m3u8') !== -1 ||
      String(src.type || '').indexOf('mpegurl') !== -1;
    const qualityLabel = src.label ? `${labelPrefix} (${src.label})` : labelPrefix;
    hlsStreams.push({
      url: streamUrl,
      quality: qualityLabel,
      type: isHls ? 'hls' : 'mp4',
      headers: {
        Referer: `${embedOrigin}/`,
        Origin: embedOrigin,
        'User-Agent': userAgent,
      },
    });
    added++;
  }
  return added;
}

async function resolveEmbedSources(
  sourceUrl,
  label,
  pageUrl,
  baseUrl,
  userAgent
) {
  const res = await Claw.http.get(sourceUrl, {
    Accept: 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
    'User-Agent': userAgent,
    Referer: pageUrl,
  });
  if (res.status < 200 || res.status >= 300) {
    throw new Error(`HTTP ${res.status} on embed ${sourceUrl}`);
  }
  const finalUrl = res.url || sourceUrl;
  const embedOrigin = originFromUrl(finalUrl) || originFromUrl(sourceUrl);
  const body = typeof res.body === 'string' ? res.body : String(res.body || '');

  const vdMatch = body.match(/window\.videoData\s*=\s*(\{[\s\S]*?\});/);
  if (!vdMatch) {
    const directM3u8 = body.match(/https?:\/\/[^"'\s<>\\]+\.m3u8[^"'\s<>\\]*/i);
    if (directM3u8) {
      return {
        embedOrigin,
        sources: [
          {
            file: directM3u8[0],
            label: 'HLS',
            type: 'application/vnd.apple.mpegurl',
          },
        ],
      };
    }
    return { embedOrigin, sources: [] };
  }

  const videoData = JSON.parse(vdMatch[1]);
  if (Array.isArray(videoData.sources) && videoData.sources.length > 0) {
    return { embedOrigin, sources: videoData.sources };
  }

  if (videoData.id) {
    const domain = videoData.domain || hostFromUrl(baseUrl);
    const configUrl = `${embedOrigin}/videos/${encodeURIComponent(
      videoData.id
    )}/config?d=${encodeURIComponent(domain)}`;
    const cfgRes = await Claw.http.post(configUrl, '{}', {
      Accept: 'application/json, text/plain, */*',
      'Content-Type': 'application/json',
      Referer: finalUrl,
      Origin: embedOrigin,
      'User-Agent': userAgent,
    });
    if (cfgRes.status >= 200 && cfgRes.status < 300) {
      const cfgJson = JSON.parse(
        typeof cfgRes.body === 'string'
          ? cfgRes.body
          : String(cfgRes.body || '{}')
      );
      if (Array.isArray(cfgJson.sources) && cfgJson.sources.length > 0) {
        return { embedOrigin, sources: cfgJson.sources };
      }
    }
  }

  return { embedOrigin, sources: [] };
}

async function getStream(episodeId) {
  const { baseUrl, userAgent, referer } = getConfig();
  const rawSlug = String(episodeId || '').replace(/^\/+|\/+$/g, '');
  if (!rawSlug) {
    throw new Error('Missing episodeId');
  }
  const slug = rawSlug.startsWith('phim-sex/')
    ? rawSlug
    : `phim-sex/${rawSlug}`;
  const pageUrl = `${baseUrl}/${slug}`;
  Claw.log('info', `TopGai getStream url=${pageUrl}`);

  const html = await fetchHtml(pageUrl, referer);

  const candidates = [];
  const seenSources = Object.create(null);
  const btnRegex =
    /<button[^>]+class=["'][^"']*\bset-player-source\b[^"']*["'][^>]*>([\s\S]*?)<\/button>/gi;
  let bm;
  while ((bm = btnRegex.exec(html)) !== null) {
    const tag = bm[0];
    const sourceMatch = tag.match(/\bdata-source=["']([^"']+)["']/i);
    if (!sourceMatch) continue;
    const sourceUrl = decodeHtmlAttr(sourceMatch[1]);
    if (!sourceUrl || seenSources[sourceUrl]) continue;
    seenSources[sourceUrl] = true;
    const label = cleanText(bm[1]) || `Server ${candidates.length + 1}`;
    candidates.push({ sourceUrl, label });
  }

  if (candidates.length === 0) {
    throw new Error(`No video sources found on ${pageUrl}`);
  }

  const hlsStreams = [];
  const embedStreams = [];
  const seenUrls = Object.create(null);

  for (const cand of candidates) {
    try {
      const resolved = await resolveEmbedSources(
        cand.sourceUrl,
        cand.label,
        pageUrl,
        baseUrl,
        userAgent
      );
      const count = addResolvedSources(
        resolved.sources,
        resolved.embedOrigin,
        cand.label,
        userAgent,
        hlsStreams,
        seenUrls
      );
      if (count === 0 && !seenUrls[cand.sourceUrl]) {
        seenUrls[cand.sourceUrl] = true;
        embedStreams.push({
          url: cand.sourceUrl,
          quality: `${cand.label} (Embed)`,
          type: 'embed',
          headers: {
            Referer: pageUrl,
            'User-Agent': userAgent,
          },
        });
      }
    } catch (err) {
      Claw.log('warn', `TopGai server ${cand.label} error: ${err.message}`);
      if (!seenUrls[cand.sourceUrl]) {
        seenUrls[cand.sourceUrl] = true;
        embedStreams.push({
          url: cand.sourceUrl,
          quality: `${cand.label} (Embed)`,
          type: 'embed',
          headers: {
            Referer: pageUrl,
            'User-Agent': userAgent,
          },
        });
      }
    }
  }

  const streams = hlsStreams.concat(embedStreams);
  if (streams.length === 0) {
    throw new Error(`Failed to resolve any stream for ${pageUrl}`);
  }

  return { streams };
}

module.exports = {
  getCategories,
  getHome,
  search,
  getDetail,
  getStream,
};
