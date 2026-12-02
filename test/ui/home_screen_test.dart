import 'package:claw_media/app/providers.dart';
import 'package:claw_media/core/plugin_engine/plugin_repository.dart';
import 'package:claw_media/core/repo_manager/source_repo_model.dart';
import 'package:claw_media/core/storage/app_database.dart';
import 'package:claw_media/features/home/home_screen.dart';
import 'package:claw_media/shared/models/media_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _FakeHomePluginRepository implements PluginRepository {
  final List<(int page, String? categoryId)> getHomeCalls = [];
  List<MediaCategory> categoriesResult = const [];

  @override
  Future<List<MediaCategory>> getCategories(String pluginId) async {
    return categoriesResult;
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
}
