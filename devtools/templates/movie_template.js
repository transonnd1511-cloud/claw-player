/**
 * Claw Media — Movie Plugin Template
 *
 * Host Bridge API available on `globalThis.Claw`:
 *   - Claw.config                              Effective plugin config object
 *   - await Claw.http.get(url, headers?)       -> { status, headers, body }
 *   - await Claw.http.post(url, body, headers?)-> { status, headers, body }
 *   - Claw.html.select(html, cssSelector)      -> [{ text, html, attrs }]
 *   - Claw.html.selectFirst(html, cssSelector) -> { text, html, attrs } | null
 *   - Claw.crypto.md5(str)
 *   - Claw.crypto.base64Encode(str)
 *   - Claw.crypto.base64Decode(str)
 *   - Claw.crypto.aesDecrypt(cipherBase64, key, iv, mode)
 *   - Claw.log(level, message)
 */

const SAMPLE_HOME_HTML = `
<section class="catalog">
  <article class="movie-card" data-id="movie-matrix-1999">
    <img src="https://cdn.example.com/posters/matrix.jpg" alt="The Matrix" />
    <h3 class="title">The Matrix</h3>
    <span class="subtitle">1999 • Sci-Fi</span>
  </article>
  <article class="movie-card" data-id="movie-inception-2010">
    <img src="https://cdn.example.com/posters/inception.jpg" alt="Inception" />
    <h3 class="title">Inception</h3>
    <span class="subtitle">2010 • Thriller</span>
  </article>
</section>
`;

const SAMPLE_DETAIL_HTML = `
<div class="movie-detail" data-id="movie-matrix-1999">
  <h1 class="title">The Matrix</h1>
  <img class="poster" src="https://cdn.example.com/posters/matrix.jpg" />
  <span class="author">The Wachowskis</span>
  <p class="description">A computer hacker learns about the true nature of reality.</p>
  <ul class="tags">
    <li>Sci-Fi</li>
    <li>Action</li>
  </ul>
  <div class="server" data-name="Server VIP">
    <a class="episode" data-id="ep-matrix-hd" href="/watch/ep-matrix-hd">Full HD</a>
  </div>
</div>
`;

async function fetchHtml(path, fallbackHtml) {
  const baseUrl = Claw.config && Claw.config.baseUrl;
  if (baseUrl) {
    const url = String(baseUrl).replace(/\/+$/, '') + path;
    Claw.log('info', 'Fetching ' + url);
    const response = await Claw.http.get(url, {
      'User-Agent': 'ClawMedia/1.0',
    });
    if (response.status >= 200 && response.status < 300) {
      return response.body;
    }
    throw new Error('HTTP ' + response.status + ' while fetching ' + url);
  }

  Claw.log('info', 'No Claw.config.baseUrl set; using embedded sample HTML');
  return fallbackHtml;
}

function parseMediaCards(html) {
  const cards = Claw.html.select(html, 'article.movie-card');
  return cards.map((card) => {
    const img = Claw.html.selectFirst(card.html, 'img');
    const titleEl = Claw.html.selectFirst(card.html, '.title');
    const subtitleEl = Claw.html.selectFirst(card.html, '.subtitle');
    return {
      id: card.attrs['data-id'] || '',
      title: titleEl ? titleEl.text.trim() : 'Untitled',
      posterUrl: img ? img.attrs.src : undefined,
      subtitle: subtitleEl ? subtitleEl.text.trim() : undefined,
      type: 'movie',
    };
  });
}

/**
 * @param {number} [page=1]
 * @returns {Promise<{ items: Array, hasNext: boolean }>} PagedMediaResult
 */
async function getHome(page = 1) {
  const currentPage = Number(page) || 1;
  Claw.log('info', 'movie_template.getHome page=' + currentPage);
  const html = await fetchHtml('/movies?page=' + currentPage, SAMPLE_HOME_HTML);
  const items = parseMediaCards(html);
  return {
    items,
    hasNext: currentPage < 2,
  };
}

/**
 * @param {string} query
 * @param {number} [page=1]
 * @returns {Promise<{ items: Array, hasNext: boolean }>} PagedMediaResult
 */
async function search(query, page = 1) {
  const q = String(query || '').trim();
  const currentPage = Number(page) || 1;
  Claw.log('info', 'movie_template.search query="' + q + '" page=' + currentPage);
  const html = await fetchHtml(
    '/search?q=' + encodeURIComponent(q) + '&page=' + currentPage,
    SAMPLE_HOME_HTML,
  );
  const items = parseMediaCards(html).filter(
    (item) => !q || item.title.toLowerCase().includes(q.toLowerCase()),
  );
  return {
    items,
    hasNext: false,
  };
}

/**
 * @param {string} id
 * @returns {Promise<object>} MediaDetail
 */
async function getDetail(id) {
  const itemId = String(id || 'movie-matrix-1999');
  Claw.log('info', 'movie_template.getDetail id=' + itemId);
  const html = await fetchHtml('/movie/' + encodeURIComponent(itemId), SAMPLE_DETAIL_HTML);

  const titleEl = Claw.html.selectFirst(html, '.movie-detail .title');
  const posterEl = Claw.html.selectFirst(html, '.movie-detail img.poster');
  const authorEl = Claw.html.selectFirst(html, '.movie-detail .author');
  const descEl = Claw.html.selectFirst(html, '.movie-detail .description');
  const tags = Claw.html.select(html, '.movie-detail .tags li').map((el) => el.text.trim());
  const serverEls = Claw.html.select(html, '.movie-detail .server');

  const servers = serverEls.map((serverEl) => {
    const episodes = Claw.html.select(serverEl.html, 'a.episode').map((epEl) => ({
      id: epEl.attrs['data-id'] || epEl.attrs.href || 'ep-1',
      name: epEl.text.trim(),
    }));
    return {
      name: serverEl.attrs['data-name'] || 'Default',
      episodes,
    };
  });

  return {
    id: itemId,
    title: titleEl ? titleEl.text.trim() : 'The Matrix',
    posterUrl: posterEl ? posterEl.attrs.src : undefined,
    author: authorEl ? authorEl.text.trim() : undefined,
    description: descEl ? descEl.text.trim() : undefined,
    tags,
    servers,
  };
}

/**
 * @param {string} episodeId
 * @returns {Promise<{ streams: Array }>} StreamResult
 */
async function getStream(episodeId) {
  const epId = String(episodeId || 'ep-matrix-hd');
  Claw.log('info', 'movie_template.getStream episodeId=' + epId);

  const baseUrl = Claw.config && Claw.config.baseUrl;
  if (baseUrl) {
    const url = String(baseUrl).replace(/\/+$/, '') + '/stream/' + encodeURIComponent(epId);
    const res = await Claw.http.get(url);
    const data = JSON.parse(res.body);
    return { streams: data.streams || [] };
  }

  return {
    streams: [
      {
        url: 'https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8',
        quality: '1080p',
        headers: {
          Referer: 'https://example.com/',
        },
        subtitles: [
          {
            url: 'https://cdn.example.com/subtitles/' + encodeURIComponent(epId) + '.vtt',
            label: 'English',
            lang: 'en',
          },
        ],
      },
    ],
  };
}

module.exports = {
  getHome,
  search,
  getDetail,
  getStream,
};
