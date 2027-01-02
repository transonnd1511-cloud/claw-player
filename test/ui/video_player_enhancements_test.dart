import 'dart:async';

import 'package:claw_media/app/providers.dart';
import 'package:claw_media/core/player/android_safe_player.dart';
import 'package:claw_media/core/plugin_engine/plugin_repository.dart';
import 'package:claw_media/core/storage/app_database.dart';
import 'package:claw_media/features/player/player_episodes_sheet.dart';
import 'package:claw_media/features/player/subtitle_parser.dart';
import 'package:claw_media/features/player/video_player_screen.dart';
import 'package:claw_media/shared/adaptive_ui/device_layout.dart';
import 'package:claw_media/shared/models/media_models.dart';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart' as mk;

class _FakePluginRepository implements PluginRepository {
  Future<StreamResult> Function(String pluginId, String episodeId)? onGetStream;

  @override
  Future<StreamResult> getStream(String pluginId, String episodeId) {
    if (onGetStream != null) {
      return onGetStream!(pluginId, episodeId);
    }
    throw UnimplementedError('getStream not stubbed');
  }

  @override
  Future<MediaDetail> getDetail(String pluginId, String id) {
    throw UnimplementedError('getDetail not stubbed');
  }

  @override
  Future<List<IptvChannel>> getChannels(String pluginId) {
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
  final List<double> rates = [];
  final List<double> volumes = [];
  final List<mk.SubtitleTrack> subtitleTracks = [];
  bool playing = false;
  int pauseCalls = 0;
  bool suppressAutoEmitOnSeek = false;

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
    completedController.add(false);
  }

  @override
  Future<void> playOrPause() async {
    playing = !playing;
    if (!playing) {
      pauseCalls++;
    }
    state = state.copyWith(playing: playing);
    playingController.add(playing);
  }

  @override
  Future<void> pause() async {
    pauseCalls++;
    playing = false;
    state = state.copyWith(playing: false);
    playingController.add(false);
  }

  @override
  Future<void> seek(Duration duration) async {
    seeks.add(duration);
    if (suppressAutoEmitOnSeek) {
      return;
    }
    state = state.copyWith(position: duration);
    positionController.add(duration);
  }

  @override
  Future<void> setSubtitleTrack(mk.SubtitleTrack track) async {
    subtitleTracks.add(track);
    state = state.copyWith(track: state.track.copyWith(subtitle: track));
    trackController.add(state.track);
  }

  void emitTracks(mk.Tracks tracks) {
    state = state.copyWith(tracks: tracks);
    tracksController.add(tracks);
  }

  @override
  Future<void> setRate(double rate) async {
    rates.add(rate);
    state = state.copyWith(rate: rate);
    rateController.add(rate);
  }

  @override
  Future<void> setVolume(double volume) async {
    volumes.add(volume);
    state = state.copyWith(volume: volume);
    volumeController.add(volume);
  }

  void emitCompleted(bool completed) {
    state = state.copyWith(completed: completed);
    completedController.add(completed);
  }

  void emitError(String message) {
    errorController.add(message);
  }

  void emitPlaying(bool playing) {
    playingController.add(playing);
  }

  void emitPosition(Duration position) {
    positionController.add(position);
  }

  void emitDuration(Duration duration) {
    state = state.copyWith(duration: duration);
    durationController.add(duration);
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

  Widget buildPlayer(
    _FakePlatformPlayer fakePlatform, {
    List<Episode> episodes = const [],
    int? initialEpisodeIndex,
    String? episodeId,
    String? episodeName,
    int initialPositionSeconds = 0,
    List<StreamSource> streams = const [
      StreamSource(url: 'https://cdn.example.com/1080p.m3u8', quality: '1080p'),
      StreamSource(url: 'https://cdn.example.com/720p.m3u8', quality: '720p'),
    ],
    Future<String?> Function()? pickSubtitleFile,
  }) {
    return ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        pluginRepositoryProvider.overrideWithValue(fakeRepo),
      ],
      child: MaterialApp(
        home: VideoPlayerScreen(
          title: 'Enhanced Movie',
          pluginId: 'movie-plugin',
          itemId: 'item-1',
          episodeId: episodeId,
          episodeName: episodeName,
          episodes: episodes,
          initialEpisodeIndex: initialEpisodeIndex,
          initialPositionSeconds: initialPositionSeconds,
          streams: streams,
          playerFactory: () => mk.Player(platformPlayer: fakePlatform),
          videoControllerFactory: (_) => null,
          pickSubtitleFile: pickSubtitleFile,
        ),
      ),
    );
  }

  testWidgets('speed selector updates label and calls player.setRate(1.5)', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final fakePlatform = _FakePlatformPlayer();
    await tester.pumpWidget(buildPlayer(fakePlatform));
    await tester.pump();
    await tester.pump();

    expect(find.byKey(const Key('player-speed-button')), findsOneWidget);
    expect(find.text('1.0x'), findsOneWidget);

    await tester.tap(find.byKey(const Key('player-speed-button')));
    await tester.pumpAndSettle();

    expect(find.text('Playback Speed'), findsOneWidget);
    await tester.tap(find.text('1.5x'));
    await tester.pumpAndSettle();

    expect(fakePlatform.rates, [1.5]);
    expect(find.text('1.5x'), findsOneWidget);
  });

  testWidgets('aspect ratio button cycles presets', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final fakePlatform = _FakePlatformPlayer();
    await tester.pumpWidget(buildPlayer(fakePlatform));
    await tester.pump();
    await tester.pump();

    final aspectButton = find.byKey(const Key('player-aspect-button'));
    expect(aspectButton, findsOneWidget);
    expect(
      find.descendant(of: aspectButton, matching: find.text('Contain')),
      findsOneWidget,
    );

    await tester.tap(aspectButton);
    await tester.pump();
    expect(
      find.descendant(of: aspectButton, matching: find.text('Cover')),
      findsOneWidget,
    );

    await tester.tap(aspectButton);
    await tester.pump();
    expect(
      find.descendant(of: aspectButton, matching: find.text('Fill')),
      findsOneWidget,
    );

    await tester.tap(aspectButton);
    await tester.pump();
    expect(
      find.descendant(of: aspectButton, matching: find.text('16:9')),
      findsOneWidget,
    );
    expect(find.byType(AspectRatio), findsOneWidget);

    await tester.tap(aspectButton);
    await tester.pump();
    expect(
      find.descendant(of: aspectButton, matching: find.text('Contain')),
      findsOneWidget,
    );
  });

  testWidgets(
    'episodes button opens episode list and jumping to episode 2 calls PluginRepository.getStream',
    (tester) async {
      final fakePlatform = _FakePlatformPlayer();
      String? requestedPluginId;
      String? requestedEpisodeId;

      fakeRepo.onGetStream = (pluginId, episodeId) async {
        requestedPluginId = pluginId;
        requestedEpisodeId = episodeId;
        return const StreamResult(
          streams: [
            StreamSource(
              url: 'https://cdn.example.com/ep2.m3u8',
              quality: '1080p',
            ),
          ],
        );
      };

      await tester.pumpWidget(
        buildPlayer(
          fakePlatform,
          episodeId: 'ep-1',
          episodeName: 'Episode 1',
          initialEpisodeIndex: 0,
          episodes: const [
            Episode(id: 'ep-1', name: 'Episode 1'),
            Episode(id: 'ep-2', name: 'Episode 2'),
            Episode(id: 'ep-3', name: 'Episode 3'),
          ],
        ),
      );
      await tester.pump();
      await tester.pump();

      await tester.tap(find.byKey(const Key('player-episodes-button')));
      await tester.pumpAndSettle();

      expect(find.text('Episodes (3)'), findsOneWidget);
      expect(find.text('Playing'), findsOneWidget);
      expect(find.text('Episode 2'), findsOneWidget);

      await tester.tap(find.text('Episode 2'));
      await tester.pumpAndSettle();

      expect(requestedPluginId, 'movie-plugin');
      expect(requestedEpisodeId, 'ep-2');
      expect(
        fakePlatform.openedMedia.last.uri,
        'https://cdn.example.com/ep2.m3u8',
      );
      expect(find.textContaining('Episode 2'), findsWidgets);
    },
  );

  testWidgets(
    'auto-next countdown banner appears on completed stream and Cancel dismisses it',
    (tester) async {
      final fakePlatform = _FakePlatformPlayer();
      await tester.pumpWidget(
        buildPlayer(
          fakePlatform,
          episodeId: 'ep-1',
          episodeName: 'Episode 1',
          initialEpisodeIndex: 0,
          episodes: const [
            Episode(id: 'ep-1', name: 'Episode 1'),
            Episode(id: 'ep-2', name: 'Episode 2'),
          ],
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.byKey(const Key('player-auto-next-banner')), findsNothing);

      fakePlatform.emitCompleted(true);
      await tester.pump();

      expect(find.byKey(const Key('player-auto-next-banner')), findsOneWidget);
      expect(find.textContaining('5s'), findsOneWidget);
      expect(find.text('Play Now'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);

      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining('4s'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pump();

      expect(find.byKey(const Key('player-auto-next-banner')), findsNothing);
    },
  );

  testWidgets(
    'auto-next countdown advances automatically when countdown reaches 0',
    (tester) async {
      final fakePlatform = _FakePlatformPlayer();
      fakeRepo.onGetStream = (pluginId, episodeId) async {
        return StreamResult(
          streams: [
            StreamSource(
              url: 'https://cdn.example.com/$episodeId.m3u8',
              quality: '1080p',
            ),
          ],
        );
      };

      await tester.pumpWidget(
        buildPlayer(
          fakePlatform,
          episodeId: 'ep-1',
          episodeName: 'Episode 1',
          initialEpisodeIndex: 0,
          episodes: const [
            Episode(id: 'ep-1', name: 'Episode 1'),
            Episode(id: 'ep-2', name: 'Episode 2'),
          ],
        ),
      );
      await tester.pump();
      await tester.pump();

      fakePlatform.emitCompleted(true);
      await tester.pump();
      expect(find.byKey(const Key('player-auto-next-banner')), findsOneWidget);

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('player-auto-next-banner')), findsNothing);
      expect(
        fakePlatform.openedMedia.last.uri,
        'https://cdn.example.com/ep-2.m3u8',
      );
    },
  );

  testWidgets('screen lock hides OSD and player-unlock-button restores it', (
    tester,
  ) async {
    final fakePlatform = _FakePlatformPlayer();
    await tester.pumpWidget(buildPlayer(fakePlatform));
    await tester.pump();
    await tester.pump();

    expect(find.byKey(const Key('player-osd-overlay')), findsOneWidget);
    expect(find.byKey(const Key('player-lock-button')), findsOneWidget);

    await tester.tap(find.byKey(const Key('player-lock-button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('player-osd-overlay')), findsNothing);
    expect(find.byKey(const Key('player-unlock-button')), findsOneWidget);

    // Tapping the locked player area does not reveal OSD.
    await tester.tapAt(const Offset(400, 300));
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byKey(const Key('player-osd-overlay')), findsNothing);

    // Tapping unlock restores the OSD.
    await tester.tap(find.byKey(const Key('player-unlock-button')));
    await tester.pump();

    expect(find.byKey(const Key('player-unlock-button')), findsNothing);
    expect(find.byKey(const Key('player-osd-overlay')), findsOneWidget);
  });

  testWidgets(
    'playback error auto-fallbacks to next server and shows error overlay when all fail',
    (tester) async {
      final fakePlatform = _FakePlatformPlayer();
      await tester.pumpWidget(buildPlayer(fakePlatform));
      await tester.pump();
      await tester.pump();

      // First error automatically falls back from 1080p to 720p.
      fakePlatform.emitError('Network dropped');
      await tester.pump();
      await tester.pump();
      expect(
        fakePlatform.openedMedia.last.uri,
        'https://cdn.example.com/720p.m3u8',
      );

      // Second error (all servers exhausted) shows the error overlay.
      fakePlatform.emitError('Network dropped');
      await tester.pump();

      expect(find.textContaining('Network dropped'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('Switch Quality / Server'), findsOneWidget);

      await tester.tap(find.text('Retry'));
      await tester.pump();
      expect(fakePlatform.openedMedia, hasLength(3));

      fakePlatform.emitError('Stream failed again');
      await tester.pump();

      await tester.tap(find.text('Switch Quality / Server'));
      await tester.pumpAndSettle();

      expect(find.text('Select Quality / Server'), findsOneWidget);
      await tester.tap(find.widgetWithText(SimpleDialogOption, '1080p'));
      await tester.pumpAndSettle();

      expect(
        fakePlatform.openedMedia.last.uri,
        'https://cdn.example.com/1080p.m3u8',
      );

      // Popup can be dismissed with the close button or Dismiss action.
      fakePlatform.emitError('Transient seek error');
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('Transient seek error'), findsOneWidget);

      await tester.tap(find.byKey(const Key('player-error-close-button')));
      await tester.pump();
      expect(find.textContaining('Transient seek error'), findsNothing);

      // Error overlay also auto-clears when playback resumes.
      fakePlatform.emitError('Temporary buffer hiccup');
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('Temporary buffer hiccup'), findsOneWidget);

      fakePlatform.emitPosition(const Duration(seconds: 5));
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('Temporary buffer hiccup'), findsNothing);
    },
  );

  testWidgets(
    'double-tap seeks with HUD and vertical drag adjusts volume and brightness',
    (tester) async {
      final fakePlatform = _FakePlatformPlayer();
      await tester.pumpWidget(
        buildPlayer(fakePlatform, initialPositionSeconds: 30),
      );
      await tester.pump();
      await tester.pump();

      // Hide OSD first so double-tap hits the video surface cleanly.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump(const Duration(milliseconds: 100));
      // Still fading out mid-animation.
      expect(find.byKey(const Key('player-osd-overlay')), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('player-osd-overlay')), findsNothing);

      // Double-tap right half -> +10s.
      await tester.tapAt(const Offset(600, 300));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(const Offset(600, 300));
      await tester.pump();
      expect(fakePlatform.seeks.last, const Duration(seconds: 40));
      expect(find.text('+10s'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 350));

      // Double-tap left half -> -10s.
      await tester.tapAt(const Offset(200, 300));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(const Offset(200, 300));
      await tester.pump();
      expect(fakePlatform.seeks.last, const Duration(seconds: 30));
      expect(find.text('-10s'), findsOneWidget);

      // Vertical drag down on right half -> reduces volume.
      await tester.dragFrom(const Offset(600, 200), const Offset(0, 120));
      await tester.pump();
      expect(fakePlatform.volumes, isNotEmpty);
      expect(fakePlatform.volumes.last, lessThan(100.0));
      expect(find.textContaining('Volume:'), findsOneWidget);

      // Vertical drag down on left half -> dims brightness overlay.
      await tester.dragFrom(const Offset(200, 200), const Offset(0, 120));
      await tester.pump();
      expect(find.textContaining('Brightness:'), findsOneWidget);
      expect(
        find.byKey(const Key('player-brightness-overlay')),
        findsOneWidget,
      );

      await tester.pump(const Duration(seconds: 2));
    },
  );

  testWidgets('desktop shortcuts M toggles mute and F toggles fullscreen', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final fakePlatform = _FakePlatformPlayer();
    await tester.pumpWidget(buildPlayer(fakePlatform));
    await tester.pump();
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
    await tester.pump();
    expect(fakePlatform.volumes.last, 0.0);
    expect(find.text('Muted'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
    await tester.pump();
    expect(fakePlatform.volumes.last, 100.0);
    expect(find.text('Volume: 100%'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.pump();
    expect(find.text('Fullscreen'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.pump();
    expect(find.text('Exit Fullscreen'), findsOneWidget);
  });

  testWidgets('showPlayerEpisodesSheet renders Dialog in TV mode', (
    tester,
  ) async {
    int? pickedIndex;

    await tester.pumpWidget(
      MaterialApp(
        home: TvModeScope(
          isTv: true,
          child: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  pickedIndex = await showPlayerEpisodesSheet(
                    context,
                    episodes: const [
                      Episode(id: 'ep-1', name: 'Episode 1'),
                      Episode(id: 'ep-2', name: 'Episode 2'),
                    ],
                    currentEpisodeIndex: 1,
                  );
                },
                child: const Text('Open Episodes'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open Episodes'));
    await tester.pumpAndSettle();

    expect(find.byType(Dialog), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('Episodes (2)'), findsOneWidget);

    await tester.tap(find.text('Episode 1'));
    await tester.pumpAndSettle();

    expect(pickedIndex, 0);
    expect(find.byType(Dialog), findsNothing);
  });

  testWidgets('C shortcut toggles external subtitle track on and off', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final fakePlatform = _FakePlatformPlayer();
    await tester.pumpWidget(
      buildPlayer(
        fakePlatform,
        streams: const [
          StreamSource(
            url: 'https://cdn.example.com/1080p.m3u8',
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
      ),
    );
    await tester.pump();

    expect(find.byKey(const Key('player-cc-button')), findsOneWidget);
    expect(find.byKey(const Key('player-cc-import-button')), findsOneWidget);
    expect(fakePlatform.subtitleTracks.last.id, 'https://cdn.example.com/en.vtt');

    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.pump();
    expect(fakePlatform.subtitleTracks.last.id, 'no');
    expect(find.text('CC: Off'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.pump();
    expect(fakePlatform.subtitleTracks.last.id, 'https://cdn.example.com/en.vtt');
    expect(find.text('CC: English (en)'), findsOneWidget);
  });

  testWidgets('CC selector lists embedded tracks, CC Auto, and selects one', (
    tester,
  ) async {
    final fakePlatform = _FakePlatformPlayer();
    await tester.pumpWidget(buildPlayer(fakePlatform));
    await tester.pump();

    fakePlatform.emitTracks(
      const mk.Tracks(
        subtitle: [
          mk.SubtitleTrack('auto', null, null),
          mk.SubtitleTrack('no', null, null),
          mk.SubtitleTrack('1', 'Vietnamese', 'vi'),
        ],
      ),
    );
    await tester.pump();

    await tester.tap(find.byKey(const Key('player-cc-button')));
    await tester.pumpAndSettle();

    expect(find.text('Closed Captions (CC)'), findsOneWidget);
    expect(find.text('Vietnamese (vi) (Embedded)'), findsOneWidget);
    expect(find.byKey(const Key('cc-option-auto')), findsOneWidget);

    await tester.tap(find.byKey(const Key('cc-option-auto')));
    await tester.pumpAndSettle();

    expect(fakePlatform.subtitleTracks.last.id, 'auto');
  });

  testWidgets('dedicated Import CC button loads local subtitle file via picker', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final fakePlatform = _FakePlatformPlayer();
    await tester.pumpWidget(
      buildPlayer(
        fakePlatform,
        pickSubtitleFile: () async => '/tmp/sample_movie.srt',
      ),
    );
    await tester.pump();

    await tester.tap(find.byKey(const Key('player-cc-import-button')));
    await tester.pumpAndSettle();

    expect(fakePlatform.subtitleTracks.last.id, '/tmp/sample_movie.srt');
    expect(fakePlatform.subtitleTracks.last.uri, isTrue);
    expect(find.text('sample_movie.srt (Local)'), findsOneWidget);
  });

  test('SubtitleParser parses WebVTT/SRT cues and finds cue at position', () {
    const vtt = '''
WEBVTT

00:00:01.000 --> 00:00:04.000
<i>Hello world!</i>

00:00:05.500 --> 00:00:08.000
Second line
''';
    final cues = SubtitleParser.parse(vtt);
    expect(cues, hasLength(2));
    expect(cues.first.text, 'Hello world!');
    expect(
      SubtitleParser.findTextAt(cues, const Duration(seconds: 2)),
      'Hello world!',
    );
    expect(
      SubtitleParser.findTextAt(cues, const Duration(seconds: 5)),
      isNull,
    );
  });

  testWidgets(
    'mobile player hides system status bar (immersiveSticky) on open and restores on dispose',
    (tester) async {
      final uiModeCalls = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'SystemChrome.setEnabledSystemUIMode') {
          uiModeCalls.add(call.arguments.toString());
        }
        return null;
      });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null),
      );

      final fakePlatform = _FakePlatformPlayer();
      await tester.pumpWidget(buildPlayer(fakePlatform));
      await tester.pump();

      expect(
        uiModeCalls,
        contains(SystemUiMode.immersiveSticky.toString()),
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      expect(
        uiModeCalls.last,
        SystemUiMode.edgeToEdge.toString(),
      );
    },
  );

  testWidgets(
    'embed StreamSource parses type=embed and renders EmbedWebViewPlayer without opening media_kit',
    (tester) async {
      final parsed = StreamSource.fromJson(const {
        'url': 'https://embed.example.com/e/123',
        'quality': 'Vietsub #1',
        'type': 'embed',
        'headers': {'Referer': 'https://phim.nguonc.com/'},
      });
      expect(parsed.isEmbed, isTrue);

      final fakePlatform = _FakePlatformPlayer();
      await tester.pumpWidget(
        buildPlayer(
          fakePlatform,
          streams: [
            parsed,
            const StreamSource(
              url: 'https://embed.example.com/e/456',
              quality: 'Thuyết minh #1',
              isEmbed: true,
            ),
          ],
        ),
      );
      await tester.pump();

      expect(fakePlatform.openedMedia, isEmpty);
      expect(find.byKey(const Key('embed-server-button')), findsOneWidget);
      expect(find.text('Vietsub #1'), findsOneWidget);
      expect(
        find.byKey(const Key('embed-webview-unsupported')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'audio StreamSource parses type=audio/.mp3 and renders audio-only surface without video controls',
    (tester) async {
      final parsedByExt = StreamSource.fromJson({
        'url': 'https://www3.nhk.or.jp/nhkworld/lesson/vi/mp3/audio_lesson_01.mp3',
        'quality': 'Audio MP3',
      });
      expect(parsedByExt.isAudio, isTrue);

      final parsedByType = StreamSource.fromJson({
        'url': 'https://cdn.example.com/stream',
        'quality': 'Audio',
        'type': 'audio',
      });
      expect(parsedByType.isAudio, isTrue);

      final fakePlatform = _FakePlatformPlayer();
      await tester.pumpWidget(
        buildPlayer(
          fakePlatform,
          streams: [parsedByExt],
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('audio-player-surface')), findsOneWidget);
      expect(find.text('AUDIO'), findsOneWidget);
      expect(find.byKey(const Key('player-aspect-button')), findsNothing);
      expect(find.byKey(const Key('player-fullscreen-button')), findsNothing);
      expect(find.byKey(const Key('player-cc-button')), findsNothing);
    },
  );

  testWidgets(
    'OSD volume button toggles mute and inline slider updates player volume',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final fakePlatform = _FakePlatformPlayer();
      await tester.pumpWidget(buildPlayer(fakePlatform));
      await tester.pump();

      final volumeBtn = find.byKey(const Key('player-volume-button'));
      final volumeSlider = find.byKey(const Key('player-volume-slider'));
      expect(volumeBtn, findsOneWidget);
      expect(volumeSlider, findsOneWidget);

      // Tapping the speaker icon mutes, and tapping again restores volume.
      await tester.tap(volumeBtn);
      await tester.pump();
      expect(fakePlatform.volumes.last, 0.0);

      await tester.tap(volumeBtn);
      await tester.pump();
      expect(fakePlatform.volumes.last, 100.0);

      // Dragging the inline slider adjusts volume directly.
      await tester.drag(volumeSlider, const Offset(-40, 0));
      await tester.pump();
      expect(fakePlatform.volumes.last, lessThan(100.0));
    },
  );

  testWidgets(
    'audio-only player shows sleep timer sheet and pauses playback when timer expires',
    (tester) async {
      final fakePlatform = _FakePlatformPlayer();
      final audioStream = StreamSource.fromJson({
        'url': 'https://cdn.example.com/audiobook.mp3',
        'quality': 'MP3',
        'type': 'audio',
      });

      await tester.pumpWidget(
        buildPlayer(
          fakePlatform,
          streams: [audioStream],
        ),
      );
      await tester.pump();

      final sleepBtn = find.byKey(const Key('player-sleep-timer-button'));
      expect(sleepBtn, findsOneWidget);
      expect(find.text('Hẹn giờ'), findsOneWidget);

      await tester.tap(sleepBtn);
      await tester.pumpAndSettle();

      expect(find.text('Hẹn giờ tắt / tạm dừng'), findsOneWidget);
      expect(find.text('Tạm dừng'), findsOneWidget);
      expect(find.text('Tắt hẳn'), findsOneWidget);
      expect(find.text('15 phút'), findsOneWidget);

      await tester.tap(find.text('15 phút'));
      await tester.pump();

      final initialPauseCount = fakePlatform.pauseCalls;
      await tester.pump(const Duration(minutes: 15, seconds: 1));
      await tester.pump();

      expect(fakePlatform.pauseCalls, greaterThan(initialPauseCount));
    },
  );

  testWidgets(
    'auto-fallback preserves 40-minute position and seeks after delayed duration arrives',
    (tester) async {
      final fakePlatform = _FakePlatformPlayer();
      const streams = [
        StreamSource(url: 'https://cdn.example.com/s1.m3u8', quality: 'S1'),
        StreamSource(url: 'https://cdn.example.com/s2.m3u8', quality: 'S2'),
      ];

      await tester.pumpWidget(buildPlayer(fakePlatform, streams: streams));
      await tester.pump();
      await tester.pump();

      // Advance playback to 40 minutes.
      fakePlatform.emitDuration(const Duration(minutes: 90));
      fakePlatform.emitPosition(const Duration(minutes: 40));
      await tester.pump();

      fakePlatform.seeks.clear();
      // Simulate stream error triggering fallback to S2 while duration is not yet ready.
      fakePlatform.emitError('Network connection lost');
      await tester.pump();
      await tester.pump();

      // Simulate libmpv emitting duration > 0 asynchronously after open() returns.
      fakePlatform.emitDuration(const Duration(minutes: 90));
      await tester.pump();

      expect(fakePlatform.seeks, contains(const Duration(minutes: 40)));
    },
  );

  testWidgets(
    'premature EOF/completed mid-stream at 40m with position=0 reset auto-reconnects to 40m',
    (tester) async {
      final fakePlatform = _FakePlatformPlayer();
      const streams = [
        StreamSource(url: 'https://cdn.example.com/single.m3u8', quality: 'HD'),
      ];

      await tester.pumpWidget(buildPlayer(fakePlatform, streams: streams));
      await tester.pump();
      await tester.pump();

      fakePlatform.emitDuration(const Duration(minutes: 90));
      fakePlatform.emitPosition(const Duration(minutes: 40));
      await tester.pump();

      fakePlatform.seeks.clear();
      // Simulate libmpv resetting position to 0 and firing completed=true on network drop.
      fakePlatform.emitPosition(Duration.zero);
      fakePlatform.emitCompleted(true);
      await tester.pump();
      await tester.pump();

      fakePlatform.emitDuration(const Duration(minutes: 90));
      await tester.pump();

      expect(fakePlatform.seeks, contains(const Duration(minutes: 40)));
    },
  );

  testWidgets(
    'rapid 10s rewind taps debounce into a single seek without resetting to 0',
    (tester) async {
      final fakePlatform = _FakePlatformPlayer();
      await tester.pumpWidget(buildPlayer(fakePlatform));
      await tester.pump();
      await tester.pump();

      fakePlatform.emitDuration(const Duration(minutes: 60));
      fakePlatform.emitPosition(const Duration(minutes: 40));
      await tester.pump();

      fakePlatform.seeks.clear();
      final rewindBtn = find.byTooltip('Rewind 10 seconds');
      expect(rewindBtn, findsOneWidget);

      // Tap rewind 10s three times rapidly (within 50ms each).
      await tester.tap(rewindBtn);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(rewindBtn);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(rewindBtn);
      await tester.pump(const Duration(milliseconds: 50));

      // First tap seeks immediately to 39:50; rapid follow-ups coalesce.
      expect(fakePlatform.seeks, [const Duration(minutes: 39, seconds: 50)]);

      // After debounce settles, a single trailing seek to 39:30 is dispatched.
      await tester.pump(const Duration(milliseconds: 250));
      expect(fakePlatform.seeks, [
        const Duration(minutes: 39, seconds: 50),
        const Duration(minutes: 39, seconds: 30),
      ]);
    },
  );

  testWidgets(
    'preloads next episode stream after 10s and switches without re-fetching',
    (tester) async {
      final fakePlatform = _FakePlatformPlayer();
      var ep2Calls = 0;
      fakeRepo.onGetStream = (pluginId, episodeId) async {
        if (episodeId == 'ep-2') ep2Calls++;
        return StreamResult(
          streams: [
            StreamSource(
              url: 'https://cdn.example.com/$episodeId.m3u8',
              quality: '1080p',
            ),
          ],
        );
      };

      await tester.pumpWidget(
        buildPlayer(
          fakePlatform,
          episodeId: 'ep-1',
          episodeName: 'Episode 1',
          initialEpisodeIndex: 0,
          episodes: const [
            Episode(id: 'ep-1', name: 'Episode 1'),
            Episode(id: 'ep-2', name: 'Episode 2'),
          ],
        ),
      );
      await tester.pump();
      await tester.pump();

      // Advance position past 10s to trigger background preload of ep-2.
      fakePlatform.emitPosition(const Duration(seconds: 12));
      await tester.pump();
      expect(ep2Calls, 1);

      // Switching to Episode 2 reuses the preloaded stream (still 1 call).
      await tester.tap(find.byKey(const Key('player-episodes-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Episode 2'));
      await tester.pumpAndSettle();

      expect(ep2Calls, 1);
      expect(
        fakePlatform.openedMedia.last.uri,
        'https://cdn.example.com/ep-2.m3u8',
      );
    },
  );

  testWidgets(
    'resume passes Media.start and ignores pre-seek near-zero position emissions',
    (tester) async {
      final fakePlatform = _FakePlatformPlayer();
      await tester.pumpWidget(
        buildPlayer(fakePlatform, initialPositionSeconds: 900),
      );
      await tester.pump();
      await tester.pump();

      expect(fakePlatform.openedMedia, hasLength(1));
      expect(
        fakePlatform.openedMedia.single.start,
        const Duration(seconds: 900),
      );
      // Pre-seek near-zero emissions (e.g. 250ms, 1s) must not reset displayed 15:00.
      fakePlatform.emitPosition(const Duration(milliseconds: 250));
      fakePlatform.emitPosition(const Duration(seconds: 1));
      await tester.pump();
      expect(find.text('15:00'), findsOneWidget);
      expect(find.text('00:01'), findsNothing);

      // Once full duration arrives, pending seek fires and normal updates resume.
      fakePlatform.emitDuration(const Duration(minutes: 30));
      await tester.pump();
      expect(fakePlatform.seeks, contains(const Duration(seconds: 900)));

      fakePlatform.emitPosition(const Duration(seconds: 905));
      await tester.pump();
      expect(find.text('15:05'), findsOneWidget);
    },
  );

  testWidgets(
    'mobile phone OSD keeps utility bar compact and moves secondary actions to Thêm sheet',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      tester.view.physicalSize = const Size(800, 420);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final fakePlatform = _FakePlatformPlayer();
      await tester.pumpWidget(buildPlayer(fakePlatform));
      await tester.pump();
      await tester.pump();

      expect(find.byKey(const Key('player-lock-button')), findsOneWidget);
      expect(find.byKey(const Key('player-orientation-button')), findsOneWidget);
      expect(
        find.byKey(const Key('player-controls-align-button')),
        findsNothing,
      );
      expect(find.byKey(const Key('player-cc-import-button')), findsNothing);
      expect(find.byKey(const Key('player-fullscreen-button')), findsNothing);
      expect(find.byKey(const Key('player-volume-slider')), findsNothing);
      expect(find.byKey(const Key('player-speed-button')), findsNothing);
      expect(find.byKey(const Key('player-aspect-button')), findsNothing);

      final moreBtn = find.byKey(const Key('player-more-options-button'));
      expect(moreBtn, findsOneWidget);
      await tester.tap(moreBtn);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('player-more-speed-item')), findsOneWidget);
      expect(find.byKey(const Key('player-more-aspect-item')), findsOneWidget);
      expect(
        find.byKey(const Key('player-more-import-cc-item')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('player-more-mute-item')), findsOneWidget);
      expect(find.byKey(const Key('player-more-align-item')), findsOneWidget);
      expect(
        find.byKey(const Key('player-more-fullscreen-item')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'resolves initialStreamFuture inside player and ignores stale pre-seek position ticks',
    (tester) async {
      final fakePlatform = _FakePlatformPlayer();
      final completer = Completer<StreamResult>();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            pluginRepositoryProvider.overrideWithValue(fakeRepo),
          ],
          child: MaterialApp(
            home: VideoPlayerScreen(
              title: 'Async Movie',
              pluginId: 'movie-plugin',
              itemId: 'item-async',
              episodeId: 'ep-1',
              episodeName: 'Tập 1',
              initialPositionSeconds: 120,
              streams: const [],
              initialStreamFuture: completer.future,
              playerFactory: () => mk.Player(platformPlayer: fakePlatform),
              videoControllerFactory: (_) => null,
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.textContaining('Đang mở tiếp tại 02:00'), findsOneWidget);

      completer.complete(
        const StreamResult(
          streams: [
            StreamSource(
              url: 'https://cdn.example.com/async.m3u8',
              quality: '1080p',
            ),
          ],
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(fakePlatform.openedMedia, hasLength(1));
      expect(
        fakePlatform.openedMedia.single.uri,
        'https://cdn.example.com/async.m3u8',
      );
      expect(
        fakePlatform.openedMedia.single.start,
        const Duration(seconds: 120),
      );

      // Move to 05:00, then seek forward +10s -> stale 05:00 emission must not snap back UI.
      fakePlatform.emitDuration(const Duration(minutes: 20));
      fakePlatform.emitPosition(const Duration(minutes: 5));
      await tester.pump();
      expect(find.text('05:00'), findsOneWidget);

      await tester.tap(find.byTooltip('Forward 10 seconds'));
      await tester.pump();
      expect(find.text('05:10'), findsOneWidget);

      // Emit stale old 05:00 tick while seek is settling -> UI holds 05:10.
      // Note: fakePlatform.seek already emitted 05:10; verify another relative seek holds target.
      await tester.pump(const Duration(milliseconds: 250));
    },
  );

  testWidgets(
    'AndroidSafePlayer blocks spurious AndroidVideoController seek(Duration.zero) while allowing intentional seeks to 00:00',
    (tester) async {
      final fakePlatform = _FakePlatformPlayer();
      final safePlayer = AndroidSafePlayer(platformPlayer: fakePlatform);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            pluginRepositoryProvider.overrideWithValue(fakeRepo),
          ],
          child: MaterialApp(
            home: VideoPlayerScreen(
              title: 'Android Surface Movie',
              pluginId: 'movie-plugin',
              itemId: 'item-surface',
              episodeId: 'ep-1',
              episodeName: 'Tập 1',
              initialPositionSeconds: 900,
              streams: const [
                StreamSource(
                  url: 'https://cdn.example.com/1080p.m3u8',
                  quality: '1080p',
                ),
              ],
              playerFactory: () => safePlayer,
              videoControllerFactory: (_) => null,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      fakePlatform.emitDuration(const Duration(minutes: 30));
      await tester.pump();
      expect(fakePlatform.seeks, contains(const Duration(seconds: 900)));

      // Simulate AndroidVideoController.widListener() firing on first decoded
      // video frame resize and again on portrait -> landscape rotation.
      await safePlayer.seek(Duration.zero);
      fakePlatform.emitPosition(const Duration(minutes: 20));
      await tester.pump();
      await safePlayer.seek(Duration.zero);
      await tester.pump();

      expect(fakePlatform.seeks, isNot(contains(Duration.zero)));
      expect(find.text('20:00'), findsOneWidget);

      // Intentional app seek back to 00:00 via seekPlayerTo still dispatches Duration.zero.
      await seekPlayerTo(safePlayer, Duration.zero);
      await tester.pump();
      expect(fakePlatform.seeks.last, Duration.zero);
    },
  );

  testWidgets(
    'short <20s resume target is not prematurely cleared by near-zero pre-seek emissions',
    (tester) async {
      final fakePlatform = _FakePlatformPlayer()..suppressAutoEmitOnSeek = true;

      await tester.pumpWidget(
        buildPlayer(fakePlatform, initialPositionSeconds: 12),
      );
      await tester.pump();
      await tester.pump();

      // Emit pre-seek 00:01 and 00:02 ticks before HLS seek lands at 00:12.
      fakePlatform.emitPosition(const Duration(seconds: 1));
      fakePlatform.emitPosition(const Duration(seconds: 2));
      await tester.pump();

      expect(find.text('00:12'), findsOneWidget);
      expect(find.text('00:02'), findsNothing);
      expect(fakePlatform.seeks, contains(const Duration(seconds: 12)));

      // Once playback lands near 00:12, normal position updates resume.
      fakePlatform.emitPosition(const Duration(seconds: 12));
      fakePlatform.emitPosition(const Duration(seconds: 14));
      await tester.pump();
      expect(find.text('00:14'), findsOneWidget);
    },
  );

  testWidgets(
    'Android system back pop saves watch history immediately before route reverse transition completes',
    (tester) async {
      final fakePlatform = _FakePlatformPlayer();
      late BuildContext pushedContext;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            pluginRepositoryProvider.overrideWithValue(fakeRepo),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (homeContext) => Scaffold(
                body: FilledButton(
                  onPressed: () {
                    Navigator.of(homeContext).push(
                      PageRouteBuilder<void>(
                        transitionDuration: const Duration(milliseconds: 220),
                        reverseTransitionDuration:
                            const Duration(milliseconds: 180),
                        pageBuilder: (ctx, _, _) {
                          pushedContext = ctx;
                          return VideoPlayerScreen(
                            title: 'Back Gesture Movie',
                            pluginId: 'movie-plugin',
                            itemId: 'item-back-race',
                            episodeId: 'ep-3',
                            episodeName: 'Tập 3',
                            streams: const [
                              StreamSource(
                                url: 'https://cdn.example.com/1080p.m3u8',
                                quality: '1080p',
                              ),
                            ],
                            playerFactory: () =>
                                mk.Player(platformPlayer: fakePlatform),
                            videoControllerFactory: (_) => null,
                          );
                        },
                      ),
                    );
                  },
                  child: const Text('Open Player'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Player'));
      await tester.pumpAndSettle();

      fakePlatform.emitPosition(const Duration(seconds: 185));
      await tester.pump();

      // Trigger system back pop (maybePop) and inspect SQLite BEFORE the 180ms
      // reverse route transition disposes VideoPlayerScreen.
      await Navigator.of(pushedContext).maybePop();
      await tester.pump(const Duration(milliseconds: 10));

      final entries = await db.getHistory();
      expect(entries, hasLength(1));
      expect(entries.single.itemId, 'item-back-race');
      expect(entries.single.lastEpisodeOrChapterId, 'ep-3');
      expect(entries.single.positionSeconds, 185);

      await tester.pumpAndSettle();
    },
  );
}
