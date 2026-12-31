/**
 * NetTruyenUS Comic Plugin for Claw Media
 * Site: https://nettruyenus.monster/
 */

function getConfig() {
  const cfg = (typeof Claw !== 'undefined' && Claw.config) ? Claw.config : {};
  return {
    baseUrl: String(cfg.baseUrl || 'https://nettruyenus.monster').replace(/\/+$/, ''),
    userAgent: String(
      cfg.userAgent ||
        'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36'
    ),
    referer: String(cfg.referer || 'https://nettruyenus.monster/'),
  };
}

function decodeHtmlEntities(text) {
  if (!text) return '';
  return String(text)
    .replace(/&amp;/g, '&')
    .replace(/&quot;/g, '"')
    .replace(/&#039;|&#39;/g, "'")
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&nbsp;/g, ' ');
}

function cleanText(text) {
  if (!text) return '';
  return decodeHtmlEntities(String(text).replace(/<[^>]*>/g, ' '))
    .replace(/\s+/g, ' ')
    .trim();
}

function normalizeUrl(rawUrl, baseUrl) {
  if (!rawUrl) return '';
  const trimmed = decodeHtmlEntities(String(rawUrl)).trim();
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

function parseFigureItems(html, baseUrl) {
  const items = [];
  const seen = Object.create(null);
  const imgHeaders = posterHeaders();
  const stripped = String(html || '').replace(/<script[\s\S]*?<\/script>/gi, '');

  const figRegex = /<figure\b[^>]*>([\s\S]*?)<\/figure>/gi;
  let match;
  while ((match = figRegex.exec(stripped)) !== null) {
    const block = match[1];
    const linkMatch =
      block.match(/<h3[^>]*>[\s\S]*?<a[^>]+href=["']([^"']+)["'][^>]*>([\s\S]*?)<\/a>/i) ||
      block.match(/<div[^>]*class=["'][^"']*image[^"']*["'][^>]*>[\s\S]*?<a[^>]+href=["']([^"']+)["']/i);
    if (!linkMatch) continue;

    const id = slugFromUrl(linkMatch[1]);
    if (!id || id.includes('the-loai/') || seen[id]) continue;

    const altMatch = block.match(/<img[^>]+alt=["']([^"']+)["']/i);
    const title = cleanText(
      (linkMatch[2] && cleanText(linkMatch[2])) ||
        (altMatch ? altMatch[1].replace(/^Truyện tranh\s+/i, '') : '') ||
        'Untitled'
    );

    const imgMatch = block.match(
      /<img[^>]+(?:data-original|data-cdn|data-src|src)=["'](?!data:)([^"']+)["']/i
    );
    const posterUrl = imgMatch ? normalizeUrl(imgMatch[1], baseUrl) : null;

    const chapMatch = block.match(
      /<li[^>]*class=["'][^"']*chapter[^"']*["'][^>]*>[\s\S]*?<a[^>]*>([\s\S]*?)<\/a>/i
    );
    const subtitle = chapMatch ? cleanText(chapMatch[1]) : null;

    items.push({
      id,
      title,
      posterUrl: posterUrl || null,
      posterHeaders: imgHeaders,
      subtitle: subtitle || null,
      type: 'comic',
      badge: 'NT',
    });
    seen[id] = true;
  }

  return items;
}

function hasNextPage(html, currentPage) {
  const nextPage = currentPage + 1;
  return (
    html.includes(`page=${nextPage}`) ||
    /rel=["']next["']/i.test(html)
  );
}

async function getHomeSections() {
  const { baseUrl } = getConfig();
  const html = await fetchHtml(`${baseUrl}/`);
  const latest = parseFigureItems(html, baseUrl);
  return [
    {
      id: 'latest',
      title: 'Truyện mới cập nhật',
      layout: 'grid',
      items: latest,
    },
  ];
}

async function getCategories() {
  const { baseUrl } = getConfig();
  const html = await fetchHtml(`${baseUrl}/`);
  const categories = [{ id: 'all', name: 'Tất cả' }];
  const seen = { all: true };

  const catRegex = /<a[^>]+href=["'][^"']*\/the-loai\/([^"'/?#]+)["'][^>]*>([\s\S]*?)<\/a>/gi;
  let m;
  while ((m = catRegex.exec(html)) !== null) {
    const id = String(m[1] || '').trim();
    const name = cleanText(m[2]);
    if (!id || !name || seen[id]) continue;
    seen[id] = true;
    categories.push({ id, name });
  }

  return categories;
}

async function getHome(page, categoryId) {
  const { baseUrl } = getConfig();
  const pageNum = Number(page) > 0 ? Number(page) : 1;
  const cat = categoryId ? String(categoryId).trim() : '';

  const url =
    cat && cat !== 'all'
      ? `${baseUrl}/the-loai/${encodeURIComponent(cat)}?page=${pageNum}`
      : `${baseUrl}/?page=${pageNum}`;

  const html = await fetchHtml(url);
  const items = parseFigureItems(html, baseUrl);
  return {
    items,
    hasNext: hasNextPage(html, pageNum),
  };
}

async function search(query, page) {
  const { baseUrl } = getConfig();
  const q = String(query || '').trim();
  const pageNum = Number(page) > 0 ? Number(page) : 1;
  if (!q) {
    return getHome(pageNum);
  }

  const url = `${baseUrl}/tim-kiem-nang-cao?keyword=${encodeURIComponent(q)}&page=${pageNum}`;
  const html = await fetchHtml(url);
  const items = parseFigureItems(html, baseUrl);
  return {
    items,
    hasNext: hasNextPage(html, pageNum),
  };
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
    /<div[^>]*class=["'][^"']*col-image[^"']*["'][^>]*>[\s\S]*?<img[^>]+(?:data-original|data-src|src)=["'](?!data:)([^"']+)["']/i
  );
  const posterUrl = posterMatch ? normalizeUrl(posterMatch[1], baseUrl) : null;

  const descMatch =
    html.match(/<div[^>]*class=["'][^"']*shortened[^"']*["'][^>]*>([\s\S]*?)<\/div>/i) ||
    html.match(/<div[^>]*class=["'][^"']*detail-content[^"']*["'][^>]*>([\s\S]*?)<\/div>/i);
  const description = descMatch ? cleanText(descMatch[1]) : '';

  const authorMatch = html.match(
    /<li[^>]*class=["'][^"']*author[^"']*["'][^>]*>[\s\S]*?<p[^>]*class=["'][^"']*col-xs-8[^"']*["'][^>]*>([\s\S]*?)<\/p>/i
  );
  const author = authorMatch ? cleanText(authorMatch[1]) : null;

  const tags = [];
  const seenTags = Object.create(null);
  const kindMatch = html.match(
    /<li[^>]*class=["'][^"']*kind[^"']*["'][^>]*>([\s\S]*?)<\/li>/i
  );
  if (kindMatch) {
    const tRegex = /<a[^>]*>([\s\S]*?)<\/a>/gi;
    let tm;
    while ((tm = tRegex.exec(kindMatch[1])) !== null) {
      const t = cleanText(tm[1]);
      if (t && !seenTags[t]) {
        seenTags[t] = true;
        tags.push(t);
      }
    }
  }

  const chapters = [];
  const listSectionMatch = html.match(
    /id=["']nt_listchapter["'][\s\S]*?<ul[^>]*>([\s\S]*?)<\/ul>/i
  );
  const chapterSource = listSectionMatch ? listSectionMatch[1] : html;
  const chapRegex =
    /<li[^>]*class=["'][^"']*row[^"']*["'][^>]*>[\s\S]*?<a[^>]+href=["']([^"']+)["'][^>]*>([\s\S]*?)<\/a>[\s\S]*?<div[^>]*class=["'][^"']*col-xs-4[^"']*["'][^>]*>([\s\S]*?)<\/div>/gi;
  let cm;
  while ((cm = chapRegex.exec(chapterSource)) !== null) {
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
    author: author && author !== 'Đang cập nhật' ? author : null,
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
    /<div[^>]*class=["'][^"']*page-chapter[^"']*["'][^>]*>[\s\S]*?<img[^>]+(?:data-original|data-cdn|data-src|src)=["'](?!data:)([^"']+)["']/gi;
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
