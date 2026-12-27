/**
 * VLXX Movie Plugin for Claw Media
 */

function getConfig() {
  const cfg = typeof Claw !== 'undefined' && Claw.config ? Claw.config : {};
  return {
    baseUrl: String(cfg.baseUrl || 'https://vlxx.luxe').replace(/\/+$/, ''),
    userAgent: String(
      cfg.userAgent ||
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36'
    ),
    referer: String(cfg.referer || 'https://vlxx.luxe/'),
  };
}

function decodeHtmlAttr(text) {
  if (!text) return '';
  return String(text)
    .replace(/&amp;/g, '&')
    .replace(/&quot;/g, '"')
    .replace(/&#039;|&#39;/g, "'")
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

function extractVideoId(slugOrId) {
  const str = String(slugOrId || '').trim();
  if (/^\d+$/.test(str)) return str;
  const m = str.match(/\/(\d+)(?:\/|$)/);
  return m ? m[1] : '';
}

function stripDiacritics(str) {
  return String(str || '')
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .replace(/đ/g, 'd')
    .replace(/Đ/g, 'D');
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

  const cardRegex =
    /<div[^>]+class=["'][^"']*\b(?:vcard|video-item)\b[^"']*["'][^>]*>([\s\S]*?)<\/div>\s*(?:<\/div>|<div[^>]+class=["'][^"']*\bvcard-stats\b)/gi;
  const blocks = [];
  let match;
  while ((match = cardRegex.exec(html)) !== null) {
    blocks.push(match[1]);
  }

  // Fallback: split by vcard container if regex boundaries miss last card
  if (blocks.length === 0 && /\bvcard\b/i.test(html)) {
    const parts = html.split(/<div[^>]+class=["'][^"']*\bvcard\b[^"']*["'][^>]*>/i);
    for (let i = 1; i < parts.length; i++) {
      blocks.push(parts[i].slice(0, 2000));
    }
  }

  for (const block of blocks) {
    const linkMatch = block.match(
      /<a[^>]+href=["']([^"']*\/video\/[^"'?#]+)["'][^>]*>/i
    );
    if (!linkMatch) continue;

    const slug = slugFromUrl(linkMatch[1], baseUrl);
    if (!slug || seen[slug]) continue;

    const imgMatch = block.match(/<img[^>]*>/i);
    let posterUrl = null;
    let altTitle = '';
    if (imgMatch) {
      const imgTag = imgMatch[0];
      const srcMatch =
        imgTag.match(/\bdata-original=["']([^"']+)["']/i) ||
        imgTag.match(/\bdata-src=["']([^"']+)["']/i) ||
        imgTag.match(/\bsrc=["'](?!data:)([^"']+)["']/i);
      if (srcMatch) {
        posterUrl = normalizeUrl(srcMatch[1], baseUrl);
      }
      const altMatch = imgTag.match(/\balt=["']([^"']+)["']/i);
      if (altMatch) altTitle = cleanText(altMatch[1]);
    }

    const nameMatch =
      block.match(
        /<p[^>]+class=["'][^"']*\bvcard-name\b[^"']*["'][^>]*>([\s\S]*?)<\/p>/i
      ) ||
      block.match(
        /<div[^>]+class=["'][^"']*\bvideo-name\b[^"']*["'][^>]*>[\s\S]*?<a[^>]*>([\s\S]*?)<\/a>/i
      );
    const titleAttrMatch = linkMatch[0].match(/\btitle=["']([^"']+)["']/i);
    const title = nameMatch
      ? cleanText(nameMatch[1])
      : altTitle || (titleAttrMatch ? cleanText(titleAttrMatch[1]) : slug);

    const ribbonMatch = block.match(
      /<(?:div|span)[^>]+class=["'][^"']*\b(?:vcard-badge|ribbon)\b[^"']*["'][^>]*>([\s\S]*?)<\/(?:div|span)>/i
    );
    const badge = ribbonMatch ? cleanText(ribbonMatch[1]) : null;

    items.push({
      id: slug,
      title: title || 'Unknown',
      posterUrl,
      type: 'movie',
      badge: badge || undefined,
    });
    seen[slug] = true;
  }

  const currentPage = Math.max(1, Number(page) || 1);
  let hasNext = false;
  const pageRegex = /data-page=["'](\d+)["']/gi;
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
    { id: 'vietsub', name: 'Phim sex Vietsub' },
    { id: 'khong-che', name: 'Không che' },
    { id: 'jav', name: 'JAV' },
    { id: 'phim-sex-hay', name: 'Phim sex hay' },
    { id: 'vung-trom', name: 'Vụng trộm - Ngoại tình' },
    { id: 'hoc-sinh', name: 'Sex học sinh' },
    { id: 'cap-3', name: 'Phim cấp 3' },
    { id: 'chau-au', name: 'Sex Mỹ - Châu Âu' },
    { id: 'xvideos', name: 'XVIDEOS' },
    { id: 'xnxx', name: 'XNXX' },
  ];
}

async function getHome(page = 1, categoryId = 'latest') {
  const { baseUrl } = getConfig();
  const pageNum = Math.max(1, Number(page) || 1);
  let url;
  if (categoryId && categoryId !== 'latest' && categoryId !== 'all') {
    const cleanCat = String(categoryId).replace(/^\/+|\/+$/g, '');
    url = pageNum > 1 ? `${baseUrl}/${cleanCat}/${pageNum}/` : `${baseUrl}/${cleanCat}/`;
  } else {
    url = pageNum > 1 ? `${baseUrl}/new/${pageNum}/` : `${baseUrl}/`;
  }

  Claw.log('info', `VLXX getHome url=${url}`);
  const html = await fetchHtml(url);
  return parseListResponse(html, pageNum, baseUrl);
}

async function search(query, page = 1) {
  const { baseUrl } = getConfig();
  const q = stripDiacritics(String(query || '').trim())
    .replace(/\s+/g, '-')
    .replace(/-+/g, '-')
    .replace(/^-|-$/g, '');
  if (!q) {
    return { items: [], hasNext: false };
  }
  const pageNum = Math.max(1, Number(page) || 1);
  const encoded = encodeURIComponent(q);
  const url =
    pageNum > 1
      ? `${baseUrl}/search/${encoded}/${pageNum}/`
      : `${baseUrl}/search/${encoded}/`;

  Claw.log('info', `VLXX search url=${url}`);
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
  Claw.log('info', `VLXX getDetail url=${url}`);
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

  const descBlockMatch = html.match(
    /<div[^>]+class=["'][^"']*\bvideo-description\b[^"']*["'][^>]*>([\s\S]*?)<\/div>/i
  );
  const metaDescMatch = html.match(
    /<meta[^>]+name=["']description["'][^>]+content=["']([^"']+)["']/i
  );
  const description = descBlockMatch
    ? cleanText(descBlockMatch[1])
    : metaDescMatch
    ? cleanText(metaDescMatch[1])
    : null;

  const tags = [];
  const seenTags = Object.create(null);

  const codeMatch = html.match(
    /<span[^>]+class=["'][^"']*\bvideo-code\b[^"']*["'][^>]*>([\s\S]*?)<\/span>/i
  );
  if (codeMatch) {
    const code = cleanText(codeMatch[1]);
    if (code && !seenTags[code]) {
      tags.push(code);
      seenTags[code] = true;
    }
  }

  const tagsBlockMatch = html.match(
    /<div[^>]+class=["'][^"']*\bvideo-tags\b[^"']*["'][^>]*>([\s\S]*?)<\/div>\s*<\/div>/i
  );
  const tagSource = tagsBlockMatch ? tagsBlockMatch[1] : html;
  const tagRegex = /<a[^>]+href=["'][^"']+["'][^>]*>([\s\S]*?)<\/a>/gi;
  let tm;
  while ((tm = tagRegex.exec(tagSource)) !== null) {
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

async function fetchServerEmbedUrl(baseUrl, videoId, serverNum, pageUrl, userAgent) {
  const body = `vlxx_server=1&id=${encodeURIComponent(videoId)}&server=${encodeURIComponent(serverNum)}`;
  const res = await Claw.http.post(`${baseUrl}/ajax.php`, body, {
    'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
    'X-Requested-With': 'XMLHttpRequest',
    'User-Agent': userAgent,
    Referer: pageUrl,
  });
  if (res.status < 200 || res.status >= 300) {
    throw new Error(`ajax.php returned HTTP ${res.status}`);
  }
  const parsed = typeof res.body === 'string' ? JSON.parse(res.body) : res.body;
  if (!parsed || !parsed.player) {
    return null;
  }
  const iframeMatch = String(parsed.player).match(/<iframe[^>]+src=["']([^"']+)["']/i);
  return iframeMatch ? normalizeUrl(iframeMatch[1], baseUrl) : null;
}

async function extractDirectStreamsFromEmbed(embedUrl, serverNum, pageReferer, userAgent) {
  const embedHtml = await fetchHtml(embedUrl, pageReferer);
  const srcMatch = embedHtml.match(/window\.__SRC\s*=\s*(\[[\s\S]*?\])\s*;/);
  if (!srcMatch) {
    return [];
  }
  let list;
  try {
    list = JSON.parse(srcMatch[1]);
  } catch (_) {
    return [];
  }
  if (!Array.isArray(list)) {
    return [];
  }

  const originMatch = embedUrl.match(/^(https?:\/\/[^/]+)/i);
  const embedReferer = originMatch ? `${originMatch[1]}/` : pageReferer;

  const out = [];
  for (const item of list) {
    if (!item || !item.file) continue;
    const label = item.label ? cleanText(item.label) : '';
    const quality = label ? `Server #${serverNum} (${label})` : `Server #${serverNum}`;
    const type = item.type === 'mp4' ? 'mp4' : 'hls';
    out.push({
      url: String(item.file),
      quality,
      type,
      headers: {
        Referer: embedReferer,
        'User-Agent': userAgent,
      },
    });
  }
  return out;
}

async function getStream(episodeId) {
  const { baseUrl, userAgent, referer } = getConfig();
  const slug = slugFromUrl(episodeId, baseUrl);
  const pageUrl = slug ? `${baseUrl}/${slug}/` : referer;
  let videoId = extractVideoId(slug || episodeId);

  let serverNums = [];
  if (slug) {
    try {
      const html = await fetchHtml(pageUrl, referer);
      if (!videoId) {
        const idMatch = html.match(/data-id=["'](\d+)["']/i);
        if (idMatch) videoId = idMatch[1];
      }
      const svRegex = /onclick=["']server\(\s*(\d+)\s*,\s*\d+\s*\)["']/gi;
      let sm;
      while ((sm = svRegex.exec(html)) !== null) {
        const num = parseInt(sm[1], 10);
        if (num && !serverNums.includes(num)) {
          serverNums.push(num);
        }
      }
    } catch (err) {
      Claw.log('warn', `VLXX getStream detail fetch warning: ${err.message}`);
    }
  }

  if (!videoId) {
    throw new Error('Could not determine VLXX video id');
  }
  if (serverNums.length === 0) {
    serverNums = [1, 2];
  }

  const streams = [];
  const seenUrls = Object.create(null);

  for (const sv of serverNums) {
    try {
      const embedUrl = await fetchServerEmbedUrl(baseUrl, videoId, sv, pageUrl, userAgent);
      if (!embedUrl) continue;

      let extracted = [];
      try {
        extracted = await extractDirectStreamsFromEmbed(embedUrl, sv, pageUrl, userAgent);
      } catch (err) {
        Claw.log('warn', `VLXX embed extract failed for server ${sv}: ${err.message}`);
      }

      if (extracted.length > 0) {
        for (const s of extracted) {
          if (!seenUrls[s.url]) {
            streams.push(s);
            seenUrls[s.url] = true;
          }
        }
      } else if (!seenUrls[embedUrl]) {
        streams.push({
          url: embedUrl,
          quality: `Server #${sv} (Embed)`,
          type: 'embed',
          headers: {
            Referer: pageUrl,
            'User-Agent': userAgent,
          },
        });
        seenUrls[embedUrl] = true;
      }
    } catch (err) {
      Claw.log('warn', `VLXX server ${sv} error: ${err.message}`);
    }
  }

  if (streams.length === 0) {
    throw new Error(`No stream sources found for video ${videoId}`);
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
