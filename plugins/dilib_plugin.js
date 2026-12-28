/**
 * Dilib.vn Audiobook Plugin for Claw Media
 */

function getConfig() {
  const cfg = (typeof Claw !== 'undefined' && Claw.config) ? Claw.config : {};
  return {
    baseUrl: String(cfg.baseUrl || 'https://dilib.vn').replace(/\/+$/, ''),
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

function parseBookCards(html) {
  const items = [];
  const seen = new Set();
  const blockRegex = /<div class="block_product_thumbnail">([\s\S]*?)<\/div>\s*(?:<div|<\/li|<\/article|<\/div)/gi;
  let match;
  while ((match = blockRegex.exec(html)) !== null) {
    const block = match[1];
    const hrefMatch = block.match(/<a[^>]+href=["']([^"']+\.html)["']/i);
    if (!hrefMatch) continue;
    const href = hrefMatch[1];
    if (seen.has(href)) continue;
    seen.add(href);

    const imgMatch = block.match(/<img[^>]+(?:data-src|src)=["']([^"']+)["']/i);
    const altMatch = block.match(/alt=["']([^"']+)["']/i) || block.match(/title=["']([^"']+)["']/i);
    const rawTitle = altMatch ? altMatch[1].replace(/^Audio book\s+/i, '') : href;
    const durationMatch = block.match(/>(\d{1,2}:\d{2}(?::\d{2})?)</);

    items.push({
      id: href,
      title: decodeEntities(rawTitle),
      posterUrl: imgMatch ? absUrl(imgMatch[1]) : null,
      subtitle: durationMatch ? durationMatch[1] : null,
      type: 'audiobook',
    });
  }
  return items;
}

async function getCategories() {
  const base = getConfig().baseUrl;
  const fallback = [
    { id: 'sach-noi', name: 'Sách nói mới' },
    { id: 'sach-noi/tam-ly-ky-nang', name: 'Tâm Lý - Kỹ Năng' },
    { id: 'sach-noi/ton-giao-tam-linh', name: 'Tôn Giáo - Tâm Linh' },
    { id: 'sach-noi/khoa-hoc-cong-nghe', name: 'Khoa Học - Công Nghệ' },
    { id: 'sach-noi/quan-tri-kinh-doanh', name: 'Quản Trị - Kinh Doanh' },
    { id: 'sach-noi/van-hoc-nghe-thuat', name: 'Văn Học - Nghệ Thuật' },
    { id: 'radio', name: 'Radio' },
  ];
  try {
    const html = await fetchHtml(`${base}/sach-noi/`);
    const sachNoiCats = [{ id: 'sach-noi', name: 'Sách nói mới' }];
    const radioCats = [{ id: 'radio', name: 'Radio' }];
    const seen = new Set(['/sach-noi/', '/radio/']);
    const regex = /<a[^>]+href=["'](\/(?:sach-noi|radio)\/[^"']*\/)["'][^>]*>([\s\S]*?)<\/a>/gi;
    let m;
    while ((m = regex.exec(html)) !== null) {
      const href = m[1];
      if (seen.has(href)) continue;
      const name = stripTags(m[2]);
      if (!name) continue;
      seen.add(href);
      const id = href.replace(/^\/|\/$/g, '');
      if (id.startsWith('sach-noi/')) {
        sachNoiCats.push({ id, name });
      } else {
        radioCats.push({ id, name });
      }
    }
    const combined = [...sachNoiCats, ...radioCats];
    return combined.length > 2 ? combined : fallback;
  } catch (_) {
    return fallback;
  }
}

async function getHome(page = 1, categoryId = null) {
  const base = getConfig().baseUrl;
  const cat = (categoryId && String(categoryId).trim()) ? String(categoryId).replace(/^\/+|\/+$/g, '') : 'sach-noi';
  const url = page > 1 ? `${base}/${cat}/page/${page}` : `${base}/${cat}/`;
  const html = await fetchHtml(url);
  const items = parseBookCards(html);
  const hasNext = new RegExp(`/${cat.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}/page/${page + 1}`, 'i').test(html);
  return { items, hasNext };
}

async function search(query, page = 1) {
  const q = String(query || '').trim();
  if (!q) return { items: [], hasNext: false };
  const base = getConfig().baseUrl;
  const encoded = encodeURIComponent(q).replace(/%20/g, '+');
  const url = page > 1 ? `${base}/search/${encoded}/page/${page}` : `${base}/search/${encoded}/`;
  const html = await fetchHtml(url);
  const items = parseBookCards(html);
  return { items, hasNext: false };
}

async function getDetail(id) {
  const url = absUrl(id);
  const html = await fetchHtml(url);

  const titleMatch = html.match(/<h1[^>]*>([\s\S]*?)<\/h1>/i) ||
    html.match(/<meta[^>]+property=["']og:title["'][^>]+content=["']([^"']+)["']/i);
  const title = stripTags(titleMatch ? titleMatch[1] : id);

  const posterMatch = html.match(/<meta[^>]+property=["']og:image["'][^>]+content=["']([^"']+)["']/i) ||
    html.match(/<img[^>]+src=["']([^"']*\/img\/news\/[^"']+)["']/i);
  const posterUrl = posterMatch ? absUrl(posterMatch[1]) : null;

  const descMatch = html.match(/<meta[^>]+name=["']description["'][^>]+content=["']([^"']+)["']/i);
  const description = descMatch ? decodeEntities(descMatch[1]) : null;

  const episodes = [];
  const seenAudio = new Set();
  const audioRegex = /<(?:audio|source)[^>]+src=["']([^"']+\.(?:mp3|m4a|ogg|aac)[^"']*)["'][^>]*>/gi;
  let m;
  while ((m = audioRegex.exec(html)) !== null) {
    const audioUrl = absUrl(m[1]);
    if (seenAudio.has(audioUrl)) continue;
    seenAudio.add(audioUrl);
    episodes.push({
      id: audioUrl,
      name: episodes.length === 0 ? 'Nghe Audio' : `Phần ${episodes.length + 1}`,
    });
  }

  if (episodes.length === 0) {
    const idMatch = String(id).match(/\/([^/]+)-(\d+)\.html/i);
    if (idMatch) {
      const slug = idMatch[1];
      const numId = idMatch[2];
      const base = getConfig().baseUrl;
      episodes.push({
        id: `${base}/img/audio/${numId}-${slug}-thuviensach.vn.mp3`,
        name: 'Nghe Audio',
      });
    }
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
  const audioUrl = absUrl(episodeId);
  return {
    streams: [
      {
        url: audioUrl,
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
