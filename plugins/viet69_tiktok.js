/**
 * Viet69 TikTok (Short Feed) Plugin for Claw Media
 */

function getConfig() {
  const cfg = typeof Claw !== 'undefined' && Claw.config ? Claw.config : {};
  return {
    baseUrl: String(cfg.baseUrl || 'https://viet69.be').replace(/\/+$/, ''),
    userAgent: String(
      cfg.userAgent ||
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36'
    ),
    referer: String(cfg.referer || 'https://viet69.be/'),
  };
}

function decodeHtmlAttr(text) {
  if (!text) return '';
  return String(text)
    .replace(/&amp;/g, '&')
    .replace(/&quot;/g, '"')
    .replace(/&#039;|&#39;|&#8217;/g, "'")
    .replace(/&#8211;/g, '-')
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&nbsp;/g, ' ')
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
    /<a[^>]+class=["'][^"']*\bclip-link\b[^"']*["'][^>]*>([\s\S]*?)<\/a>/gi;
  let match;
  while ((match = linkRegex.exec(html)) !== null) {
    const tag = match[0];
    const inner = match[1];

    const hrefMatch = tag.match(/\bhref=["']([^"']+)["']/i);
    if (!hrefMatch) continue;
    const slug = slugFromUrl(hrefMatch[1], baseUrl);
    if (!slug || seen[slug]) continue;

    const imgMatch = inner.match(/<img[^>]*>/i);
    let posterUrl = null;
    let altTitle = '';
    if (imgMatch) {
      const imgTag = imgMatch[0];
      const srcMatch =
        imgTag.match(/\bdata-src=["']([^"']+)["']/i) ||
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
      type: 'short',
    });
    seen[slug] = true;
  }

  const currentPage = Math.max(1, Number(page) || 1);
  let hasNext = /class=["'][^"']*\bnextpostslink\b[^"']*["']/i.test(html);
  if (!hasNext) {
    const pageRegex = /\/page\/(\d+)\//gi;
    let pm;
    while ((pm = pageRegex.exec(html)) !== null) {
      if (parseInt(pm[1], 10) > currentPage) {
        hasNext = true;
        break;
      }
    }
  }

  return { items, hasNext };
}

async function getCategories() {
  return [
    { id: 'latest', name: 'Mới nhất' },
    { id: 'bai-viet', name: 'Thành viên mới' },
    { id: 'sex-viet', name: 'Phim sex Việt mới' },
    { id: 'sinh-vien', name: 'Phim sex sinh viên' },
    { id: 'teen', name: 'Teen' },
    { id: 'check-hang', name: 'Check hàng' },
    { id: 'camera', name: 'Camera' },
    { id: 'bdsm', name: 'BDSM' },
    { id: 'may-bay-ba-gia', name: 'Máy bay bà già' },
    { id: 'thu-dam', name: 'Thủ dâm' },
  ];
}

async function getHome(page = 1, categoryId = 'latest') {
  const { baseUrl } = getConfig();
  const pageNum = Math.max(1, Number(page) || 1);
  let url;
  if (categoryId && categoryId !== 'latest' && categoryId !== 'all') {
    const cleanCat = String(categoryId).replace(/^\/+|\/+$/g, '');
    url =
      pageNum > 1
        ? `${baseUrl}/${cleanCat}/page/${pageNum}/`
        : `${baseUrl}/${cleanCat}/`;
  } else {
    url = pageNum > 1 ? `${baseUrl}/page/${pageNum}/` : `${baseUrl}/`;
  }

  Claw.log('info', `Viet69 TikTok getHome url=${url}`);
  const html = await fetchHtml(url);
  return parseListResponse(html, pageNum, baseUrl);
}

async function search(query, page = 1) {
  const { baseUrl } = getConfig();
  const q = String(query || '').trim();
  if (!q) {
    return { items: [], hasNext: false };
  }
  const pageNum = Math.max(1, Number(page) || 1);
  const encoded = encodeURIComponent(q);
  const url =
    pageNum > 1
      ? `${baseUrl}/page/${pageNum}/?s=${encoded}`
      : `${baseUrl}/?s=${encoded}`;

  Claw.log('info', `Viet69 TikTok search url=${url}`);
  const html = await fetchHtml(url);
  return parseListResponse(html, pageNum, baseUrl);
}

async function getDetail(id) {
  const { baseUrl } = getConfig();
  const slug = slugFromUrl(id, baseUrl);
  if (!slug) {
    throw new Error('Movie id is required');
  }
  const url = `${baseUrl}/${slug}/`;
  Claw.log('info', `Viet69 TikTok getDetail url=${url}`);
  const html = await fetchHtml(url);

  const ogTitleMatch = html.match(
    /<meta[^>]+property=["']og:title["'][^>]+content=["']([^"']+)["']/i
  );
  const titleTagMatch = html.match(/<title[^>]*>([\s\S]*?)<\/title>/i);
  let title = ogTitleMatch
    ? cleanText(ogTitleMatch[1])
    : titleTagMatch
    ? cleanText(titleTagMatch[1])
    : slug;
  title = title.replace(/\s*[-–|]\s*VIET69.*$/i, '').trim();

  const ogImgMatch = html.match(
    /<meta[^>]+property=["']og:image["'][^>]+content=["']([^"']+)["']/i
  );
  const posterUrl = ogImgMatch ? normalizeUrl(ogImgMatch[1], baseUrl) : null;

  const descMatch = html.match(
    /<meta[^>]+name=["']description["'][^>]+content=["']([^"']+)["']/i
  );
  const description = descMatch ? cleanText(descMatch[1]) : null;

  const tags = [];
  const seenTags = Object.create(null);
  const tagRegex = /<a[^>]+rel=["']tag["'][^>]*>([\s\S]*?)<\/a>/gi;
  let tm;
  while ((tm = tagRegex.exec(html)) !== null) {
    const t = cleanText(tm[1]);
    if (t && !seenTags[t]) {
      tags.push(t);
      seenTags[t] = true;
    }
  }

  return {
    id: slug,
    title,
    posterUrl,
    description,
    tags,
    servers: [
      {
        name: 'Server',
        episodes: [
          {
            id: slug,
            name: 'Xem phim',
          },
        ],
      },
    ],
  };
}

async function resolveVideoEmbed(baseUrl, movieId, dataType, pageUrl, userAgent) {
  const path =
    String(dataType) === '10' ? '/get.xvideo.php' : '/get.video.php';
  const body = `movie_id=${encodeURIComponent(movieId)}&type=${encodeURIComponent(dataType)}&index=1`;
  const bases = [baseUrl];
  if (baseUrl !== 'https://viet69.be') {
    bases.push('https://viet69.be');
  }

  let lastStatus = null;
  for (const host of bases) {
    const endpoint = `${host}${path}`;
    const res = await Claw.http.post(endpoint, body, {
      'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
      'X-Requested-With': 'XMLHttpRequest',
      'User-Agent': userAgent,
      Referer: pageUrl,
    });
    if (res.status < 200 || res.status >= 300) {
      lastStatus = `${endpoint} returned HTTP ${res.status}`;
      continue;
    }
    const html = typeof res.body === 'string' ? res.body : String(res.body || '');
    const iframeMatch = html.match(/<iframe[^>]+src=["']([^"']+)["']/i);
    if (iframeMatch) {
      return normalizeUrl(iframeMatch[1], host);
    }
  }
  if (lastStatus) {
    throw new Error(lastStatus);
  }
  return null;
}

async function extractFromCdVsEmbed(embedUrl, label, pageUrl, userAgent) {
  const originMatch = embedUrl.match(/^(https?:\/\/[^/]+)/i);
  const embedOrigin = originMatch ? originMatch[1] : '';
  const idMatch = embedUrl.match(/\/embed\/([^/?#]+)/i);
  if (!embedOrigin || !idMatch) {
    return [];
  }

  const videoId = idMatch[1];
  const triedIds = [];
  const directStreams = [];
  const embedFallbacks = [];
  const maxAttempts = 4;

  for (let counter = 0; counter < maxAttempts; counter++) {
    const apiUrl = `${embedOrigin}/api/get-video?id=${encodeURIComponent(videoId)}&counter=${counter}&tried_ids=${encodeURIComponent(triedIds.join(','))}`;
    const res = await Claw.http.get(apiUrl, {
      Accept: 'application/json, text/plain, */*',
      'User-Agent': userAgent,
      Referer: embedUrl,
    });
    if (res.status < 200 || res.status >= 300) {
      break;
    }

    const data = typeof res.body === 'string' ? JSON.parse(res.body) : res.body;
    if (!data) break;

    if (data.type === 1) {
      const urls = [];
      if (data.url) urls.push(String(data.url));
      if (Array.isArray(data.urls)) {
        for (const u of data.urls) {
          if (u && !urls.includes(String(u))) urls.push(String(u));
        }
      }
      for (const u of urls) {
        directStreams.push({
          url: u,
          quality: label,
          type: u.includes('.mp4') ? 'mp4' : 'hls',
          headers: {
            Referer: `${embedOrigin}/`,
            'User-Agent': userAgent,
          },
        });
      }
      if (directStreams.length > 0) {
        return directStreams;
      }
    } else if (data.url && embedFallbacks.length === 0) {
      embedFallbacks.push({
        url: String(data.url),
        quality: `${label} (Embed)`,
        type: 'embed',
        headers: {
          Referer: `${embedOrigin}/`,
          'User-Agent': userAgent,
        },
      });
    }

    if (data.server !== undefined && data.server !== null) {
      const sid = String(data.server);
      if (!triedIds.includes(sid)) {
        triedIds.push(sid);
      }
    }
    const total = Number(data.total) || 1;
    if (counter + 1 >= total) {
      break;
    }
  }

  return directStreams.length > 0 ? directStreams : embedFallbacks;
}

function extractDirectVideoTags(html, baseUrl, pageUrl, userAgent) {
  const streams = [];
  const seen = Object.create(null);
  const videoRegex =
    /<(?:video|source)[^>]+(?:data-src|src)=["']([^"']+\.(?:m3u8|mp4)(?:\?[^"']*)?)["'][^>]*>/gi;
  let vm;
  while ((vm = videoRegex.exec(html)) !== null) {
    const rawUrl = normalizeUrl(vm[1], baseUrl);
    if (!rawUrl || seen[rawUrl]) continue;
    seen[rawUrl] = true;
    streams.push({
      url: rawUrl,
      quality: 'HD',
      type: rawUrl.includes('.mp4') ? 'mp4' : 'hls',
      headers: {
        Referer: pageUrl,
        'User-Agent': userAgent,
      },
    });
  }
  return streams;
}

async function getStream(episodeId) {
  const { baseUrl, userAgent, referer } = getConfig();
  const slug = slugFromUrl(episodeId, baseUrl);
  if (!slug) {
    throw new Error('Episode id is required');
  }
  const pageUrl = `${baseUrl}/${slug}/`;
  Claw.log('info', `Viet69 TikTok getStream url=${pageUrl}`);
  const html = await fetchHtml(pageUrl, referer);

  const directTagStreams = extractDirectVideoTags(
    html,
    baseUrl,
    pageUrl,
    userAgent
  );
  if (directTagStreams.length > 0) {
    return { streams: directTagStreams };
  }

  const candidates = [];
  const seenKeys = Object.create(null);

  const btnRegex = /<button[^>]+class=["'][^"']*\bvideo2-btn\b[^"']*["'][^>]*>([\s\S]*?)<\/button>/gi;
  let bm;
  while ((bm = btnRegex.exec(html)) !== null) {
    const tag = bm[0];
    const label = cleanText(bm[1]) || `Server #${candidates.length + 1}`;
    const videoMatch = tag.match(/\bdata-video=["']([^"']+)["']/i);
    if (!videoMatch) continue;
    const typeMatch = tag.match(/\bdata-type=["']([^"']+)["']/i);
    const movieId = decodeHtmlAttr(videoMatch[1]);
    const dataType = typeMatch ? decodeHtmlAttr(typeMatch[1]) : '25';
    const key = `${dataType}:${movieId}`;
    if (!movieId || seenKeys[key]) continue;
    seenKeys[key] = true;
    candidates.push({ movieId, dataType, label });
  }

  if (candidates.length === 0) {
    const loaderMatch = html.match(
      /<div[^>]+class=["'][^"']*\bmovieLoader\b[^"']*["'][^>]*>/i
    );
    if (loaderMatch) {
      const tag = loaderMatch[0];
      const videoMatch = tag.match(/\bdata-movie=["']([^"']+)["']/i);
      const typeMatch = tag.match(/\bdata-type=["']([^"']+)["']/i);
      if (videoMatch) {
        candidates.push({
          movieId: decodeHtmlAttr(videoMatch[1]),
          dataType: typeMatch ? decodeHtmlAttr(typeMatch[1]) : '25',
          label: 'Server #1',
        });
      }
    }
  }

  if (candidates.length === 0) {
    throw new Error(`No video sources found on ${pageUrl}`);
  }

  const hlsStreams = [];
  const embedStreams = [];
  const seenUrls = Object.create(null);

  for (const cand of candidates) {
    try {
      const embedUrl = await resolveVideoEmbed(
        baseUrl,
        cand.movieId,
        cand.dataType,
        pageUrl,
        userAgent
      );
      if (!embedUrl) continue;

      let resolved = [];
      try {
        resolved = await extractFromCdVsEmbed(
          embedUrl,
          cand.label,
          pageUrl,
          userAgent
        );
      } catch (err) {
        Claw.log('warn', `Viet69 TikTok embed extract warning: ${err.message}`);
      }

      if (resolved.length > 0) {
        for (const s of resolved) {
          if (seenUrls[s.url]) continue;
          seenUrls[s.url] = true;
          if (s.type === 'embed') {
            embedStreams.push(s);
          } else {
            hlsStreams.push(s);
          }
        }
      } else if (!seenUrls[embedUrl]) {
        seenUrls[embedUrl] = true;
        embedStreams.push({
          url: embedUrl,
          quality: `${cand.label} (Embed)`,
          type: 'embed',
          headers: {
            Referer: pageUrl,
            'User-Agent': userAgent,
          },
        });
      }
    } catch (err) {
      Claw.log('warn', `Viet69 TikTok server ${cand.label} error: ${err.message}`);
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
