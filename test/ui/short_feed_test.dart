import 'package:claw_media/app/providers.dart';
import 'package:claw_media/core/plugin_engine/plugin_repository.dart';
import 'package:claw_media/core/repo_manager/source_group_catalog.dart';
import 'package:claw_media/core/repo_manager/source_repo_model.dart';
import 'package:claw_media/core/storage/app_database.dart';
import 'package:claw_media/features/home/home_screen.dart';
import 'package:claw_media/features/short/short_feed_view.dart';
import 'package:claw_media/shared/models/media_models.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart' as mk;

class _FakeShortPluginRepository implements PluginRepository {
  final List<String> streamRequests = [];

  @override
  Future<List<MediaCategory>> getCategories(String pluginId) async => const [
        MediaCategory(id: 'latest', name: 'Mới nhất'),
        MediaCategory(id: 'clip-sex-hot', name: 'Clip hot'),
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
          id: 'video/101/clip-1',
          title: 'Clip ngắn 1',
          type: 'movie',
        ),
        MediaItem(
          id: 'video/102/clip-2',
          title: 'Clip ngắn 2',
          type: 'movie',
        ),
      ],
      hasNext: false,
    );
  }

  @override
  Future<StreamResult> getStream(String pluginId, String episodeId) async {
    streamRequests.add(episodeId);
    return StreamResult(
      streams: [
        StreamSource(
          url: 'https://cdn.example.com/$episodeId.mp4',
          quality: '720p',
          headers: const {'Referer': 'https://xnhauvn.com/'},
        ),
      ],
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePlatformPlayer extends mk.PlatformPlayer {
  _FakePlatformPlayer() : super(configuration: const mk.PlayerConfiguration());

  final List<mk.Media> openedMedia = [];

  @override
  Future<void> open(mk.Playable playable, {bool play = true}) async {
    if (playable is mk.Media) {
      openedMedia.add(playable);
    }
    state = state.copyWith(
      playing: play,
      duration: const Duration(minutes: 2),
    );
    playingController.add(play);
    durationController.add(const Duration(minutes: 2));
    completedController.add(false);
  }

  @override
  Future<void> play() async {
    state = state.copyWith(playing: true);
    playingController.add(true);
  }

  @override
  Future<void> pause() async {
    state = state.copyWith(playing: false);
    playingController.add(false);
  }

  @override
  Future<void> stop() async {
    state = state.copyWith(playing: false);
    playingController.add(false);
  }

  @override
  Future<void> setVolume(double volume) async {
    state = state.copyWith(volume: volume);
    volumeController.add(volume);
  }

  @override
  Future<void> seek(Duration duration) async {
    state = state.copyWith(position: duration);
    positionController.add(duration);
  }
}

void main() {
  test('SourceRepo parses type=short cleanly', () {
    final repo = SourceRepo.fromJson(const {
      'schemaVersion': 1,
      'repoId': 'claw-extended-sources',
      'repoName': 'Claw Extended Sources',
      'isExtended': true,
      'plugins': [
        {
          'id': 'xnhau-short',
          'name': 'xNhau Shorts',
          'type': 'short',
          'version': '1.0.0',
          'isExtended': true,
          'entryUrl': 'https://example.com/xnhau_plugin.js',
        },
      ],
    });
    expect(repo.plugins.single.type, PluginType.short);
    expect(repo.plugins.single.isExtended, isTrue);
  });

  testWidgets('ShortFeedView loads feed, plays first video, and swipes to next',
      (tester) async {
    final repo = _FakeShortPluginRepository();
    final platformPlayer = _FakePlatformPlayer();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          pluginRepositoryProvider.overrideWithValue(repo),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: ShortFeedView(
              pluginId: 'xnhau-short',
              pluginName: 'xNhau Shorts',
              playerFactory: () => mk.Player(platformPlayer: platformPlayer),
              videoControllerFactory: (_) => null,
            ),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Clip ngắn 1'), findsOneWidget);
    expect(find.byKey(const Key('short-feed-category-chip')), findsOneWidget);
    expect(platformPlayer.openedMedia.length, 1);
    expect(
      platformPlayer.openedMedia.first.uri,
      'https://cdn.example.com/video/101/clip-1.mp4',
    );
    expect(repo.streamRequests, contains('video/102/clip-2'));

    await tester.fling(
      find.byKey(const Key('short-feed-pageview')),
      const Offset(0, -400),
      1000,
    );
    await tester.pumpAndSettle();

    expect(find.text('Clip ngắn 2'), findsOneWidget);
    expect(platformPlayer.openedMedia.length, 2);
    expect(
      platformPlayer.openedMedia.last.uri,
      'https://cdn.example.com/video/102/clip-2.mp4',
    );

    // Tap prev button to return to first video
    await tester.tap(find.byKey(const Key('short-feed-prev-button')));
    await tester.pumpAndSettle();
    expect(find.text('Clip ngắn 1'), findsOneWidget);

    // Press ArrowDown key to advance to second video
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(find.text('Clip ngắn 2'), findsOneWidget);
  });

  testWidgets(
      'HomeScreen shows TikTok feed button for extended movie plugins',
      (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = _FakeShortPluginRepository();

    const extendedMoviePlugin = PluginsCacheData(
      repoUrl: 'https://example.com/repo2.json',
      pluginId: 'xnhau',
      name: 'xNhau',
      type: 'movie',
      format: 'js',
      version: '1.0.0',
      entryUrl: 'https://example.com/xnhau_plugin.js',
      scriptPayload: '',
      defaultConfigJson: '{}',
      enabled: true,
    );

    final catalog = SourceGroupCatalog.fromRepositories([
      const Repository(
        url: 'https://example.com/repo2.json',
        repoId: 'claw-extended-sources',
        repoName: 'Claw Extended Sources',
        rawManifestJson:
            '{"schemaVersion":1,"repoId":"claw-extended-sources","repoName":"Claw Extended Sources","isExtended":true,"plugins":[{"id":"xnhau","name":"xNhau","type":"movie","version":"1.0.0","isExtended":true,"entryUrl":"https://example.com/xnhau_plugin.js"}]}',
        enabled: true,
      ),
    ]);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          dioProvider.overrideWithValue(Dio()),
          pluginRepositoryProvider.overrideWithValue(repo),
          sourceGroupCatalogProvider.overrideWithValue(catalog),
          enabledPluginsProvider.overrideWith(
            (ref, _) async => [extendedMoviePlugin],
          ),
          activePluginIdProvider.overrideWith((ref) => 'xnhau'),
          appUpdateCheckProvider.overrideWith((ref) async => null),
        ],
        child: const MaterialApp(home: HomeScreen()),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.byKey(const Key('open-short-feed-button')), findsOneWidget);
  });
}
