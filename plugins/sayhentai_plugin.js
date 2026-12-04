/**
 * SayHentai Comic Plugin for Claw Media
 * Adapted from Tuangayxx/VAXplugin/plugins/sayhentai_plugin.js
 */

function getConfig() {
  const cfg = (typeof Claw !== 'undefined' && Claw.config) ? Claw.config : {};
  return {
    baseUrl: String(cfg.baseUrl || 'https://sayhentai.cx').replace(/\/+$/, ''),
    userAgent: String(
      cfg.userAgent ||
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36'
    ),
    referer: String(cfg.referer || 'https://sayhentai.cx/'),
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

function slugFromUrl(rawUrl, baseUrl) {
  const full = normalizeUrl(rawUrl, baseUrl);
  return full
    .replace(/^https?:\/\/[^/]+\/?/i, '')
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

function parseListResponse(html, page, baseUrl) {
  const items = [];
  const foundSlugs = Object.create(null);

  const itemRegex =
    /<div[^>]*class="[^"]*page-item-detail[^"]*"[^>]*>([\s\S]*?)<\/div>\s*<\/div>/gi;
  let match;
  while ((match = itemRegex.exec(html)) !== null) {
    const itemHtml = match[1];

    const linkMatch =
      itemHtml.match(
        /<h3[^>]*class="[^"]*font-title[^"]*"[^>]*>\s*<a[^>]+href="([^"]+)"/i
      ) ||
      itemHtml.match(
        /<div[^>]*class="[^"]*item-thumb[^"]*"[^>]*>\s*<a[^>]+href="([^"]+)"/i
      );
    if (!linkMatch) continue;

    const slug = slugFromUrl(linkMatch[1], baseUrl);
    if (!slug || foundSlugs[slug]) continue;

    const titleMatch =
      itemHtml.match(/title="([^"]+)"/i) ||
      itemHtml.match(/<a[^>]+>([^<]+)<\/a><\/h3>/i);
    const title = titleMatch ? cleanText(titleMatch[1]) : 'Unknown';

    const thumbMatch =
      itemHtml.match(/<img[^>]+data-src="([^"]+)"/i) ||
      itemHtml.match(/<img[^>]+data-lazy-src="([^"]+)"/i) ||
      itemHtml.match(/<img[^>]+src="(?!data:)([^"]+)"/i);
    const posterUrl = thumbMatch ? normalizeUrl(thumbMatch[1], baseUrl) : null;

    const chapterMatch = itemHtml.match(
      /<span[^>]*class="[^"]*chapter[^"]*"[^>]*>\s*<a[^>]*>([\s\S]*?)<\/a>/i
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
  let currentPage = Number(page) > 0 ? Number(page) : 1;

  const currentMatch =
    html.match(
      /<li[^>]*class="[^"]*active[^"]*"[^>]*>\s*<span[^>]*>(\d+)<\/span>\s*<\/li>/i
    ) || html.match(/<span[^>]*class="[^"]*current[^"]*"[^>]*>(\d+)<\/span>/i);
  if (currentMatch) {
    currentPage = parseInt(currentMatch[1], 10) || currentPage;
  }

  const pageRegex = /[?&]page=(\d+)/g;
  let pMatch;
  while ((pMatch = pageRegex.exec(html)) !== null) {
    const p = parseInt(pMatch[1], 10);
    if (p > totalPages) totalPages = p;
  }

  const pageNumRegex = /<a[^>]*href="[^"]*[?&]page=(\d+)[^"]*"[^>]*>(\d+)<\/a>/g;
  let numMatch;
  while ((numMatch = pageNumRegex.exec(html)) !== null) {
    const p1 = parseInt(numMatch[1], 10);
    const p2 = parseInt(numMatch[2], 10);
    if (p1 > totalPages) totalPages = p1;
    if (p2 > totalPages) totalPages = p2;
  }

  return {
    items,
    hasNextPage: currentPage < totalPages && items.length > 0,
  };
}

function buildListUrl(categoryId, page, baseUrl) {
  const safePage = Number(page) > 0 ? Number(page) : 1;
  const cat = String(categoryId || '').trim().replace(/^\/+/, '');
  if (cat && cat.startsWith('genre/')) {
    return `${baseUrl}/${cat}?page=${safePage}`;
  }
  if (safePage > 1) {
    return `${baseUrl}?page=${safePage}`;
  }
  return `${baseUrl}/`;
}

async function getCategories() {
  return [
    { id: '', name: 'Mới Nhất' },
    { id: 'genre/manhwa', name: 'Manhwa' },
    { id: 'genre/completed', name: 'Truyện Full' },
    { id: 'genre/romance', name: 'Romance' },
    { id: 'genre/drama', name: 'Drama' },
    { id: 'genre/hoc-duong', name: 'Học Đường' },
    { id: 'genre/truyen-mau', name: 'Truyện Màu' },
    { id: 'genre/yuri', name: 'Yuri' },
    { id: 'genre/ntr', name: 'NTR' },
  ];
}

async function getHomeSections() {
  const { baseUrl } = getConfig();
  Claw.log('info', 'SayHentai getHomeSections');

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
      categoryId: 'genre/manhwa',
      layout: 'horizontal',
    },
    {
      id: 'completed',
      title: 'Truyện Full',
      categoryId: 'genre/completed',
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
    return { items: [], hasNextPage: false };
  }
  const safePage = Number(page) > 0 ? Number(page) : 1;
  const url = `${baseUrl}/page/${safePage}/?s=${encodeURIComponent(q)}&post_type=wp-manga`;
  const html = await fetchHtml(url);
  return parseListResponse(html, safePage, baseUrl);
}

async function getDetail(id) {
  const { baseUrl } = getConfig();
  const slug = String(id || '').trim();
  if (!slug) {
    throw new Error('Comic id is required');
  }

  const detailUrl = slug.startsWith('http')
    ? slug
    : `${baseUrl}/${slug.replace(/^\/+/, '')}${slug.endsWith('.html') ? '' : '.html'}`;
  const html = await fetchHtml(detailUrl);

  const titleMatch =
    html.match(/<div[^>]*class="post-title"[^>]*>\s*<h1>([\s\S]*?)<\/h1>/i) ||
    html.match(/<h1[^>]*>([\s\S]*?)<\/h1>/i);
  const title = titleMatch ? cleanText(titleMatch[1]) : slug;

  const descMatch =
    html.match(/<div[^>]*class="description-summary"[^>]*>([\s\S]*?)<\/div>/i) ||
    html.match(/<div[^>]*class="summary__content[^"]*"[^>]*>([\s\S]*?)<\/div>/i);
  const description = descMatch ? cleanText(descMatch[1]) : '';

  const posterMatch =
    html.match(
      /<div[^>]*class="summary_image[^"]*"[^>]*>[\s\S]*?<img[^>]+(?:data-src|data-lazy-src|src)="([^"]+)"/i
    ) || html.match(/<meta property="og:image" content="([^"]+)"/i);
  const posterUrl = posterMatch ? normalizeUrl(posterMatch[1], baseUrl) : null;

  const chapters = [];
  const chapterRegex =
    /<li[^>]*class="wp-manga-chapter[^"]*"[^>]*>\s*<a[^>]+href="([^"]+)"[^>]*>([\s\S]*?)<\/a>/gi;
  let cMatch;
  while ((cMatch = chapterRegex.exec(html)) !== null) {
    const cUrl = normalizeUrl(cMatch[1], baseUrl);
    const cTitle = cleanText(cMatch[2]);
    if (cUrl) {
      chapters.push({
        id: cUrl,
        name: cTitle || 'Chapter',
        updatedAt: null,
      });
    }
  }
  chapters.reverse();

  const tags = [];
  const catBlock = html.match(/<div[^>]*class="genres-content"[^>]*>([\s\S]*?)<\/div>/i);
  if (catBlock) {
    const cSingleRegex = /<a[^>]*rel="tag"[^>]*>([^<]+)<\/a>/gi;
    let cm;
    while ((cm = cSingleRegex.exec(catBlock[1])) !== null) {
      const tag = cleanText(cm[1]);
      if (tag) tags.push(tag);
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
  const imgRegex =
    /<div[^>]*class="page-break[^"]*"[^>]*>\s*<img[^>]+(?:data-src|data-lazy-src|src)="(?!data:)([^"]+)"/gi;
  let match;
  while ((match = imgRegex.exec(html)) !== null) {
    const imgUrl = normalizeUrl(match[1], baseUrl);
    if (imgUrl) images.push(imgUrl);
  }

  if (images.length === 0) {
    const readerMatch = html.match(
      /<div[^>]*class="reading-content"[^>]*>([\s\S]*?)<\/div>/i
    );
    if (readerMatch) {
      const readerHtml = readerMatch[1];
      const fallbackRegex = /<img[^>]+(?:data-src|data-lazy-src|src)="(?!data:)([^"]+)"/gi;
      let fm;
      while ((fm = fallbackRegex.exec(readerHtml)) !== null) {
        const imgUrl = normalizeUrl(fm[1], baseUrl);
        if (imgUrl) images.push(imgUrl);
      }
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
