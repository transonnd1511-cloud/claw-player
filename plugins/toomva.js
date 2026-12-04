/**
 * Claw Media — Toomva Plugin (Bilingual English–Vietnamese Video Learning)
 */

function getBaseUrl() {
  const raw =
    Claw.config && Claw.config.baseUrl
      ? String(Claw.config.baseUrl)
      : 'https://toomva.com';
  return raw.replace(/\/+$/, '');
}

function buildHeaders() {
  const baseUrl = getBaseUrl();
  return {
    'User-Agent':
      (Claw.config && Claw.config.userAgent) ||
      'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36',
    Referer: baseUrl + '/',
  };
}

function resolveUrl(pathOrUrl) {
  if (!pathOrUrl) return undefined;
  const val = String(pathOrUrl).trim();
  if (!val) return undefined;
  if (val.startsWith('http://') || val.startsWith('https://')) return val;
  if (val.startsWith('//')) return 'https:' + val;
  const baseUrl = getBaseUrl();
  return val.startsWith('/') ? baseUrl + val : baseUrl + '/' + val;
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

function getMeta(html, attrName, attrVal) {
  const regex = new RegExp(
    attrName + '=["\']' + attrVal + '["\'][^>]*content=["\']([^"\']+)["\']',
    'i',
  );
  const match = html.match(regex);
  return match ? cleanText(match[1]) : '';
}

async function fetchHtml(url) {
  Claw.log('info', 'Toomva fetching ' + url);
  const res = await Claw.http.get(url, buildHeaders());
  if (res.status >= 200 && res.status < 300) {
    return res.body || '';
  }
  throw new Error('HTTP ' + res.status + ' while fetching ' + url);
}

function parseListCards(html) {
  const cards = Claw.html.select(html, '.grid-search-video, .lv-img');
  const items = [];
  const seen = {};

  for (let i = 0; i < cards.length; i++) {
    const card = cards[i];
    const linkEl = Claw.html.selectFirst(card.html, 'a[href*="/video/"]');
    if (!linkEl || !linkEl.attrs.href) continue;

    const fullUrl = resolveUrl(linkEl.attrs.href);
    if (!fullUrl || seen[fullUrl]) continue;
    seen[fullUrl] = true;

    const imgEl = Claw.html.selectFirst(card.html, 'img');
    const titleEl = Claw.html.selectFirst(card.html, 'h3, h4, .title');
    const timeEl = Claw.html.selectFirst(card.html, '.show-time-second');

    const title = cleanText(
      (titleEl && titleEl.text) ||
        linkEl.attrs.title ||
        linkEl.attrs.alt ||
        (imgEl && (imgEl.attrs.alt || imgEl.attrs.title)) ||
        'Untitled',
    );
    const posterUrl = resolveUrl(
      imgEl && (imgEl.attrs['data-src'] || imgEl.attrs.src),
    );
    const duration = timeEl ? cleanText(timeEl.text) : '';

    items.push({
      id: fullUrl,
      title,
      posterUrl,
      subtitle: duration || undefined,
      type: 'movie',
    });
  }

  return items;
}

async function getCategories() {
  return [
    { id: 'Video-Hoc-Tieng-Anh/c=45', name: 'Học Tiếng Anh' },
    { id: 'Hoc-tieng-Anh-qua-bai-hat/c=16', name: 'Qua Bài Hát' },
    { id: 'Luyen-nghe-tieng-Anh/c=46', name: 'Luyện Nghe' },
    { id: 'Tieng-Anh-giao-tiep/c=31', name: 'Giao Tiếp' },
    { id: 'Hoc-phat-am-tieng-Anh/c=48', name: 'Phát Âm' },
    { id: 'Tieng-Anh-tre-em/c=10', name: 'Thiếu Nhi' },
    { id: 'Video-Hai/c=30', name: 'Video Hài' },
  ];
}

async function getHome(page = 1, categoryId) {
  const currentPage = Math.max(1, Number(page) || 1);
  const cat = categoryId ? String(categoryId).trim() : 'Video-Hoc-Tieng-Anh/c=45';
  const basePath = getBaseUrl() + '/' + cat.replace(/^\/+/, '');
  const url = currentPage > 1 ? basePath + '/p=' + currentPage : basePath;
  const html = await fetchHtml(url);
  const items = parseListCards(html);
  return {
    items,
    hasNext: items.length > 0 && currentPage < 20,
  };
}

async function getHomeSections() {
  const [learning, comm] = await Promise.all([
    getHome(1, 'Video-Hoc-Tieng-Anh/c=45'),
    getHome(1, 'Tieng-Anh-giao-tiep/c=31'),
  ]);
  return [
    {
      id: 'hoc-tieng-anh',
      title: 'Video Học Tiếng Anh (Song ngữ)',
      categoryId: 'Video-Hoc-Tieng-Anh/c=45',
      layout: 'horizontal',
      items: learning.items,
    },
    {
      id: 'giao-tiep',
      title: 'Tiếng Anh Giao Tiếp',
      categoryId: 'Tieng-Anh-giao-tiep/c=31',
      layout: 'horizontal',
      items: comm.items,
    },
  ];
}

async function search(query, page = 1) {
  const q = String(query || '').trim();
  const currentPage = Math.max(1, Number(page) || 1);
  if (!q) {
    return getHome(currentPage);
  }
  const basePath = getBaseUrl() + '/tim-kiem/k=' + encodeURIComponent(q);
  const url = currentPage > 1 ? basePath + '/p=' + currentPage : basePath;
  const html = await fetchHtml(url);
  const items = parseListCards(html);
  return {
    items,
    hasNext: items.length > 0 && currentPage < 10,
  };
}

function extractMediaFromDetail(html) {
  const videoVarMatch = html.match(
    /var\s+currentVideoUrl\s*=\s*['"]([^'"]+)['"]/i,
  );
  const sourceMatch = html.match(
    /<source[^>]+src=["']([^"']+\.(?:mp4|m3u8)[^"']*)["']/i,
  );
  const videoUrl = resolveUrl(
    (videoVarMatch && videoVarMatch[1]) || (sourceMatch && sourceMatch[1]),
  );

  const enMatch = html.match(/enpath\s*=\s*['"]([^'"]+\.(?:vtt|srt))['"]/i);
  const viMatch = html.match(/vipath\s*=\s*['"]([^'"]+\.(?:vtt|srt))['"]/i);

  const subtitles = [];
  if (enMatch && enMatch[1]) {
    subtitles.push({
      url: resolveUrl(enMatch[1]),
      label: 'English',
      lang: 'en',
    });
  }
  if (viMatch && viMatch[1]) {
    subtitles.push({
      url: resolveUrl(viMatch[1]),
      label: 'Tiếng Việt',
      lang: 'vi',
    });
  }

  return { videoUrl, subtitles };
}

async function getDetail(id) {
  const pageUrl = resolveUrl(id);
  const html = await fetchHtml(pageUrl);

  const titleEl = Claw.html.selectFirst(html, 'h1');
  const title =
    (titleEl && cleanText(titleEl.text)) ||
    getMeta(html, 'property', 'og:title') ||
    String(id);
  const posterUrl = resolveUrl(getMeta(html, 'property', 'og:image'));
  const description = getMeta(html, 'property', 'og:description') || undefined;

  const { videoUrl } = extractMediaFromDetail(html);
  const servers = videoUrl
    ? [
        {
          name: 'Toomva MP4 (EN/VI)',
          episodes: [{ id: pageUrl, name: 'Full Video' }],
        },
      ]
    : [];

  return {
    id: pageUrl,
    title,
    posterUrl,
    description,
    tags: ['Song ngữ Anh-Việt'],
    servers,
  };
}

async function getStream(episodeId) {
  const pageUrl = resolveUrl(episodeId);
  const html = await fetchHtml(pageUrl);
  const { videoUrl, subtitles } = extractMediaFromDetail(html);
  if (!videoUrl) {
    throw new Error('Could not find playable MP4 stream on ' + pageUrl);
  }
  return {
    streams: [
      {
        url: videoUrl,
        quality: 'MP4',
        headers: buildHeaders(),
        subtitles,
      },
    ],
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
