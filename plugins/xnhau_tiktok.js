/**
 * xNhau TikTok (Short Feed) Plugin for Claw Media
 */

function getConfig() {
  const cfg = typeof Claw !== 'undefined' && Claw.config ? Claw.config : {};
  return {
    baseUrl: String(cfg.baseUrl || 'https://xnhauvn.com').replace(/\/+$/, ''),
    userAgent: String(
      cfg.userAgent ||
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36'
    ),
    referer: String(cfg.referer || 'https://xnhauvn.com/'),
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
    /<a[^>]+href=["']([^"']*\/video\/\d+\/[^"']*)["'][^>]*>([\s\S]*?)<\/a>/gi;
  let match;
  while ((match = linkRegex.exec(html)) !== null) {
    const tag = match[0];
    const href = match[1];
    const inner = match[2];

    const slug = slugFromUrl(href, baseUrl);
    if (!slug || seen[slug]) continue;

    const imgMatch = inner.match(/<img[^>]*>/i);
    let posterUrl = null;
    let altTitle = '';
    if (imgMatch) {
      const imgTag = imgMatch[0];
      const srcMatch =
        imgTag.match(/\bdata-original=["']([^"']+)["']/i) ||
        imgTag.match(/\bdata-webp=["']([^"']+)["']/i) ||
        imgTag.match(/\bdata-src=["']([^"']+)["']/i) ||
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
  let hasNext = /<li[^>]+class=["'][^"']*\bnext\b[^"']*["'][^>]*>\s*<a\b/i.test(
    html
  );
  if (!hasNext) {
    const pageRegex = /data-parameters=["'][^"']*from:(\d+)/gi;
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
    { id: 'clip-sex-hay', name: 'Clip sex hay' },
    { id: 'clip-sex-hot', name: 'Clip sex hot' },
    { id: 'the-loai/vietnam', name: 'Việt Nam' },
    { id: 'the-loai/tu-quay', name: 'Tự quay' },
    { id: 'the-loai/gai-xinh', name: 'Gái xinh' },
    { id: 'the-loai/gai-teen', name: 'Gái teen' },
    { id: 'the-loai/sinh-vien', name: 'Sinh viên' },
    { id: 'the-loai/hoc-sinh', name: 'Học sinh' },
    { id: 'the-loai/thu-dam', name: 'Thủ dâm' },
    { id: 'the-loai/vu-bu-vu-to', name: 'Vú bự' },
    { id: 'the-loai/dit-bu-mong-to', name: 'Đít bự' },
    { id: 'the-loai/blowjob-bu-cu', name: 'Bú cu' },
    { id: 'the-loai/doggy', name: 'Doggy' },
    { id: 'the-loai/xuat-trong', name: 'Xuất trong' },
  ];
}

async function getHome(page = 1, categoryId = 'latest') {
  const { baseUrl } = getConfig();
  const pageNum = Math.max(1, Number(page) || 1);
  const path =
    categoryId && categoryId !== 'latest' && categoryId !== 'all'
      ? String(categoryId).replace(/^\/+|\/+$/g, '')
      : 'clip-sex-moi';

  const url =
    pageNum > 1 ? `${baseUrl}/${path}/${pageNum}/` : `${baseUrl}/${path}/`;

  Claw.log('info', `xNhau getHome url=${url}`);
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
  const slugQuery = encodeURIComponent(q.replace(/\s+/g, '-'));
  const url =
    pageNum > 1
      ? `${baseUrl}/search/${slugQuery}/${pageNum}/`
      : `${baseUrl}/search/${slugQuery}/`;

  Claw.log('info', `xNhau search url=${url}`);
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
  Claw.log('info', `xNhau getDetail url=${url}`);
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
  title = title.replace(/\s*[-–|]\s*xNhau.*$/i, '').trim();

  const ogImgMatch = html.match(
    /<meta[^>]+property=["']og:image["'][^>]+content=["']([^"']+)["']/i
  );
  const previewMatch = html.match(/preview_url\s*:\s*['"]([^'"]+)['"]/i);
  const posterUrl = ogImgMatch
    ? normalizeUrl(ogImgMatch[1], baseUrl)
    : previewMatch
    ? normalizeUrl(previewMatch[1], baseUrl)
    : null;

  const descMatch = html.match(
    /<meta[^>]+name=["']description["'][^>]+content=["']([^"']+)["']/i
  );
  const description = descMatch ? cleanText(descMatch[1]) : null;

  const tags = [];
  const seenTags = Object.create(null);
  const tagRegex =
    /<a[^>]+href=["'][^"']*\/(?:tags|the-loai)\/[^"']+["'][^>]*>([\s\S]*?)<\/a>/gi;
  let tm;
  while ((tm = tagRegex.exec(html)) !== null) {
    const t = cleanText(tm[1]);
    if (t && t.length <= 40 && !seenTags[t]) {
      tags.push(t);
      seenTags[t] = true;
    }
  }

  return {
    id: slug,
    title,
    posterUrl,
    description,
    tags: tags.slice(0, 15),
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

function qualityRank(label) {
  const m = String(label || '').match(/(\d{3,4})p/i);
  return m ? parseInt(m[1], 10) : 0;
}

function isPlayableStreamUrl(url) {
  if (!url) return false;
  if (/[?&]login\b/i.test(url)) return false;
  if (/_preview\.mp4/i.test(url)) return false;
  return /\/get_file\//i.test(url) || /\.(mp4|m3u8)(\?|$|\/)/i.test(url);
}

async function getStream(episodeId) {
  const { baseUrl, userAgent, referer } = getConfig();
  const slug = slugFromUrl(episodeId, baseUrl);
  if (!slug) {
    throw new Error('Episode id is required');
  }
  const pageUrl = `${baseUrl}/${slug}/`;
  Claw.log('info', `xNhau getStream url=${pageUrl}`);
  const html = await fetchHtml(pageUrl, referer);

  const streams = [];
  const seenUrls = Object.create(null);

  const slots = [
    { urlKey: 'video_alt_url2', textKey: 'video_alt_url2_text', redirectKey: 'video_alt_url2_redirect', fallback: '1080p' },
    { urlKey: 'video_alt_url', textKey: 'video_alt_url_text', redirectKey: 'video_alt_url_redirect', fallback: '720p' },
    { urlKey: 'video_url', textKey: 'video_url_text', redirectKey: 'video_url_redirect', fallback: '480p' },
  ];

  for (const slot of slots) {
    const redirectMatch = html.match(
      new RegExp(`${slot.redirectKey}\\s*:\\s*['"]?1['"]?`, 'i')
    );
    if (redirectMatch) continue;

    const urlMatch = html.match(
      new RegExp(`\\b${slot.urlKey}\\s*:\\s*['"]([^'"]+)['"]`, 'i')
    );
    if (!urlMatch) continue;

    const rawUrl = normalizeUrl(urlMatch[1], baseUrl);
    if (!isPlayableStreamUrl(rawUrl) || seenUrls[rawUrl]) continue;

    const textMatch = html.match(
      new RegExp(`\\b${slot.textKey}\\s*:\\s*['"]([^'"]+)['"]`, 'i')
    );
    const quality = textMatch ? cleanText(textMatch[1]) : slot.fallback;

    seenUrls[rawUrl] = true;
    streams.push({
      url: rawUrl,
      quality: quality || slot.fallback,
      type: rawUrl.includes('.m3u8') ? 'hls' : 'mp4',
      headers: {
        Referer: `${baseUrl}/`,
        'User-Agent': userAgent,
      },
    });
  }

  if (streams.length === 0) {
    const fallbackRegex =
      /https?:\/\/[^"'\s<>]+\/get_file\/[^"'\s<>]+\.mp4[^"'\s<>]*/gi;
    let fm;
    while ((fm = fallbackRegex.exec(html)) !== null) {
      const rawUrl = normalizeUrl(fm[0], baseUrl);
      if (!isPlayableStreamUrl(rawUrl) || seenUrls[rawUrl]) continue;
      seenUrls[rawUrl] = true;
      const qMatch = rawUrl.match(/_(\d{3,4}p)\.mp4/i);
      streams.push({
        url: rawUrl,
        quality: qMatch ? qMatch[1] : 'HD',
        type: 'mp4',
        headers: {
          Referer: `${baseUrl}/`,
          'User-Agent': userAgent,
        },
      });
    }
  }

  streams.sort((a, b) => qualityRank(b.quality) - qualityRank(a.quality));

  if (streams.length === 0) {
    throw new Error(`No video sources found on ${pageUrl}`);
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
