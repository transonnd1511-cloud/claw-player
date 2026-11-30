/**
 * Claw Media — Novel Plugin Template
 *
 * Exports:
 *   - getHome(page)       -> PagedMediaResult
 *   - search(query, page) -> PagedMediaResult
 *   - getDetail(id)       -> MediaDetail (with chapters[])
 *   - getChapter(id)      -> ChapterContent ({ type: 'novel', content, isHtml })
 */

const SAMPLE_NOVEL_LIST_HTML = `
<ul class="novel-list">
  <li class="novel-item" data-id="novel-star-01">
    <img src="https://cdn.example.com/novels/star-cover.jpg" />
    <a class="title" href="/novel/star-01">Starlight Chronicles</a>
    <span class="subtitle">Completed • 320 Chapters</span>
  </li>
</ul>
`;

async function fetchPage(path, fallbackHtml) {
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
  Claw.log('info', 'novel_template.getHome page=' + currentPage);
  const html = await fetchPage('/novels?page=' + currentPage, SAMPLE_NOVEL_LIST_HTML);
  const items = Claw.html.select(html, '.novel-item').map((el) => {
    const img = Claw.html.selectFirst(el.html, 'img');
    const title = Claw.html.selectFirst(el.html, '.title');
    const subtitle = Claw.html.selectFirst(el.html, '.subtitle');
    return {
      id: el.attrs['data-id'] || 'novel-1',
      title: title ? title.text.trim() : 'Untitled Novel',
      posterUrl: img ? img.attrs.src : undefined,
      subtitle: subtitle ? subtitle.text.trim() : undefined,
      type: 'novel',
    };
  });
  return {
    items,
    hasNext: false,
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
  const novelId = String(id || 'novel-star-01');
  Claw.log('info', 'novel_template.getDetail id=' + novelId);
  return {
    id: novelId,
    title: 'Starlight Chronicles',
    posterUrl: 'https://cdn.example.com/novels/star-cover.jpg',
    author: 'A. Writer',
    description: 'Sample web novel plugin demonstrating text and HTML chapter output.',
    tags: ['Sci-Fi', 'Adventure'],
    chapters: [
      { id: novelId + '-ch-1', name: 'Chapter 1: Departure', updatedAt: '2026-01-01' },
      { id: novelId + '-ch-2', name: 'Chapter 2: Orbit', updatedAt: '2026-01-02' },
    ],
  };
}

/**
 * @param {string} chapterId
 * @returns {Promise<{ type: 'novel', content: string, isHtml: boolean }>}
 */
async function getChapter(chapterId) {
  const chapId = String(chapterId || 'chap-1');
  Claw.log('info', 'novel_template.getChapter chapterId=' + chapId);

  const baseUrl = Claw.config && Claw.config.baseUrl;
  if (baseUrl) {
    const res = await Claw.http.get(
      String(baseUrl).replace(/\/+$/, '') + '/chapter/' + encodeURIComponent(chapId),
    );
    const bodyEl = Claw.html.selectFirst(res.body, '#chapter-content');
    return {
      type: 'novel',
      content: bodyEl ? bodyEl.html : res.body,
      isHtml: true,
    };
  }

  return {
    type: 'novel',
    content:
      '<h2>Chapter 1: Departure</h2>' +
      '<p>The orbital elevator hummed softly as the station lights faded below the cloud deck.</p>' +
      '<p>Chapter ID: ' + chapId + '</p>',
    isHtml: true,
  };
}

module.exports = {
  getHome,
  search,
  getDetail,
  getChapter,
};
