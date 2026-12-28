/**
 * SachNoiVietNam.com Audiobook Plugin for Claw Media
 */

function getConfig() {
  const cfg = (typeof Claw !== 'undefined' && Claw.config) ? Claw.config : {};
  return {
    baseUrl: String(cfg.baseUrl || 'https://sachnoivietnam.com').replace(/\/+$/, ''),
    userAgent: String(cfg.userAgent || 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36'),
  };
}

function defaultHeaders() {
  const cfg = getConfig();
  return {
    'User-Agent': cfg.userAgent,
    'Referer': cfg.baseUrl + '/',
  };
}

function absUrl(href) {
  if (!href) return '';
  const s = String(href).trim();
  if (s.startsWith('http://') || s.startsWith('https://')) return s;
  const base = getConfig().baseUrl;
  return s.startsWith('/') ? base + s : base + '/' + s;
}

function decodeEntities(str) {
  if (!str) return '';
  return String(str)
    .replace(/&amp;/g, '&')
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"')
    .replace(/&#39;|&apos;/g, "'")
    .replace(/&#8211;/g, '–')
    .replace(/&#8217;/g, "'")
    .replace(/&nbsp;/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

function stripTags(html) {
  return decodeEntities(String(html || '').replace(/<[^>]*>/g, ' '));
}

async function fetchHtml(url) {
  const res = await Claw.http.get(url, defaultHeaders());
  if (res.status < 200 || res.status >= 400) {
    throw new Error(`HTTP ${res.status} for ${url}`);
  }
  return String(res.body || '');
}

function parseArticles(html) {
  const items = [];
  const seen = new Set();
  const articleRegex = /<article[^>]*>([\s\S]*?)<\/article>/gi;
  let match;
  while ((match = articleRegex.exec(html)) !== null) {
    const block = match[1];
    const linkMatch = block.match(/<a[^>]+href=["'](https?:\/\/sachnoivietnam\.com\/[^"']+\.html)["'][^>]*>([\s\S]*?)<\/a>/i) ||
      block.match(/<a[^>]+href=["'](https?:\/\/sachnoivietnam\.com\/[^"']+\.html)["']/i);
    if (!linkMatch) continue;
    const href = linkMatch[1];
    if (seen.has(href)) continue;
    seen.add(href);

    const hMatch = block.match(/<h[1-4][^>]*>[\s\S]*?<a[^>]*>([\s\S]*?)<\/a>[\s\S]*?<\/h[1-4]>/i);
    const title = stripTags(hMatch ? hMatch[1] : (linkMatch[2] || href));
    if (!title || title === 'Play latest episode') continue;

    const imgMatch = block.match(/<img[^>]+(?:data-src|src)=["']([^"']+\.(?:jpg|jpeg|png|webp)[^"']*)["']/i);

    items.push({
      id: href,
      title,
      posterUrl: imgMatch ? absUrl(imgMatch[1]) : null,
      type: 'audiobook',
    });
  }

  if (items.length === 0) {
    const fallbackRegex = /<a[^>]+href=["'](https?:\/\/sachnoivietnam\.com\/(?!category\/|tag\/|author\/|page\/|wp-)[^"']+\.html)["'][^>]*>([\s\S]*?)<\/a>/gi;
    while ((match = fallbackRegex.exec(html)) !== null) {
      const href = match[1];
      const title = stripTags(match[2]);
      if (!title || title.length < 4 || /play latest/i.test(title) || seen.has(href)) continue;
      seen.add(href);
      items.push({ id: href, title, posterUrl: null, type: 'audiobook' });
    }
  }
  return items;
}

async function getCategories() {
  const base = getConfig().baseUrl;
  const fallback = [
    { id: 'all', name: 'Mới nhất' },
    { id: 'loi-khuyen-thanh-cong-vi-dai', name: 'Lời khuyên thành công' },
    { id: 'kinh-dien-ve-tu-duy-thanh-cong', name: 'Tư duy thành công' },
    { id: 'bi-quyet-lam-chu-ban-than', name: 'Làm chủ bản thân' },
    { id: 'nhac-hay-tinh-tam-thu-gian', name: 'Nhạc hay thư giãn' },
  ];
  try {
    const html = await fetchHtml(`${base}/`);
    const cats = [{ id: 'all', name: 'Mới nhất' }];
    const seen = new Set();
    const regex = /<a[^>]+href=["']https?:\/\/sachnoivietnam\.com\/category\/([^"']+)["'][^>]*>([\s\S]*?)<\/a>/gi;
    let m;
    while ((m = regex.exec(html)) !== null) {
      const slug = m[1].replace(/\/+$/, '');
      const name = stripTags(m[2]);
      if (!slug || !name || seen.has(slug)) continue;
      seen.add(slug);
      cats.push({ id: slug, name });
    }
    return cats.length > 1 ? cats : fallback;
  } catch (_) {
    return fallback;
  }
}

async function getHome(page = 1, categoryId = null) {
  const base = getConfig().baseUrl;
  let url;
  if (categoryId && categoryId !== 'all') {
    url = page > 1 ? `${base}/category/${categoryId}/page/${page}` : `${base}/category/${categoryId}`;
  } else {
    url = page > 1 ? `${base}/page/${page}` : `${base}/`;
  }
  const html = await fetchHtml(url);
  const items = parseArticles(html);
  const hasNext = html.includes(`/page/${page + 1}`);
  return { items, hasNext };
}

async function search(query, page = 1) {
  const q = String(query || '').trim();
  if (!q) return { items: [], hasNext: false };
  const base = getConfig().baseUrl;
  const url = page > 1
    ? `${base}/page/${page}?s=${encodeURIComponent(q)}`
    : `${base}/?s=${encodeURIComponent(q)}`;
  const html = await fetchHtml(url);
  const items = parseArticles(html);
  return { items, hasNext: html.includes(`/page/${page + 1}`) };
}

async function getDetail(id) {
  const url = absUrl(id);
  const html = await fetchHtml(url);

  const titleMatch = html.match(/<h1[^>]*>([\s\S]*?)<\/h1>/i) ||
    html.match(/<meta[^>]+property=["']og:title["'][^>]+content=["']([^"']+)["']/i);
  const title = stripTags(titleMatch ? titleMatch[1] : id);

  const posterMatch = html.match(/<meta[^>]+property=["']og:image["'][^>]+content=["']([^"']+)["']/i);
  const posterUrl = posterMatch ? absUrl(posterMatch[1]) : null;

  const descMatch = html.match(/<meta[^>]+name=["']description["'][^>]+content=["']([^"']+)["']/i);
  const description = descMatch ? decodeEntities(descMatch[1]) : null;

  const episodes = [];
  const seenAudio = new Set();
  const audioRegex = /(https?:\/\/[^"'\s<>]+\.(?:mp3|m4a|ogg|aac)(?:\?[^"'\s<>]*)?)/gi;
  let m;
  while ((m = audioRegex.exec(html)) !== null) {
    const audioUrl = decodeEntities(m[1]);
    if (seenAudio.has(audioUrl)) continue;
    seenAudio.add(audioUrl);
    const fileName = decodeURIComponent(audioUrl.split('/').pop().split('?')[0]).replace(/\.(mp3|m4a|ogg|aac)$/i, '');
    episodes.push({
      id: audioUrl,
      name: fileName || `Phần ${episodes.length + 1}`,
    });
  }

  return {
    id: String(id),
    title,
    posterUrl,
    posterHeaders: defaultHeaders(),
    description,
    tags: ['Sách nói'],
    servers: episodes.length > 0 ? [{ name: 'Audio', episodes }] : [],
  };
}

async function getStream(episodeId) {
  return {
    streams: [
      {
        url: absUrl(episodeId),
        quality: 'MP3',
        type: 'audio',
        headers: defaultHeaders(),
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
