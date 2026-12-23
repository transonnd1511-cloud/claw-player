/**
 * SayHentai (sayhentai.site) Comic Plugin for Claw Media
 */

function getConfig() {
  const cfg = typeof Claw !== 'undefined' && Claw.config ? Claw.config : {};
  return {
    baseUrl: String(cfg.baseUrl || 'https://sayhentai.site').replace(/\/+$/, ''),
    userAgent: String(
      cfg.userAgent ||
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36'
    ),
    referer: String(cfg.referer || 'https://sayhentai.site/'),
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
  const foundSlugs = Object.create(null);

  const itemRegex =
    /<div[^>]*class="[^"]*\bhalim-item\b[^"]*"[^>]*>([\s\S]*?)<\/article>/gi;
  let match;
  while ((match = itemRegex.exec(html)) !== null) {
    const itemHtml = match[1];

    const linkMatch = itemHtml.match(
      /<a[^>]*class="[^"]*\bhalim-thumb\b[^"]*"[^>]*href="([^"]+)"/i
    );
    if (!linkMatch) continue;

    const slug = slugFromUrl(linkMatch[1], baseUrl);
    if (!slug || foundSlugs[slug]) continue;

    const titleMatch =
      itemHtml.match(/<h2[^>]*class="[^"]*\bentry-title\b[^"]*"[^>]*>([\s\S]*?)<\/h2>/i) ||
      itemHtml.match(/\btitle="([^"]+)"/i);
    const title = titleMatch ? cleanText(titleMatch[1]) : 'Unknown';

    const thumbMatch =
      itemHtml.match(/<img[^>]+data-src="([^"]+)"/i) ||
      itemHtml.match(/<img[^>]+data-lazy-src="([^"]+)"/i) ||
      itemHtml.match(/<img[^>]+src="(?!data:)([^"]+)"/i);
    const posterUrl = thumbMatch ? normalizeUrl(thumbMatch[1], baseUrl) : null;

    const chapterMatch = itemHtml.match(
      /<span[^>]*class="[^"]*\bepisode\b[^"]*"[^>]*>([\s\S]*?)<\/span>/i
    );
    const chapter = chapterMatch ? cleanText(chapterMatch[1]) : '';

    items.push({
      id: slug,
      title,
      posterUrl: posterUrl || null,
      subtitle: chapter || null,
      type: 'comic',
      badge: 'HD',
    });
    foundSlugs[slug] = true;
  }

  let totalPages = 1;
  const currentPage = Number(page) > 0 ? Number(page) : 1;
  const pageRegex = /[?&]page=(\d+)/g;
  let pMatch;
  while ((pMatch = pageRegex.exec(html)) !== null) {
    const p = parseInt(pMatch[1], 10);
    if (p > totalPages) totalPages = p;
  }

  return {
    items,
    hasNext: currentPage < totalPages && items.length > 0,
  };
}

function buildListUrl(categoryId, page, baseUrl) {
  const safePage = Number(page) > 0 ? Number(page) : 1;
  const cat = String(categoryId || '').trim().replace(/^\/+|\/+$/g, '');
  if (cat && cat.startsWith('the-loai/')) {
    return safePage > 1 ? `${baseUrl}/${cat}?page=${safePage}` : `${baseUrl}/${cat}`;
  }
  if (safePage > 1) {
    return `${baseUrl}/?page=${safePage}`;
  }
  return `${baseUrl}/`;
}

async function getCategories() {
  return [
    { id: '', name: 'Mới Nhất' },
    { id: 'the-loai/manhwa', name: 'Manhwa' },
    { id: 'the-loai/da-full', name: 'Truyện Full' },
    { id: 'the-loai/truyen-mau', name: 'Truyện Màu' },
    { id: 'the-loai/romance', name: 'Romance' },
    { id: 'the-loai/drama', name: 'Drama' },
    { id: 'the-loai/hoc-duong', name: 'Học Đường' },
    { id: 'the-loai/yuri', name: 'Yuri' },
    { id: 'the-loai/ntr', name: 'NTR' },
    { id: 'the-loai/18', name: '18+' },
  ];
}

async function getHomeSections() {
  const { baseUrl } = getConfig();
  Claw.log('info', 'SayHentai Site getHomeSections');

  const specs = [
    {
      id: 'latest-manga',
      title: 'Truyện Mới Cập Nhật',
      categoryId: '',
      layout: 'hero',
    },
    {
      id: 'manhwa',
      title: 'Manhwa',
      categoryId: 'the-loai/manhwa',
      layout: 'horizontal',
    },
    {
      id: 'completed',
      title: 'Truyện Full',
      categoryId: 'the-loai/da-full',
      layout: 'horizontal',
    },
  ];

  const settled = await Promise.allSettled(
    specs.map(async (spec) => {
      const html = await fetchHtml(buildListUrl(spec.categoryId, 1, baseUrl));
      const { items } = parseListResponse(html, 1, baseUrl);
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
  return parseListResponse(html, safePage, baseUrl);
}

async function search(query, page = 1) {
  const { baseUrl } = getConfig();
  const q = String(query || '').trim();
  if (!q) {
    return { items: [], hasNext: false };
  }
  const safePage = Number(page) > 0 ? Number(page) : 1;
  const url =
    safePage > 1
      ? `${baseUrl}/search?q=${encodeURIComponent(q)}&page=${safePage}`
      : `${baseUrl}/search?q=${encodeURIComponent(q)}`;
  const html = await fetchHtml(url);
  return parseListResponse(html, safePage, baseUrl);
}

async function getDetail(id) {
  const { baseUrl } = getConfig();
  const slug = String(id || '').trim();
  if (!slug) {
    throw new Error('Comic id is required');
  }

  let detailUrl;
  if (slug.startsWith('http')) {
    detailUrl = slug;
  } else {
    const clean = slug.replace(/^\/+/, '');
    detailUrl = clean.endsWith('.html') ? `${baseUrl}/${clean}` : `${baseUrl}/${clean}.html`;
  }

  const html = await fetchHtml(detailUrl);

  const titleMatch = html.match(/<h1[^>]*class="[^"]*\bentry-title\b[^"]*"[^>]*>([\s\S]*?)<\/h1>/i) ||
    html.match(/<h1[^>]*>([\s\S]*?)<\/h1>/i);
  const title = titleMatch ? cleanText(titleMatch[1]) : slug;

  const descMatch = html.match(
    /<article[^>]*class="[^"]*\bitem-content\b[^"]*"[^>]*>([\s\S]*?)<\/article>/i
  );
  const description = descMatch ? cleanText(descMatch[1]) : '';

  const posterMatch =
    html.match(/<meta[^>]+property="og:image"[^>]+content="([^"]+)"/i) ||
    html.match(/<div[^>]*class="[^"]*\bmovie-poster\b[^"]*"[^>]*>[\s\S]*?<img[^>]+(?:data-src|src)="([^"]+)"/i);
  const posterUrl = posterMatch ? normalizeUrl(posterMatch[1], baseUrl) : null;

  const chapters = [];
  const listMatch = html.match(/<ul[^>]*id="list-chap"[^>]*>([\s\S]*?)<\/ul>/i);
  if (listMatch) {
    const chapterRegex =
      /<li[^>]*class="[^"]*\bchapter\b[^"]*"[^>]*>\s*<a[^>]+href="([^"]+)"[^>]*>([\s\S]*?)<\/a>/gi;
    let cMatch;
    while ((cMatch = chapterRegex.exec(listMatch[1])) !== null) {
      const cUrl = normalizeUrl(cMatch[1], baseUrl);
      const nameMatch = cMatch[2].match(/<span[^>]*class="[^"]*\bchap-name\b[^"]*"[^>]*>([\s\S]*?)<\/span>/i);
      const cTitle = cleanText(nameMatch ? nameMatch[1] : cMatch[2]);
      if (cUrl) {
        chapters.push({
          id: cUrl,
          name: cTitle || 'Chapter',
          updatedAt: null,
        });
      }
    }
  }
  chapters.reverse();

  const tags = [];
  const seenTags = Object.create(null);
  const tagRegex = /<a[^>]+rel="category tag"[^>]*>([\s\S]*?)<\/a>/gi;
  let tm;
  while ((tm = tagRegex.exec(html)) !== null) {
    const tag = cleanText(tm[1]);
    if (tag && !seenTags[tag]) {
      tags.push(tag);
      seenTags[tag] = true;
    }
  }

  return {
    id: slug,
    title,
    posterUrl,
    author: null,
    description,
    tags,
    servers: [],
    chapters,
  };
}

async function getChapter(chapterId) {
  const { baseUrl, userAgent, referer } = getConfig();
  const raw = String(chapterId || '').trim();
  if (!raw) {
    throw new Error('Chapter id is required');
  }

  const chapterUrl = normalizeUrl(raw, baseUrl);
  const html = await fetchHtml(chapterUrl);

  const images = [];
  const seen = Object.create(null);
  const imgRegex = /<img[^>]*class="[^"]*\bsimg\b[^"]*"[^>]*>/gi;
  let match;
  while ((match = imgRegex.exec(html)) !== null) {
    const tag = match[0];
    const srcMatch =
      tag.match(/\bdata-sv1="([^"]+)"/i) ||
      tag.match(/\bdata-src="([^"]+)"/i) ||
      tag.match(/\bsrc="(?!data:)([^"]+)"/i);
    if (!srcMatch) continue;
    const imgUrl = normalizeUrl(srcMatch[1], baseUrl);
    if (imgUrl && !seen[imgUrl]) {
      seen[imgUrl] = true;
      images.push(imgUrl);
    }
  }

  if (images.length === 0) {
    throw new Error(`No images found for chapter "${chapterUrl}"`);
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
