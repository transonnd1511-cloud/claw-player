/**
 * TruyenQQ Comic Plugin for Claw Media
 * Site: https://truyenqqko.com/doc-truyen
 */

function getConfig() {
  const cfg = (typeof Claw !== 'undefined' && Claw.config) ? Claw.config : {};
  return {
    baseUrl: String(cfg.baseUrl || 'https://truyenqqko.com').replace(/\/+$/, ''),
    userAgent: String(
      cfg.userAgent ||
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36'
    ),
    referer: String(cfg.referer || 'https://truyenqqko.com/'),
  };
}

function cleanText(text) {
  if (!text) return '';
  return String(text)
    .replace(/<[^>]*>/g, ' ')
    .replace(/&amp;/g, '&')
    .replace(/&quot;/g, '"')
    .replace(/&#039;/g, "'")
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/\s+/g, ' ')
    .trim();
}

function normalizeUrl(rawUrl, baseUrl) {
  if (!rawUrl) return '';
  const trimmed = String(rawUrl).trim();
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

function slugFromUrl(rawUrl) {
  return String(rawUrl || '')
    .trim()
    .replace(/^https?:\/\/[^/]+/i, '')
    .replace(/^\/+/, '')
    .replace(/\/+$/, '');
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

function posterHeaders() {
  const { userAgent, referer } = getConfig();
  return {
    'User-Agent': userAgent,
    Referer: referer,
  };
}

function parseListHtml(html, baseUrl) {
  const items = [];
  const seen = Object.create(null);
  const imgHeaders = posterHeaders();

  // Primary: parse HTML <ul class="list_grid grid"><li>...</li></ul> cards
  const liRegex = /<li[^>]*>([\s\S]*?)<\/li>/gi;
  let liMatch;
  while ((liMatch = liRegex.exec(html)) !== null) {
    const block = liMatch[1];
    if (!block.includes('book_avatar')) continue;

    const hrefMatch = block.match(
      /<a[^>]+href=["']([^"']*\/truyen-tranh\/[^"']+)["']/i
    );
    if (!hrefMatch) continue;
    const id = slugFromUrl(hrefMatch[1]);
    if (!id || seen[id]) continue;

    const titleMatch =
      block.match(/<div[^>]*class=["'][^"']*book_name[^"']*["'][^>]*>[\s\S]*?<a[^>]*>([\s\S]*?)<\/a>/i) ||
      block.match(/alt=["']([^"']+)["']/i);
    const title = titleMatch ? cleanText(titleMatch[1]) : 'Untitled';

    const imgMatch =
      block.match(/<img[^>]+(?:data-original|data-src|src)=["']([^"']+)["']/i);
    const posterUrl = imgMatch ? normalizeUrl(imgMatch[1], baseUrl) : null;

    const chapMatch = block.match(
      /<div[^>]*class=["'][^"']*last_chapter[^"']*["'][^>]*>[\s\S]*?<a[^>]*>([\s\S]*?)<\/a>/i
    );
    const subtitle = chapMatch ? cleanText(chapMatch[1]) : null;

    items.push({
      id,
      title,
      posterUrl: posterUrl || null,
      posterHeaders: imgHeaders,
      subtitle: subtitle || null,
      type: 'comic',
      badge: 'QQ',
    });
    seen[id] = true;
  }

  // Fallback: JSON-LD ItemList
  if (items.length === 0) {
    const ldRegex =
      /\{"@type":"ListItem","position":\d+,"url":"([^"]+)","name":"([^"]+)","image":"([^"]+)"\}/g;
    let m;
    while ((m = ldRegex.exec(html)) !== null) {
      const id = slugFromUrl(m[1]);
      if (!id || seen[id]) continue;
      items.push({
        id,
        title: cleanText(m[2]),
        posterUrl: normalizeUrl(m[3], baseUrl),
        posterHeaders: imgHeaders,
        subtitle: null,
        type: 'comic',
        badge: 'QQ',
      });
      seen[id] = true;
    }
  }

  const hasNextPage = /trang-\d+/i.test(html) && items.length > 0;
  return { items, hasNextPage };
}

function buildListUrl(categoryId, page, baseUrl) {
  const safePage = Number(page) > 0 ? Number(page) : 1;
  const cat = String(categoryId || 'truyen-moi-cap-nhat')
    .trim()
    .replace(/^\/+|\/+$/g, '');
  if ((!cat || cat === 'truyen-moi-cap-nhat') && safePage === 1) {
    return `${baseUrl}/doc-truyen`;
  }
  const path = cat || 'truyen-moi-cap-nhat';
  return safePage > 1
    ? `${baseUrl}/${path}/trang-${safePage}`
    : `${baseUrl}/${path}`;
}

async function getCategories() {
  return [
    { id: 'truyen-moi-cap-nhat', name: 'Mới cập nhật' },
    { id: 'the-loai/manga-469', name: 'Manga' },
    { id: 'the-loai/manhwa-49', name: 'Manhwa' },
    { id: 'the-loai/manhua-35', name: 'Manhua' },
    { id: 'the-loai/romance-36', name: 'Romance' },
  ];
}

async function getHomeSections() {
  const { baseUrl } = getConfig();
  Claw.log('info', 'TruyenQQ getHomeSections');

  const specs = [
    {
      id: 'latest-comics',
      title: 'Truyện Mới Cập Nhật',
      categoryId: 'truyen-moi-cap-nhat',
      layout: 'hero',
    },
    {
      id: 'manga',
      title: 'Manga',
      categoryId: 'the-loai/manga-469',
      layout: 'horizontal',
    },
    {
      id: 'manhwa',
      title: 'Manhwa',
      categoryId: 'the-loai/manhwa-49',
      layout: 'horizontal',
    },
    {
      id: 'manhua',
      title: 'Manhua',
      categoryId: 'the-loai/manhua-35',
      layout: 'horizontal',
    },
  ];

  const settled = await Promise.allSettled(
    specs.map(async (spec) => {
      const html = await fetchHtml(buildListUrl(spec.categoryId, 1, baseUrl));
      const { items } = parseListHtml(html, baseUrl);
      return {
        id: spec.id,
        title: spec.title,
        categoryId: spec.categoryId,
        layout: spec.layout,
        items: spec.layout === 'hero' ? items.slice(0, 8) : items.slice(0, 12),
      };
    })
  );

  return settled
    .filter((r) => r.status === 'fulfilled' && r.value.items.length > 0)
    .map((r) => r.value);
}

async function getHome(page = 1, categoryId = null) {
  const { baseUrl } = getConfig();
  const safePage = Number(page) > 0 ? Number(page) : 1;
  const html = await fetchHtml(buildListUrl(categoryId, safePage, baseUrl));
  return parseListHtml(html, baseUrl);
}

async function search(query, page = 1) {
  const { baseUrl, userAgent, referer } = getConfig();
  const q = String(query || '').trim();
  if (!q || Number(page) > 1) {
    return { items: [], hasNextPage: false };
  }

  const res = await Claw.http.post(
    `${baseUrl}/frontend/search/search`,
    `search=${encodeURIComponent(q)}&type=0`,
    {
      'User-Agent': userAgent,
      Referer: referer,
      'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
      'X-Requested-With': 'XMLHttpRequest',
    }
  );
  if (res.status < 200 || res.status >= 300) {
    throw new Error(`HTTP ${res.status} when searching TruyenQQ`);
  }
  const html = typeof res.body === 'string' ? res.body : String(res.body || '');

  const items = [];
  const seen = Object.create(null);
  const imgHeaders = posterHeaders();
  const liRegex = /<li[^>]*>([\s\S]*?)<\/li>/gi;
  let m;
  while ((m = liRegex.exec(html)) !== null) {
    const block = m[1];
    const hrefMatch = block.match(/<a[^>]+href=["']([^"']+)["']/i);
    if (!hrefMatch) continue;
    const id = slugFromUrl(hrefMatch[1]);
    if (!id || seen[id]) continue;

    const nameMatch = block.match(/<p[^>]*class=["']name["'][^>]*>([\s\S]*?)<\/p>/i);
    const title = nameMatch ? cleanText(nameMatch[1]) : 'Untitled';

    const imgMatch = block.match(/<img[^>]+src=["']([^"']+)["']/i);
    const posterUrl = imgMatch ? normalizeUrl(imgMatch[1], baseUrl) : null;

    const epMatch = block.match(/<p[^>]*class=["']episode["'][^>]*>([\s\S]*?)<\/p>/i);
    const subtitle = epMatch ? cleanText(epMatch[1]) : null;

    items.push({
      id,
      title,
      posterUrl: posterUrl || null,
      posterHeaders: imgHeaders,
      subtitle: subtitle || null,
      type: 'comic',
      badge: 'QQ',
    });
    seen[id] = true;
  }

  return { items, hasNextPage: false };
}

async function getDetail(id) {
  const { baseUrl } = getConfig();
  const slug = slugFromUrl(id);
  if (!slug) {
    throw new Error('Comic id is required');
  }

  const html = await fetchHtml(`${baseUrl}/${slug}`);

  const titleMatch = html.match(/<h1[^>]*>([\s\S]*?)<\/h1>/i);
  const title = titleMatch ? cleanText(titleMatch[1]) : slug;

  const posterMatch = html.match(
    /<div[^>]*class=["'][^"']*book_avatar[^"']*["'][^>]*>[\s\S]*?<img[^>]+src=["']([^"']+)["']/i
  );
  const posterUrl = posterMatch ? normalizeUrl(posterMatch[1], baseUrl) : null;

  const descMatch = html.match(
    /<div[^>]*class=["'][^"']*story-detail-info[^"']*["'][^>]*>([\s\S]*?)<\/div>/i
  );
  const description = descMatch ? cleanText(descMatch[1]) : '';

  const tags = [];
  const tagListMatch = html.match(/<ul[^>]*class=["']list01["'][^>]*>([\s\S]*?)<\/ul>/i);
  if (tagListMatch) {
    const tRegex = /<a[^>]*>([\s\S]*?)<\/a>/gi;
    let tm;
    while ((tm = tRegex.exec(tagListMatch[1])) !== null) {
      const t = cleanText(tm[1]);
      if (t) tags.push(t);
    }
  }

  const chapters = [];
  const chapRegex =
    /<div[^>]*class=["']works-chapter-item["'][^>]*>[\s\S]*?<a[^>]+href=["']([^"']+)["'][^>]*>([\s\S]*?)<\/a>[\s\S]*?<div[^>]*class=["'][^"']*time-chap[^"']*["'][^>]*>([\s\S]*?)<\/div>/gi;
  let cm;
  while ((cm = chapRegex.exec(html)) !== null) {
    const chapId = slugFromUrl(cm[1]);
    const chapName = cleanText(cm[2]);
    const updatedAt = cleanText(cm[3]);
    if (chapId) {
      chapters.push({
        id: chapId,
        name: chapName || 'Chapter',
        updatedAt: updatedAt || null,
      });
    }
  }

  return {
    id: slug,
    title,
    posterUrl,
    posterHeaders: posterHeaders(),
    author: null,
    description,
    tags,
    servers: [],
    chapters,
  };
}

async function getChapter(chapterId) {
  const { baseUrl, userAgent, referer } = getConfig();
  const slug = slugFromUrl(chapterId);
  if (!slug) {
    throw new Error('Chapter id is required');
  }

  const html = await fetchHtml(`${baseUrl}/${slug}`);
  const images = [];
  const imgRegex =
    /<div[^>]*class=["']page-chapter["'][^>]*>[\s\S]*?<img[^>]+(?:data-original|data-cdn|data-src|src)=["'](?!data:)([^"']+)["']/gi;
  let m;
  while ((m = imgRegex.exec(html)) !== null) {
    const url = normalizeUrl(m[1], baseUrl);
    if (url) images.push(url);
  }

  if (images.length === 0) {
    throw new Error(`No images found for chapter "${slug}"`);
  }

  return {
    type: 'comic',
    images: images.map((url) => ({
      url,
      headers: {
        'User-Agent': userAgent,
        Referer: referer,
      },
    })),
    content: null,
    isHtml: false,
  };
}

module.exports = {
  getHomeSections,
  getCategories,
  getHome,
  search,
  getDetail,
  getChapter,
};
