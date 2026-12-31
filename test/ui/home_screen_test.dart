import 'package:claw_media/app/providers.dart';
import 'package:claw_media/core/app_config/app_config_model.dart';
import 'package:claw_media/core/app_config/app_updater.dart';
import 'package:dio/dio.dart';
import 'package:claw_media/core/plugin_engine/plugin_repository.dart';
import 'package:claw_media/core/repo_manager/repo_manager_service.dart';
import 'package:claw_media/core/storage/app_database.dart';
import 'package:claw_media/core/storage/app_preferences.dart';
import 'package:claw_media/features/home/home_screen.dart';
import 'package:claw_media/features/player/video_player_screen.dart';
import 'package:claw_media/shared/adaptive_ui/device_layout.dart';
import 'package:claw_media/shared/models/media_models.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class _FakeHomePluginRepository implements PluginRepository {
  final List<(String pluginId, int page, String? categoryId)> getHomeCalls = [];
  List<MediaCategory> categoriesResult = const [];
  List<MediaSection> homeSectionsResult = const [];
  List<IptvChannel> channelsResult = const [];
  List<MediaItem>? customItems;
  Map<String, List<MediaItem>>? customItemsByPlugin;

  @override
  Future<List<MediaCategory>> getCategories(String pluginId) async {
    return categoriesResult;
  }

  @override
  Future<List<MediaSection>> getHomeSections(String pluginId) async {
    return homeSectionsResult;
  }

  @override
  Future<PagedMediaResult> getHome(
    String pluginId, {
    int page = 1,
    String? categoryId,
  }) async {
    getHomeCalls.add((pluginId, page, categoryId));
    final pluginItems = customItemsByPlugin?[pluginId];
    return PagedMediaResult(
      items: pluginItems ??
          customItems ??
          [
            MediaItem(
              id: '${categoryId ?? 'all'}-$page',
              title: 'Item ${categoryId ?? 'all'} p$page',
            ),
          ],
      hasNext: page == 1,
    );
  }

  @override
  Future<List<IptvChannel>> getChannels(String pluginId) async {
    return channelsResult;
  }

  @override
  Future<ChapterContent> getChapter(String pluginId, String chapterId) {
    throw UnimplementedError();
  }

  @override
  Future<MediaDetail> getDetail(String pluginId, String id) {
    throw UnimplementedError();
  }

  @override
  Future<StreamResult> getStream(String pluginId, String episodeId) {
    throw UnimplementedError();
  }

  @override
  Future<PagedMediaResult> search(
    String pluginId,
    String query, {
    int page = 1,
  }) {
    throw UnimplementedError();
  }
}

void main() {
  const moviePlugin = PluginsCacheData(
    repoUrl: 'https://example.com/repo.json',
    pluginId: 'movie-js',
    name: 'Movie JS',
    type: 'movie',
    format: 'js',
    version: '1.0.0',
    iconUrl: null,
    entryUrl: 'https://example.com/movie.js',
    scriptPayload: '',
    defaultConfigJson: '{}',
    overrideConfigJson: null,
    enabled: true,
  );

  const comicPlugin = PluginsCacheData(
    repoUrl: 'https://example.com/repo.json',
    pluginId: 'comic-js',
    name: 'Comic JS',
    type: 'comic',
    format: 'js',
    version: '1.2.0',
    iconUrl: null,
    entryUrl: 'https://example.com/comic.js',
    scriptPayload: '',
    defaultConfigJson: '{}',
    overrideConfigJson: null,
    enabled: true,
  );

  const iptvPlugin = PluginsCacheData(
    repoUrl: 'https://example.com/repo.json',
    pluginId: 'iptv-m3u',
    name: 'Live TV M3U',
    type: 'iptv',
    format: 'm3u',
    version: '2.0.0',
    iconUrl: null,
    entryUrl: 'https://example.com/tv.m3u',
    scriptPayload: '',
    defaultConfigJson: '{}',
    overrideConfigJson: null,
    enabled: true,
  );

  Widget buildTestApp(
    _FakeHomePluginRepository repo, {
    List<PluginsCacheData> plugins = const [moviePlugin],
    String? initialActivePluginId,
  }) {
    return ProviderScope(
      overrides: [
        pluginRepositoryProvider.overrideWithValue(repo),
        appUpdateCheckProvider.overrideWith((ref) async => null),
        if (initialActivePluginId != null)
          activePluginIdProvider.overrideWith((ref) => initialActivePluginId),
        enabledPluginsProvider.overrideWith((ref, type) async {
          if (type == null) {
            return plugins;
          }
          return [
            for (final plugin in plugins)
              if (plugin.type == type.name) plugin,
          ];
        }),
      ],
      child: const MaterialApp(
        home: HomeScreen(),
      ),
    );
  }

  Widget buildRouterTestApp({
    required _FakeHomePluginRepository repo,
    AppDatabase? db,
    required List<String> navigatedRoutes,
    List<PluginsCacheData> plugins = const [moviePlugin],
    String? initialActivePluginId,
  }) {
    final router = GoRouter(
      initialLocation: '/home',
      routes: [
        GoRoute(
          path: '/home',
          builder: (context, state) => const HomeScreen(),
        ),
        GoRoute(
          path: '/sources',
          builder: (context, state) {
            navigatedRoutes.add('/sources');
            return const Scaffold(body: Text('Sources Route'));
          },
        ),
        GoRoute(
          path: '/movie/:pluginId/:itemId',
          builder: (context, state) {
            final route = state.uri.toString();
            navigatedRoutes.add(route);
            return Scaffold(body: Text('Movie Route: $route'));
          },
        ),
        GoRoute(
          path: '/reader/:pluginId/:itemId',
          builder: (context, state) {
            final route = state.uri.toString();
            navigatedRoutes.add(route);
            return Scaffold(body: Text('Reader Route: $route'));
          },
        ),
        GoRoute(
          path: '/player',
          builder: (context, state) {
            final extra = state.extra;
            final title = extra is VideoPlayerArgs ? extra.title : 'unknown';
            final route = '/player:$title';
            navigatedRoutes.add(route);
            return Scaffold(body: Text('Player Route: $title'));
          },
        ),
      ],
    );

    return ProviderScope(
      overrides: [
        if (db != null) appDatabaseProvider.overrideWithValue(db),
        pluginRepositoryProvider.overrideWithValue(repo),
        appUpdateCheckProvider.overrideWith((ref) async => null),
        if (initialActivePluginId != null)
          activePluginIdProvider.overrideWith((ref) => initialActivePluginId),
        enabledPluginsProvider.overrideWith((ref, type) async {
          if (type == null) {
            return plugins;
          }
          return [
            for (final plugin in plugins)
              if (plugin.type == type.name) plugin,
          ];
        }),
      ],
      child: MaterialApp.router(routerConfig: router),
    );
  }

  testWidgets(
    'has no content-type ChoiceChip bar, renders category ChoiceChips, switches category, and passes categoryId to loadMore',
    (tester) async {
      final repo = _FakeHomePluginRepository()
        ..categoriesResult = const [
          MediaCategory(id: 'phim-bo', name: 'Phim Bộ'),
          MediaCategory(id: 'phim-le', name: 'Phim Lẻ'),
        ];

      await tester.pumpWidget(buildTestApp(repo));
      await tester.pumpAndSettle();

      // Content-type switcher chips must NOT be present on HomeScreen.
      expect(find.widgetWithText(ChoiceChip, 'Movie'), findsNothing);
      expect(find.widgetWithText(ChoiceChip, 'Comic'), findsNothing);
      expect(find.widgetWithText(ChoiceChip, 'Novel'), findsNothing);
      expect(find.widgetWithText(ChoiceChip, 'IPTV'), findsNothing);

      // Compact active-source header displays active source name & type badge.
      expect(
        find.byKey(const Key('home-active-source-header')),
        findsOneWidget,
      );
      expect(find.text('Movie JS'), findsOneWidget);
      expect(find.text('Movie'), findsOneWidget);

      expect(find.text('Phim Bộ'), findsOneWidget);
      expect(find.text('Phim Lẻ'), findsOneWidget);
      expect(find.text('Item phim-bo p1'), findsOneWidget);
      expect(repo.getHomeCalls, [('movie-js', 1, 'phim-bo')]);

      await tester.tap(find.text('Phim Lẻ'));
      await tester.pumpAndSettle();

      expect(find.text('Item phim-le p1'), findsOneWidget);
      expect(repo.getHomeCalls, [
        ('movie-js', 1, 'phim-bo'),
        ('movie-js', 1, 'phim-le'),
      ]);

      await tester.tap(find.text('Load more'));
      await tester.pumpAndSettle();

      expect(find.text('Item phim-le p1'), findsOneWidget);
      expect(find.text('Item phim-le p2'), findsOneWidget);
      expect(repo.getHomeCalls, [
        ('movie-js', 1, 'phim-bo'),
        ('movie-js', 1, 'phim-le'),
        ('movie-js', 2, 'phim-le'),
      ]);
    },
  );

  testWidgets('omits category row and renders zero ChoiceChips when plugin returns empty categories', (
    tester,
  ) async {
    final repo = _FakeHomePluginRepository()..categoriesResult = const [];

    await tester.pumpWidget(buildTestApp(repo));
    await tester.pumpAndSettle();

    expect(find.byType(ChoiceChip), findsNothing);
    expect(find.text('Item all p1'), findsOneWidget);
    expect(repo.getHomeCalls, [('movie-js', 1, null)]);
  });

  testWidgets('renders rating pill with amber star and FHD badge when provided', (
    tester,
  ) async {
    final repo = _FakeHomePluginRepository()
      ..customItems = const [
        MediaItem(
          id: 'rated-1',
          title: 'Rated Film',
          rating: 8.4,
          ratingSource: 'TMDB',
          badge: 'FHD',
        ),
        MediaItem(
          id: 'unrated-2',
          title: 'Unrated Film',
          rating: 0,
          badge: '   ',
        ),
      ];

    await tester.pumpWidget(buildTestApp(repo));
    await tester.pumpAndSettle();

    expect(find.text('Rated Film'), findsOneWidget);
    expect(find.text('Unrated Film'), findsOneWidget);
    expect(find.text('8.4'), findsOneWidget);
    expect(find.text('FHD'), findsOneWidget);

    final starIcon = tester.widget<Icon>(find.byIcon(Icons.star));
    expect(starIcon.color, Colors.amber);
  });

  testWidgets(
    'switches source cleanly via quick source-picker sheet and activePluginIdProvider updates',
    (tester) async {
      final repo = _FakeHomePluginRepository()
        ..customItemsByPlugin = {
          'movie-js': const [
            MediaItem(id: 'm1', title: 'Movie Item One'),
          ],
          'comic-js': const [
            MediaItem(id: 'c1', title: 'Comic Chapter One', type: 'comic'),
          ],
        }
        ..channelsResult = const [
          IptvChannel(
            id: 'ch-1',
            name: 'VTV1 HD',
            group: 'News',
            streamUrl: 'https://iptv.example.com/vtv1.m3u8',
          ),
        ];

      await tester.pumpWidget(
        buildTestApp(
          repo,
          plugins: const [moviePlugin, comicPlugin, iptvPlugin],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Movie JS'), findsOneWidget);
      expect(find.text('Movie Item One'), findsOneWidget);

      // Open quick source-picker sheet from compact active source header.
      await tester.tap(find.byKey(const Key('home-active-source-header')));
      await tester.pumpAndSettle();

      expect(find.text('Chọn nguồn phát'), findsOneWidget);
      expect(find.text('Comic JS'), findsOneWidget);
      expect(find.text('Live TV M3U'), findsOneWidget);

      // Select Comic JS from quick source-picker sheet.
      await tester.tap(find.text('Comic JS'));
      await tester.pumpAndSettle();

      expect(find.text('Comic JS'), findsOneWidget);
      expect(find.text('Comic Chapter One'), findsOneWidget);
      expect(find.text('Movie Item One'), findsNothing);

      // Programmatically switch activePluginIdProvider to IPTV plugin.
      final container = ProviderScope.containerOf(
        tester.element(find.byType(HomeScreen)),
      );
      container.read(activePluginIdProvider.notifier).state = 'iptv-m3u';
      await tester.pumpAndSettle();

      expect(find.text('Live TV M3U'), findsOneWidget);
      expect(find.text('VTV1 HD'), findsOneWidget);
    },
  );

  testWidgets(
    'renders IPTV channel browser inline when active plugin is IPTV, filters by group/search, and opens player',
    (tester) async {
      final repo = _FakeHomePluginRepository()
        ..channelsResult = const [
          IptvChannel(
            id: 'ch-1',
            name: 'Global News 24',
            group: 'News',
            streamUrl: 'https://iptv.example.com/news.m3u8',
          ),
          IptvChannel(
            id: 'ch-2',
            name: 'Premier Sports HD',
            group: 'Sports',
            streamUrl: 'https://iptv.example.com/sports.m3u8',
          ),
          IptvChannel(
            id: 'ch-3',
            name: 'City News Live',
            group: 'News',
            streamUrl: 'https://iptv.example.com/city.m3u8',
          ),
        ];

      final navigatedRoutes = <String>[];
      await tester.pumpWidget(
        buildRouterTestApp(
          repo: repo,
          navigatedRoutes: navigatedRoutes,
          plugins: const [iptvPlugin],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Live TV M3U'), findsOneWidget);
      expect(find.text('3 channels'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'All'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'News'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Sports'), findsOneWidget);
      expect(find.text('Global News 24'), findsOneWidget);
      expect(find.text('Premier Sports HD'), findsOneWidget);

      // Filter by Sports group.
      await tester.tap(find.widgetWithText(ChoiceChip, 'Sports'));
      await tester.pumpAndSettle();

      expect(find.text('1 channels'), findsOneWidget);
      expect(find.text('Premier Sports HD'), findsOneWidget);
      expect(find.text('Global News 24'), findsNothing);

      // Switch to News and search.
      await tester.tap(find.widgetWithText(ChoiceChip, 'News'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'City');
      await tester.pumpAndSettle();

      expect(find.text('City News Live'), findsOneWidget);
      expect(find.text('Global News 24'), findsNothing);

      // Tapping channel launches VideoPlayer route.
      await tester.tap(find.text('City News Live'));
      await tester.pumpAndSettle();
      expect(navigatedRoutes, ['/player:City News Live']);
    },
  );

  testWidgets(
    'shows empty state when no plugin is enabled and navigates to /sources on Manage Sources tap',
    (tester) async {
      final repo = _FakeHomePluginRepository();
      final navigatedRoutes = <String>[];

      await tester.pumpWidget(
        buildRouterTestApp(
          repo: repo,
          navigatedRoutes: navigatedRoutes,
          plugins: const [],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('No sources enabled'), findsOneWidget);
      await tester.tap(find.text('Chọn nguồn'));
      await tester.pumpAndSettle();

      expect(navigatedRoutes, ['/sources']);
      expect(find.text('Sources Route'), findsOneWidget);
    },
  );

  group('Sectioned Khám phá homepage', () {
    late AppDatabase db;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    testWidgets(
      'renders Hero Banner, Continue Watching, Favorites, horizontal sections, and switches to grid on Xem tất cả',
      (tester) async {
        await db.upsertHistory(
          pluginId: 'movie-js',
          itemId: 'hist-1',
          type: 'movie',
          title: 'Dune History',
          lastEpisodeOrChapterName: 'Tập 3',
          positionSeconds: 125,
        );
        await db.upsertHistory(
          pluginId: 'other-plugin',
          itemId: 'hist-other',
          type: 'movie',
          title: 'Other Plugin History',
        );
        await db.toggleFavorite(
          pluginId: 'movie-js',
          itemId: 'fav-1',
          type: 'movie',
          title: 'Interstellar Fav',
        );
        await db.toggleFavorite(
          pluginId: 'other-plugin',
          itemId: 'fav-other',
          type: 'movie',
          title: 'Other Plugin Fav',
        );

        final repo = _FakeHomePluginRepository()
          ..categoriesResult = const [
            MediaCategory(id: 'phim-le', name: 'Phim Lẻ'),
            MediaCategory(id: 'phim-bo', name: 'Phim Bộ'),
          ]
          ..homeSectionsResult = const [
            MediaSection(
              id: 'hero',
              title: 'Nổi bật',
              layout: 'hero',
              items: [
                MediaItem(
                  id: 'hero-1',
                  title: 'Featured Hero Film',
                  subtitle: '2026 • Sci-Fi',
                  rating: 9.2,
                  badge: '4K',
                ),
              ],
            ),
            MediaSection(
              id: 'top-phim-le',
              title: 'Top Phim Lẻ',
              categoryId: 'phim-le',
              items: [
                MediaItem(id: 'm1', title: 'Top Single 1', badge: 'FHD'),
                MediaItem(id: 'm2', title: 'Top Single 2'),
              ],
            ),
            MediaSection(
              id: 'trending',
              title: 'Thịnh hành',
              items: [
                MediaItem(id: 't1', title: 'Trending Movie'),
              ],
            ),
          ];

        final navigatedRoutes = <String>[];
        await tester.pumpWidget(
          buildRouterTestApp(
            repo: repo,
            db: db,
            navigatedRoutes: navigatedRoutes,
          ),
        );
        await tester.pumpAndSettle();

        // Synthetic 'Khám phá' chip is prepended and selected by default without calling getHome.
        expect(find.text('Khám phá'), findsOneWidget);
        expect(find.text('Phim Lẻ'), findsOneWidget);
        expect(find.text('Phim Bộ'), findsOneWidget);
        expect(repo.getHomeCalls, isEmpty);

        // Hero Banner
        expect(find.byKey(const Key('home-hero-banner')), findsOneWidget);
        expect(find.text('Featured Hero Film'), findsOneWidget);
        expect(find.text('2026 • Sci-Fi'), findsOneWidget);
        expect(find.text('9.2'), findsOneWidget);
        expect(find.text('4K'), findsOneWidget);
        expect(find.text('Xem ngay'), findsOneWidget);

        // Continue Watching (filtered to active pluginId)
        expect(
          find.byKey(const Key('home-continue-watching-section')),
          findsOneWidget,
        );
        expect(find.text('Đang xem'), findsOneWidget);
        expect(find.text('Dune History'), findsOneWidget);
        expect(find.text('Tập 3 • 02:05'), findsOneWidget);
        expect(find.text('Other Plugin History'), findsNothing);

        // Favorites (filtered to active pluginId)
        expect(find.byKey(const Key('home-favorites-section')), findsOneWidget);
        expect(find.text('Yêu thích'), findsOneWidget);
        expect(find.text('Interstellar Fav'), findsOneWidget);
        expect(find.text('Other Plugin Fav'), findsNothing);

        // Horizontal plugin sections ('Thịnh hành' has no categoryId so only 1 'Xem tất cả' button)
        expect(find.text('Top Phim Lẻ'), findsOneWidget);
        expect(find.text('Top Single 1'), findsOneWidget);
        expect(find.text('Thịnh hành'), findsOneWidget);
        expect(find.text('Trending Movie'), findsOneWidget);
        expect(find.text('Xem tất cả'), findsOneWidget);

        // Tapping Xem ngay navigates to hero item detail
        await tester.tap(find.text('Xem ngay'));
        await tester.pumpAndSettle();
        expect(navigatedRoutes, ['/movie/movie-js/hero-1']);

        // Go back to HomeScreen
        tester.state<NavigatorState>(find.byType(Navigator)).pop();
        await tester.pumpAndSettle();

        // Tapping Continue Watching card navigates to item detail
        await tester.ensureVisible(find.text('Dune History'));
        await tester.tap(find.text('Dune History'));
        await tester.pumpAndSettle();
        expect(navigatedRoutes.last, '/movie/movie-js/hist-1');

        tester.state<NavigatorState>(find.byType(Navigator)).pop();
        await tester.pumpAndSettle();

        // Tapping Favorites card navigates to item detail
        await tester.ensureVisible(find.text('Interstellar Fav'));
        await tester.tap(find.text('Interstellar Fav'));
        await tester.pumpAndSettle();
        expect(navigatedRoutes.last, '/movie/movie-js/fav-1');

        tester.state<NavigatorState>(find.byType(Navigator)).pop();
        await tester.pumpAndSettle();

        // Tapping "Xem tất cả" switches to that category's paginated grid
        await tester.ensureVisible(find.text('Xem tất cả'));
        await tester.tap(find.text('Xem tất cả'));
        await tester.pumpAndSettle();

        expect(repo.getHomeCalls, [('movie-js', 1, 'phim-le')]);
        expect(find.text('Item phim-le p1'), findsOneWidget);
        expect(find.byKey(const Key('home-hero-banner')), findsNothing);

        // Tapping 'Khám phá' returns to sectioned view without reloading getHome
        await tester.tap(find.text('Khám phá'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('home-hero-banner')), findsOneWidget);
        expect(repo.getHomeCalls, [('movie-js', 1, 'phim-le')]);
      },
    );
  });

  testWidgets(
    'shows Thể loại ▾ picker chip when >7 categories exist and selects extra genre from dialog',
    (tester) async {
      final repo = _FakeHomePluginRepository()
        ..categoriesResult = [
          for (var i = 1; i <= 9; i++)
            MediaCategory(id: 'cat-$i', name: 'Genre $i'),
        ];

      await tester.pumpWidget(buildTestApp(repo));
      await tester.pumpAndSettle();

      // First 6 categories are shown inline; 7..9 are behind Thể loại ▾ picker.
      for (var i = 1; i <= 6; i++) {
        expect(find.text('Genre $i'), findsOneWidget);
      }
      expect(find.text('Genre 7'), findsNothing);
      expect(find.text('Genre 8'), findsNothing);
      expect(find.text('Genre 9'), findsNothing);

      final pickerFinder = find.byKey(const Key('home-genres-picker-chip'));
      expect(pickerFinder, findsOneWidget);
      expect(find.text('Thể loại \u25BE'), findsOneWidget);

      await tester.ensureVisible(pickerFinder);
      await tester.tap(pickerFinder);
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('Genre 7'), findsOneWidget);
      expect(find.text('Genre 8'), findsOneWidget);
      expect(find.text('Genre 9'), findsOneWidget);

      await tester.tap(find.text('Genre 8'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(repo.getHomeCalls, [
        ('movie-js', 1, 'cat-1'),
        ('movie-js', 1, 'cat-8'),
      ]);
      expect(find.text('Item cat-8 p1'), findsOneWidget);
      expect(find.text('Genre 8 \u25BE'), findsOneWidget);
      final updatedChip = tester.widget<ChoiceChip>(pickerFinder);
      expect(updatedChip.selected, isTrue);
    },
  );

  testWidgets(
    'showSourcePickerSheet renders a Dialog in TV mode (TvModeScope)',
    (tester) async {
      final repo = _FakeHomePluginRepository()
        ..customItemsByPlugin = {
          'movie-js': const [
            MediaItem(id: 'm1', title: 'Movie Item One'),
          ],
          'comic-js': const [
            MediaItem(id: 'c1', title: 'Comic Chapter One', type: 'comic'),
          ],
        };

      await tester.pumpWidget(
        TvModeScope(
          isTv: true,
          child: buildTestApp(
            repo,
            plugins: const [moviePlugin, comicPlugin],
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('home-active-source-header')));
      await tester.pumpAndSettle();

      expect(find.byType(Dialog), findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text('Chọn nguồn phát'), findsOneWidget);
      expect(find.text('Comic JS'), findsOneWidget);

      await tester.tap(find.text('Comic JS'));
      await tester.pumpAndSettle();

      expect(find.byType(Dialog), findsNothing);
      expect(find.text('Comic Chapter One'), findsOneWidget);
    },
  );

  testWidgets(
    'update banner downloads and launches installer via AppUpdater on Cập nhật tap',
    (tester) async {
      final localDb = AppDatabase(NativeDatabase.memory());
      addTearDown(localDb.close);
      final repo = _FakeHomePluginRepository()
        ..customItems = const [MediaItem(id: 'm1', title: 'Movie One')];
      final fakeUpdater = _FakeAppUpdater();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(localDb),
            pluginRepositoryProvider.overrideWithValue(repo),
            enabledPluginsProvider.overrideWith((ref, _) async => [moviePlugin]),
            appUpdateCheckProvider.overrideWith(
              (ref) async => const AppUpdateInfo(
                latestVersion: '1.0.2',
                minSupportedVersion: '1.0.0',
                changelog: 'Auto-update support',
                downloads: {
                  'android': 'https://example.com/claw-media-v1.0.2.apk',
                },
              ),
            ),
            appUpdaterProvider.overrideWithValue(fakeUpdater),
          ],
          child: const MaterialApp(home: HomeScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Update available: v1.0.2'), findsOneWidget);
      final updateBtn = find.byKey(const Key('home-update-button'));
      expect(updateBtn, findsOneWidget);

      await tester.tap(updateBtn);
      await tester.pumpAndSettle();

      expect(
        fakeUpdater.requestedUrls,
        ['https://example.com/claw-media-v1.0.2.apk'],
      );
      expect(fakeUpdater.requestedVersions, ['1.0.2']);
      expect(
        find.text('Đã tải xong, đang mở trình cài đặt...'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'displays subtle app version badge in top-right AppBar actions on HomeScreen',
    (tester) async {
      final localDb = AppDatabase(NativeDatabase.memory());
      addTearDown(localDb.close);
      final repo = _FakeHomePluginRepository()
        ..customItems = const [MediaItem(id: 'm1', title: 'Movie One')];

      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(localDb),
            pluginRepositoryProvider.overrideWithValue(repo),
            enabledPluginsProvider.overrideWith((ref, _) async => [moviePlugin]),
            appVersionProvider.overrideWith((ref) async => '1.0.3'),
          ],
          child: const MaterialApp(home: HomeScreen()),
        ),
      );
      await tester.pumpAndSettle();

      final badgeFinder = find.byKey(const Key('home-version-badge'));
      expect(badgeFinder, findsOneWidget);
      expect(find.text('v1.0.3'), findsOneWidget);

      final badgeTopRight = tester.getTopRight(badgeFinder);
      expect(badgeTopRight.dx, greaterThan(300));
      expect(badgeTopRight.dy, lessThan(60));
    },
  );

  testWidgets(
    'update banner shows 3 build variants, pre-selects remembered choice, and downloads selected URL',
    (tester) async {
      final localDb = AppDatabase(NativeDatabase.memory());
      addTearDown(localDb.close);
      final repo = _FakeHomePluginRepository()
        ..customItems = const [MediaItem(id: 'm1', title: 'Movie One')];
      final fakeUpdater = _FakeAppUpdater();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(localDb),
            pluginRepositoryProvider.overrideWithValue(repo),
            enabledPluginsProvider.overrideWith((ref, _) async => [moviePlugin]),
            deviceSupportedAbisProvider.overrideWith(
              (ref) async => const ['arm64-v8a', 'armeabi-v7a'],
            ),
            updateAbiPreferenceProvider.overrideWith((ref) async => 'armeabi-v7a'),
            appUpdateCheckProvider.overrideWith(
              (ref) async => const AppUpdateInfo(
                latestVersion: '1.0.21',
                minSupportedVersion: '1.0.0',
                changelog: 'Split ABI builds',
                downloads: {
                  'android': 'https://example.com/claw-media-v1.0.21.apk',
                  'android_arm64-v8a':
                      'https://example.com/claw-media-v1.0.21-arm64-v8a.apk',
                  'android_armeabi-v7a':
                      'https://example.com/claw-media-v1.0.21-armeabi-v7a.apk',
                },
              ),
            ),
            appUpdaterProvider.overrideWithValue(fakeUpdater),
          ],
          child: const MaterialApp(home: HomeScreen()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('home-update-button')));
      await tester.pumpAndSettle();

      expect(find.text('Chọn phiên bản tải về'), findsOneWidget);
      expect(
        find.text('Đã chọn sẵn phiên bản bạn dùng ở lần trước.'),
        findsOneWidget,
      );
      expect(find.text('64-bit (arm64-v8a)'), findsOneWidget);
      expect(find.text('32-bit (armeabi-v7a)'), findsOneWidget);
      expect(find.text('Bản đầy đủ (Universal)'), findsOneWidget);

      await tester.tap(find.byKey(const Key('confirm-update-variant-button')));
      await tester.pumpAndSettle();

      expect(
        fakeUpdater.requestedUrls,
        ['https://example.com/claw-media-v1.0.21-armeabi-v7a.apk'],
      );
    },
  );

  testWidgets(
    'shows source update banner with old->new versions and hides extended sources for regular users',
    (tester) async {
      final localDb = AppDatabase(NativeDatabase.memory());
      addTearDown(localDb.close);
      final repo = _FakeHomePluginRepository()
        ..customItems = const [MediaItem(id: 'm1', title: 'Movie One')];

      const summary = SourceUpdateSummary(
        checkedRepos: 2,
        changes: [
          PluginVersionChange(
            repoUrl: 'https://example.com/source_repo.json',
            repoName: 'Official',
            pluginId: 'kkphim',
            pluginName: 'KKPhim',
            oldVersion: '1.0.0',
            newVersion: '1.0.2',
            isNewSource: false,
            isExtended: false,
          ),
          PluginVersionChange(
            repoUrl: 'https://example.com/source_repo_2.json',
            repoName: 'Extended',
            pluginId: 'ext-1',
            pluginName: 'Sensitive Source',
            newVersion: '2.0.0',
            isNewSource: true,
            isExtended: true,
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(localDb),
            pluginRepositoryProvider.overrideWithValue(repo),
            enabledPluginsProvider.overrideWith((ref, _) async => [moviePlugin]),
            sourceUpdateCheckProvider.overrideWith((ref) async => summary),
          ],
          child: const MaterialApp(home: HomeScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('home-source-update-banner')),
        findsOneWidget,
      );
      expect(find.textContaining('KKPhim (v1.0.0 → v1.0.2)'), findsOneWidget);
      expect(find.textContaining('Sensitive Source'), findsNothing);
    },
  );

  testWidgets(
    'separates Continue Watching history between normal and extended sources',
    (tester) async {
      final localDb = AppDatabase(NativeDatabase.memory());
      addTearDown(localDb.close);
      final repo = _FakeHomePluginRepository()
        ..customItems = const [MediaItem(id: 'm1', title: 'Item One')];

      const normalRepoUrl = 'https://example.com/normal.json';
      const extRepoUrl = 'https://example.com/source_repo_2.json';

      final normalRepoRow = Repository(
        url: normalRepoUrl,
        repoId: 'normal',
        repoName: 'Normal',
        enabled: true,
        rawManifestJson:
            '{"schemaVersion":1,"repoId":"normal","repoName":"Normal","plugins":[{"id":"normal-movie","name":"Normal Movie","type":"movie","format":"js","version":"1.0.0","entryUrl":"https://example.com/n.js"}]}',
      );
      final extRepoRow = Repository(
        url: extRepoUrl,
        repoId: 'ext',
        repoName: 'Extended',
        enabled: true,
        rawManifestJson:
            '{"schemaVersion":1,"repoId":"ext","repoName":"Extended","isExtended":true,"showInContinueWatching":false,"plugins":[{"id":"ext-movie","name":"Ext Source","type":"movie","format":"js","version":"1.0.0","entryUrl":"https://example.com/e.js"}]}',
      );

      final extPlugin = PluginsCacheData(
        repoUrl: extRepoUrl,
        pluginId: 'ext-movie',
        name: 'Ext Source',
        type: 'movie',
        format: 'js',
        version: '1.0.0',
        entryUrl: 'https://example.com/e.js',
        scriptPayload: '',
        defaultConfigJson: '{}',
        enabled: true,
      );

      await localDb.upsertHistory(
        pluginId: 'movie-plugin',
        itemId: 'n1',
        type: 'movie',
        title: 'Normal Movie History',
        positionSeconds: 120,
      );
      await localDb.upsertHistory(
        pluginId: 'ext-movie',
        itemId: 'e1',
        type: 'movie',
        title: 'Extended History Item',
        positionSeconds: 240,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(localDb),
            pluginRepositoryProvider.overrideWithValue(repo),
            repositoriesListProvider.overrideWith(
              (ref) async => [normalRepoRow, extRepoRow],
            ),
            enabledPluginsProvider.overrideWith(
              (ref, _) async => [extPlugin],
            ),
            showExtendedSourcesProvider.overrideWith(
              (ref) => PersistedBoolNotifier(
                prefs: AppPreferences(),
                key: AppPreferences.keyShowExtendedSources,
              )..setEnabled(true),
            ),
            sourceUpdateCheckProvider.overrideWith(
              (ref) async => SourceUpdateSummary.empty,
            ),
          ],
          child: const MaterialApp(home: HomeScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Extended History Item'), findsOneWidget);
      expect(find.text('Normal Movie History'), findsNothing);
    },
  );
}

class _FakeAppUpdater extends AppUpdater {
  _FakeAppUpdater() : super(Dio());

  final List<String> requestedUrls = [];
  final List<String> requestedVersions = [];

  @override
  Future<AppUpdateInstallStatus> downloadAndInstall(
    String url, {
    required String version,
    void Function(double? progress)? onProgress,
  }) async {
    requestedUrls.add(url);
    requestedVersions.add(version);
    onProgress?.call(0.5);
    onProgress?.call(1.0);
    return AppUpdateInstallStatus.started;
  }
}
