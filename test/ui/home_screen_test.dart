import 'package:claw_media/app/providers.dart';
import 'package:claw_media/core/plugin_engine/plugin_repository.dart';
import 'package:claw_media/core/repo_manager/source_repo_model.dart';
import 'package:claw_media/core/storage/app_database.dart';
import 'package:claw_media/features/home/home_screen.dart';
import 'package:claw_media/shared/models/media_models.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class _FakeHomePluginRepository implements PluginRepository {
  final List<(int page, String? categoryId)> getHomeCalls = [];
  List<MediaCategory> categoriesResult = const [];
  List<MediaSection> homeSectionsResult = const [];

  @override
  Future<List<MediaCategory>> getCategories(String pluginId) async {
    return categoriesResult;
  }

  @override
  Future<List<MediaSection>> getHomeSections(String pluginId) async {
    return homeSectionsResult;
  }

  List<MediaItem>? customItems;

  @override
  Future<PagedMediaResult> getHome(
    String pluginId, {
    int page = 1,
    String? categoryId,
  }) async {
    getHomeCalls.add((page, categoryId));
    return PagedMediaResult(
      items: customItems ??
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
  Future<List<IptvChannel>> getChannels(String pluginId) async => const [];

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

  Widget buildTestApp(_FakeHomePluginRepository repo) {
    return ProviderScope(
      overrides: [
        pluginRepositoryProvider.overrideWithValue(repo),
        appUpdateCheckProvider.overrideWith((ref) async => null),
        enabledPluginsProvider.overrideWith((ref, type) async {
          if (type == PluginType.movie) {
            return const [moviePlugin];
          }
          return const [];
        }),
      ],
      child: const MaterialApp(
        home: HomeScreen(),
      ),
    );
  }

  Widget buildRouterTestApp({
    required _FakeHomePluginRepository repo,
    required AppDatabase db,
    required List<String> navigatedRoutes,
  }) {
    final router = GoRouter(
      initialLocation: '/home',
      routes: [
        GoRoute(
          path: '/home',
          builder: (context, state) => const HomeScreen(),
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
      ],
    );

    return ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        pluginRepositoryProvider.overrideWithValue(repo),
        appUpdateCheckProvider.overrideWith((ref) async => null),
        enabledPluginsProvider.overrideWith((ref, type) async {
          if (type == PluginType.movie) {
            return const [moviePlugin];
          }
          return const [];
        }),
      ],
      child: MaterialApp.router(routerConfig: router),
    );
  }

  testWidgets('renders category ChoiceChips, switches category, and passes categoryId to loadMore', (tester) async {
    final repo = _FakeHomePluginRepository()
      ..categoriesResult = const [
        MediaCategory(id: 'phim-bo', name: 'Phim Bộ'),
        MediaCategory(id: 'phim-le', name: 'Phim Lẻ'),
      ];

    await tester.pumpWidget(buildTestApp(repo));
    await tester.pumpAndSettle();

    expect(find.text('Phim Bộ'), findsOneWidget);
    expect(find.text('Phim Lẻ'), findsOneWidget);
    expect(find.text('Item phim-bo p1'), findsOneWidget);
    expect(repo.getHomeCalls, [(1, 'phim-bo')]);

    await tester.tap(find.text('Phim Lẻ'));
    await tester.pumpAndSettle();

    expect(find.text('Item phim-le p1'), findsOneWidget);
    expect(repo.getHomeCalls, [(1, 'phim-bo'), (1, 'phim-le')]);

    await tester.tap(find.text('Load more'));
    await tester.pumpAndSettle();

    expect(find.text('Item phim-le p1'), findsOneWidget);
    expect(find.text('Item phim-le p2'), findsOneWidget);
    expect(repo.getHomeCalls, [
      (1, 'phim-bo'),
      (1, 'phim-le'),
      (2, 'phim-le'),
    ]);
  });

  testWidgets('omits category row when plugin returns empty categories', (tester) async {
    final repo = _FakeHomePluginRepository()..categoriesResult = const [];

    await tester.pumpWidget(buildTestApp(repo));
    await tester.pumpAndSettle();

    expect(find.byType(ChoiceChip), findsNWidgets(PluginType.values.length));
    expect(find.text('Item all p1'), findsOneWidget);
    expect(repo.getHomeCalls, [(1, null)]);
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
        expect(find.text('Watch / Details'), findsOneWidget);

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

        // Tapping Watch / Details navigates to hero item detail
        await tester.tap(find.text('Watch / Details'));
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

        expect(repo.getHomeCalls, [(1, 'phim-le')]);
        expect(find.text('Item phim-le p1'), findsOneWidget);
        expect(find.byKey(const Key('home-hero-banner')), findsNothing);

        // Tapping 'Khám phá' returns to sectioned view without reloading getHome
        await tester.tap(find.text('Khám phá'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('home-hero-banner')), findsOneWidget);
        expect(repo.getHomeCalls, [(1, 'phim-le')]);
      },
    );
  });
}
