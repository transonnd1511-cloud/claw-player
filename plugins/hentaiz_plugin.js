/**
 * HentaiZ.bot Movie Plugin for Claw Media
 */

function getConfig() {
  const cfg = typeof Claw !== 'undefined' && Claw.config ? Claw.config : {};
  return {
    baseUrl: String(cfg.baseUrl || 'https://hentaiz.bot').replace(/\/+$/, ''),
    userAgent: String(
      cfg.userAgent ||
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36'
    ),
    referer: String(cfg.referer || 'https://hentaiz.bot/'),
  };
}

function cleanText(text) {
  if (!text) return '';
  return String(text)
    .replace(/<[^>]*>/g, '')
    .replace(/&amp;/g, '&')
    .replace(/&quot;/g, '"')
    .replace(/&#039;/g, "'")
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/\s+/g, ' ')
    .trim();
}

function decodeHtmlAttr(text) {
  if (!text) return '';
  return String(text)
    .replace(/&amp;/g, '&')
    .replace(/&quot;/g, '"')
    .replace(/&#039;/g, "'")
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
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

async function fetchHtml(url) {
  const { userAgent, referer } = getConfig();
  const res = await Claw.http.get(url, {
    Accept: 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
    'User-Agent': userAgent,
    Referer: referer,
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
    /<a[^>]+href=["']([^"']*\/hentai\/[^"'?#]+)["'][^>]*>([\s\S]*?)<\/a>/gi;
  let match;
  while ((match = linkRegex.exec(html)) !== null) {
    const slug = slugFromUrl(match[1], baseUrl);
    const inner = match[2];
    if (!slug || seen[slug]) continue;
    if (!/<img/i.test(inner)) continue;

    const imgMatch =
      inner.match(/<img[^>]+class=["'][^"']*image-box__poster__poster["'][^>]*>/i) ||
      inner.match(/<img[^>]*>/i);
    if (!imgMatch) continue;

    const imgTag = imgMatch[0];
    const srcMatch =
      imgTag.match(/\bdata-src=["']([^"']+)["']/i) ||
      imgTag.match(/\bsrc=["'](?!data:)([^"']+)["']/i);
    const altMatch = imgTag.match(/\balt=["']([^"']+)["']/i);
    const titleMatch =
      altMatch || inner.match(/<h3[^>]*>([\s\S]*?)<\/h3>/i);

    const title = titleMatch ? cleanText(titleMatch[1]) : slug.split('/').pop();
    const posterUrl = srcMatch ? normalizeUrl(srcMatch[1], baseUrl) : null;

    items.push({
      id: slug,
      title: title || 'Unknown',
      posterUrl,
      type: 'movie',
      badge: 'Vietsub',
    });
    seen[slug] = true;
  }

  const currentPage = Math.max(1, Number(page) || 1);
  let hasNext = false;
  const pageRegex = /[?&]page=(\d+)/gi;
  let pm;
  while ((pm = pageRegex.exec(html)) !== null) {
    const pNum = parseInt(pm[1], 10);
    if (pNum > currentPage) {
      hasNext = true;
      break;
    }
  }

  return { items, hasNext };
}

async function getCategories() {
  return [
    { id: 'latest', name: 'Mới cập nhật' },
    { id: 'the-loai/vietsub', name: 'Hentai Vietsub' },
    { id: 'the-loai/khong-che', name: 'Không Che' },
    { id: 'the-loai/3d', name: 'Hentai 3D' },
    { id: 'the-loai/school-girl', name: 'Học Sinh' },
  ];
}

async function getHome(page = 1, categoryId = 'latest') {
  const { baseUrl } = getConfig();
  const pageNum = Math.max(1, Number(page) || 1);
  let url;
  if (categoryId && categoryId !== 'latest' && categoryId !== 'all') {
    const cleanCat = String(categoryId).replace(/^\/+|\/+$/g, '');
    url = pageNum > 1 ? `${baseUrl}/${cleanCat}?page=${pageNum}` : `${baseUrl}/${cleanCat}`;
  } else {
    url = pageNum > 1 ? `${baseUrl}?page=${pageNum}` : baseUrl;
  }

  Claw.log('info', `HentaiZ getHome url=${url}`);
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
  const url = `${baseUrl}/tim-kiem?k=${encodeURIComponent(q)}&page=${pageNum}`;
  Claw.log('info', `HentaiZ search url=${url}`);
  const html = await fetchHtml(url);
  return parseListResponse(html, pageNum, baseUrl);
}

async function getDetail(id) {
  const { baseUrl } = getConfig();
  const slug = slugFromUrl(id, baseUrl);
  if (!slug) {
    throw new Error('Movie id is required');
  }
  const url = `${baseUrl}/${slug}`;
  Claw.log('info', `HentaiZ getDetail url=${url}`);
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

  const descMatch = html.match(
    /<meta[^>]+name=["']description["'][^>]+content=["']([^"']+)["']/i
  );
  const description = descMatch ? cleanText(descMatch[1]) : null;

  const tags = [];
  const seenTags = Object.create(null);
  const tagRegex = /<a[^>]+href=["'][^"']*\/the-loai\/[^"']+["'][^>]*>([\s\S]*?)<\/a>/gi;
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

async function getStream(episodeId) {
  const { baseUrl, userAgent, referer } = getConfig();
  const slug = slugFromUrl(episodeId, baseUrl);
  if (!slug) {
    throw new Error('Episode id is required');
  }
  const url = `${baseUrl}/${slug}`;
  Claw.log('info', `HentaiZ getStream url=${url}`);
  const html = await fetchHtml(url);

  const streams = [];
  const seenUrls = Object.create(null);
  const btnRegex =
    /<button[^>]*class=["'][^"']*set-player-source[^"']*["'][^>]*>([\s\S]*?)<\/button>/gi;
  let bm;
  while ((bm = btnRegex.exec(html)) !== null) {
    const tag = bm[0];
    const labelText = cleanText(bm[1]);
    const sourceMatch = tag.match(/\bdata-source=["']([^"']+)["']/i);
    if (!sourceMatch) continue;
    const streamUrl = decodeHtmlAttr(sourceMatch[1]);
    if (!streamUrl || seenUrls[streamUrl]) continue;

    const cdnMatch = tag.match(/\bdata-cdn-name=["']([^"']+)["']/i);
    const cdnName = cdnMatch ? cleanText(cdnMatch[1]) : '';
    const quality =
      labelText && cdnName
        ? `${labelText} (${cdnName})`
        : labelText || cdnName || `Server ${streams.length + 1}`;

    streams.push({
      url: streamUrl,
      quality,
      type: 'embed',
      headers: {
        Referer: referer,
        'User-Agent': userAgent,
      },
    });
    seenUrls[streamUrl] = true;
  }

  if (streams.length === 0) {
    throw new Error(`No stream sources found on ${url}`);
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
