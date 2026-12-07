/**
 * MissKon Photo Gallery Plugin for Claw Media
 * Adapted from Tuangayxx/VAXplugin/plugins/misskon_plugin.js
 */

function getConfig() {
  const cfg = (typeof Claw !== 'undefined' && Claw.config) ? Claw.config : {};
  return {
    baseUrl: String(cfg.baseUrl || 'https://misskon.com').replace(/\/+$/, ''),
    userAgent: String(
      cfg.userAgent ||
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36'
    ),
    referer: String(cfg.referer || 'https://misskon.com/'),
  };
}

function cleanText(text) {
  if (!text) return '';
  return String(text)
    .replace(/<[^>]*>/g, '')
    .replace(/&amp;/g, '&')
    .replace(/&quot;/g, '"')
    .replace(/&#039;/g, "'")
    .replace(/&#8217;/g, "'")
    .replace(/&#8211;/g, '-')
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
    /<article[^>]*class="[^"]*item-list[^"]*"[^>]*>([\s\S]*?)<\/article>/gi;
  let match;
  while ((match = itemRegex.exec(html)) !== null) {
    const itemHtml = match[1];

    const linkMatch =
      itemHtml.match(
        /<h2[^>]*class="[^"]*post-box-title[^"]*"[^>]*>\s*<a[^>]+href="([^"]+)"/i
      ) ||
      itemHtml.match(
        /<div[^>]*class="[^"]*post-thumbnail[^"]*"[^>]*>\s*<a[^>]+href="([^"]+)"/i
      );
    if (!linkMatch) continue;

    const slug = slugFromUrl(linkMatch[1], baseUrl);
    if (!slug || foundSlugs[slug]) continue;

    const titleMatch = itemHtml.match(
      /<h2[^>]*class="[^"]*post-box-title[^"]*"[^>]*>\s*<a[^>]*>([\s\S]*?)<\/a>/i
    );
    const title = titleMatch ? cleanText(titleMatch[1]) : slug;

    const thumbMatch =
      itemHtml.match(/<img[^>]+data-src="([^"]+)"/i) ||
      itemHtml.match(/<img[^>]+data-lazy-src="([^"]+)"/i) ||
      itemHtml.match(/<img[^>]+src="(?!data:)([^"]+)"/i);
    const posterUrl = thumbMatch ? normalizeUrl(thumbMatch[1], baseUrl) : null;

    const viewsMatch = itemHtml.match(
      /<span[^>]*class="[^"]*post-views[^"]*"[^>]*>([\s\S]*?)<\/span>/i
    );
    const views = viewsMatch ? cleanText(viewsMatch[1]) : '';

    items.push({
      id: slug,
      title,
      posterUrl: posterUrl || null,
      subtitle: views ? `${views} views` : 'Gallery',
      type: 'comic',
      badge: 'HD',
    });
    foundSlugs[slug] = true;
  }

  let totalPages = 1;
  let currentPage = Number(page) > 0 ? Number(page) : 1;

  const currentMatch = html.match(
    /<span[^>]*class="[^"]*current[^"]*"[^>]*>(\d+)<\/span>/i
  );
  if (currentMatch) {
    currentPage = parseInt(currentMatch[1], 10) || currentPage;
  }

  const pageRegex = /class="[^"]*\bpage\b[^"]*"[^>]*>([\d,]+)<\/a>/gi;
  let pMatch;
  while ((pMatch = pageRegex.exec(html)) !== null) {
    const p = parseInt(pMatch[1].replace(/,/g, ''), 10);
    if (p > totalPages) totalPages = p;
  }

  const hasNextLink =
    /<link[^>]+rel="next"/i.test(html) ||
    /<span[^>]*id="tie-next-page"[^>]*>\s*<a/i.test(html);

  return {
    items,
    hasNextPage: (currentPage < totalPages || hasNextLink) && items.length > 0,
  };
}

function buildListUrl(categoryId, page, baseUrl) {
  const safePage = Number(page) > 0 ? Number(page) : 1;
  const cat = String(categoryId || '')
    .trim()
    .replace(/^\/+|\/+$/g, '');
  const path = cat ? `/${cat}` : '';
  if (safePage > 1) {
    return `${baseUrl}${path}/page/${safePage}/`;
  }
  return `${baseUrl}${path}/`;
}

async function getCategories() {
  return [
    { id: '', name: 'Mới Cập Nhật' },
    { id: 'top3', name: 'Top 3' },
    { id: 'top7', name: 'Top 7' },
    { id: 'top30', name: 'Top 30' },
    { id: 'top60', name: 'Top 60' },
    { id: 'tag/ai-generated', name: 'AI Generated' },
    { id: 'tag/cosplay', name: 'Cosplay' },
    { id: 'tag/jp', name: 'Japanese' },
    { id: 'tag/xiuren', name: 'XIUREN' },
    { id: 'tag/xiaoyu', name: 'XiaoYu' },
    { id: 'tag/xingyan', name: 'XingYan' },
    { id: 'tag/mygirl', name: 'MyGirl' },
    { id: 'tag/mfstar', name: 'MFStar' },
    { id: 'tag/jvad', name: 'JVAD' },
    { id: 'tag/otherxxx', name: 'Other' },
  ];
}

async function getHomeSections() {
  const { baseUrl } = getConfig();
  Claw.log('info', 'MissKon getHomeSections');

  const specs = [
    {
      id: 'latest',
      title: 'Mới Cập Nhật',
      categoryId: '',
      layout: 'hero',
    },
    {
      id: 'top3',
      title: 'Top 3',
      categoryId: 'top3',
      layout: 'horizontal',
    },
    {
      id: 'top7',
      title: 'Top 7',
      categoryId: 'top7',
      layout: 'horizontal',
    },
    {
      id: 'top30',
      title: 'Top 30',
      categoryId: 'top30',
      layout: 'horizontal',
    },
    {
      id: 'cosplay',
      title: 'Cosplay',
      categoryId: 'tag/cosplay',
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
  const url =
    safePage > 1
      ? `${baseUrl}/page/${safePage}/?s=${encodeURIComponent(q)}`
      : `${baseUrl}/?s=${encodeURIComponent(q)}`;
  const html = await fetchHtml(url);
  return parseListResponse(html, safePage, baseUrl);
}

async function getDetail(id) {
  const { baseUrl } = getConfig();
  const slug = String(id || '').trim().replace(/^\/+|\/+$/g, '');
  if (!slug) {
    throw new Error('Gallery id is required');
  }

  const detailUrl = slug.startsWith('http') ? slug : `${baseUrl}/${slug}/`;
  const html = await fetchHtml(detailUrl);

  const titleMatch =
    html.match(/<h1[^>]*class="[^"]*entry-title[^"]*"[^>]*>([\s\S]*?)<\/h1>/i) ||
    html.match(/<h1[^>]*>([\s\S]*?)<\/h1>/i);
  const title = titleMatch ? cleanText(titleMatch[1]) : slug;

  let posterUrl = null;
  const posterMatch =
    html.match(/<meta[^>]+property="og:image"[^>]+content="([^"]+)"/i) ||
    html.match(/<meta[^>]+name="twitter:image"[^>]+content="([^"]+)"/i) ||
    html.match(/<img[^>]+(?:data-src|src)="([^"]+misskon\.com\/(?:uploads|media)\/[^"]+)"/i);
  if (posterMatch) {
    posterUrl = normalizeUrl(posterMatch[1], baseUrl);
  }

  const canonicalMatch = html.match(/<link[^>]+rel="canonical"[^>]+href="([^"]+)"/i);
  const page1Url = (canonicalMatch ? canonicalMatch[1] : detailUrl).replace(/\/+$/, '') + '/';

  const chapters = [{ id: page1Url, name: 'Trang 1', updatedAt: null }];
  const seenPages = { '1': true };
  const pageRegex = /<a[^>]+href="([^"]+)"[^>]*class="[^"]*post-page-numbers[^"]*"[^>]*>(\d+)<\/a>/gi;
  let pm;
  while ((pm = pageRegex.exec(html)) !== null) {
    const pUrl = normalizeUrl(pm[1], baseUrl);
    const pNum = pm[2];
    if (pUrl && !seenPages[pNum]) {
      chapters.push({
        id: pUrl,
        name: `Trang ${pNum}`,
        updatedAt: null,
      });
      seenPages[pNum] = true;
    }
  }

  chapters.sort((a, b) => {
    const na = parseInt(a.name.replace(/\D+/g, ''), 10) || 0;
    const nb = parseInt(b.name.replace(/\D+/g, ''), 10) || 0;
    return na - nb;
  });

  const tags = [];
  const tagRegex = /<a[^>]+rel="tag"[^>]*>([^<]+)<\/a>/gi;
  let tm;
  while ((tm = tagRegex.exec(html)) !== null) {
    const tag = cleanText(tm[1]);
    if (tag && tags.indexOf(tag) === -1) {
      tags.push(tag);
    }
  }

  const entryMatch = html.match(
    /<div[^>]*class="[^"]*\bentry\b[^"]*"[^>]*>([\s\S]*?)<\/div><!--\s*\.entry\s*\/-->/i
  );
  const entryHtml = entryMatch ? entryMatch[1] : '';

  const downloadLinks = [];
  const seenUrls = Object.create(null);
  if (entryHtml) {
    const linkRegex = /<a[^>]+href="(https?:\/\/[^"]+)"[^>]*>([\s\S]*?)<\/a>/gi;
    let lm;
    while ((lm = linkRegex.exec(entryHtml)) !== null) {
      const href = lm[1].trim();
      const rawLabel = cleanText(lm[2]);
      if (!href || seenUrls[href]) continue;
      if (href.indexOf('misskon.com') !== -1) continue;

      const isDownloadLink =
        /download\s*link/i.test(rawLabel) ||
        /(?:ouo\.io|mediafire\.com|terabox|1024terabox|mega\.nz|drive\.google\.com|pixeldrain\.com|gofile\.io|katfile|turbobit|rapidgator)/i.test(
          href
        );
      if (!isDownloadLink) continue;

      const label =
        rawLabel.replace(/^download\s*link\s*:\s*/i, '').trim() || 'Download';
      downloadLinks.push({ label, url: href });
      seenUrls[href] = true;
    }
  }

  let description = '';
  if (entryHtml) {
    const infoLines = [];
    const lineSrc = entryHtml
      .replace(/<br\s*\/?>/gi, '\n')
      .replace(/<\/p>/gi, '\n')
      .replace(/<[^>]*>/g, ' ');
    for (const rawLine of lineSrc.split('\n')) {
      const line = cleanText(rawLine);
      if (
        /^(?:Album title|Model|Number of items|File size|Dimensions|Password unrar)\s*:/i.test(
          line
        )
      ) {
        infoLines.push(line);
      }
    }
    description = infoLines.join('\n');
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
    downloadLinks,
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

  const entryMatch = html.match(
    /<div[^>]*class="[^"]*\bentry\b[^"]*"[^>]*>([\s\S]*?)<\/div><!--\s*\.entry\s*\/-->/i
  );
  let contentHtml = entryMatch ? entryMatch[1] : '';
  if (!contentHtml) {
    const articleMatch = html.match(/<article[^>]*id="the-post"[^>]*>([\s\S]*?)<\/article>/i);
    contentHtml = articleMatch ? articleMatch[1] : html;
  }

  contentHtml = contentHtml.replace(/<div[^>]*class="[^"]*yarpp-related[^"]*"[^>]*>[\s\S]*/i, '');

  const images = [];
  const imgTagRegex = /<img[^>]+>/gi;
  let tagMatch;
  while ((tagMatch = imgTagRegex.exec(contentHtml)) !== null) {
    const tagHtml = tagMatch[0];
    const urlMatch =
      tagHtml.match(/data-src="([^"]+)"/i) ||
      tagHtml.match(/data-lazy-src="([^"]+)"/i) ||
      tagHtml.match(/src="(?!data:)([^"]+)"/i);
    if (!urlMatch) continue;

    const imgUrl = normalizeUrl(urlMatch[1], baseUrl);
    const isContentImg =
      /misskon\.com\/(?:uploads|media)\//i.test(imgUrl) ||
      /class="[^"]*aligncenter[^"]*"/i.test(tagHtml);
    const isGarbage =
      imgUrl.indexOf('data:image/svg+xml') !== -1 ||
      imgUrl.indexOf('misskon.ico') !== -1 ||
      imgUrl.indexOf('gravatar') !== -1 ||
      imgUrl.indexOf('ad-provider') !== -1 ||
      imgUrl.indexOf('/ads') !== -1;

    if (isContentImg && !isGarbage && images.indexOf(imgUrl) === -1) {
      images.push(imgUrl);
    }
  }

  if (images.length === 0) {
    throw new Error(`No images found for page "${chapterUrl}"`);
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
