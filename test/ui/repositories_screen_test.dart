import 'dart:convert';
import 'dart:typed_data';

import 'package:claw_media/app/providers.dart';
import 'package:claw_media/core/repo_manager/repo_manager_service.dart';
import 'package:claw_media/core/storage/app_database.dart';
import 'package:claw_media/core/storage/app_preferences.dart';
import 'package:claw_media/features/repositories/repositories_screen.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

typedef _MockHandler = Future<ResponseBody> Function(RequestOptions options);

class _MockHttpClientAdapter implements HttpClientAdapter {
  _MockHttpClientAdapter(this._handler);

  _MockHandler _handler;

  set handler(_MockHandler value) => _handler = value;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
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
}) {
  return ResponseBody.fromString(
    body,
    statusCode,
    headers: {
      Headers.contentTypeHeader: ['text/plain'],
    },
  );
}

class _InMemoryAppPreferences extends AppPreferences {
  final Map<String, List<String>> _stringLists = {};

  @override
  Future<List<String>> readStringListSetting(String key) async {
    return List<String>.from(_stringLists[key] ?? const []);
  }

  @override
  Future<void> writeStringListSetting(String key, List<String> value) async {
    _stringLists[key] = List<String>.from(value);
  }
}

void main() {
  const repoUrl = 'https://example.com/source_repo.json';
  const pluginUrl = 'https://example.com/plugins/demo_movie.js';

  late AppDatabase db;
  late Dio dio;
  late _MockHttpClientAdapter adapter;

  Map<String, dynamic> buildManifest({
    String repoName = 'Community Sources',
    String baseUrl = 'https://movie.example.com',
  }) {
    return {
      'schemaVersion': 1,
      'repoId': 'community-sources',
      'repoName': repoName,
      'author': 'claw-dev',
      'plugins': [
        {
          'id': 'demo-movie',
          'name': 'Demo Movie',
          'type': 'movie',
          'version': '1.0.0',
          'format': 'js',
          'entryUrl': pluginUrl,
          'config': {
            'baseUrl': baseUrl,
            'timeoutSeconds': 15,
          },
        },
      ],
    };
  }

  Map<String, dynamic> buildMultiTypeManifest() {
    return {
      'schemaVersion': 1,
      'repoId': 'multi-type-sources',
      'repoName': 'All Media Repo',
      'author': 'claw-dev',
      'plugins': [
        {
          'id': 'alpha-movie',
          'name': 'Alpha Movie',
          'type': 'movie',
          'version': '1.0.0',
          'format': 'js',
          'entryUrl': 'https://example.com/plugins/alpha_movie.js',
          'config': {'baseUrl': 'https://movie.example.com'},
        },
        {
          'id': 'beta-comic',
          'name': 'Beta Comic',
          'type': 'comic',
          'version': '1.1.0',
          'format': 'js',
          'entryUrl': 'https://example.com/plugins/beta_comic.js',
          'config': {'baseUrl': 'https://comic.example.com'},
        },
        {
          'id': 'gamma-novel',
          'name': 'Gamma Novel',
          'type': 'novel',
          'version': '1.2.0',
          'format': 'js',
          'entryUrl': 'https://example.com/plugins/gamma_novel.js',
          'config': {'baseUrl': 'https://novel.example.com'},
        },
        {
          'id': 'delta-iptv',
          'name': 'Delta IPTV',
          'type': 'iptv',
          'version': '2.0.0',
          'format': 'm3u',
          'entryUrl': 'https://example.com/plugins/delta.m3u',
          'config': <String, dynamic>{},
        },
      ],
    };
  }

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    dio = Dio();
    adapter = _MockHttpClientAdapter((options) async {
      throw UnimplementedError('Unexpected request: ${options.uri}');
    });
    dio.httpClientAdapter = adapter;
  });

  tearDown(() async {
    await db.close();
  });

  Widget buildTestApp() {
    return ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        dioProvider.overrideWithValue(dio),
      ],
      child: const MaterialApp(
        home: Scaffold(
          body: RepositoriesScreen(),
        ),
      ),
    );
  }

  Widget buildRouterTestApp({required List<String> navigatedRoutes}) {
    final router = GoRouter(
      initialLocation: '/sources',
      routes: [
        GoRoute(
          path: '/sources',
          builder: (context, state) => const RepositoriesScreen(),
        ),
        GoRoute(
          path: '/home',
          builder: (context, state) {
            navigatedRoutes.add('/home');
            return const Scaffold(body: Text('Home Route'));
          },
        ),
        GoRoute(
          path: '/playground',
          builder: (context, state) {
            final route = state.uri.toString();
            navigatedRoutes.add(route);
            return Scaffold(body: Text('Playground Route: $route'));
          },
        ),
      ],
    );

    return ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        dioProvider.overrideWithValue(dio),
      ],
      child: MaterialApp.router(routerConfig: router),
    );
  }

  testWidgets('adds source_repo.json URL, toggles, syncs, edits config, and deletes', (
    tester,
  ) async {
    var syncedRepoName = 'Community Sources';

    adapter.handler = (options) async {
      switch (options.uri.toString()) {
        case repoUrl:
          return _jsonResponse(
            buildManifest(repoName: syncedRepoName),
            headers: {
              'etag': ['"etag-v1"'],
            },
          );
        case pluginUrl:
          return _textResponse('module.exports = { getHome: () => ({ items: [] }) };');
        default:
          return _textResponse('Not Found', statusCode: 404);
      }
    };

    await tester.pumpWidget(buildTestApp());
    await tester.pumpAndSettle();

    // Active Sources tab shows empty guidance when no repositories exist yet.
    expect(find.text('Chưa có nguồn nào đang bật'), findsOneWidget);

    // Switch to Repositories tab.
    await tester.tap(find.text('Repositories'));
    await tester.pumpAndSettle();

    expect(find.text('No source repositories added yet'), findsOneWidget);

    // Enter source_repo.json URL and tap Add Repo URL.
    await tester.enterText(find.byType(TextField).first, repoUrl);
    await tester.tap(find.text('Add Repo URL'));
    await tester.pumpAndSettle();

    expect(find.text('Community Sources'), findsOneWidget);
    expect(find.text(repoUrl), findsOneWidget);

    // Toggle repository switch off and verify database state.
    final repoSwitch = find.byType(Switch).first;
    await tester.tap(repoSwitch);
    await tester.pumpAndSettle();

    var storedRepos = await db.select(db.repositories).get();
    expect(storedRepos.single.enabled, isFalse);

    // Sync repository with updated manifest name.
    syncedRepoName = 'Community Sources v2';
    await tester.tap(find.byTooltip('Sync repository'));
    await tester.pumpAndSettle();

    expect(find.text('Community Sources v2'), findsOneWidget);

    // Repository card is expanded by default, showing plugin list and Edit Config.
    expect(find.text('Demo Movie'), findsOneWidget);
    await tester.tap(find.text('Edit Config'));
    await tester.pumpAndSettle();

    final overrideField = find.byKey(const Key('plugin-config-override-field'));
    expect(overrideField, findsOneWidget);
    await tester.enterText(
      overrideField,
      '{"baseUrl": "https://mirror.example.com"}',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final storedPlugin = await (db.select(db.pluginsCache)
          ..where((t) => t.pluginId.equals('demo-movie')))
        .getSingle();
    expect(
      jsonDecode(storedPlugin.overrideConfigJson!),
      {'baseUrl': 'https://mirror.example.com'},
    );

    // Delete repository and verify removal.
    await tester.tap(find.byTooltip('Delete repository'));
    await tester.pumpAndSettle();

    expect(find.text('Community Sources v2'), findsNothing);
    expect(find.text('No source repositories added yet'), findsOneWidget);
  });

  testWidgets(
    'filters active sources by content type chips, supports config/debug actions, and selecting a plugin updates activePluginIdProvider and navigates to /home',
    (tester) async {
      adapter.handler = (options) async {
        final uri = options.uri.toString();
        if (uri == repoUrl) {
          return _jsonResponse(buildMultiTypeManifest());
        }
        return _textResponse('module.exports = {};');
      };

      final navigatedRoutes = <String>[];
      await tester.pumpWidget(buildRouterTestApp(navigatedRoutes: navigatedRoutes));
      await tester.pumpAndSettle();

      // Switch to Repositories tab and add multi-type repository.
      await tester.tap(find.text('Repositories'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, repoUrl);
      await tester.tap(find.text('Add Repo URL'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('repo-plugin-select-confirm')));
      await tester.pumpAndSettle();

      // Switch back to Danh sách nguồn tab.
      await tester.tap(find.text('Danh sách nguồn'));
      await tester.pumpAndSettle();

      // Visible active source cards appear under 'Tất cả'.
      expect(find.widgetWithText(ChoiceChip, 'Tất cả'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Movie'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Comic'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Novel'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'IPTV'), findsOneWidget);

      expect(
        find.byKey(const Key('active-source-card-alpha-movie')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('active-source-card-beta-comic')),
        findsOneWidget,
      );

      // First alphabetically (Alpha Movie) is active by default.
      expect(find.text('Đang dùng'), findsOneWidget);

      // Filter by Movie.
      await tester.tap(find.widgetWithText(ChoiceChip, 'Movie'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('active-source-card-alpha-movie')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('active-source-card-beta-comic')),
        findsNothing,
      );

      // Filter by Novel.
      await tester.tap(find.widgetWithText(ChoiceChip, 'Novel'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('active-source-card-gamma-novel')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('active-source-card-alpha-movie')),
        findsNothing,
      );

      // Filter by Comic.
      await tester.tap(find.widgetWithText(ChoiceChip, 'Comic'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('active-source-card-beta-comic')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('active-source-card-gamma-novel')),
        findsNothing,
      );

      // Cài đặt button opens Edit Config dialog from Active Sources card.
      await tester.tap(find.text('Cài đặt'));
      await tester.pumpAndSettle();
      expect(find.text('Edit Config: Beta Comic'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      // Filter by IPTV.
      await tester.tap(find.widgetWithText(ChoiceChip, 'IPTV'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('active-source-card-delta-iptv')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('active-source-card-beta-comic')),
        findsNothing,
      );

      // Select Delta IPTV via 'Chọn' button.
      final container = ProviderScope.containerOf(
        tester.element(find.byType(RepositoriesScreen)),
      );
      await tester.tap(find.text('Chọn'));
      await tester.pumpAndSettle();

      expect(container.read(activePluginIdProvider), 'delta-iptv');
      expect(navigatedRoutes, ['/home']);
      expect(find.text('Home Route'), findsOneWidget);
    },
  );

  testWidgets(
    'entering 0000 resolves to default sources branch source_repo.json URL',
    (tester) async {
      const defaultUrl =
          'https://raw.githubusercontent.com/transonnd1511-cloud/claw-player/sources/source_repo.json';

      adapter.handler = (options) async {
        switch (options.uri.toString()) {
          case defaultUrl:
            return _jsonResponse({
              'schemaVersion': 1,
              'repoId': 'claw-player-official-sources',
              'repoName': 'Claw Player Official Sources',
              'plugins': [
                {
                  'id': 'kkphim-movie',
                  'name': 'KKPhim',
                  'type': 'movie',
                  'version': '1.0.0',
                  'format': 'js',
                  'entryUrl': 'https://example.com/kkphim.js',
                },
              ],
            });
          case 'https://example.com/kkphim.js':
            return _textResponse('module.exports = {};');
          default:
            throw StateError('Unexpected URL: ${options.uri}');
        }
      };

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            dioProvider.overrideWithValue(dio),
          ],
          child: const MaterialApp(home: RepositoriesScreen()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Repositories'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, '0000');
      await tester.tap(find.text('Add Repo URL'));
      await tester.pumpAndSettle();

      expect(find.text('Claw Player Official Sources'), findsOneWidget);
      expect(find.text(defaultUrl), findsOneWidget);
    },
  );

  testWidgets(
    'entering 7890 resolves to extended sources-extended branch source_repo_2.json URL',
    (tester) async {
      const extendedUrl =
          'https://raw.githubusercontent.com/transonnd1511-cloud/claw-player/sources-extended/source_repo_2.json';

      adapter.handler = (options) async {
        switch (options.uri.toString()) {
          case extendedUrl:
            return _jsonResponse({
              'schemaVersion': 1,
              'repoId': 'claw-extended-sources',
              'repoName': 'Claw Extended Sources',
              'isExtended': true,
              'plugins': [
                {
                  'id': 'xnhau_tiktok',
                  'name': 'xNhau TikTok',
                  'type': 'short',
                  'version': '1.0.0',
                  'isExtended': true,
                  'entryUrl': 'https://example.com/xnhau_tiktok.js',
                },
              ],
            });
          case 'https://example.com/xnhau_tiktok.js':
            return _textResponse('module.exports = {};');
          default:
            throw StateError('Unexpected URL: ${options.uri}');
        }
      };

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            dioProvider.overrideWithValue(dio),
          ],
          child: const MaterialApp(home: RepositoriesScreen()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Repositories'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, '7890');
      await tester.tap(find.text('Add Repo URL'));
      await tester.pumpAndSettle();

      expect(find.text('Claw Extended Sources'), findsOneWidget);
      expect(find.text(extendedUrl), findsOneWidget);
    },
  );

  testWidgets(
    'toggles individual plugin source switch on/off and updates Active Sources',
    (tester) async {
      adapter.handler = (options) async {
        final uri = options.uri.toString();
        if (uri == repoUrl) {
          return _jsonResponse(buildMultiTypeManifest());
        }
        return _textResponse('module.exports = {};');
      };

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Repositories'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, repoUrl);
      await tester.tap(find.text('Add Repo URL'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('repo-plugin-select-confirm')));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Danh sách nguồn'));
      await tester.pumpAndSettle();

      final sourceSwitch = find.byKey(const Key('source-toggle-alpha-movie'));
      expect(sourceSwitch, findsOneWidget);
      expect(tester.widget<Switch>(sourceSwitch).value, isTrue);

      await tester.tap(sourceSwitch);
      await tester.pumpAndSettle();

      var storedMovie = await (db.select(db.pluginsCache)
            ..where((t) => t.pluginId.equals('alpha-movie')))
          .getSingle();
      expect(storedMovie.enabled, isFalse);
      // Card remains visible in Danh sách nguồn with Switch off so it can be re-enabled.
      expect(find.text('Alpha Movie'), findsOneWidget);
      expect(tester.widget<Switch>(sourceSwitch).value, isFalse);

      await tester.tap(sourceSwitch);
      await tester.pumpAndSettle();

      storedMovie = await (db.select(db.pluginsCache)
            ..where((t) => t.pluginId.equals('alpha-movie')))
          .getSingle();
      expect(storedMovie.enabled, isTrue);
      expect(tester.widget<Switch>(sourceSwitch).value, isTrue);
    },
  );

  testWidgets(
    'Repositories tab renders plugin names cleanly on narrow 360px phone width',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      adapter.handler = (options) async {
        if (options.uri.toString() == repoUrl) {
          return _jsonResponse(buildMultiTypeManifest());
        }
        return _textResponse('module.exports = {};');
      };

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Repositories'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, repoUrl);
      await tester.tap(find.text('Add Repo URL'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('repo-plugin-select-confirm')));
      await tester.pumpAndSettle();

      final titleBox = tester.getSize(find.text('Alpha Movie'));
      expect(titleBox.width, greaterThan(60));
      expect(titleBox.height, lessThan(40));
    },
  );

  testWidgets(
    'selective plugin dialog skips downloading unchecked plugins on add',
    (tester) async {
      final downloadedUrls = <String>[];
      adapter.handler = (options) async {
        final u = options.uri.toString();
        if (u == repoUrl) {
          return _jsonResponse(buildMultiTypeManifest());
        }
        downloadedUrls.add(u);
        return _textResponse('module.exports = {};');
      };

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Repositories'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, repoUrl);
      await tester.tap(find.text('Add Repo URL'));
      await tester.pumpAndSettle();

      // Uncheck Beta Comic before confirming.
      await tester.tap(find.text('Beta Comic'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('repo-plugin-select-confirm')));
      await tester.pumpAndSettle();

      expect(
        downloadedUrls,
        isNot(contains('https://example.com/plugins/beta_comic.js')),
      );
      expect(
        downloadedUrls,
        contains('https://example.com/plugins/alpha_movie.js'),
      );

      final beta = await (db.select(db.pluginsCache)
            ..where((t) => t.pluginId.equals('beta-comic')))
          .getSingle();
      expect(beta.enabled, isFalse);
      expect(beta.scriptPayload, isEmpty);
    },
  );

  testWidgets(
    'reorders repositories via Sắp xếp controls and persists order',
    (tester) async {
      final prefs = _InMemoryAppPreferences();
      final service = RepoManagerService(db, dio, prefs);

      const urlA = 'https://example.com/a.json';
      const urlB = 'https://example.com/b.json';

      adapter.handler = (options) async {
        switch (options.uri.toString()) {
          case urlA:
            return _jsonResponse({
              'schemaVersion': 1,
              'repoId': 'repo-a',
              'repoName': 'Alpha Repo',
              'plugins': [
                {
                  'id': 'alpha-movie',
                  'name': 'Alpha Movie',
                  'type': 'movie',
                  'version': '1.0.0',
                  'format': 'js',
                  'entryUrl': 'https://example.com/a.js',
                },
              ],
            });
          case urlB:
            return _jsonResponse({
              'schemaVersion': 1,
              'repoId': 'repo-b',
              'repoName': 'Beta Repo',
              'plugins': [
                {
                  'id': 'beta-movie',
                  'name': 'Beta Movie',
                  'type': 'movie',
                  'version': '1.0.0',
                  'format': 'js',
                  'entryUrl': 'https://example.com/b.js',
                },
              ],
            });
          default:
            return _textResponse('module.exports = {};');
        }
      };

      await tester.runAsync(() async {
        await service.addRepository(urlA);
        await service.addRepository(urlB);
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            dioProvider.overrideWithValue(dio),
            appPreferencesProvider.overrideWithValue(prefs),
          ],
          child: const MaterialApp(home: RepositoriesScreen()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Repositories'));
      await tester.pumpAndSettle();

      expect(
        tester.getTopLeft(find.text('Alpha Repo')).dy,
        lessThan(tester.getTopLeft(find.text('Beta Repo')).dy),
      );

      await tester.tap(find.byKey(const Key('repo-reorder-toggle-button')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('repo-move-up-$urlB')));
      await tester.pumpAndSettle();

      expect(
        tester.getTopLeft(find.text('Beta Repo')).dy,
        lessThan(tester.getTopLeft(find.text('Alpha Repo')).dy),
      );
      final savedOrder =
          await prefs.readStringListSetting(AppPreferences.keyRepoOrder);
      expect(savedOrder, [urlB, urlA]);
    },
  );
}
