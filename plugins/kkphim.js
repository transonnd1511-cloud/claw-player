/**
 * KKPhim Movie Plugin for Claw Media
 * API: https://phimapi.com
 */

function getConfig() {
  const cfg = (typeof Claw !== 'undefined' && Claw.config) ? Claw.config : {};
  return {
    baseUrl: String(cfg.baseUrl || 'https://phimapi.com').replace(/\/+$/, ''),
    imageCdn: String(cfg.imageCdn || 'https://phimimg.com').replace(/\/+$/, ''),
    searchLimit: Number(cfg.searchLimit || 24),
  };
}

function normalizeImageUrl(rawUrl, cdnBase) {
  if (!rawUrl) return null;
  const trimmed = String(rawUrl).trim();
  if (!trimmed) return null;
  if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
    return trimmed;
  }
  const cleanPath = trimmed.replace(/^\/+/, '');
  return `${cdnBase}/${cleanPath}`;
}

function stripHtml(html) {
  if (!html) return '';
  return String(html).replace(/<[^>]*>/g, ' ').replace(/\s+/g, ' ').trim();
}

function extractRating(item) {
  const imdbScore = Number(item && item.imdb && item.imdb.vote_average);
  if (Number.isFinite(imdbScore) && imdbScore > 0) {
    return {
      rating: Math.round(imdbScore * 10) / 10,
      ratingSource: 'IMDb',
    };
  }
  const tmdbScore = Number(item && item.tmdb && item.tmdb.vote_average);
  if (Number.isFinite(tmdbScore) && tmdbScore > 0) {
    return {
      rating: Math.round(tmdbScore * 10) / 10,
      ratingSource: 'TMDB',
    };
  }
  return { rating: null, ratingSource: null };
}

async function fetchJson(url) {
  const res = await Claw.http.get(url, {
    Accept: 'application/json',
    'User-Agent': 'ClawMedia/1.0',
  });
  if (res.status < 200 || res.status >= 300) {
    throw new Error(`HTTP ${res.status} when requesting ${url}`);
  }
  return typeof res.body === 'string' ? JSON.parse(res.body) : res.body;
}

function mapMovieItem(item, cdnBase) {
  const subtitleParts = [];
  if (item.year) subtitleParts.push(String(item.year));
  if (item.episode_current) subtitleParts.push(String(item.episode_current));
  else if (item.origin_name) subtitleParts.push(String(item.origin_name));

  const { rating, ratingSource } = extractRating(item);
  const badge = item.quality ? String(item.quality).trim() : null;

  return {
    id: String(item.slug || item._id),
    title: String(item.name || item.origin_name || 'Untitled'),
    posterUrl: normalizeImageUrl(item.poster_url || item.thumb_url, cdnBase),
    subtitle: subtitleParts.join(' • ') || null,
    type: 'movie',
    rating,
    ratingSource,
    badge: badge && badge.length > 0 ? badge : null,
  };
}

async function getHomeSections() {
  const { baseUrl, imageCdn } = getConfig();
  Claw.log('info', 'KKPhim getHomeSections');

  const specs = [
    {
      id: 'hero-latest',
      title: 'Phim Mới Nổi Bật',
      categoryId: 'danh-sach/phim-moi-cap-nhat',
      layout: 'hero',
      path: 'danh-sach/phim-moi-cap-nhat?page=1',
    },
    {
      id: 'top-movies',
      title: 'Top Phim Lẻ Đánh Giá Cao',
      categoryId: 'v1/api/danh-sach/phim-le?sort_field=tmdb.vote_average&sort_type=desc',
      layout: 'horizontal',
      path: 'v1/api/danh-sach/phim-le?sort_field=tmdb.vote_average&sort_type=desc&page=1&limit=12',
    },
    {
      id: 'top-series',
      title: 'Top Phim Bộ Đánh Giá Cao',
      categoryId: 'v1/api/danh-sach/phim-bo?sort_field=tmdb.vote_average&sort_type=desc',
      layout: 'horizontal',
      path: 'v1/api/danh-sach/phim-bo?sort_field=tmdb.vote_average&sort_type=desc&page=1&limit=12',
    },
    {
      id: 'series-latest',
      title: 'Phim Bộ Mới',
      categoryId: 'v1/api/danh-sach/phim-bo',
      layout: 'horizontal',
      path: 'v1/api/danh-sach/phim-bo?page=1&limit=12',
    },
    {
      id: 'movies-latest',
      title: 'Phim Lẻ Mới',
      categoryId: 'v1/api/danh-sach/phim-le',
      layout: 'horizontal',
      path: 'v1/api/danh-sach/phim-le?page=1&limit=12',
    },
    {
      id: 'anime-latest',
      title: 'Hoạt Hình & Anime',
      categoryId: 'v1/api/danh-sach/hoat-hinh',
      layout: 'horizontal',
      path: 'v1/api/danh-sach/hoat-hinh?page=1&limit=12',
    },
  ];

  const results = await Promise.all(
    specs.map(async (spec) => {
      try {
        const json = await fetchJson(`${baseUrl}/${spec.path}`);
        const payload =
          (json && json.data && Array.isArray(json.data.items)) ? json.data : json;
        const cdnBase = String(
          (payload && payload.APP_DOMAIN_CDN_IMAGE) || imageCdn,
        ).replace(/\/+$/, '');
        const rawItems = Array.isArray(payload && payload.items) ? payload.items : [];
        return {
          id: spec.id,
          title: spec.title,
          categoryId: spec.categoryId,
          layout: spec.layout,
          items: rawItems.slice(0, 12).map((item) => mapMovieItem(item, cdnBase)),
        };
      } catch (err) {
        Claw.log('warn', `Section ${spec.id} failed: ${err.message || err}`);
        return null;
      }
    }),
  );

  return results.filter((s) => s && s.items.length > 0);
}

async function getCategories() {
  const { baseUrl } = getConfig();
  const categories = [
    { id: 'danh-sach/phim-moi-cap-nhat', name: 'Mới cập nhật' },
    {
      id: 'v1/api/danh-sach/phim-le?sort_field=tmdb.vote_average&sort_type=desc',
      name: 'Top Phim Lẻ',
    },
    {
      id: 'v1/api/danh-sach/phim-bo?sort_field=tmdb.vote_average&sort_type=desc',
      name: 'Top Phim Bộ',
    },
    { id: 'v1/api/danh-sach/phim-bo', name: 'Phim Bộ' },
    { id: 'v1/api/danh-sach/phim-le', name: 'Phim Lẻ' },
    { id: 'v1/api/danh-sach/hoat-hinh', name: 'Hoạt Hình' },
    { id: 'v1/api/danh-sach/tv-shows', name: 'TV Shows' },
  ];

  try {
    const json = await fetchJson(`${baseUrl}/the-loai`);
    const genres = (json && json.data && Array.isArray(json.data.items))
      ? json.data.items
      : (Array.isArray(json) ? json : []);
    for (const g of genres) {
      if (g && g.slug && g.name) {
        categories.push({
          id: `v1/api/the-loai/${g.slug}`,
          name: String(g.name),
        });
      }
    }
  } catch (err) {
    Claw.log('warn', `Failed to load dynamic genres: ${err.message || err}`);
  }

  return categories;
}

async function getHome(page = 1, categoryId = 'danh-sach/phim-moi-cap-nhat') {
  const { baseUrl, imageCdn } = getConfig();
  const pageNum = Math.max(1, Number(page) || 1);
  const path = String(categoryId || 'danh-sach/phim-moi-cap-nhat').replace(/^\/+/, '');
  const sep = path.includes('?') ? '&' : '?';
  const url = `${baseUrl}/${path}${sep}page=${pageNum}`;
  Claw.log('info', `KKPhim getHome category="${path}" page=${pageNum}`);

  const json = await fetchJson(url);
  const payload = (json && json.data && Array.isArray(json.data.items)) ? json.data : json;
  const cdnBase = String((payload && payload.APP_DOMAIN_CDN_IMAGE) || imageCdn).replace(/\/+$/, '');
  const rawItems = Array.isArray(payload && payload.items) ? payload.items : [];
  const pagination = (payload && (payload.pagination || (payload.params && payload.params.pagination))) || {};
  const currentPage = Number(pagination.currentPage || pageNum);
  const totalPages = Number(pagination.totalPages || currentPage);

  return {
    items: rawItems.map((item) => mapMovieItem(item, cdnBase)),
    hasNext: currentPage < totalPages,
  };
}

async function search(query, page = 1) {
  const { baseUrl, imageCdn, searchLimit } = getConfig();
  const q = String(query || '').trim();
  if (!q) {
    return { items: [], hasNext: false };
  }

  const pageNum = Math.max(1, Number(page) || 1);
  const url =
    `${baseUrl}/v1/api/tim-kiem?keyword=${encodeURIComponent(q)}` +
    `&page=${pageNum}&limit=${searchLimit}`;
  Claw.log('info', `KKPhim search query="${q}" page=${pageNum}`);

  const json = await fetchJson(url);
  const payload = json.data || {};
  const cdnBase = String(payload.APP_DOMAIN_CDN_IMAGE || imageCdn).replace(/\/+$/, '');
  const rawItems = Array.isArray(payload.items) ? payload.items : [];
  const pagination = (payload.params && payload.params.pagination) || {};
  const currentPage = Number(pagination.currentPage || pageNum);
  const totalPages = Number(pagination.totalPages || currentPage);

  return {
    items: rawItems.map((item) => mapMovieItem(item, cdnBase)),
    hasNext: currentPage < totalPages,
  };
}

async function getDetail(id) {
  const { baseUrl, imageCdn } = getConfig();
  const slug = String(id || '').trim();
  if (!slug) {
    throw new Error('Movie slug is required');
  }

  const url = `${baseUrl}/phim/${encodeURIComponent(slug)}`;
  Claw.log('info', `KKPhim getDetail slug="${slug}"`);

  const json = await fetchJson(url);
  const movie = json.movie;
  if (!movie) {
    throw new Error(`Movie not found for slug "${slug}"`);
  }

  const rawEpisodes = Array.isArray(json.episodes) ? json.episodes : [];
  const servers = rawEpisodes
    .map((srv, serverIdx) => {
      const serverName = String(srv.server_name || `Server ${serverIdx + 1}`);
      const serverData = Array.isArray(srv.server_data) ? srv.server_data : [];
      const episodes = serverData
        .filter((ep) => ep && (ep.link_m3u8 || ep.link_embed))
        .map((ep, epIdx) => {
          const epSlug = String(ep.slug || ep.name || epIdx);
          return {
            id: `${slug}::${serverIdx}::${epSlug}`,
            name: String(ep.name || `Tập ${epIdx + 1}`),
          };
        });
      return { name: serverName, episodes };
    })
    .filter((srv) => srv.episodes.length > 0);

  const tags = [];
  if (Array.isArray(movie.category)) {
    for (const c of movie.category) {
      if (c && c.name) tags.push(String(c.name));
    }
  }
  if (movie.year) tags.push(String(movie.year));
  if (movie.quality) tags.push(String(movie.quality));

  const { rating, ratingSource } = extractRating(movie);

  return {
    id: String(movie.slug || slug),
    title: String(movie.name || movie.origin_name || slug),
    posterUrl: normalizeImageUrl(movie.poster_url || movie.thumb_url, imageCdn),
    author: Array.isArray(movie.director) && movie.director.length > 0
      ? movie.director.filter(Boolean).join(', ')
      : null,
    description: stripHtml(movie.content),
    tags,
    rating,
    ratingSource,
    servers,
    chapters: [],
  };
}

async function getStream(episodeId) {
  const { baseUrl } = getConfig();
  const raw = String(episodeId || '');
  const parts = raw.split('::');
  if (parts.length < 3) {
    throw new Error(`Invalid episodeId format: "${raw}"`);
  }

  const slug = parts[0];
  const serverIdx = Number(parts[1]);
  const epSlug = parts.slice(2).join('::');

  const url = `${baseUrl}/phim/${encodeURIComponent(slug)}`;
  Claw.log('info', `KKPhim getStream slug="${slug}" server=${serverIdx} ep="${epSlug}"`);

  const json = await fetchJson(url);
  const movie = json.movie || {};
  const rawEpisodes = Array.isArray(json.episodes) ? json.episodes : [];
  const server = rawEpisodes[serverIdx];
  if (!server || !Array.isArray(server.server_data)) {
    throw new Error(`Server ${serverIdx} not found for "${slug}"`);
  }

  const episode = server.server_data.find(
    (ep) => String(ep.slug || ep.name || '') === epSlug,
  );
  if (!episode) {
    throw new Error(`Episode "${epSlug}" not found on server ${serverIdx}`);
  }

  const streamUrl = String(episode.link_m3u8 || '').trim();
  if (!streamUrl) {
    throw new Error(`No m3u8 stream available for "${epSlug}"`);
  }

  return {
    streams: [
      {
        url: streamUrl,
        quality: String(movie.quality || 'HD'),
        headers: {
          Referer: `${baseUrl}/`,
        },
        subtitles: [],
      },
    ],
  };
}

module.exports = {
  getHomeSections,
  getCategories,
  getHome,
  search,
  getDetail,
  getStream,
};
