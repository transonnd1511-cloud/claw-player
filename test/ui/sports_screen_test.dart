import 'package:claw_media/app/providers.dart';
import 'package:claw_media/core/plugin_engine/plugin_repository.dart';
import 'package:claw_media/core/repo_manager/source_repo_model.dart';
import 'package:claw_media/core/storage/app_database.dart';
import 'package:claw_media/features/home/home_screen.dart';
import 'package:claw_media/features/sports/sports_detail_screen.dart';
import 'package:claw_media/shared/models/media_models.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _FakeSportsPluginRepository implements PluginRepository {
  @override
  Future<List<MediaCategory>> getCategories(String pluginId) async => const [
        MediaCategory(id: 'all', name: 'Tất cả trận'),
        MediaCategory(id: 'live', name: 'Đang trực tiếp'),
      ];

  @override
  Future<List<MediaSection>> getHomeSections(String pluginId) async =>
      const [];

  @override
  Future<PagedMediaResult> getHome(
    String pluginId, {
    int page = 1,
    String? categoryId,
  }) async {
    return const PagedMediaResult(
      items: [
        MediaItem(
          id: 'match-1',
          title: 'Arsenal vs Chelsea',
          subtitle: 'LIVE 2H • 2 - 1 • Premier League',
          type: 'sports',
          badge: 'LIVE',
        ),
        MediaItem(
          id: 'match-2',
          title: 'Real Madrid vs Barcelona',
          subtitle: 'Sắp đá • 21:00 04/12 • La Liga',
          type: 'sports',
          badge: 'NS',
        ),
      ],
      hasNext: false,
    );
  }

  @override
  Future<MediaDetail> getDetail(String pluginId, String id) async {
    return const MediaDetail(
      id: 'match-1',
      title: 'Arsenal vs Chelsea',
      description: 'Round 15 • 20:00 04/12 • 2H',
      servers: [
        EpisodeServer(
          name: 'Trực tiếp HLS',
          episodes: [
            Episode(id: 'match-1::stream1', name: 'BLV MeoMeo'),
            Episode(id: 'match-1::stream2', name: 'BLV Lá Chanh'),
          ],
        ),
      ],
    );
  }

  @override
  Future<StreamResult> getStream(String pluginId, String episodeId) async {
    return const StreamResult(
      streams: [
        StreamSource(
          url: 'https://playback.livetl005.com/live/stream1.m3u8',
          quality: 'BLV MeoMeo',
        ),
      ],
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('SourceRepo parses type=sports cleanly', () {
    final repo = SourceRepo.fromJson(const {
      'schemaVersion': 1,
      'repoId': 'sports-repo',
      'repoName': 'Sports',
      'plugins': [
        {
          'id': 'gavangtv',
          'name': 'Gà Vàng TV',
          'type': 'sports',
          'version': '1.0.2',
          'entryUrl': 'https://example.com/gavangtv.js',
        },
      ],
    });
    expect(repo.plugins.single.type, PluginType.sports);
  });

  testWidgets('HomeScreen renders SportsMatchesView for type=sports plugin', (
    tester,
  ) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = _FakeSportsPluginRepository();
    const sportsPlugin = PluginsCacheData(
      repoUrl: 'https://example.com/repo.json',
      pluginId: 'gavangtv-sports',
      name: 'Gà Vàng TV',
      type: 'sports',
      format: 'js',
      version: '1.0.2',
      entryUrl: 'https://example.com/gavangtv.js',
      scriptPayload: '',
      defaultConfigJson: '{}',
      enabled: true,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          dioProvider.overrideWithValue(Dio()),
          pluginRepositoryProvider.overrideWithValue(repo),
          enabledPluginsProvider.overrideWith((ref, _) async => [sportsPlugin]),
          activePluginIdProvider.overrideWith((ref) => 'gavangtv-sports'),
        ],
        child: const MaterialApp(home: HomeScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('sports-match-match-1')), findsOneWidget);
    expect(find.byKey(const Key('sports-match-match-2')), findsOneWidget);
    expect(find.text('Arsenal'), findsOneWidget);
    expect(find.text('Chelsea'), findsOneWidget);
    expect(find.text('2 - 1'), findsOneWidget);
    expect(find.text('LIVE 2H'), findsOneWidget);
    expect(find.byKey(const Key('sports-category-all')), findsOneWidget);
    expect(find.byKey(const Key('sports-category-live')), findsOneWidget);
  });

  testWidgets('SportsDetailScreen displays teams and BLV commentator rooms', (
    tester,
  ) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = _FakeSportsPluginRepository();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          pluginRepositoryProvider.overrideWithValue(repo),
        ],
        child: const MaterialApp(
          home: SportsDetailScreen(
            pluginId: 'gavangtv-sports',
            itemId: 'match-1',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Arsenal'), findsOneWidget);
    expect(find.text('Chelsea'), findsOneWidget);
    expect(find.text('BLV MeoMeo'), findsOneWidget);
    expect(find.text('BLV Lá Chanh'), findsOneWidget);
  });
}
