/**
 * Claw Media — Comic Plugin Template
 *
 * Exports:
 *   - getHome(page)       -> PagedMediaResult
 *   - search(query, page) -> PagedMediaResult
 *   - getDetail(id)       -> MediaDetail (with chapters[])
 *   - getChapter(id)      -> ChapterContent ({ type: 'comic', images: [...] })
 */

const SAMPLE_COMIC_LIST_HTML = `
<div class="comic-grid">
  <div class="comic-card" data-id="comic-solo-01">
    <img src="https://cdn.example.com/comics/solo-cover.jpg" />
    <a class="title" href="/comic/solo-01">Shadow Ascent</a>
    <span class="subtitle">Ch. 120</span>
  </div>
</div>
`;

async function loadHtml(path, fallbackHtml) {
  const baseUrl = Claw.config && Claw.config.baseUrl;
  if (baseUrl) {
    const url = String(baseUrl).replace(/\/+$/, '') + path;
    Claw.log('info', 'Fetching ' + url);
    const res = await Claw.http.get(url);
    return res.body;
  }
  Claw.log('info', 'Using sample HTML for ' + path);
  return fallbackHtml;
}

/**
 * @param {number} [page=1]
 */
async function getHome(page = 1) {
  const currentPage = Number(page) || 1;
  Claw.log('info', 'comic_template.getHome page=' + currentPage);
  const html = await loadHtml('/comics?page=' + currentPage, SAMPLE_COMIC_LIST_HTML);
  const items = Claw.html.select(html, '.comic-card').map((card) => {
    const img = Claw.html.selectFirst(card.html, 'img');
    const title = Claw.html.selectFirst(card.html, '.title');
    const subtitle = Claw.html.selectFirst(card.html, '.subtitle');
    return {
      id: card.attrs['data-id'] || 'comic-1',
      title: title ? title.text.trim() : 'Untitled Comic',
      posterUrl: img ? img.attrs.src : undefined,
      subtitle: subtitle ? subtitle.text.trim() : undefined,
      type: 'comic',
    };
  });
  return {
    items,
    hasNext: currentPage < 2,
  };
}

/**
 * @param {string} query
 * @param {number} [page=1]
 */
async function search(query, page = 1) {
  const q = String(query || '').trim();
  const home = await getHome(page);
  return {
    items: home.items.filter(
      (item) => !q || item.title.toLowerCase().includes(q.toLowerCase()),
    ),
    hasNext: false,
  };
}

/**
 * @param {string} id
 */
async function getDetail(id) {
  const comicId = String(id || 'comic-solo-01');
  Claw.log('info', 'comic_template.getDetail id=' + comicId);
  return {
    id: comicId,
    title: 'Shadow Ascent',
    posterUrl: 'https://cdn.example.com/comics/solo-cover.jpg',
    author: 'Example Studio',
    description: 'Sample comic series demonstrating Chapter list & image headers.',
    tags: ['Action', 'Fantasy'],
    chapters: [
      { id: comicId + '-ch-1', name: 'Chapter 1: Awakening', updatedAt: '2026-01-01' },
      { id: comicId + '-ch-2', name: 'Chapter 2: Gate', updatedAt: '2026-01-08' },
    ],
  };
}

/**
 * @param {string} chapterId
 * @returns {Promise<{ type: 'comic', images: Array<{ url: string, headers: object }> }>}
 */
async function getChapter(chapterId) {
  const chapId = String(chapterId || 'chap-1');
  Claw.log('info', 'comic_template.getChapter chapterId=' + chapId);

  const baseUrl = Claw.config && Claw.config.baseUrl;
  if (baseUrl) {
    const res = await Claw.http.get(
      String(baseUrl).replace(/\/+$/, '') + '/chapter/' + encodeURIComponent(chapId),
    );
    const imgs = Claw.html.select(res.body, '.reader-page img');
    return {
      type: 'comic',
      images: imgs.map((img) => ({
        url: img.attrs['data-src'] || img.attrs.src || '',
        headers: { Referer: baseUrl },
      })),
    };
  }

  return {
    type: 'comic',
    images: [
      {
        url: 'https://cdn.example.com/comics/' + encodeURIComponent(chapId) + '/001.webp',
        headers: { Referer: 'https://example.com/' },
      },
      {
        url: 'https://cdn.example.com/comics/' + encodeURIComponent(chapId) + '/002.webp',
        headers: { Referer: 'https://example.com/' },
      },
    ],
  };
}

module.exports = {
  getHome,
  search,
  getDetail,
  getChapter,
};
