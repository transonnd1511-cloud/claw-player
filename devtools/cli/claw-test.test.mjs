import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import { execFile } from 'node:child_process';
import crypto from 'node:crypto';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { promisify } from 'node:util';
import { fileURLToPath } from 'node:url';

import {
  createClawBridge,
  runPlugin,
  validateOutputSchema,
} from './claw-test.mjs';

const execFileAsync = promisify(execFile);

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const DEVTOOLS_DIR = path.resolve(__dirname, '..');
const CLI_PATH = path.join(__dirname, 'claw-test.mjs');
const TEMPLATES_DIR = path.join(DEVTOOLS_DIR, 'templates');
const SCHEMA_PATH = path.join(DEVTOOLS_DIR, 'schemas', 'source_repo.schema.json');

describe('devtools/cli/claw-test.mjs & templates', () => {
  it('runs movie_template.js getHome, search, getDetail, and getStream cleanly via CLI and runner', async () => {
    const movieTemplate = path.join(TEMPLATES_DIR, 'movie_template.js');

    const { stdout, stderr } = await execFileAsync(process.execPath, [
      CLI_PATH,
      movieTemplate,
      'getHome',
      '1',
    ]);
    assert.match(stdout, /PASS/);
    const jsonStart = stdout.indexOf('{');
    assert.notEqual(jsonStart, -1, `Expected JSON output in stdout, got: ${stdout}`);
    const homeData = JSON.parse(stdout.slice(jsonStart));
    assert.ok(Array.isArray(homeData.items));
    assert.ok(homeData.items.length > 0);
    assert.equal(typeof homeData.hasNext, 'boolean');
    assert.equal(typeof stderr, 'string');

    const searchResult = await runPlugin({
      pluginPath: movieTemplate,
      functionName: 'search',
      args: ['matrix', 1],
    });
    assert.equal(searchResult.modelName, 'PagedMediaResult');
    assert.ok(searchResult.data.items.length > 0);

    const detailResult = await runPlugin({
      pluginPath: movieTemplate,
      functionName: 'getDetail',
      args: [homeData.items[0].id],
    });
    assert.equal(detailResult.modelName, 'MediaDetail');
    assert.ok(Array.isArray(detailResult.data.servers));
    assert.ok(detailResult.data.servers.length > 0);
    assert.ok(detailResult.data.servers[0].episodes.length > 0);

    const streamResult = await runPlugin({
      pluginPath: movieTemplate,
      functionName: 'getStream',
      args: [detailResult.data.servers[0].episodes[0].id],
    });
    assert.equal(streamResult.modelName, 'StreamResult');
    assert.ok(streamResult.data.streams.length > 0);
    assert.ok(streamResult.data.streams[0].url.length > 0);
  });

  it('runs comic_template.js and novel_template.js getChapter and validates ChapterContent', async () => {
    const comicTemplate = path.join(TEMPLATES_DIR, 'comic_template.js');
    const novelTemplate = path.join(TEMPLATES_DIR, 'novel_template.js');

    const comicChapter = await runPlugin({
      pluginPath: comicTemplate,
      functionName: 'getChapter',
      args: ['chap-1'],
    });
    assert.equal(comicChapter.modelName, 'ChapterContent');
    assert.equal(comicChapter.data.type, 'comic');
    assert.ok(Array.isArray(comicChapter.data.images));
    assert.ok(comicChapter.data.images.length > 0);
    assert.ok(comicChapter.data.images[0].url.length > 0);

    const novelChapter = await runPlugin({
      pluginPath: novelTemplate,
      functionName: 'getChapter',
      args: ['chap-1'],
    });
    assert.equal(novelChapter.modelName, 'ChapterContent');
    assert.equal(novelChapter.data.type, 'novel');
    assert.equal(typeof novelChapter.data.content, 'string');
    assert.ok(novelChapter.data.content.length > 0);
    assert.equal(typeof novelChapter.data.isHtml, 'boolean');
  });

  it('supports Claw.crypto (md5, base64Encode, base64Decode, aesDecrypt)', () => {
    const { claw } = createClawBridge();

    assert.equal(claw.crypto.md5('hello'), '5d41402abc4b2a76b9719d911017c592');

    const original = 'Claw Media / Xin chào 🎬';
    const encoded = claw.crypto.base64Encode(original);
    assert.equal(encoded, Buffer.from(original, 'utf8').toString('base64'));
    assert.equal(claw.crypto.base64Decode(encoded), original);

    // AES-128-CBC roundtrip
    const key = '1234567890123456';
    const iv = 'abcdefghijklmnop';
    const plain = 'https://cdn.example.com/master.m3u8?token=abc';
    const cbcCipher = crypto.createCipheriv(
      'aes-128-cbc',
      Buffer.from(key, 'utf8'),
      Buffer.from(iv, 'utf8'),
    );
    const cbcBase64 =
      cbcCipher.update(plain, 'utf8', 'base64') + cbcCipher.final('base64');
    assert.equal(claw.crypto.aesDecrypt(cbcBase64, key, iv, 'cbc'), plain);

    // AES-128-ECB roundtrip
    const ecbCipher = crypto.createCipheriv(
      'aes-128-ecb',
      Buffer.from(key, 'utf8'),
      null,
    );
    const ecbBase64 =
      ecbCipher.update(plain, 'utf8', 'base64') + ecbCipher.final('base64');
    assert.equal(claw.crypto.aesDecrypt(ecbBase64, key, '', 'ecb'), plain);
  });

  it('supports Claw.html.select and Claw.html.selectFirst with tag, class, id, and attr selectors', () => {
    const { claw } = createClawBridge();
    const sampleHtml = `
      <html>
        <body>
          <div id="catalog" class="grid main">
            <ul class="movies">
              <li class="item active" data-id="m1"><a href="/m/1">Movie <b>One</b></a></li>
              <li class="item" data-id="m2"><a href="/m/2">Movie Two</a></li>
            </ul>
          </div>
        </body>
      </html>
    `;

    const items = claw.html.select(sampleHtml, 'ul.movies > li.item');
    assert.equal(items.length, 2);
    assert.equal(items[0].text, 'Movie One');
    assert.equal(items[0].html, '<a href="/m/1">Movie <b>One</b></a>');
    assert.deepEqual(items[0].attrs, {
      class: 'item active',
      'data-id': 'm1',
    });
    assert.deepEqual(items[1].attrs, {
      class: 'item',
      'data-id': 'm2',
    });

    const firstByIdAndAttr = claw.html.selectFirst(
      sampleHtml,
      '#catalog li[data-id="m2"] a[href^="/m/"]',
    );
    assert.ok(firstByIdAndAttr);
    assert.equal(firstByIdAndAttr.text, 'Movie Two');
    assert.deepEqual(firstByIdAndAttr.attrs, { href: '/m/2' });

    assert.equal(claw.html.selectFirst(sampleHtml, '.does-not-exist'), null);
  });

  it('fails with non-zero exit code when schema validation fails (e.g. empty streams)', async () => {
    assert.throws(
      () => validateOutputSchema('getStream', { streams: [] }),
      /streams/,
    );

    const tmpDir = await fs.mkdtemp(path.join(os.tmpdir(), 'claw-cli-test-'));
    try {
      const badPluginPath = path.join(tmpDir, 'bad_movie.js');
      const configPath = path.join(tmpDir, 'config.json');
      await fs.writeFile(
        badPluginPath,
        `module.exports = {
          getStream: async function(epId) {
            Claw.log('warn', 'Returning invalid empty streams for ' + epId);
            return { streams: [] };
          }
        };`,
        'utf8',
      );
      await fs.writeFile(
        configPath,
        JSON.stringify({ baseUrl: 'https://example.com' }),
        'utf8',
      );

      await assert.rejects(
        () =>
          execFileAsync(process.execPath, [
            CLI_PATH,
            badPluginPath,
            'getStream',
            'ep-1',
            '--config',
            configPath,
          ]),
        (err) => {
          assert.equal(err.code, 1);
          assert.match(`${err.stdout}\n${err.stderr}`, /streams/i);
          return true;
        },
      );
    } finally {
      await fs.rm(tmpDir, { recursive: true, force: true });
    }
  });

  it('ships valid source_repo.schema.json and iptv_template.m3u', async () => {
    const schemaRaw = await fs.readFile(SCHEMA_PATH, 'utf8');
    const schema = JSON.parse(schemaRaw);
    assert.equal(schema.properties.schemaVersion.const, 1);
    assert.deepEqual(
      schema.$defs.PluginManifest.properties.type.enum,
      ['movie', 'comic', 'novel', 'iptv'],
    );
    assert.deepEqual(
      schema.$defs.PluginManifest.properties.format.enum,
      ['js', 'm3u', 'json'],
    );

    const m3uRaw = await fs.readFile(
      path.join(TEMPLATES_DIR, 'iptv_template.m3u'),
      'utf8',
    );
    assert.match(m3uRaw, /^#EXTM3U/);
    assert.match(m3uRaw, /tvg-id=/);
    assert.match(m3uRaw, /tvg-logo=/);
    assert.match(m3uRaw, /group-title=/);
    assert.match(m3uRaw, /#EXTVLCOPT:/);
  });

  it('validates all exported functions of comic_template.js and novel_template.js', async () => {
    for (const file of ['comic_template.js', 'novel_template.js']) {
      const pluginPath = path.join(TEMPLATES_DIR, file);
      const home = await runPlugin({ pluginPath, functionName: 'getHome', args: [1] });
      assert.equal(home.modelName, 'PagedMediaResult');
      assert.ok(home.data.items.length > 0);

      const search = await runPlugin({
        pluginPath,
        functionName: 'search',
        args: ['', 1],
      });
      assert.equal(search.modelName, 'PagedMediaResult');
      assert.ok(search.data.items.length > 0);

      const detail = await runPlugin({
        pluginPath,
        functionName: 'getDetail',
        args: [home.data.items[0].id],
      });
      assert.equal(detail.modelName, 'MediaDetail');
      assert.ok(detail.data.chapters.length > 0);
    }
  });

  it('supports Claw.http.get/post, timeout enforcement, and getChannels validation', async () => {
    const requests = [];
    const { claw, httpTraces } = createClawBridge({
      config: { apiKey: 'secret' },
      fetchImpl: async (url, init) => {
        requests.push({ url, init });
        return new Response(JSON.stringify({ ok: true }), {
          status: 200,
          headers: { 'x-test': '1' },
        });
      },
    });

    assert.equal(claw.config.apiKey, 'secret');
    const getRes = await claw.http.get('https://api.example.com/items', {
      Authorization: 'Bearer abc',
    });
    assert.equal(getRes.status, 200);
    assert.equal(getRes.headers['x-test'], '1');
    assert.equal(getRes.body, '{"ok":true}');

    const postRes = await claw.http.post('https://api.example.com/search', {
      q: 'claw',
    });
    assert.equal(postRes.status, 200);
    assert.equal(requests[1].init.method, 'POST');
    assert.equal(requests[1].init.body, '{"q":"claw"}');
    assert.equal(httpTraces.length, 2);

    assert.equal(
      validateOutputSchema('getChannels', [
        {
          id: 'ch1',
          name: 'Channel 1',
          group: 'News',
          streamUrl: 'https://cdn.example.com/live.m3u8',
        },
      ]),
      'IptvChannel[]',
    );
    assert.throws(
      () => validateOutputSchema('getChannels', { channels: [{ id: 'ch1', name: 'Ch1', group: 'G', streamUrl: '   ' }] }),
      /streamUrl/,
    );

    const tmpDir = await fs.mkdtemp(path.join(os.tmpdir(), 'claw-timeout-test-'));
    try {
      const slowPlugin = path.join(tmpDir, 'slow.js');
      await fs.writeFile(
        slowPlugin,
        `module.exports = {
          getHome: () => new Promise(() => {})
        };`,
        'utf8',
      );
      await assert.rejects(
        () =>
          runPlugin({
            pluginPath: slowPlugin,
            functionName: 'getHome',
            timeoutMs: 30,
          }),
        /timed out/i,
      );
    } finally {
      await fs.rm(tmpDir, { recursive: true, force: true });
    }
  });

  it('validates getCategories output in both Array and { categories } formats', () => {
    assert.equal(
      validateOutputSchema('getCategories', [
        { id: 'phim-bo', name: 'Phim Bộ' },
        { id: 'phim-le', name: 'Phim Lẻ' },
      ]),
      'MediaCategory[]',
    );
    assert.equal(
      validateOutputSchema('getCategories', {
        categories: [{ id: 'anime', name: 'Anime' }],
      }),
      'MediaCategory[]',
    );
    assert.throws(
      () => validateOutputSchema('getCategories', [{ id: 'phim-bo' }]),
      /name/,
    );
    assert.throws(
      () => validateOutputSchema('getCategories', { items: [] }),
      /categories/,
    );
  });

  it('validates getHomeSections output in Array, { sections }, and null formats', () => {
    assert.equal(
      validateOutputSchema('getHomeSections', [
        {
          id: 'hero',
          title: 'Nổi bật',
          layout: 'hero',
          items: [{ id: 'm1', title: 'Featured', rating: 8.9, badge: 'FHD' }],
        },
        {
          id: 'top-phim-le',
          title: 'Top Phim Lẻ',
          categoryId: 'phim-le',
          items: [{ id: 'm2', title: 'Movie Two' }],
        },
      ]),
      'MediaSection[]',
    );
    assert.equal(
      validateOutputSchema('getHomeSections', {
        sections: [
          {
            id: 'phim-bo',
            title: 'Phim Bộ',
            items: [],
          },
        ],
      }),
      'MediaSection[]',
    );
    assert.equal(validateOutputSchema('getHomeSections', null), 'MediaSection[]');
    assert.throws(
      () => validateOutputSchema('getHomeSections', [{ id: 's1', items: [] }]),
      /title/,
    );
    assert.throws(
      () => validateOutputSchema('getHomeSections', [{ id: 's1', title: 'No items' }]),
      /items/,
    );
    assert.throws(
      () => validateOutputSchema('getHomeSections', { categories: [] }),
      /sections/,
    );
  });

  it('validates optional rating, ratingSource, and badge on MediaItem and MediaDetail', () => {
    assert.equal(
      validateOutputSchema('getHome', {
        items: [
          {
            id: 'm1',
            title: 'Rated',
            rating: 8.4,
            ratingSource: 'TMDB',
            badge: 'FHD',
          },
        ],
        hasNext: false,
      }),
      'PagedMediaResult',
    );
    assert.equal(
      validateOutputSchema('getDetail', {
        id: 'm1',
        title: 'Rated',
        rating: 8.4,
        ratingSource: 'TMDB',
      }),
      'MediaDetail',
    );
    assert.throws(
      () =>
          validateOutputSchema('getHome', {
            items: [{ id: 'm1', title: 'Bad', rating: '8.4' }],
          }),
      /rating/,
    );
  });
});
