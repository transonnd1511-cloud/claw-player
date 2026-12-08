/**
 * NguonC Movie Plugin for Claw Media (Embed WebView playback)
 * API: https://phim.nguonc.com/api
 */

function getConfig() {
  const cfg = (typeof Claw !== 'undefined' && Claw.config) ? Claw.config : {};
  return {
    baseUrl: String(cfg.baseUrl || 'https://phim.nguonc.com/api').replace(/\/+$/, ''),
  };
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

function mapMovieItem(item) {
  const subtitleParts = [];
  if (item.year) subtitleParts.push(String(item.year));
  if (item.current_episode) subtitleParts.push(String(item.current_episode));
  else if (item.original_name) subtitleParts.push(String(item.original_name));

  const { rating, ratingSource } = extractRating(item);
  const badge = item.quality ? String(item.quality).trim() : null;

  return {
    id: String(item.slug || item.id),
    title: String(item.name || item.original_name || 'Untitled'),
    posterUrl: item.poster_url || item.thumb_url || null,
    subtitle: subtitleParts.join(' • ') || null,
    type: 'movie',
    rating,
    ratingSource,
    badge: badge && badge.length > 0 ? badge : null,
  };
}

function parseListResponse(json, page) {
  const items = Array.isArray(json && json.items) ? json.items : [];
  const paginate = (json && json.paginate) || {};
  const currentPage = Number(paginate.current_page || page || 1);
  const totalPages = Number(paginate.total_page || currentPage);
  return {
    items: items.map(mapMovieItem),
    hasNextPage: currentPage < totalPages && items.length > 0,
  };
}

async function getHomeSections() {
  const { baseUrl } = getConfig();
  Claw.log('info', 'NguonC getHomeSections');

  const specs = [
    {
      id: 'hero-latest',
      title: 'Phim Mới Nổi Bật',
      categoryId: 'films/phim-moi-cap-nhat',
      layout: 'hero',
      path: 'films/phim-moi-cap-nhat?page=1',
    },
    {
      id: 'series-latest',
      title: 'Phim Bộ Mới',
      categoryId: 'films/danh-sach/phim-bo',
      layout: 'horizontal',
      path: 'films/danh-sach/phim-bo?page=1',
    },
    {
      id: 'movies-latest',
      title: 'Phim Lẻ Mới',
      categoryId: 'films/danh-sach/phim-le',
      layout: 'horizontal',
      path: 'films/danh-sach/phim-le?page=1',
    },
    {
      id: 'anime-latest',
      title: 'Hoạt Hình',
      categoryId: 'films/danh-sach/hoat-hinh',
      layout: 'horizontal',
      path: 'films/danh-sach/hoat-hinh?page=1',
    },
    {
      id: 'tvshows-latest',
      title: 'TV Shows',
      categoryId: 'films/danh-sach/tv-shows',
      layout: 'horizontal',
      path: 'films/danh-sach/tv-shows?page=1',
    },
  ];

  const settled = await Promise.allSettled(
    specs.map(async (spec) => {
      const json = await fetchJson(`${baseUrl}/${spec.path}`);
      const items = (Array.isArray(json && json.items) ? json.items : []).map(mapMovieItem);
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

async function getCategories() {
  return [
    { id: 'films/phim-moi-cap-nhat', name: 'Mới cập nhật' },
    { id: 'films/danh-sach/phim-bo', name: 'Phim Bộ' },
    { id: 'films/danh-sach/phim-le', name: 'Phim Lẻ' },
    { id: 'films/danh-sach/hoat-hinh', name: 'Hoạt Hình' },
    { id: 'films/danh-sach/tv-shows', name: 'TV Shows' },
    { id: 'films/the-loai/hanh-dong', name: 'Hành Động' },
    { id: 'films/the-loai/tinh-cam', name: 'Tình Cảm' },
    { id: 'films/the-loai/hai-huoc', name: 'Hài Hước' },
    { id: 'films/the-loai/co-trang', name: 'Cổ Trang' },
    { id: 'films/the-loai/vien-tuong', name: 'Viễn Tưởng' },
    { id: 'films/the-loai/kinh-di', name: 'Kinh Dị' },
    { id: 'films/the-loai/tam-ly', name: 'Tâm Lý' },
    { id: 'films/the-loai/vo-thuat', name: 'Võ Thuật' },
    { id: 'films/the-loai/hinh-su', name: 'Hình Sự' },
    { id: 'films/the-loai/phieu-luu', name: 'Phiêu Lưu' },
    { id: 'films/the-loai/gia-dinh', name: 'Gia Đình' },
    { id: 'films/the-loai/tai-lieu', name: 'Tài Liệu' },
  ];
}

async function getHome(page = 1, categoryId = null) {
  const { baseUrl } = getConfig();
  const safePage = Number(page) > 0 ? Number(page) : 1;
  const endpoint = categoryId && String(categoryId).trim().length > 0
    ? String(categoryId).trim().replace(/^\/+/, '')
    : 'films/phim-moi-cap-nhat';
  const joiner = endpoint.includes('?') ? '&' : '?';
  const url = `${baseUrl}/${endpoint}${joiner}page=${safePage}`;
  const json = await fetchJson(url);
  return parseListResponse(json, safePage);
}

async function search(query, page = 1) {
  const { baseUrl } = getConfig();
  const q = String(query || '').trim();
  if (!q) {
    return { items: [], hasNextPage: false };
  }
  const safePage = Number(page) > 0 ? Number(page) : 1;
  const url = `${baseUrl}/films/search?keyword=${encodeURIComponent(q)}&page=${safePage}`;
  const json = await fetchJson(url);
  return parseListResponse(json, safePage);
}

function collectGenres(categoryMap) {
  if (!categoryMap || typeof categoryMap !== 'object') return [];
  const genres = [];
  for (const key of Object.keys(categoryMap)) {
    const group = categoryMap[key];
    if (!group || !Array.isArray(group.list)) continue;
    for (const entry of group.list) {
      if (entry && entry.name) {
        genres.push(String(entry.name));
      }
    }
  }
  return genres;
}

async function getDetail(id) {
  const { baseUrl } = getConfig();
  const slug = String(id || '').trim();
  if (!slug) {
    throw new Error('Missing movie slug');
  }

  const json = await fetchJson(`${baseUrl}/film/${encodeURIComponent(slug)}`);
  const movie = json && json.movie;
  if (!movie) {
    throw new Error(`Movie not found: ${slug}`);
  }

  const rawServers = Array.isArray(movie.episodes) ? movie.episodes : [];
  const servers = rawServers
    .map((server, sIdx) => {
      const serverName = String(
        (server && server.server_name) || `Server ${sIdx + 1}`,
      ).trim();
      const items = Array.isArray(server && server.items) ? server.items : [];
      const episodes = items
        .filter((ep) => ep && ep.embed)
        .map((ep, eIdx) => {
          const epSlug = String(ep.slug || `ep-${eIdx + 1}`);
          const epName = String(ep.name || `Tập ${eIdx + 1}`);
          return {
            id: `${slug}::${sIdx}::${epSlug}`,
            name: epName,
          };
        });
      return { name: serverName, episodes };
    })
    .filter((srv) => srv.episodes.length > 0);

  const tags = collectGenres(movie.category);
  if (movie.quality) tags.push(String(movie.quality));

  const { rating, ratingSource } = extractRating(movie);
  const director = movie.director ? String(movie.director).trim() : null;

  return {
    id: String(movie.slug || slug),
    title: String(movie.name || movie.original_name || slug),
    posterUrl: movie.poster_url || movie.thumb_url || null,
    author: director && director.length > 0 ? director : null,
    description: stripHtml(movie.description),
    tags,
    rating,
    ratingSource,
    servers,
  };
}

async function getStream(episodeId) {
  const { baseUrl } = getConfig();
  const raw = String(episodeId || '').trim();
  const parts = raw.split('::');
  if (parts.length < 3) {
    throw new Error(`Invalid episodeId format: ${raw}`);
  }
  const slug = parts[0];
  const preferredServerIdx = Number(parts[1]);
  const epSlug = parts.slice(2).join('::');

  const json = await fetchJson(`${baseUrl}/film/${encodeURIComponent(slug)}`);
  const movie = json && json.movie;
  const servers = Array.isArray(movie && movie.episodes) ? movie.episodes : [];

  const streams = [];
  for (let sIdx = 0; sIdx < servers.length; sIdx++) {
    const server = servers[sIdx] || {};
    const serverName = String(server.server_name || `Server ${sIdx + 1}`).trim();
    const items = Array.isArray(server.items) ? server.items : [];
    const match = items.find((item) => String(item && item.slug) === epSlug);
    if (match && match.embed) {
      const streamObj = {
        url: String(match.embed),
        quality: serverName,
        type: 'embed',
        headers: {
          Referer: 'https://phim.nguonc.com/',
        },
      };
      if (sIdx === preferredServerIdx) {
        streams.unshift(streamObj);
      } else {
        streams.push(streamObj);
      }
    }
  }

  if (streams.length === 0) {
    throw new Error(`No embed stream found for ${raw}`);
  }

  return { streams };
}

module.exports = {
  getHomeSections,
  getCategories,
  getHome,
  search,
  getDetail,
  getStream,
};
