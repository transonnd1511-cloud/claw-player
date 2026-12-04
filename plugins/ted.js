/**
 * Claw Media — TED Talks Plugin (Bilingual EN/VI via HLS Subtitles)
 */

function getGraphqlUrl() {
  return (
    (Claw.config && Claw.config.graphqlUrl) || 'https://gql.ted.com/graphql'
  );
}

function getLanguage() {
  return (Claw.config && Claw.config.lang) || 'vi';
}

function buildHeaders() {
  return {
    'Content-Type': 'application/json',
    'User-Agent':
      (Claw.config && Claw.config.userAgent) ||
      'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36',
  };
}

function formatDuration(seconds) {
  const total = Number(seconds) || 0;
  if (total <= 0) return '';
  const mins = Math.floor(total / 60);
  const secs = total % 60;
  return mins + ':' + (secs < 10 ? '0' + secs : String(secs));
}

async function runGraphql(query, variables) {
  const res = await Claw.http.post(
    getGraphqlUrl(),
    JSON.stringify({ query, variables }),
    buildHeaders(),
  );
  if (res.status < 200 || res.status >= 300) {
    throw new Error('TED GraphQL HTTP ' + res.status);
  }
  const parsed = JSON.parse(res.body);
  if (parsed.errors && parsed.errors.length > 0) {
    throw new Error(parsed.errors[0].message || 'TED GraphQL error');
  }
  return parsed.data || {};
}

function mapVideoNode(node) {
  const images = node.primaryImageSet || [];
  const posterUrl =
    images.length > 0 ? images[images.length - 1].url : undefined;
  const dur = formatDuration(node.duration);
  const speaker = node.presenterDisplayName
    ? String(node.presenterDisplayName).trim()
    : '';
  const subParts = [speaker, dur].filter(Boolean);
  return {
    id: String(node.slug || node.id),
    title: String(node.title || 'Untitled'),
    posterUrl,
    subtitle: subParts.length ? subParts.join(' • ') : undefined,
    type: 'movie',
  };
}

async function getCategories() {
  return [{ id: 'vi', name: 'TED Talks (Anh - Việt)' }];
}

async function getHome(page = 1, categoryId) {
  const currentPage = Math.max(1, Number(page) || 1);
  const pageSize = 20;
  const fetchCount = currentPage * pageSize;

  const query = `
    query ($first: Int, $language: String) {
      videos(first: $first, language: $language) {
        nodes {
          id
          slug
          title
          duration
          presenterDisplayName
          primaryImageSet { url }
        }
        pageInfo {
          hasNextPage
        }
      }
    }
  `;

  const data = await runGraphql(query, {
    first: fetchCount,
    language: getLanguage(),
  });
  const nodes = (data.videos && data.videos.nodes) || [];
  const start = (currentPage - 1) * pageSize;
  const slice = nodes.slice(start, start + pageSize);
  return {
    items: slice.map(mapVideoNode),
    hasNext:
      nodes.length >= fetchCount &&
      Boolean(data.videos && data.videos.pageInfo && data.videos.pageInfo.hasNextPage),
  };
}

async function getHomeSections() {
  const home = await getHome(1);
  return [
    {
      id: 'ted-talks-vi',
      title: 'TED Talks (Song ngữ Anh - Việt)',
      categoryId: 'vi',
      layout: 'horizontal',
      items: home.items,
    },
  ];
}

async function search(queryText, page = 1) {
  const q = String(queryText || '').trim().toLowerCase();
  const currentPage = Math.max(1, Number(page) || 1);
  if (!q) {
    return getHome(currentPage);
  }

  const query = `
    query ($first: Int, $language: String) {
      videos(first: $first, language: $language) {
        nodes {
          id
          slug
          title
          duration
          presenterDisplayName
          primaryImageSet { url }
        }
      }
    }
  `;
  const data = await runGraphql(query, {
    first: 60,
    language: getLanguage(),
  });
  const nodes = (data.videos && data.videos.nodes) || [];
  const matched = nodes.filter((n) => {
    const t = String(n.title || '').toLowerCase();
    const s = String(n.presenterDisplayName || '').toLowerCase();
    return t.includes(q) || s.includes(q);
  });

  const pageSize = 20;
  const start = (currentPage - 1) * pageSize;
  const slice = matched.slice(start, start + pageSize);
  return {
    items: slice.map(mapVideoNode),
    hasNext: start + pageSize < matched.length,
  };
}

async function fetchVideoDetail(slug) {
  const query = `
    query ($slug: String, $language: String) {
      video(slug: $slug, language: $language) {
        id
        slug
        title
        description
        presenterDisplayName
        hlsUrl
        primaryImageSet { url }
        topics { nodes { name } }
      }
    }
  `;
  const data = await runGraphql(query, {
    slug: String(slug),
    language: getLanguage(),
  });
  if (!data.video) {
    throw new Error('TED talk not found: ' + slug);
  }
  return data.video;
}

async function getDetail(id) {
  const video = await fetchVideoDetail(id);
  const images = video.primaryImageSet || [];
  const posterUrl =
    images.length > 0 ? images[images.length - 1].url : undefined;
  const topicNodes = (video.topics && video.topics.nodes) || [];
  const tags = topicNodes.map((t) => String(t.name)).filter(Boolean);

  return {
    id: String(video.slug || id),
    title: String(video.title || id),
    posterUrl,
    author: video.presenterDisplayName
      ? String(video.presenterDisplayName)
      : undefined,
    description: video.description ? String(video.description) : undefined,
    tags,
    servers: video.hlsUrl
      ? [
          {
            name: 'TED HLS (EN/VI CC)',
            episodes: [
              {
                id: String(video.slug || id),
                name: 'Full Talk',
              },
            ],
          },
        ]
      : [],
  };
}

async function getStream(episodeId) {
  const video = await fetchVideoDetail(episodeId);
  if (!video.hlsUrl) {
    throw new Error('No HLS stream available for TED talk: ' + episodeId);
  }
  const hlsUrl = String(video.hlsUrl);
  const headers = {
    'User-Agent':
      (Claw.config && Claw.config.userAgent) ||
      'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36',
  };

  const subtitles = [];
  try {
    const m3u8Res = await Claw.http.get(hlsUrl, headers);
    if (m3u8Res.status >= 200 && m3u8Res.status < 300 && m3u8Res.body) {
      const originMatch = hlsUrl.match(/^(https?:\/\/[^/]+)/i);
      const origin = originMatch ? originMatch[1] : 'https://hls.ted.com';
      const lines = m3u8Res.body.split('\n');
      const seenLangs = {};
      for (let i = 0; i < lines.length; i++) {
        const line = lines[i].trim();
        if (!line.includes('TYPE=SUBTITLES')) continue;
        const langMatch = line.match(/LANGUAGE="([^"]+)"/i);
        const nameMatch = line.match(/NAME="([^"]+)"/i);
        const uriMatch = line.match(/URI="([^"]+)"/i);
        if (!langMatch || !uriMatch) continue;
        const lang = langMatch[1];
        if (lang !== 'en' && lang !== 'vi') continue;
        if (seenLangs[lang]) continue;
        seenLangs[lang] = true;
        const rawUri = uriMatch[1];
        const subUrl = rawUri.startsWith('http')
          ? rawUri
          : origin + (rawUri.startsWith('/') ? rawUri : '/' + rawUri);
        subtitles.push({
          url: subUrl,
          label: nameMatch ? nameMatch[1] : lang.toUpperCase(),
          lang,
        });
      }
      subtitles.sort((a, b) => (a.lang === 'en' ? -1 : b.lang === 'en' ? 1 : 0));
    }
  } catch (_) {
    // Fallback to embedded HLS subtitles if master playlist fetch fails.
  }

  return {
    streams: [
      {
        url: hlsUrl,
        quality: 'HLS (Auto)',
        headers,
        subtitles,
      },
    ],
  };
}

module.exports = {
  getCategories,
  getHome,
  getHomeSections,
  search,
  getDetail,
  getStream,
};
