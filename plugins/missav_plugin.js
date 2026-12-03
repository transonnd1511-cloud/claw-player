/**
 * Claw Media — MissAV Scraper Plugin (for source_repo_2.json)
 *
 * Ported for Claw Media QuickJS runtime (`globalThis.Claw` Host Bridge):
 *   - Claw.config                              Config from source_repo_2.json
 *   - await Claw.http.get(url, headers?)       -> { status, headers, body }
 *   - Claw.log(level, message)
 */

function getBaseUrl() {
  const raw =
    Claw.config && Claw.config.baseUrl
      ? String(Claw.config.baseUrl)
      : 'https://missav.media';
  return raw.replace(/\/+$/, '');
}

function getLangPrefix() {
  const lang =
    Claw.config && Claw.config.lang ? String(Claw.config.lang).trim() : 'vi';
  return lang || 'vi';
}

function buildHeaders() {
  const baseUrl = getBaseUrl();
  return {
    'User-Agent':
      (Claw.config && Claw.config.userAgent) ||
      'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36',
    Referer: (Claw.config && Claw.config.referer) || baseUrl + '/',
  };
}

function normalizeHtml(html) {
  if (!html) return '';
  return html.replace(/class="([^"]*)"/g, function (_, classValue) {
    return 'class="' + classValue.replace(/missav_media-/g, '') + '"';
  });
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

function getMeta(html, property) {
  const regex = new RegExp(
    'property=["\']' + property + '["\']\\s+content=["\']([^"\']+)["\']',
    'i',
  );
  const match = html.match(regex);
  return match ? cleanText(match[1]) : '';
}

function resolvePageUrl(pathOrUrl) {
  const val = String(pathOrUrl || '').trim();
  if (val.startsWith('http://') || val.startsWith('https://')) return val;
  const baseUrl = getBaseUrl();
  if (!val) return baseUrl + '/' + getLangPrefix() + '/new';
  return val.startsWith('/') ? baseUrl + val : baseUrl + '/' + val;
}

async function fetchPage(url) {
  Claw.log('info', 'MissAV fetching ' + url);
  const res = await Claw.http.get(url, buildHeaders());
  if (res.status >= 200 && res.status < 300) {
    return res.body || '';
  }
  throw new Error('HTTP ' + res.status + ' while fetching ' + url);
}

function parseMovieCards(rawHtml) {
  const html = normalizeHtml(rawHtml);
  let parts = html.split('thumbnail group');
  if (parts.length <= 1) {
    parts = html.split('class="thumbnail');
  }

  const items = [];
  const seen = {};

  for (let i = 1; i < parts.length; i++) {
    const itemHtml = parts[i];

    const fullLinkMatch = itemHtml.match(/<a[^>]+href="([^"]+)"/);
    let slug = '';
    if (fullLinkMatch) {
      slug = fullLinkMatch[1].replace(/^https?:\/\/[^/]+/, '');
      if (!slug.startsWith('/')) slug = '/' + slug;
    }

    if (
      !slug ||
      slug.includes('/actresses') ||
      slug.includes('/genres') ||
      slug.includes('item.') ||
      slug.includes('{{') ||
      slug === '/' ||
      slug === '#'
    ) {
      continue;
    }
    if (seen[slug]) continue;
    seen[slug] = true;

    const codeMatch = itemHtml.match(
      /class="[^"]*text-nord13[^"]*"[^>]*>([\s\S]*?)<\/a>/,
    );
    let code = codeMatch ? cleanText(codeMatch[1]) : '';
    if (!code) {
      const slugParts = slug.split('/');
      code = slugParts[slugParts.length - 1] || '';
    }

    const titleCandidates = [];
    const imgTitleMatch = itemHtml.match(/<img[^>]+(?:alt|title)="([^"]+)"/i);
    if (imgTitleMatch) titleCandidates.push(cleanText(imgTitleMatch[1]));

    const otherTitleRegex = /title="([^"]+)"/gi;
    let tMatch;
    while ((tMatch = otherTitleRegex.exec(itemHtml)) !== null) {
      const val = cleanText(tMatch[1]);
      if (val.toUpperCase() !== code.toUpperCase()) {
        titleCandidates.push(val);
      }
    }

    let bestTitle = '';
    for (let c = 0; c < titleCandidates.length; c++) {
      if (titleCandidates[c].length > bestTitle.length) {
        bestTitle = titleCandidates[c];
      }
    }

    let title = bestTitle || code || 'No Title';
    if (code && title.toUpperCase().indexOf(code.toUpperCase()) === 0) {
      const stripped = title.substring(code.length).replace(/^[-\s]+/, '').trim();
      if (stripped.length > 3) {
        title = stripped;
      }
    }
    if (title.includes('item.') || title.includes('{{')) continue;

    const thumbMatch =
      itemHtml.match(/<img[\s\S]*?data-src="([^"]+)"/) ||
      itemHtml.match(/<img[\s\S]*?src="([^"]+)"/);
    let posterUrl = thumbMatch ? thumbMatch[1] : undefined;
    if (posterUrl && posterUrl.includes('cover-t.jpg')) {
      posterUrl = posterUrl.replace('/cover-t.jpg', '/cover.jpg');
    }
    if (posterUrl && (posterUrl.includes('item.') || posterUrl.includes('itemUrl'))) {
      posterUrl = undefined;
    }

    const durationMatch = itemHtml.match(
      /<span[^>]*>\s*(\d+:\d+:\d+)\s*<\/span>/,
    );
    const duration = durationMatch ? durationMatch[1] : '';
    const subtitleParts = [code ? code.toUpperCase() : '', duration].filter(
      Boolean,
    );

    items.push({
      id: slug,
      title,
      posterUrl,
      subtitle: subtitleParts.length ? subtitleParts.join(' • ') : undefined,
      type: 'movie',
    });
  }

  let totalPages = 1;
  const allPageNums = html.match(/page=(\d+)/g);
  if (allPageNums) {
    for (let j = 0; j < allPageNums.length; j++) {
      const p = parseInt(allPageNums[j].match(/\d+/)[0], 10);
      if (p > totalPages) totalPages = p;
    }
  }

  return { items, totalPages };
}

function unpackPacker(p, a, c, k) {
  const base36 = function (n) {
    return (n < a ? '' : base36(Math.floor(n / a))) +
      ((n = n % a) > 35 ? String.fromCharCode(n + 29) : n.toString(36));
  };
  const dict = {};
  let count = c;
  while (count--) {
    dict[base36(count)] = k[count] || base36(count);
  }
  return p.replace(/\b\w+\b/g, function (word) {
    return Object.prototype.hasOwnProperty.call(dict, word) ? dict[word] : word;
  });
}

function extractStreams(html) {
  const streams = [];
  const seenUrls = {};
  const addStream = function (url, quality) {
    if (!url) return;
    const clean = String(url).trim().replace(/\.+$/, '');
    if (!clean || seenUrls[clean]) return;
    seenUrls[clean] = true;
    streams.push({ url: clean, quality: quality || 'HLS' });
  };

  // Strategy 1: Unpack Dean Edwards Packer `eval(function(p,a,c,k,e,d){...}('...',a,c,'...'.split('|'),0,{}))`
  const packerRegex =
    /eval\(function\(p,a,c,k,e,d\)[\s\S]*?return p\}\('((?:\\.|[^'\\])*)'\s*,\s*(\d+)\s*,\s*(\d+)\s*,\s*'((?:\\.|[^'\\])*)'\.split\('\|'\)/gi;
  let packerMatch;
  while ((packerMatch = packerRegex.exec(html)) !== null) {
    const p = packerMatch[1].replace(/\\'/g, "'").replace(/\\\\/g, '\\');
    const a = parseInt(packerMatch[2], 10);
    const c = parseInt(packerMatch[3], 10);
    const k = packerMatch[4].split('|');
    const unpacked = unpackPacker(p, a, c, k);
    const matches = unpacked.match(/https?:\/\/[^'"\s;\\]+\.m3u8[^'"\s;\\]*/gi) || [];
    for (let i = 0; i < matches.length; i++) {
      const u = matches[i];
      const q = u.includes('1080p')
        ? '1080p'
        : u.includes('720p')
          ? '720p'
          : u.includes('480p')
            ? '480p'
            : 'Auto HLS';
      addStream(u, q);
    }
  }

  if (streams.length > 0) {
    return streams;
  }

  // Strategy 2: Direct CDN URLs in HTML
  const directMatch = html.match(
    /https?:\/\/[^'"\s;\\]*(?:surrit|mrstcdn|sixyik|nineyu|fourhoi)[^'"\s;\\]*\.m3u8[^'"\s;\\]*/gi,
  );
  if (directMatch) {
    for (let i = 0; i < directMatch.length; i++) {
      addStream(directMatch[i], 'HLS');
    }
    if (streams.length > 0) return streams;
  }

  // Strategy 3: Fallback UUID reconstruction
  let uuid = '';
  const hostMatch =
    html.match(/surrit\.com\/([0-9a-f-]{36})/i) ||
    html.match(/sixyik\.com\/([0-9a-f-]{36})/i) ||
    html.match(/nineyu\.com\/([0-9a-f-]{36})/i) ||
    html.match(/fourhoi\.com\/([0-9a-f-]{36})/i);
  if (hostMatch) {
    uuid = hostMatch[1];
  } else {
    const blobMatch = html.match(
      /src=["']blob:[^"']+\/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})["']/i,
    );
    if (blobMatch) {
      uuid = blobMatch[1];
    }
  }
  if (uuid) {
    addStream('https://c-surrit.mrstcdn.store/' + uuid + '/playlist.m3u8', 'HLS');
  }
  return streams;
}

async function getCategories() {
  const lang = getLangPrefix();
  return [
    { id: lang + '/new', name: 'Mới cập nhật' },
    { id: lang + '/today-hot', name: 'Hot hôm nay' },
    { id: lang + '/weekly-hot', name: 'Hot trong tuần' },
    { id: lang + '/monthly-hot', name: 'Hot trong tháng' },
    { id: lang + '/uncensored-leak', name: 'Không che (Leak)' },
    { id: lang + '/chinese-subtitle', name: 'Phụ đề' },
  ];
}

async function getHome(page = 1, categoryId) {
  const currentPage = Number(page) || 1;
  const lang = getLangPrefix();
  const slug = categoryId ? String(categoryId).trim() : lang + '/new';
  const url = resolvePageUrl(slug) + '?page=' + currentPage;
  const html = await fetchPage(url);
  const parsed = parseMovieCards(html);
  return {
    items: parsed.items,
    hasNext: currentPage < parsed.totalPages,
  };
}

async function getHomeSections() {
  const lang = getLangPrefix();
  const [hotToday, latest] = await Promise.all([
    getHome(1, lang + '/today-hot'),
    getHome(1, lang + '/new'),
  ]);
  return [
    {
      id: 'today-hot',
      title: 'Hot hôm nay',
      categoryId: lang + '/today-hot',
      layout: 'horizontal',
      items: hotToday.items,
    },
    {
      id: 'new',
      title: 'Mới cập nhật',
      categoryId: lang + '/new',
      layout: 'horizontal',
      items: latest.items,
    },
  ];
}

async function search(query, page = 1) {
  const q = String(query || '').trim();
  const currentPage = Number(page) || 1;
  if (!q) {
    return getHome(currentPage);
  }
  const lang = getLangPrefix();
  const url =
    getBaseUrl() +
    '/' +
    lang +
    '/search/' +
    encodeURIComponent(q) +
    '?page=' +
    currentPage;
  const html = await fetchPage(url);
  const parsed = parseMovieCards(html);
  return {
    items: parsed.items,
    hasNext: currentPage < parsed.totalPages,
  };
}

async function getDetail(id) {
  const pageUrl = resolvePageUrl(id);
  const rawHtml = await fetchPage(pageUrl);
  const html = normalizeHtml(rawHtml);

  const title = getMeta(html, 'og:title') || String(id);
  const posterUrl = getMeta(html, 'og:image') || undefined;
  const description = getMeta(html, 'og:description') || undefined;

  const extractLinks = function (labelKey) {
    const startRegex = new RegExp('<span>' + labelKey + ':<\\/span>', 'i');
    const startMatch = html.match(startRegex);
    if (!startMatch) return [];
    const slice = html.substring(startMatch.index + startMatch[0].length);
    const endIdx = slice.indexOf('</div>');
    const block = endIdx === -1 ? slice : slice.substring(0, endIdx);
    const values = [];
    const linkRegex = /<a[^>]+>([^<]+)<\/a>/g;
    let m;
    while ((m = linkRegex.exec(block)) !== null) {
      const txt = cleanText(m[1]);
      if (txt) values.push(txt);
    }
    return values;
  };

  const actresses = extractLinks('Nữ diễn viên').concat(
    extractLinks('Actresses'),
  );
  const genres = extractLinks('thể loại')
    .concat(extractLinks('Genre'))
    .concat(extractLinks('Genres'));
  const tags = Array.from(new Set(genres));

  const streams = extractStreams(html);
  const servers = streams.length > 0
    ? [
        {
          name: 'MissAV Stream',
          episodes: [{ id: pageUrl, name: 'Full' }],
        },
      ]
    : [];

  return {
    id: String(id),
    title,
    posterUrl,
    author: actresses.length ? actresses.join(', ') : undefined,
    description,
    tags,
    servers,
  };
}

async function getStream(episodeId) {
  const pageUrl = resolvePageUrl(episodeId);
  const html = await fetchPage(pageUrl);
  const extracted = extractStreams(html);
  if (extracted.length === 0) {
    throw new Error('Could not extract MissAV stream URL from ' + pageUrl);
  }
  const headers = buildHeaders();
  return {
    streams: extracted.map((item) => ({
      url: item.url,
      quality: item.quality,
      headers,
      subtitles: [],
    })),
  };
}

module.exports = {
  getCategories,
  getHome,
  getHomeSections,
  search,
  getDetail,
  getStream,
};
