/**
 * NHK WORLD-JAPAN — Cùng nhau học tiếng Nhật (Bilingual Japanese–Vietnamese)
 * Site: https://www3.nhk.or.jp/nhkworld/lesson/vi/
 */

function getConfig() {
  const cfg = (typeof Claw !== 'undefined' && Claw.config) ? Claw.config : {};
  return {
    baseUrl: String(cfg.baseUrl || 'https://www3.nhk.or.jp').replace(/\/+$/, ''),
    langPath: String(cfg.langPath || '/nhkworld/lesson/vi').replace(/\/+$/, ''),
    userAgent: String(
      cfg.userAgent ||
        'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36'
    ),
  };
}

function cleanText(text) {
  return String(text || '')
    .replace(/<[^>]*>/g, ' ')
    .replace(/&amp;/g, '&')
    .replace(/&quot;/g, '"')
    .replace(/&#039;/g, "'")
    .replace(/&#39;/g, "'")
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/\s+/g, ' ')
    .trim();
}

function resolveUrl(rawUrl, baseUrl) {
  const u = String(rawUrl || '').trim();
  if (!u) return null;
  if (u.startsWith('http://') || u.startsWith('https://')) return u;
  if (u.startsWith('//')) return `https:${u}`;
  return `${baseUrl}${u.startsWith('/') ? '' : '/'}${u}`;
}

async function fetchHtml(url) {
  const { baseUrl, userAgent } = getConfig();
  const res = await Claw.http.get(url, {
    Accept: 'text/html,application/xhtml+xml,*/*',
    'User-Agent': userAgent,
    Referer: `${baseUrl}/`,
  });
  if (res.status < 200 || res.status >= 300) {
    throw new Error(`HTTP ${res.status} when requesting ${url}`);
  }
  return typeof res.body === 'string' ? res.body : String(res.body || '');
}

function parseLessonsList(html, baseUrl, langPath) {
  const items = [];
  const seen = Object.create(null);

  const liRe = /<li[^>]*>([\s\S]*?)<\/li>/gi;
  let m;
  while ((m = liRe.exec(html)) !== null) {
    const block = m[1];
    const hrefM = block.match(
      new RegExp(`href=["'](${langPath.replace(/\//g, '\\/')}\\/lessons\\/(\\d+)\\.html)["']`, 'i')
    );
    if (!hrefM) continue;

    const id = hrefM[2];
    if (seen[id]) continue;
    seen[id] = true;

    const imgM = block.match(/<img[^>]+src=["']([^"']+)["']/i);
    const numM = block.match(/class=["'][^"']*num[^"']*["'][^>]*>([\s\S]*?)<\/p>/i);
    const candoM = block.match(/class=["'][^"']*cando["'][^>]*>([\s\S]*?)<\/p>/i);
    const titleM = block.match(/<div[^>]*class=["']in-box["'][^>]*>[\s\S]*?<\/div>\s*<p[^>]*>([\s\S]*?)<\/p>/i);

    const numLabel = numM ? cleanText(numM[1]) : `#${Number(id)}`;
    const cando = candoM ? cleanText(candoM[1]) : '';
    const rawTitle = titleM ? cleanText(titleM[1]) : `Bài ${Number(id)}`;
    const title = cando ? `${numLabel}: ${cando}` : `${numLabel}: ${rawTitle}`;

    items.push({
      id,
      title,
      posterUrl: imgM ? resolveUrl(imgM[1], baseUrl) : null,
      subtitle: rawTitle || cando || undefined,
      type: 'bilingual',
      badge: numLabel,
      _num: Number(id) || 0,
    });
  }

  items.sort((a, b) => a._num - b._num);
  return items;
}

function stripInternal(item) {
  return {
    id: item.id,
    title: item.title,
    posterUrl: item.posterUrl,
    subtitle: item.subtitle,
    type: item.type,
    badge: item.badge,
  };
}

async function loadAllLessons() {
  const { baseUrl, langPath } = getConfig();
  const html = await fetchHtml(`${baseUrl}${langPath}/lessons/`);
  return parseLessonsList(html, baseUrl, langPath);
}

async function getCategories() {
  return [
    { id: 'all', name: 'Tất cả (48 bài)' },
    { id: 'part-1', name: 'Bài 1 – 16' },
    { id: 'part-2', name: 'Bài 17 – 32' },
    { id: 'part-3', name: 'Bài 33 – 48' },
  ];
}

async function getHomeSections() {
  Claw.log('info', 'NHK Japanese getHomeSections');
  const lessons = await loadAllLessons();
  const clean = lessons.map(stripInternal);
  const sections = [];
  if (clean.length > 0) {
    sections.push({
      id: 'nhk-intro',
      title: 'Nhập Môn Tiếng Nhật (NHK)',
      categoryId: 'part-1',
      layout: 'hero',
      items: clean.slice(0, 16),
    });
  }
  if (clean.length > 16) {
    sections.push({
      id: 'nhk-intermediate',
      title: 'Giao Tiếp Hàng Ngày (Bài 17 – 32)',
      categoryId: 'part-2',
      layout: 'horizontal',
      items: clean.slice(16, 32),
    });
  }
  if (clean.length > 32) {
    sections.push({
      id: 'nhk-advanced',
      title: 'Mở Rộng Tình Huống (Bài 33 – 48)',
      categoryId: 'part-3',
      layout: 'horizontal',
      items: clean.slice(32, 48),
    });
  }
  return sections;
}

async function getHome(page = 1, categoryId = null) {
  const pageNum = Math.max(1, Number(page) || 1);
  const pageSize = 24;
  const lessons = await loadAllLessons();
  const cat = String(categoryId || 'all').trim();
  let filtered = lessons;
  if (cat === 'part-1') {
    filtered = lessons.filter((l) => l._num >= 1 && l._num <= 16);
  } else if (cat === 'part-2') {
    filtered = lessons.filter((l) => l._num >= 17 && l._num <= 32);
  } else if (cat === 'part-3') {
    filtered = lessons.filter((l) => l._num >= 33);
  }
  const start = (pageNum - 1) * pageSize;
  return {
    items: filtered.slice(start, start + pageSize).map(stripInternal),
    hasNextPage: start + pageSize < filtered.length,
  };
}

async function search(query, page = 1) {
  const pageNum = Math.max(1, Number(page) || 1);
  const pageSize = 24;
  const q = String(query || '').trim().toLowerCase();
  if (!q) return { items: [], hasNextPage: false };

  const lessons = await loadAllLessons();
  const hits = lessons.filter(
    (l) =>
      l.title.toLowerCase().includes(q) ||
      (l.subtitle && l.subtitle.toLowerCase().includes(q))
  );
  const start = (pageNum - 1) * pageSize;
  return {
    items: hits.slice(start, start + pageSize).map(stripInternal),
    hasNextPage: start + pageSize < hits.length,
  };
}

async function getDetail(id) {
  const { baseUrl, langPath } = getConfig();
  const lessonId = String(id || '').trim().replace(/[^0-9]/g, '').padStart(2, '0');
  if (!lessonId) {
    throw new Error('Lesson ID is required');
  }

  const lessonUrl = `${baseUrl}${langPath}/lessons/${lessonId}.html`;
  const html = await fetchHtml(lessonUrl);

  const titleM = html.match(/<title>([^<]+)<\/title>/i);
  const h1M = html.match(/<h1[^>]*>([\s\S]*?)<\/h1>/i);
  const title = cleanText(h1M ? h1M[1] : (titleM ? titleM[1].split('|')[0] : `Bài ${Number(lessonId)}`));

  const ogImgM = html.match(/property=["']og:image["'][^>]+content=["']([^"']+)["']/i);
  const skitImg = `${baseUrl}/nhkworld/lesson/assets/images/video/${lessonId}/skit.jpg`;
  const posterUrl = ogImgM ? ogImgM[1] : skitImg;

  const skitM = html.match(/class=["'][^"']*skit[^"']*["'][^>]*>([\s\S]{0,3000})<\/section>/i);
  const description = skitM
    ? cleanText(skitM[1])
    : `Bài học tiếng Nhật #${Number(lessonId)} từ NHK WORLD-JAPAN`;

  const hlsM = html.match(/https:\/\/vod-stream\.nhk\.jp\/[^\s"'<>]+\.m3u8/i);
  const mp3M = html.match(/\/nhkworld\/[^\s"'<>]+\.mp3/i);

  const videoUrl = `${baseUrl}${langPath}/video/${lessonId}.html`;

  const servers = [
    {
      name: 'Video Tình Huống (WebView)',
      episodes: [
        { id: `embed::${videoUrl}`, name: `Video Bài ${Number(lessonId)}` },
      ],
    },
  ];
  if (hlsM) {
    servers.push({
      name: 'Audio Bài Học (HLS)',
      episodes: [
        { id: `hls::${hlsM[0]}`, name: `Audio HLS Bài ${Number(lessonId)}` },
      ],
    });
  }
  if (mp3M) {
    servers.push({
      name: 'Audio MP3',
      episodes: [
        { id: `mp3::${resolveUrl(mp3M[0], baseUrl)}`, name: `Audio MP3 Bài ${Number(lessonId)}` },
      ],
    });
  }

  return {
    id: lessonId,
    title,
    posterUrl,
    author: 'NHK WORLD-JAPAN',
    description,
    tags: ['Tiếng Nhật', 'NHK', 'Song ngữ'],
    servers,
    chapters: [],
  };
}

async function getStream(episodeId) {
  const { baseUrl, userAgent } = getConfig();
  const raw = String(episodeId || '').trim();
  if (raw.startsWith('embed::')) {
    return {
      streams: [
        {
          url: raw.slice(7),
          quality: 'Video Tình Huống',
          type: 'embed',
          headers: {
            'User-Agent': userAgent,
            Referer: `${baseUrl}/`,
          },
        },
      ],
    };
  }
  if (raw.startsWith('hls::')) {
    return {
      streams: [
        {
          url: raw.slice(5),
          quality: 'Audio HLS',
          type: 'audio',
          headers: {
            'User-Agent': userAgent,
            Referer: `${baseUrl}/`,
          },
        },
      ],
    };
  }
  if (raw.startsWith('mp3::')) {
    return {
      streams: [
        {
          url: raw.slice(5),
          quality: 'Audio MP3',
          type: 'audio',
          headers: {
            'User-Agent': userAgent,
            Referer: `${baseUrl}/`,
          },
        },
      ],
    };
  }
  throw new Error(`Unsupported episodeId: ${raw}`);
}

module.exports = {
  getCategories,
  getHomeSections,
  getHome,
  search,
  getDetail,
  getStream,
};
