/**
 * MangaDex Comic Plugin for Claw Media
 * API: https://api.mangadex.org
 */

function getConfig() {
  const cfg = (typeof Claw !== 'undefined' && Claw.config) ? Claw.config : {};
  return {
    baseUrl: String(cfg.baseUrl || 'https://api.mangadex.org').replace(/\/+$/, ''),
    uploadsUrl: String(cfg.uploadsUrl || 'https://uploads.mangadex.org').replace(/\/+$/, ''),
    lang: String(cfg.lang || 'vi').trim() || 'vi',
    fallbackLang: String(cfg.fallbackLang || 'en').trim() || 'en',
    dataSaver: Boolean(cfg.dataSaver),
    pageSize: Math.min(50, Math.max(1, Number(cfg.pageSize || 24))),
  };
}

function pickLocalizedText(map, preferredLang = 'vi') {
  if (!map || typeof map !== 'object') return '';
  if (map[preferredLang]) return String(map[preferredLang]);
  if (map.en) return String(map.en);
  if (map['ja-ro']) return String(map['ja-ro']);
  if (map['ko-ro']) return String(map['ko-ro']);
  const keys = Object.keys(map);
  return keys.length > 0 ? String(map[keys[0]]) : '';
}

async function fetchJson(url) {
  const res = await Claw.http.get(url, {
    Accept: 'application/json',
    'User-Agent': 'ClawMedia/1.0 (https://github.com/transonnd1511-cloud/claw-player)',
  });
  if (res.status < 200 || res.status >= 300) {
    throw new Error(`HTTP ${res.status} when requesting ${url}`);
  }
  return typeof res.body === 'string' ? JSON.parse(res.body) : res.body;
}

function mapMangaItem(manga, uploadsUrl, lang) {
  const attrs = manga.attributes || {};
  const title = pickLocalizedText(attrs.title, lang) || 'Untitled';
  const rels = Array.isArray(manga.relationships) ? manga.relationships : [];
  const coverRel = rels.find((r) => r && r.type === 'cover_art');
  const fileName = coverRel && coverRel.attributes && coverRel.attributes.fileName;
  const posterUrl = fileName
    ? `${uploadsUrl}/covers/${manga.id}/${fileName}.512.jpg`
    : null;

  const subtitleParts = [];
  if (attrs.year) subtitleParts.push(String(attrs.year));
  if (attrs.status) subtitleParts.push(String(attrs.status).toUpperCase());

  return {
    id: String(manga.id),
    title,
    posterUrl,
    subtitle: subtitleParts.join(' • ') || null,
    type: 'comic',
    badge: attrs.originalLanguage ? String(attrs.originalLanguage).toUpperCase() : null,
  };
}

function buildMangaListQuery(categoryId, page, pageSize, lang) {
  const offset = (Math.max(1, Number(page) || 1) - 1) * pageSize;
  const baseParams = [
    `limit=${pageSize}`,
    `offset=${offset}`,
    'includes[]=cover_art',
    `availableTranslatedLanguage[]=${encodeURIComponent(lang)}`,
    'contentRating[]=safe',
    'contentRating[]=suggestive',
  ];

  const cat = String(categoryId || 'order:latestUploadedChapter');
  if (cat.startsWith('tag:')) {
    const tagId = cat.slice(4);
    baseParams.push(`includedTags[]=${encodeURIComponent(tagId)}`);
    baseParams.push('order[followedCount]=desc');
  } else if (cat.startsWith('order:')) {
    const orderField = cat.slice(6) || 'latestUploadedChapter';
    baseParams.push(`order[${encodeURIComponent(orderField)}]=desc`);
  } else {
    baseParams.push('order[latestUploadedChapter]=desc');
  }

  return baseParams.join('&');
}

async function getHomeSections() {
  const { baseUrl, uploadsUrl, lang } = getConfig();
  Claw.log('info', `MangaDex getHomeSections lang=${lang}`);

  const specs = [
    {
      id: 'latest-chapters',
      title: 'Truyện Mới Cập Nhật',
      categoryId: 'order:latestUploadedChapter',
      layout: 'hero',
    },
    {
      id: 'top-followed',
      title: 'Top Theo Dõi Nhiều Nhất',
      categoryId: 'order:followedCount',
      layout: 'horizontal',
    },
    {
      id: 'top-rated',
      title: 'Top Đánh Giá Cao',
      categoryId: 'order:rating',
      layout: 'horizontal',
    },
    {
      id: 'newly-added',
      title: 'Mới Phát Hành',
      categoryId: 'order:createdAt',
      layout: 'horizontal',
    },
  ];

  const sections = await Promise.all(
    specs.map(async (spec) => {
      try {
        const qs = buildMangaListQuery(spec.categoryId, 1, 12, lang);
        const json = await fetchJson(`${baseUrl}/manga?${qs}`);
        const data = Array.isArray(json.data) ? json.data : [];
        return {
          id: spec.id,
          title: spec.title,
          categoryId: spec.categoryId,
          layout: spec.layout,
          items: data.map((m) => mapMangaItem(m, uploadsUrl, lang)),
        };
      } catch (err) {
        Claw.log('warn', `Section ${spec.id} failed: ${err.message || err}`);
        return null;
      }
    }),
  );

  return sections.filter((s) => s && s.items.length > 0);
}

async function getCategories() {
  const { baseUrl } = getConfig();
  const categories = [
    { id: 'order:latestUploadedChapter', name: 'Mới cập nhật' },
    { id: 'order:followedCount', name: 'Top Theo Dõi' },
    { id: 'order:rating', name: 'Top Đánh Giá' },
    { id: 'order:createdAt', name: 'Mới Phát Hành' },
  ];

  try {
    const json = await fetchJson(`${baseUrl}/manga/tag`);
    const tags = Array.isArray(json.data) ? json.data : [];
    const genreTags = tags
      .filter((t) => t && t.id && t.attributes && t.attributes.group === 'genre')
      .slice(0, 20);
    for (const tag of genreTags) {
      const name = pickLocalizedText(tag.attributes.name, 'en');
      if (name) {
        categories.push({ id: `tag:${tag.id}`, name });
      }
    }
  } catch (err) {
    Claw.log('warn', `Failed to load MangaDex tags: ${err.message || err}`);
  }

  return categories;
}

async function getHome(page = 1, categoryId = 'order:latestUploadedChapter') {
  const { baseUrl, uploadsUrl, lang, pageSize } = getConfig();
  const pageNum = Math.max(1, Number(page) || 1);
  const qs = buildMangaListQuery(categoryId, pageNum, pageSize, lang);
  Claw.log('info', `MangaDex getHome category="${categoryId}" page=${pageNum}`);

  const json = await fetchJson(`${baseUrl}/manga?${qs}`);
  const data = Array.isArray(json.data) ? json.data : [];
  const total = Number(json.total || 0);
  const offset = Number(json.offset || 0);

  return {
    items: data.map((m) => mapMangaItem(m, uploadsUrl, lang)),
    hasNext: offset + data.length < total,
  };
}

async function search(query, page = 1) {
  const { baseUrl, uploadsUrl, lang, pageSize } = getConfig();
  const q = String(query || '').trim();
  if (!q) {
    return { items: [], hasNext: false };
  }

  const pageNum = Math.max(1, Number(page) || 1);
  const offset = (pageNum - 1) * pageSize;
  const qs = [
    `title=${encodeURIComponent(q)}`,
    `limit=${pageSize}`,
    `offset=${offset}`,
    'includes[]=cover_art',
    'contentRating[]=safe',
    'contentRating[]=suggestive',
    'order[relevance]=desc',
  ].join('&');
  Claw.log('info', `MangaDex search query="${q}" page=${pageNum}`);

  const json = await fetchJson(`${baseUrl}/manga?${qs}`);
  const data = Array.isArray(json.data) ? json.data : [];
  const total = Number(json.total || 0);

  return {
    items: data.map((m) => mapMangaItem(m, uploadsUrl, lang)),
    hasNext: offset + data.length < total,
  };
}

async function getDetail(id) {
  const { baseUrl, uploadsUrl, lang, fallbackLang } = getConfig();
  const mangaId = String(id || '').trim();
  if (!mangaId) {
    throw new Error('Manga id is required');
  }

  Claw.log('info', `MangaDex getDetail id="${mangaId}"`);
  const detailJson = await fetchJson(
    `${baseUrl}/manga/${encodeURIComponent(mangaId)}?includes[]=cover_art&includes[]=author`,
  );
  const manga = detailJson.data;
  if (!manga) {
    throw new Error(`Manga "${mangaId}" not found`);
  }

  const attrs = manga.attributes || {};
  const rels = Array.isArray(manga.relationships) ? manga.relationships : [];
  const coverRel = rels.find((r) => r && r.type === 'cover_art');
  const fileName = coverRel && coverRel.attributes && coverRel.attributes.fileName;
  const posterUrl = fileName
    ? `${uploadsUrl}/covers/${manga.id}/${fileName}.512.jpg`
    : null;

  const authors = rels
    .filter((r) => r && r.type === 'author' && r.attributes && r.attributes.name)
    .map((r) => String(r.attributes.name));

  const tags = [];
  if (Array.isArray(attrs.tags)) {
    for (const t of attrs.tags) {
      const tName = t && t.attributes && pickLocalizedText(t.attributes.name, 'en');
      if (tName) tags.push(tName);
    }
  }
  if (attrs.year) tags.push(String(attrs.year));
  if (attrs.status) tags.push(String(attrs.status).toUpperCase());

  let feedJson = await fetchJson(
    `${baseUrl}/manga/${encodeURIComponent(mangaId)}/feed` +
      `?translatedLanguage[]=${encodeURIComponent(lang)}` +
      '&includeEmptyPages=0&order[chapter]=desc&limit=100',
  );
  let rawChapters = Array.isArray(feedJson.data) ? feedJson.data : [];

  if (rawChapters.length === 0 && fallbackLang && fallbackLang !== lang) {
    feedJson = await fetchJson(
      `${baseUrl}/manga/${encodeURIComponent(mangaId)}/feed` +
        `?translatedLanguage[]=${encodeURIComponent(fallbackLang)}` +
        '&includeEmptyPages=0&order[chapter]=desc&limit=100',
    );
    rawChapters = Array.isArray(feedJson.data) ? feedJson.data : [];
  }

  const chapters = rawChapters
    .filter((ch) => ch && ch.id && Number(ch.attributes && ch.attributes.pages) > 0)
    .map((ch) => {
      const cAttrs = ch.attributes || {};
      const chNum = cAttrs.chapter ? `Ch. ${cAttrs.chapter}` : 'Oneshot';
      const chTitle = cAttrs.title ? ` — ${cAttrs.title}` : '';
      return {
        id: String(ch.id),
        name: `${chNum}${chTitle}`,
        updatedAt: cAttrs.publishAt ? String(cAttrs.publishAt) : null,
      };
    });

  return {
    id: String(manga.id),
    title: pickLocalizedText(attrs.title, lang) || mangaId,
    posterUrl,
    author: authors.length > 0 ? authors.join(', ') : null,
    description: pickLocalizedText(attrs.description, lang),
    tags,
    servers: [],
    chapters,
  };
}

async function getChapter(chapterId) {
  const { baseUrl, dataSaver } = getConfig();
  const id = String(chapterId || '').trim();
  if (!id) {
    throw new Error('Chapter id is required');
  }

  Claw.log('info', `MangaDex getChapter id="${id}"`);
  const json = await fetchJson(`${baseUrl}/at-home/server/${encodeURIComponent(id)}`);
  const cdnBase = String(json.baseUrl || '').replace(/\/+$/, '');
  const chapter = json.chapter || {};
  const hash = String(chapter.hash || '');
  const files = dataSaver && Array.isArray(chapter.dataSaver) && chapter.dataSaver.length > 0
    ? chapter.dataSaver
    : (Array.isArray(chapter.data) ? chapter.data : []);
  const qualityPath = dataSaver ? 'data-saver' : 'data';

  if (!cdnBase || !hash || files.length === 0) {
    throw new Error(`No readable images returned for chapter "${id}"`);
  }

  return {
    type: 'comic',
    images: files.map((file) => ({
      url: `${cdnBase}/${qualityPath}/${hash}/${file}`,
      headers: {
        Referer: 'https://mangadex.org/',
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
