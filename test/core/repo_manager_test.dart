import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:claw_media/core/repo_manager/repo_manager_service.dart';
import 'package:claw_media/core/repo_manager/source_repo_model.dart';
import 'package:claw_media/core/storage/app_database.dart';
import 'package:claw_media/core/storage/app_preferences.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _MockHandler = Future<ResponseBody> Function(RequestOptions options);

class _MockHttpClientAdapter implements HttpClientAdapter {
  _MockHttpClientAdapter(this._handler);

  _MockHandler _handler;
  final List<RequestOptions> requests = [];

  set handler(_MockHandler value) => _handler = value;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    requests.add(options);
    return _handler(options);
  }
}

ResponseBody _jsonResponse(
  Object body, {
  int statusCode = 200,
  Map<String, List<String>>? headers,
}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
      ...?headers,
    },
  );
}

ResponseBody _textResponse(
  String body, {
  int statusCode = 200,
  String contentType = 'text/plain',
  Map<String, List<String>>? headers,
}) {
  return ResponseBody.fromString(
    body,
    statusCode,
    headers: {
      Headers.contentTypeHeader: [contentType],
      ...?headers,
    },
  );
}

void main() {
  late AppDatabase db;
  late Dio dio;
  late _MockHttpClientAdapter adapter;
  late RepoManagerService service;

  const repoUrl = 'https://example.com/source_repo.json';
  const movieScriptUrl = 'https://example.com/plugins/movie.js';
  const iptvJsonUrl = 'https://example.com/plugins/iptv.json';

  Map<String, dynamic> buildManifest({
    String repoName = 'Demo Repo',
    String movieVersion = '1.0.0',
    String baseUrl = 'https://movie.example.com',
    bool includeIptv = true,
  }) {
    return {
      'schemaVersion': 1,
      'repoId': 'demo-repo',
      'repoName': repoName,
      'author': 'Claw Team',
      'plugins': [
        {
          'id': 'demo-movie',
          'name': 'Demo Movie',
          'type': 'movie',
          'version': movieVersion,
          'iconUrl': 'https://example.com/icon.png',
          'format': 'js',
          'entryUrl': movieScriptUrl,
          'config': {
            'baseUrl': baseUrl,
            'timeoutSeconds': 15,
          },
        },
        if (includeIptv)
          {
            'id': 'demo-iptv',
            'name': 'Demo IPTV',
            'type': 'iptv',
            'version': '1.0.0',
            'format': 'json',
            'entryUrl': iptvJsonUrl,
            'config': {
              'userAgent': 'ClawTV/1.0',
            },
          },
      ],
    };
  }

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    dio = Dio();
    adapter = _MockHttpClientAdapter((options) async {
      throw UnimplementedError('Unexpected request to ${options.uri}');
    });
    dio.httpClientAdapter = adapter;
    service = RepoManagerService(db, dio);
  });

  tearDown(() async {
    await db.close();
  });

  group('RepoManagerService.addRepository', () {
    test('fetches manifest + plugin scripts and persists them', () async {
      const movieScript = 'module.exports = { getHome: () => ({ items: [] }) };';
      const iptvPayload = '[{"id":"vtv1","name":"VTV1","group":"VTV","streamUrl":"https://stream.example/vtv1.m3u8"}]';

      adapter.handler = (options) async {
        switch (options.uri.toString()) {
          case repoUrl:
            return _jsonResponse(
              buildManifest(),
              headers: {
                'etag': ['"v1-etag"'],
              },
            );
          case movieScriptUrl:
            return _textResponse(movieScript);
          case iptvJsonUrl:
            return _textResponse(
              iptvPayload,
              contentType: Headers.jsonContentType,
            );
          default:
            return _textResponse('not found', statusCode: 404);
        }
      };

      final repo = await service.addRepository(repoUrl);

      expect(repo.repoId, 'demo-repo');
      expect(repo.repoName, 'Demo Repo');
      expect(repo.sourceUrl, repoUrl);
      expect(repo.plugins, hasLength(2));

      final repos = await service.listRepositories();
      expect(repos, hasLength(1));
      expect(repos.first.url, repoUrl);
      expect(repos.first.etag, '"v1-etag"');
      expect(repos.first.enabled, isTrue);
      expect(repos.first.lastSyncedAt, isNotNull);

      final moviePlugin = await service.getPlugin('demo-movie');
      expect(moviePlugin, isNotNull);
      expect(moviePlugin!.scriptPayload, movieScript);
      expect(moviePlugin.version, '1.0.0');
      expect(
        jsonDecode(moviePlugin.defaultConfigJson),
        {'baseUrl': 'https://movie.example.com', 'timeoutSeconds': 15},
      );

      final iptvPlugin = await service.getPlugin('demo-iptv');
      expect(iptvPlugin, isNotNull);
      expect(iptvPlugin!.format, 'json');
      expect(iptvPlugin.scriptPayload, iptvPayload);
    });

    test('throws SchemaValidationException and does not persist invalid manifest', () async {
      adapter.handler = (_) async => _jsonResponse({'schemaVersion': 99});

      await expectLater(
        () => service.addRepository(repoUrl),
        throwsA(isA<SchemaValidationException>()),
      );

      expect(await service.listRepositories(), isEmpty);
      expect(await service.listEnabledPlugins(), isEmpty);
    });
  });

  group('RepoManagerService.syncRepository', () {
    test('returns null when repository url is not stored', () async {
      final result = await service.syncRepository('https://example.com/missing.json');
      expect(result, isNull);
      expect(adapter.requests, isEmpty);
    });

    test('bypasses If-None-Match and re-downloads scripts when lockVersion is true', () async {
      var scriptBody = 'module.exports = { v: 1 };';

      adapter.handler = (options) async {
        switch (options.uri.toString()) {
          case repoUrl:
            return _jsonResponse(
              {
                ...buildManifest(includeIptv: false),
                'lockVersion': true,
              },
              headers: {
                'etag': ['"etag-locked"'],
              },
            );
          case movieScriptUrl:
            return _textResponse(scriptBody);
          default:
            throw StateError('Unexpected URL: ${options.uri}');
        }
      };

      await service.addRepository(repoUrl);
      scriptBody = 'module.exports = { v: 2 };';
      adapter.requests.clear();

      await service.syncRepository(repoUrl);

      final repoReq = adapter.requests.firstWhere(
        (r) => r.uri.toString() == repoUrl,
      );
      expect(repoReq.headers.containsKey('If-None-Match'), isFalse);
      expect(repoReq.headers['Cache-Control'], 'no-cache');

      final updatedPlugin = await service.getPlugin('demo-movie');
      expect(updatedPlugin?.scriptPayload, 'module.exports = { v: 2 };');
    });

    test('sends If-None-Match and preserves cache on 304 Not Modified', () async {
      const initialScript = 'module.exports = { version: 1 };';

      adapter.handler = (options) async {
        switch (options.uri.toString()) {
          case repoUrl:
            return _jsonResponse(
              buildManifest(includeIptv: false),
              headers: {
                'etag': ['"etag-123"'],
              },
            );
          case movieScriptUrl:
            return _textResponse(initialScript);
          default:
            return _textResponse('not found', statusCode: 404);
        }
      };

      await service.addRepository(repoUrl);
      await service.saveConfigOverride(repoUrl, 'demo-movie', {
        'baseUrl': 'https://mirror.example.com',
      });

      final beforeSync = (await service.listRepositories()).single;
      adapter.requests.clear();

      // Introduce slight delay so updated lastSyncedAt is strictly >= beforeSync.lastSyncedAt.
      await Future<void>.delayed(const Duration(milliseconds: 10));

      adapter.handler = (options) async {
        expect(options.uri.toString(), repoUrl);
        expect(options.headers['If-None-Match'], '"etag-123"');
        return ResponseBody.fromString('', 304);
      };

      final synced = await service.syncRepository(repoUrl);

      expect(synced, isNotNull);
      expect(synced!.repoName, 'Demo Repo');
      expect(synced.plugins, hasLength(1));
      expect(adapter.requests, hasLength(1));

      final afterSync = (await service.listRepositories()).single;
      expect(afterSync.etag, '"etag-123"');
      expect(
        afterSync.lastSyncedAt!.isAfter(beforeSync.lastSyncedAt!) ||
            afterSync.lastSyncedAt!.isAtSameMomentAs(beforeSync.lastSyncedAt!),
        isTrue,
      );

      final cachedPlugin = await service.getPlugin('demo-movie');
      expect(cachedPlugin, isNotNull);
      expect(cachedPlugin!.scriptPayload, initialScript);
      expect(
        jsonDecode(cachedPlugin.overrideConfigJson!),
        {'baseUrl': 'https://mirror.example.com'},
      );
    });

    test('updates manifest, etag, and plugin payloads on 200 while preserving overrideConfigJson', () async {
      adapter.handler = (options) async {
        switch (options.uri.toString()) {
          case repoUrl:
            return _jsonResponse(
              buildManifest(includeIptv: false),
              headers: {
                'etag': ['"etag-v1"'],
              },
            );
          case movieScriptUrl:
            return _textResponse('module.exports = { v: 1 };');
          default:
            return _textResponse('not found', statusCode: 404);
        }
      };

      await service.addRepository(repoUrl);
      await service.saveConfigOverride(repoUrl, 'demo-movie', {
        'baseUrl': 'https://custom-mirror.example.com',
        'apiKey': 'secret-key',
      });

      adapter.requests.clear();
      adapter.handler = (options) async {
        switch (options.uri.toString()) {
          case repoUrl:
            expect(options.headers['If-None-Match'], '"etag-v1"');
            return _jsonResponse(
              buildManifest(
                repoName: 'Demo Repo Updated',
                movieVersion: '2.0.0',
                baseUrl: 'https://new-default.example.com',
                includeIptv: false,
              ),
              headers: {
                'etag': ['"etag-v2"'],
              },
            );
          case movieScriptUrl:
            return _textResponse('module.exports = { v: 2 };');
          default:
            return _textResponse('not found', statusCode: 404);
        }
      };

      final updated = await service.syncRepository(repoUrl);

      expect(updated, isNotNull);
      expect(updated!.repoName, 'Demo Repo Updated');
      expect(updated.plugins.single.version, '2.0.0');

      final storedRepo = (await service.listRepositories()).single;
      expect(storedRepo.etag, '"etag-v2"');
      expect(storedRepo.repoName, 'Demo Repo Updated');

      final updatedPlugin = await service.getPlugin('demo-movie');
      expect(updatedPlugin, isNotNull);
      expect(updatedPlugin!.version, '2.0.0');
      expect(updatedPlugin.scriptPayload, 'module.exports = { v: 2 };');
      expect(
        jsonDecode(updatedPlugin.defaultConfigJson),
        {'baseUrl': 'https://new-default.example.com', 'timeoutSeconds': 15},
      );
      expect(
        jsonDecode(updatedPlugin.overrideConfigJson!),
        {'baseUrl': 'https://custom-mirror.example.com', 'apiKey': 'secret-key'},
      );
    });
  });

  group('RepoManagerService config & lifecycle', () {
    test('getEffectivePluginConfig merges defaultConfigJson with overrideConfigJson', () async {
      adapter.handler = (options) async {
        switch (options.uri.toString()) {
          case repoUrl:
            return _jsonResponse(buildManifest(includeIptv: false));
          case movieScriptUrl:
            return _textResponse('// movie');
          default:
            return _textResponse('not found', statusCode: 404);
        }
      };

      await service.addRepository(repoUrl);
      var plugin = (await service.getPlugin('demo-movie'))!;
      expect(service.getEffectivePluginConfig(plugin), {
        'baseUrl': 'https://movie.example.com',
        'timeoutSeconds': 15,
      });

      await service.saveConfigOverride(repoUrl, 'demo-movie', {
        'baseUrl': 'https://override.example.com',
        'extraFlag': true,
      });

      plugin = (await service.getPlugin('demo-movie'))!;
      expect(service.getEffectivePluginConfig(plugin), {
        'baseUrl': 'https://override.example.com',
        'timeoutSeconds': 15,
        'extraFlag': true,
      });
    });

    test('toggleRepository filters listEnabledPlugins and removeRepository deletes repo and plugins', () async {
      adapter.handler = (options) async {
        switch (options.uri.toString()) {
          case repoUrl:
            return _jsonResponse(buildManifest());
          case movieScriptUrl:
            return _textResponse('// movie');
          case iptvJsonUrl:
            return _textResponse('[]');
          default:
            return _textResponse('not found', statusCode: 404);
        }
      };

      await service.addRepository(repoUrl);

      expect(await service.listEnabledPlugins(), hasLength(2));
      expect(
        await service.listEnabledPlugins(type: PluginType.movie),
        hasLength(1),
      );
      expect(
        await service.listEnabledPlugins(type: PluginType.iptv),
        hasLength(1),
      );
      expect(
        await service.listEnabledPlugins(type: PluginType.comic),
        isEmpty,
      );

      await service.toggleRepository(repoUrl, false);
      expect(await service.listEnabledPlugins(), isEmpty);
      expect((await service.listRepositories()).single.enabled, isFalse);

      await service.toggleRepository(repoUrl, true);
      expect(await service.listEnabledPlugins(), hasLength(2));

      await service.removeRepository(repoUrl);
      expect(await service.listRepositories(), isEmpty);
      expect(await service.listEnabledPlugins(), isEmpty);
      expect(await service.getPlugin('demo-movie'), isNull);
    });
  });

  group('AppDatabase history & favorites', () {
    test('upserts and queries history ordered by updatedAt descending', () async {
      final t1 = DateTime.utc(2026, 1, 1, 10, 0);
      final t2 = DateTime.utc(2026, 1, 1, 11, 0);
      final t3 = DateTime.utc(2026, 1, 1, 12, 0);

      await db.upsertHistory(
        pluginId: 'demo-movie',
        itemId: 'movie-1',
        type: 'movie',
        title: 'First Movie',
        posterUrl: 'https://example.com/p1.jpg',
        lastEpisodeOrChapterId: 'ep-1',
        lastEpisodeOrChapterName: 'Episode 1',
        positionSeconds: 120,
        updatedAt: t1,
      );
      await db.upsertHistory(
        pluginId: 'demo-comic',
        itemId: 'comic-1',
        type: 'comic',
        title: 'First Comic',
        lastEpisodeOrChapterId: 'ch-5',
        lastEpisodeOrChapterName: 'Chapter 5',
        updatedAt: t2,
      );

      var all = await db.getHistory();
      expect(all.map((e) => e.itemId), ['comic-1', 'movie-1']);

      // Upsert existing movie item with new episode & position.
      await db.upsertHistory(
        pluginId: 'demo-movie',
        itemId: 'movie-1',
        type: 'movie',
        title: 'First Movie',
        posterUrl: 'https://example.com/p1.jpg',
        lastEpisodeOrChapterId: 'ep-2',
        lastEpisodeOrChapterName: 'Episode 2',
        positionSeconds: 450,
        updatedAt: t3,
      );

      all = await db.getHistory();
      expect(all, hasLength(2));
      expect(all.first.itemId, 'movie-1');
      expect(all.first.lastEpisodeOrChapterId, 'ep-2');
      expect(all.first.positionSeconds, 450);

      final comicsOnly = await db.getHistory(type: 'comic');
      expect(comicsOnly, hasLength(1));
      expect(comicsOnly.single.itemId, 'comic-1');

      final limited = await db.getHistory(limit: 1);
      expect(limited, hasLength(1));
      expect(limited.single.itemId, 'movie-1');
    });

    test('toggles, checks, and lists favorites', () async {
      final t1 = DateTime.utc(2026, 2, 1, 9, 0);
      final t2 = DateTime.utc(2026, 2, 1, 10, 0);

      expect(await db.isFavorite('demo-movie', 'm-1'), isFalse);

      final addedMovie = await db.toggleFavorite(
        pluginId: 'demo-movie',
        itemId: 'm-1',
        type: 'movie',
        title: 'Fav Movie',
        posterUrl: 'https://example.com/fav.jpg',
        addedAt: t1,
      );
      expect(addedMovie, isTrue);
      expect(await db.isFavorite('demo-movie', 'm-1'), isTrue);

      final addedNovel = await db.toggleFavorite(
        pluginId: 'demo-novel',
        itemId: 'n-1',
        type: 'novel',
        title: 'Fav Novel',
        addedAt: t2,
      );
      expect(addedNovel, isTrue);

      final allFavs = await db.getFavorites();
      expect(allFavs.map((f) => f.itemId), ['n-1', 'm-1']);

      final movieFavs = await db.getFavorites(type: 'movie');
      expect(movieFavs, hasLength(1));
      expect(movieFavs.single.title, 'Fav Movie');

      final removedMovie = await db.toggleFavorite(
        pluginId: 'demo-movie',
        itemId: 'm-1',
        type: 'movie',
        title: 'Fav Movie',
      );
      expect(removedMovie, isFalse);
      expect(await db.isFavorite('demo-movie', 'm-1'), isFalse);
      expect((await db.getFavorites()).map((f) => f.itemId), ['n-1']);
    });

    test('togglePlugin disables and re-enables a single plugin independently', () async {
      adapter.handler = (options) async {
        switch (options.uri.toString()) {
          case repoUrl:
            return _jsonResponse(buildManifest(includeIptv: true));
          case movieScriptUrl:
            return _textResponse('module.exports = {};');
          case iptvJsonUrl:
            return _textResponse('[]');
          default:
            return _textResponse('not found', statusCode: 404);
        }
      };

      await service.addRepository(repoUrl);
      expect(
        (await service.listEnabledPlugins()).map((p) => p.pluginId).toList(),
        ['demo-iptv', 'demo-movie'],
      );

      await service.togglePlugin(repoUrl, 'demo-movie', false);
      expect(
        (await service.listEnabledPlugins()).map((p) => p.pluginId).toList(),
        ['demo-iptv'],
      );

      // Sync preserves disabled state and skips downloading demo-movie.
      adapter.requests.clear();
      await service.syncRepository(repoUrl, forceRefresh: true);
      expect(
        adapter.requests.map((r) => r.uri.toString()),
        isNot(contains(movieScriptUrl)),
      );
      expect(
        (await service.listEnabledPlugins()).map((p) => p.pluginId).toList(),
        ['demo-iptv'],
      );

      await service.togglePlugin(repoUrl, 'demo-movie', true);
      expect(
        (await service.listEnabledPlugins()).map((p) => p.pluginId).toList(),
        ['demo-iptv', 'demo-movie'],
      );
    });

    test('saveRepositoryOrder orders repositories and enabled plugins', () async {
      final tempDir = await Directory.systemTemp.createTemp('repo_order_test_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });
      final prefs = AppPreferences(directoryProvider: () async => tempDir);
      final orderedService = RepoManagerService(db, dio, prefs);

      const repoA = 'https://example.com/a.json';
      const repoB = 'https://example.com/b.json';
      const scriptA = 'https://example.com/a.js';
      const scriptB = 'https://example.com/b.js';

      adapter.handler = (options) async {
        switch (options.uri.toString()) {
          case repoA:
            return _jsonResponse({
              'schemaVersion': 1,
              'repoId': 'repo-a',
              'repoName': 'Alpha Repo',
              'plugins': [
                {
                  'id': 'alpha-src',
                  'name': 'Alpha Source',
                  'type': 'movie',
                  'format': 'js',
                  'version': '1.0.0',
                  'entryUrl': scriptA,
                },
              ],
            });
          case repoB:
            return _jsonResponse({
              'schemaVersion': 1,
              'repoId': 'repo-b',
              'repoName': 'Beta Repo',
              'plugins': [
                {
                  'id': 'beta-src',
                  'name': 'Beta Source',
                  'type': 'movie',
                  'format': 'js',
                  'version': '1.0.0',
                  'entryUrl': scriptB,
                },
              ],
            });
          case scriptA:
          case scriptB:
            return _textResponse('module.exports = {};');
          default:
            return _textResponse('not found', statusCode: 404);
        }
      };

      await orderedService.addRepository(repoA);
      await orderedService.addRepository(repoB);

      // Default alphabetical order: Alpha Repo, Beta Repo
      expect(
        (await orderedService.listRepositories()).map((r) => r.repoId).toList(),
        ['repo-a', 'repo-b'],
      );

      await orderedService.saveRepositoryOrder([repoB, repoA]);

      expect(
        (await orderedService.listRepositories()).map((r) => r.repoId).toList(),
        ['repo-b', 'repo-a'],
      );
      expect(
        (await orderedService.listEnabledPlugins())
            .map((p) => p.pluginId)
            .toList(),
        ['beta-src', 'alpha-src'],
      );

      await orderedService.removeRepository(repoB);
      expect(
        await prefs.readStringListSetting(AppPreferences.keyRepoOrder),
        [repoA],
      );
    });

    test(
        'checkForSourceUpdates detects old->new versions and hides extended sources from regular users',
        () async {
      const normalRepoUrl = 'https://example.com/normal_repo.json';
      const extendedRepoUrl = 'https://example.com/source_repo_2.json';
      const script1 = 'https://example.com/p1.js';
      const script2 = 'https://example.com/p2.js';
      const scriptExt = 'https://example.com/ext.js';

      var remoteNormalUpdated = false;

      adapter.handler = (options) async {
        switch (options.uri.toString()) {
          case normalRepoUrl:
            return _jsonResponse({
              'schemaVersion': 1,
              'repoId': 'normal-repo',
              'repoName': 'Normal Repo',
              'plugins': [
                {
                  'id': 'p1',
                  'name': 'Movie One',
                  'type': 'movie',
                  'format': 'js',
                  'version': remoteNormalUpdated ? '1.2.0' : '1.0.0',
                  'entryUrl': script1,
                },
                if (remoteNormalUpdated)
                  {
                    'id': 'p2',
                    'name': 'Comic Two',
                    'type': 'comic',
                    'format': 'js',
                    'version': '1.0.0',
                    'entryUrl': script2,
                  },
                if (remoteNormalUpdated)
                  {
                    'id': 'p-ext-inline',
                    'name': 'Sensitive Inline',
                    'type': 'movie',
                    'format': 'js',
                    'version': '2.0.0',
                    'isExtended': true,
                    'entryUrl': scriptExt,
                  },
              ],
            });
          case extendedRepoUrl:
            return _jsonResponse({
              'schemaVersion': 1,
              'repoId': 'ext-repo',
              'repoName': 'Extended Repo',
              'isExtended': true,
              'plugins': [
                {
                  'id': 'ext-1',
                  'name': 'Extended Plugin',
                  'type': 'movie',
                  'format': 'js',
                  'version': remoteNormalUpdated ? '2.0.0' : '1.0.0',
                  'entryUrl': scriptExt,
                },
              ],
            });
          case script1:
          case script2:
          case scriptExt:
            return _textResponse('module.exports = {};');
          default:
            return _textResponse('not found', statusCode: 404);
        }
      };

      await service.addRepository(normalRepoUrl);
      await service.addRepository(extendedRepoUrl);

      remoteNormalUpdated = true;

      // Regular user (includeExtended: false): never sees extended repo or inline extended plugin.
      final regularSummary =
          await service.checkForSourceUpdates(includeExtended: false);
      expect(regularSummary.checkedRepos, 1);
      final regularChanges =
          regularSummary.visibleChanges(includeExtended: false);
      expect(regularChanges.map((c) => c.pluginId), ['p1', 'p2']);
      expect(regularChanges[0].versionLabel, 'v1.0.0 → v1.2.0');
      expect(regularChanges[1].versionLabel, 'Mới • v1.0.0');

      // Extended user (includeExtended: true): sees all updates including extended.
      final extSummary =
          await service.checkForSourceUpdates(includeExtended: true);
      expect(extSummary.checkedRepos, 2);
      expect(
        extSummary.visibleChanges(includeExtended: true).map((c) => c.pluginId),
        containsAll(['p1', 'p2', 'p-ext-inline', 'ext-1']),
      );
    });
  });
}
