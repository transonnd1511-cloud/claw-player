import 'package:claw_media/app/providers.dart';
import 'package:claw_media/app/router.dart';
import 'package:claw_media/core/plugin_engine/plugin_repository.dart';
import 'package:claw_media/core/storage/app_database.dart';
import 'package:claw_media/features/iptv/iptv_screen.dart';
import 'package:claw_media/features/movie/movie_detail_screen.dart';
import 'package:claw_media/features/player/video_player_screen.dart';
import 'package:claw_media/shared/models/media_models.dart';
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart' as mk;

class _FakePluginRepository implements PluginRepository {
  Future<MediaDetail> Function(String pluginId, String id)? onGetDetail;
  Future<StreamResult> Function(String pluginId, String episodeId)? onGetStream;
  Future<List<IptvChannel>> Function(String pluginId)? onGetChannels;

  @override
  Future<MediaDetail> getDetail(String pluginId, String id) {
    if (onGetDetail != null) {
      return onGetDetail!(pluginId, id);
    }
    throw UnimplementedError('getDetail not stubbed');
  }

  @override
  Future<StreamResult> getStream(String pluginId, String episodeId) {
    if (onGetStream != null) {
      return onGetStream!(pluginId, episodeId);
    }
    throw UnimplementedError('getStream not stubbed');
  }

  @override
  Future<List<IptvChannel>> getChannels(String pluginId) {
    if (onGetChannels != null) {
      return onGetChannels!(pluginId);
    }
    throw UnimplementedError('getChannels not stubbed');
  }

  @override
  Future<ChapterContent> getChapter(String pluginId, String chapterId) {
    throw UnimplementedError('getChapter not stubbed');
  }

  @override
  Future<PagedMediaResult> getHome(
    String pluginId, {
    int page = 1,
    String? categoryId,
  }) {
    throw UnimplementedError('getHome not stubbed');
  }

  @override
  Future<List<MediaCategory>> getCategories(String pluginId) async => const [];

  @override
  Future<List<MediaSection>> getHomeSections(String pluginId) async =>
      const [];

  @override
  Future<PagedMediaResult> search(
    String pluginId,
    String query, {
    int page = 1,
  }) {
    throw UnimplementedError('search not stubbed');
  }
}

class _FakePlatformPlayer extends mk.PlatformPlayer {
  _FakePlatformPlayer() : super(configuration: const mk.PlayerConfiguration());

  final List<mk.Media> openedMedia = [];
  final List<Duration> seeks = [];
  final List<mk.SubtitleTrack> subtitleTracks = [];
  bool playing = false;

  @override
  Future<void> open(mk.Playable playable, {bool play = true}) async {
    if (playable is mk.Media) {
      openedMedia.add(playable);
    }
    playing = play;
    state = state.copyWith(
      playing: play,
      duration: const Duration(minutes: 10),
    );
    playingController.add(play);
    durationController.add(const Duration(minutes: 10));
  }

  @override
  Future<void> playOrPause() async {
    playing = !playing;
    state = state.copyWith(playing: playing);
    playingController.add(playing);
  }

  @override
  Future<void> seek(Duration duration) async {
    seeks.add(duration);
    state = state.copyWith(position: duration);
    positionController.add(duration);
  }

  @override
  Future<void> setSubtitleTrack(mk.SubtitleTrack track) async {
    subtitleTracks.add(track);
  }
}

void main() {
  late AppDatabase db;
  late _FakePluginRepository fakeRepo;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    fakeRepo = _FakePluginRepository();
  });

  tearDown(() async {
    await db.close();
  });

  Widget buildScope(Widget child) {
    return ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        pluginRepositoryProvider.overrideWithValue(fakeRepo),
      ],
      child: MaterialApp(home: child),
    );
  }

  group('MovieDetailScreen', () {
    testWidgets('renders servers, switches episodes, and toggles favorite', (
      tester,
    ) async {
      fakeRepo.onGetDetail = (pluginId, itemId) async {
        expect(pluginId, 'movie-plugin');
        expect(itemId, 'movie-1');
        return const MediaDetail(
          id: 'movie-1',
          title: 'Star Odyssey',
          description: 'An epic sci-fi adventure across galaxies.',
          tags: ['Sci-Fi', 'Action'],
          servers: [
            EpisodeServer(
              name: 'Server VIP',
              episodes: [
                Episode(id: 'ep-1', name: 'Episode 1'),
                Episode(id: 'ep-2', name: 'Episode 2'),
              ],
            ),
            EpisodeServer(
              name: 'Server Backup',
              episodes: [
                Episode(id: 'ep-b1', name: 'Backup Ep 1'),
              ],
            ),
          ],
        );
      };

      await tester.pumpWidget(
        buildScope(
          const MovieDetailScreen(
            pluginId: 'movie-plugin',
            itemId: 'movie-1',
            title: 'Star Odyssey',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Star Odyssey'), findsWidgets);
      expect(
        find.text('An epic sci-fi adventure across galaxies.'),
        findsOneWidget,
      );
      expect(find.text('Sci-Fi'), findsOneWidget);
      expect(find.text('Action'), findsOneWidget);

      // Server tabs and first server episodes are visible.
      expect(find.text('Server VIP'), findsOneWidget);
      expect(find.text('Server Backup'), findsOneWidget);
      expect(find.text('Episode 1'), findsOneWidget);
      expect(find.text('Episode 2'), findsOneWidget);
      expect(find.text('Backup Ep 1'), findsNothing);

      // Switch to second server.
      await tester.tap(find.text('Server Backup'));
      await tester.pumpAndSettle();
      expect(find.text('Backup Ep 1'), findsOneWidget);
      expect(find.text('Episode 1'), findsNothing);

      // Toggle favorite and verify AppDatabase persistence.
      expect(await db.isFavorite('movie-plugin', 'movie-1'), isFalse);
      expect(find.byIcon(Icons.favorite_border), findsOneWidget);
      await tester.tap(find.byKey(const Key('movie-favorite-button')));
      await tester.pumpAndSettle();

      expect(await db.isFavorite('movie-plugin', 'movie-1'), isTrue);
      expect(find.byIcon(Icons.favorite), findsOneWidget);

      // Toggle favorite off again.
      await tester.tap(find.byKey(const Key('movie-favorite-button')));
      await tester.pumpAndSettle();

      expect(await db.isFavorite('movie-plugin', 'movie-1'), isFalse);
      expect(find.byIcon(Icons.favorite_border), findsOneWidget);
    });

    testWidgets('renders rating chip with optional ratingSource when positive', (
      tester,
    ) async {
      fakeRepo.onGetDetail = (pluginId, itemId) async {
        return const MediaDetail(
          id: 'movie-rated',
          title: 'Rated Movie',
          rating: 8.4,
          ratingSource: 'TMDB',
        );
      };

      await tester.pumpWidget(
        buildScope(
          const MovieDetailScreen(
            pluginId: 'movie-plugin',
            itemId: 'movie-rated',
          ),
        ),
      );
      await tester.pumpAndSettle();

      final starIcon = tester.widget<Icon>(find.byIcon(Icons.star));
      expect(starIcon.color, Colors.amber);
      expect(find.text('8.4 (TMDB)'), findsOneWidget);
    });

    testWidgets('shows error state with Retry and Open in Playground and retries', (
      tester,
    ) async {
      var attempt = 0;
      fakeRepo.onGetDetail = (pluginId, itemId) async {
        attempt++;
        if (attempt == 1) {
          throw const PluginExecutionException(
            'movie-plugin',
            'getDetail',
            'Upstream timeout',
          );
        }
        return const MediaDetail(
          id: 'movie-2',
          title: 'Recovered Film',
          servers: [
            EpisodeServer(
              name: 'Default',
              episodes: [Episode(id: 'ep-10', name: 'Ep 10')],
            ),
          ],
        );
      };

      await tester.pumpWidget(
        buildScope(
          const MovieDetailScreen(
            pluginId: 'movie-plugin',
            itemId: 'movie-2',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Upstream timeout'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('Open in Playground'), findsOneWidget);

      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(attempt, 2);
      expect(find.text('Recovered Film'), findsWidgets);
      expect(find.text('Ep 10'), findsOneWidget);
    });

    testWidgets('tapping episode resolves stream, saves history, and opens player', (
      tester,
    ) async {
      fakeRepo.onGetDetail = (_, _) async => const MediaDetail(
            id: 'movie-3',
            title: 'Cyber Runner',
            servers: [
              EpisodeServer(
                name: 'Main',
                episodes: [Episode(id: 'ep-99', name: 'Pilot')],
              ),
            ],
          );
      fakeRepo.onGetStream = (pluginId, episodeId) async {
        expect(pluginId, 'movie-plugin');
        expect(episodeId, 'ep-99');
        return const StreamResult(
          streams: [
            StreamSource(
              url: 'https://cdn.example.com/pilot.m3u8',
              quality: '1080p',
              subtitles: [
                SubtitleTrack(
                  url: 'https://cdn.example.com/en.vtt',
                  label: 'English',
                  lang: 'en',
                ),
              ],
            ),
          ],
        );
      };

      await tester.pumpWidget(
        buildScope(
          const MovieDetailScreen(
            pluginId: 'movie-plugin',
            itemId: 'movie-3',
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Pilot'));
      await tester.pumpAndSettle();

      final history = await db.getHistory(type: 'movie');
      expect(history, hasLength(1));
      expect(history.single.itemId, 'movie-3');
      expect(history.single.lastEpisodeOrChapterId, 'ep-99');
      expect(history.single.lastEpisodeOrChapterName, 'Pilot');
      expect(find.byType(VideoPlayerScreen), findsOneWidget);
    });

    testWidgets(
      'shows episode range chips (1–50, 51–60) when >50 episodes exist, switches ranges, and resets on server change',
      (tester) async {
        final sixtyEpisodes = List.generate(
          60,
          (i) => Episode(id: 'ep-${i + 1}', name: 'Ep ${i + 1}'),
        );

        fakeRepo.onGetDetail = (_, _) async => MediaDetail(
              id: 'movie-long',
              title: 'Long Running Series',
              servers: [
                EpisodeServer(
                  name: 'Server Main',
                  episodes: sixtyEpisodes,
                ),
                const EpisodeServer(
                  name: 'Server Alt',
                  episodes: [
                    Episode(id: 'alt-1', name: 'Alt Ep 1'),
                  ],
                ),
              ],
            );

        await tester.pumpWidget(
          buildScope(
            const MovieDetailScreen(
              pluginId: 'movie-plugin',
              itemId: 'movie-long',
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Episodes (60)'), findsOneWidget);
        expect(find.byKey(const Key('movie-episode-range-0')), findsOneWidget);
        expect(find.byKey(const Key('movie-episode-range-1')), findsOneWidget);
        expect(find.text('1\u201350'), findsOneWidget);
        expect(find.text('51\u201360'), findsOneWidget);

        expect(find.text('Ep 1'), findsOneWidget);
        expect(find.text('Ep 51'), findsNothing);

        await tester.ensureVisible(
          find.byKey(const Key('movie-episode-range-1')),
        );
        await tester.tap(find.byKey(const Key('movie-episode-range-1')));
        await tester.pumpAndSettle();

        expect(find.text('Ep 51'), findsOneWidget);
        expect(find.text('Ep 60'), findsOneWidget);
        expect(find.text('Ep 1'), findsNothing);

        // Switching servers resets selected range back to 0.
        await tester.ensureVisible(find.text('Server Alt'));
        await tester.tap(find.text('Server Alt'));
        await tester.pumpAndSettle();
        expect(find.text('Alt Ep 1'), findsOneWidget);
        expect(find.byKey(const Key('movie-episode-range-0')), findsNothing);

        await tester.tap(find.text('Server Main'));
        await tester.pumpAndSettle();
        expect(find.text('Ep 1'), findsOneWidget);
        expect(find.text('Ep 51'), findsNothing);
      },
    );
  });

  group('IptvScreen', () {
    testWidgets('loads channels, filters by group/search, and opens player', (
      tester,
    ) async {
      fakeRepo.onGetChannels = (pluginId) async {
        expect(pluginId, 'iptv-plugin');
        return const [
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
      };

      await tester.pumpWidget(
        buildScope(const IptvScreen(pluginId: 'iptv-plugin')),
      );
      await tester.pumpAndSettle();

      expect(find.text('All'), findsOneWidget);
      expect(find.text('News'), findsWidgets);
      expect(find.text('Sports'), findsWidgets);
      expect(find.text('Global News 24'), findsOneWidget);
      expect(find.text('Premier Sports HD'), findsOneWidget);
      expect(find.text('City News Live'), findsOneWidget);

      // Filter by Sports group.
      await tester.tap(find.widgetWithText(ChoiceChip, 'Sports'));
      await tester.pumpAndSettle();

      expect(find.text('Premier Sports HD'), findsOneWidget);
      expect(find.text('Global News 24'), findsNothing);
      expect(find.text('City News Live'), findsNothing);

      // Switch to News group and search by text.
      await tester.tap(find.widgetWithText(ChoiceChip, 'News'));
      await tester.pumpAndSettle();

      expect(find.text('Global News 24'), findsOneWidget);
      expect(find.text('City News Live'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'City');
      await tester.pumpAndSettle();

      expect(find.text('City News Live'), findsOneWidget);
      expect(find.text('Global News 24'), findsNothing);

      // Tapping channel launches VideoPlayerScreen.
      await tester.tap(find.text('City News Live'));
      await tester.pumpAndSettle();
      expect(find.byType(VideoPlayerScreen), findsOneWidget);
    });
  });

  group('VideoPlayerScreen TV D-Pad OSD & media_kit integration', () {
    testWidgets('opens Media with headers, loads subtitle, seeks, and saves history on dispose', (
      tester,
    ) async {
      final fakePlatform = _FakePlatformPlayer();

      await tester.pumpWidget(
        buildScope(
          VideoPlayerScreen(
            title: 'Test Movie',
            pluginId: 'movie-plugin',
            itemId: 'item-42',
            episodeId: 'ep-5',
            episodeName: 'Episode 5',
            initialPositionSeconds: 30,
            streams: const [
              StreamSource(
                url: 'https://cdn.example.com/1080p.m3u8',
                quality: '1080p',
                headers: {'Referer': 'https://player.example.com'},
                subtitles: [
                  SubtitleTrack(
                    url: 'https://cdn.example.com/en.vtt',
                    label: 'English',
                    lang: 'en',
                  ),
                ],
              ),
              StreamSource(
                url: 'https://cdn.example.com/720p.m3u8',
                quality: '720p',
              ),
            ],
            playerFactory: () => mk.Player(platformPlayer: fakePlatform),
            videoControllerFactory: (_) => null,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(fakePlatform.openedMedia, hasLength(1));
      expect(
        fakePlatform.openedMedia.first.uri,
        'https://cdn.example.com/1080p.m3u8',
      );
      expect(
        fakePlatform.openedMedia.first.httpHeaders,
        {'Referer': 'https://player.example.com'},
      );
      expect(fakePlatform.subtitleTracks, hasLength(1));
      expect(
        fakePlatform.subtitleTracks.first.id,
        'https://cdn.example.com/en.vtt',
      );

      // ArrowRight seeks +10s (30 -> 40), ArrowLeft seeks -10s (40 -> 30).
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(fakePlatform.seeks.last, const Duration(seconds: 40));

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump(const Duration(milliseconds: 250));
      expect(fakePlatform.seeks.last, const Duration(seconds: 30));

      // Enter toggles OSD overlay off (fades out), Select toggles it back on.
      expect(find.byKey(const Key('player-osd-overlay')), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('player-osd-overlay')), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('player-osd-overlay')), findsOneWidget);

      // Quality selector switches stream.
      await tester.tap(find.byIcon(Icons.high_quality));
      await tester.pumpAndSettle();
      await tester.tap(find.text('720p'));
      await tester.pumpAndSettle();
      expect(
        fakePlatform.openedMedia.last.uri,
        'https://cdn.example.com/720p.m3u8',
      );

      // Switch back to 1080p and toggle subtitle off via Subtitle selector.
      await tester.tap(find.byIcon(Icons.high_quality));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(SimpleDialogOption, '1080p'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('player-cc-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(SimpleDialogOption, 'Off'));
      await tester.pumpAndSettle();
      expect(fakePlatform.subtitleTracks.last.id, 'no');

      // Unmount triggers dispose history save.
      await tester.pumpWidget(buildScope(const SizedBox.shrink()));
      await tester.pumpAndSettle();

      final history = await db.getHistory(type: 'movie');
      expect(history, hasLength(1));
      expect(history.single.itemId, 'item-42');
      expect(history.single.lastEpisodeOrChapterId, 'ep-5');
    });

    testWidgets('switches IPTV channels with ArrowUp and ArrowDown', (
      tester,
    ) async {
      final fakePlatform = _FakePlatformPlayer();

      await tester.pumpWidget(
        buildScope(
          VideoPlayerScreen(
            title: 'Channel 1',
            channels: const [
              IptvChannel(
                id: 'ch-1',
                name: 'Channel 1',
                group: 'News',
                streamUrl: 'https://iptv.example.com/1.m3u8',
              ),
              IptvChannel(
                id: 'ch-2',
                name: 'Channel 2',
                group: 'Sports',
                streamUrl: 'https://iptv.example.com/2.m3u8',
              ),
            ],
            playerFactory: () => mk.Player(platformPlayer: fakePlatform),
            videoControllerFactory: (_) => null,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(fakePlatform.openedMedia.last.uri, 'https://iptv.example.com/1.m3u8');

      // Hide OSD so ArrowDown switches channel instead of focusing OSD bar.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(fakePlatform.openedMedia.last.uri, 'https://iptv.example.com/2.m3u8');

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(fakePlatform.openedMedia.last.uri, 'https://iptv.example.com/1.m3u8');
    });
  });

  group('Router wiring', () {
    testWidgets('routes /movie/:pluginId/:itemId and /iptv/:pluginId to real screens', (
      tester,
    ) async {
      fakeRepo.onGetDetail = (_, _) async => const MediaDetail(
            id: 'm1',
            title: 'Routed Movie',
          );
      fakeRepo.onGetChannels = (_) async => const [
            IptvChannel(
              id: 'c1',
              name: 'Routed Channel',
              group: 'General',
              streamUrl: 'https://iptv.example.com/routed.m3u8',
            ),
          ];

      final movieRouter = createAppRouter(
        initialLocation: '/movie/movie-plugin/m1',
      );
      addTearDown(movieRouter.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            pluginRepositoryProvider.overrideWithValue(fakeRepo),
          ],
          child: MaterialApp.router(routerConfig: movieRouter),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(MovieDetailScreen), findsOneWidget);
      expect(find.text('Routed Movie'), findsWidgets);

      movieRouter.go('/iptv/iptv-plugin');
      await tester.pumpAndSettle();

      expect(find.byType(IptvScreen), findsOneWidget);
      expect(find.text('Routed Channel'), findsOneWidget);
    });

    testWidgets(
      'MovieDetailScreen auto-selects episode range from history and filters via quick search',
      (tester) async {
        final episodes = [
          for (var i = 1; i <= 120; i++) Episode(id: 'ep-$i', name: 'Tập $i'),
        ];
        await db.upsertHistory(
          pluginId: 'movie-plugin',
          itemId: 'long-series',
          type: 'movie',
          title: 'Long Series',
          lastEpisodeOrChapterId: 'ep-75',
          lastEpisodeOrChapterName: 'Tập 75',
          positionSeconds: 120,
        );
        fakeRepo.onGetDetail = (_, _) async => MediaDetail(
              id: 'long-series',
              title: 'Long Series',
              servers: [EpisodeServer(name: 'VIP', episodes: episodes)],
            );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              pluginRepositoryProvider.overrideWithValue(fakeRepo),
            ],
            child: const MaterialApp(
              home: MovieDetailScreen(
                pluginId: 'movie-plugin',
                itemId: 'long-series',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final range1 = tester.widget<ChoiceChip>(
          find.byKey(const Key('movie-episode-range-1')),
        );
        expect(range1.selected, isTrue);
        expect(find.text('Tập 51'), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('movie-episode-search')),
          '115',
        );
        await tester.pumpAndSettle();

        expect(find.text('Tập 115'), findsOneWidget);
        expect(find.text('Tập 75'), findsNothing);
      },
    );

    testWidgets(
      'MovieDetailScreen resumes across servers and makes Last chip tappable',
      (tester) async {
        await db.upsertHistory(
          pluginId: 'movie-plugin',
          itemId: 'multi-server-movie',
          type: 'movie',
          title: 'Multi Server Movie',
          lastEpisodeOrChapterId: 'srv2-ep2',
          lastEpisodeOrChapterName: 'Tập 2',
          positionSeconds: 45,
        );

        fakeRepo.onGetDetail = (_, _) async => const MediaDetail(
              id: 'multi-server-movie',
              title: 'Multi Server Movie',
              servers: [
                EpisodeServer(
                  name: 'Server 1',
                  episodes: [
                    Episode(id: 'srv1-ep1', name: 'Tập 1'),
                  ],
                ),
                EpisodeServer(
                  name: 'Server 2',
                  episodes: [
                    Episode(id: 'srv2-ep2', name: 'Tập 2'),
                  ],
                ),
              ],
            );
        String? requestedEpisodeId;
        fakeRepo.onGetStream = (_, episodeId) async {
          requestedEpisodeId = episodeId;
          return const StreamResult(
            streams: [StreamSource(url: 'https://example.com/v.m3u8')],
          );
        };

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              pluginRepositoryProvider.overrideWithValue(fakeRepo),
            ],
            child: const MaterialApp(
              home: MovieDetailScreen(
                pluginId: 'movie-plugin',
                itemId: 'multi-server-movie',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Tiếp tục • Tập 2'), findsOneWidget);
        expect(find.byKey(const Key('movie-resume-chip')), findsOneWidget);

        await tester.tap(find.byKey(const Key('movie-resume-chip')));
        await tester.pump();

        expect(requestedEpisodeId, 'srv2-ep2');
      },
    );

    testWidgets(
      'MovieDetailScreen queries fresh SQLite history on play and matches leading-zero episode names',
      (tester) async {
        await db.upsertHistory(
          pluginId: 'movie-plugin',
          itemId: 'fresh-resume-movie',
          type: 'movie',
          title: 'Fresh Resume Movie',
          lastEpisodeOrChapterId: 'other-srv-ep02',
          lastEpisodeOrChapterName: 'Tập 02',
          positionSeconds: 15,
        );

        fakeRepo.onGetDetail = (_, _) async => const MediaDetail(
              id: 'fresh-resume-movie',
              title: 'Fresh Resume Movie',
              servers: [
                EpisodeServer(
                  name: 'VIP',
                  episodes: [
                    Episode(id: 'vip-ep1', name: 'Tập 1'),
                    Episode(id: 'vip-ep2', name: 'Tập 2'),
                  ],
                ),
              ],
            );
        fakeRepo.onGetStream = (_, _) async => const StreamResult(
              streams: [StreamSource(url: 'https://example.com/ep2.m3u8')],
            );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              pluginRepositoryProvider.overrideWithValue(fakeRepo),
            ],
            child: const MaterialApp(
              home: MovieDetailScreen(
                pluginId: 'movie-plugin',
                itemId: 'fresh-resume-movie',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Leading-zero saved name ("Tập 02") matches "Tập 2".
        expect(find.text('Tiếp tục • Tập 2'), findsOneWidget);

        // Simulate VideoPlayerScreen writing a newer resume position (340s) to SQLite
        // after MovieDetailScreen already cached 15s in memory.
        await db.upsertHistory(
          pluginId: 'movie-plugin',
          itemId: 'fresh-resume-movie',
          type: 'movie',
          title: 'Fresh Resume Movie',
          lastEpisodeOrChapterId: 'vip-ep2',
          lastEpisodeOrChapterName: 'Tập 2',
          positionSeconds: 340,
        );

        await tester.tap(find.text('Tiếp tục • Tập 2'));
        await tester.pumpAndSettle();

        final updatedHistory = await db.getHistory();
        expect(updatedHistory.single.positionSeconds, 340);
        final playerWidget = tester.widget<VideoPlayerScreen>(
          find.byType(VideoPlayerScreen),
        );
        expect(playerWidget.initialPositionSeconds, 340);
      },
    );
  });
}
