import 'dart:async';

import 'package:claw_media/app/providers.dart';
import 'package:claw_media/core/platform/device_control.dart';
import 'package:claw_media/core/player/android_mpv_config.dart';
import 'package:claw_media/core/player/android_safe_player.dart';
import 'package:claw_media/core/plugin_engine/plugin_repository.dart';
import 'package:claw_media/core/storage/app_database.dart';
import 'package:claw_media/features/player/embed_webview_player.dart';
import 'package:claw_media/features/player/player_episodes_sheet.dart';
import 'package:claw_media/features/player/player_source_switch_sheet.dart';
import 'package:claw_media/features/player/subtitle_parser.dart';
import 'package:claw_media/shared/adaptive_ui/device_layout.dart';
import 'package:claw_media/shared/models/media_models.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart' as mk;
import 'package:media_kit_video/media_kit_video.dart' as mkv;
import 'package:path/path.dart' as p;

/// Navigation payload passed to `/player` via `GoRouter` `extra`.
class VideoPlayerArgs {
  const VideoPlayerArgs({
    required this.title,
    this.streams = const [],
    this.channels = const [],
    this.initialIndex = 0,
    this.pluginId,
    this.itemId,
    this.episodeId,
    this.episodeName,
    this.posterUrl,
    this.mediaType,
    this.initialPositionSeconds = 0,
    this.episodes = const [],
    this.initialEpisodeIndex,
    this.initialStreamFuture,
  });

  final String title;
  final List<StreamSource> streams;
  final List<IptvChannel> channels;
  final int initialIndex;
  final String? pluginId;
  final String? itemId;
  final String? episodeId;
  final String? episodeName;
  final String? posterUrl;
  final String? mediaType;
  final int initialPositionSeconds;
  final List<Episode> episodes;
  final int? initialEpisodeIndex;
  final Future<StreamResult>? initialStreamFuture;
}

enum _VideoAspectPreset {
  contain('Contain', BoxFit.contain),
  cover('Cover', BoxFit.cover),
  fill('Fill', BoxFit.fill),
  ratio16x9('16:9', BoxFit.contain);

  const _VideoAspectPreset(this.label, this.fit);

  final String label;
  final BoxFit fit;
}

enum _VerticalDragMode { brightness, volume }

class _ToggleOsdIntent extends Intent {
  const _ToggleOsdIntent();
}

class _SeekRelativeIntent extends Intent {
  const _SeekRelativeIntent(this.offset);

  final Duration offset;
}

class _SwitchTrackIntent extends Intent {
  const _SwitchTrackIntent(this.delta);

  final int delta;
}

class _PlayPauseIntent extends Intent {
  const _PlayPauseIntent();
}

class _FocusOsdControlsIntent extends Intent {
  const _FocusOsdControlsIntent();
}

class _BackOrHideOsdIntent extends Intent {
  const _BackOrHideOsdIntent();
}

class _ToggleMuteIntent extends Intent {
  const _ToggleMuteIntent();
}

class _ToggleFullscreenIntent extends Intent {
  const _ToggleFullscreenIntent();
}

class _ToggleCcIntent extends Intent {
  const _ToggleCcIntent();
}

class _CcTrackOption {
  const _CcTrackOption({
    required this.id,
    required this.label,
    required this.track,
    this.externalIndex = -1,
    this.isEmbedded = false,
  });

  final String id;
  final String label;
  final mk.SubtitleTrack track;
  final int externalIndex;
  final bool isEmbedded;
}

/// Video player powered by `media_kit` with HTTP header & external subtitle
/// support, periodic + on-dispose history persistence, and TV D-Pad OSD.
class VideoPlayerScreen extends ConsumerStatefulWidget {
  const VideoPlayerScreen({
    super.key,
    required this.title,
    this.streams = const [],
    this.channels = const [],
    this.initialIndex = 0,
    this.pluginId,
    this.itemId,
    this.episodeId,
    this.episodeName,
    this.posterUrl,
    this.mediaType,
    this.initialPositionSeconds = 0,
    this.episodes = const [],
    this.initialEpisodeIndex,
    this.initialStreamFuture,
    this.playerFactory,
    this.videoControllerFactory,
    this.pickSubtitleFile,
  });

  factory VideoPlayerScreen.fromArgs(VideoPlayerArgs args, {Key? key}) {
    return VideoPlayerScreen(
      key: key,
      title: args.title,
      streams: args.streams,
      channels: args.channels,
      initialIndex: args.initialIndex,
      pluginId: args.pluginId,
      itemId: args.itemId,
      episodeId: args.episodeId,
      episodeName: args.episodeName,
      posterUrl: args.posterUrl,
      mediaType: args.mediaType,
      initialPositionSeconds: args.initialPositionSeconds,
      episodes: args.episodes,
      initialEpisodeIndex: args.initialEpisodeIndex,
      initialStreamFuture: args.initialStreamFuture,
    );
  }

  final String title;
  final List<StreamSource> streams;
  final List<IptvChannel> channels;
  final int initialIndex;
  final String? pluginId;
  final String? itemId;
  final String? episodeId;
  final String? episodeName;
  final String? posterUrl;
  final String? mediaType;
  final int initialPositionSeconds;
  final List<Episode> episodes;
  final int? initialEpisodeIndex;
  final Future<StreamResult>? initialStreamFuture;
  final mk.Player Function()? playerFactory;
  final mkv.VideoController? Function(mk.Player player)? videoControllerFactory;
  final Future<String?> Function()? pickSubtitleFile;

  @override
  ConsumerState<VideoPlayerScreen> createState() => _VideoPlayerScreenState();
}

class _VideoPlayerScreenState extends ConsumerState<VideoPlayerScreen>
    with WidgetsBindingObserver {
  static const Duration _seekStep = Duration(seconds: 10);
  static const Duration _osdAutoHideDelay = Duration(seconds: 5);
  static const Duration _historySaveInterval = Duration(seconds: 5);
  static const Duration _hudDisplayDuration = Duration(milliseconds: 1200);
  static const int _autoNextSeconds = 5;
  static const List<double> _playbackSpeeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];
  static const List<double> _ccFontSizes = [24.0, 32.0, 42.0, 52.0];

  late final AppDatabase _db;
  late final PluginRepository _pluginRepo;

  final FocusNode _playerFocusNode = FocusNode(debugLabel: 'player-root');
  final FocusNode _playPauseFocusNode = FocusNode(debugLabel: 'osd-play-pause');

  mk.Player? _player;
  mkv.VideoController? _videoController;
  Object? _playerError;

  final List<StreamSubscription<dynamic>> _subscriptions = [];
  Timer? _historyTimer;
  Timer? _osdTimer;
  Timer? _autoNextTimer;
  Timer? _hudTimer;
  Timer? _stallTimer;
  Timer? _sleepTimer;
  Duration? _sleepRemaining;
  bool _sleepAfterCurrentEpisode = false;
  bool _sleepTimerStopAndExit = false;

  late List<StreamSource> _streams;
  late List<Episode> _episodes;
  String? _activePluginId;
  String? _activeItemId;
  final Set<int> _triedStreamIndices = <int>{};
  final Map<String, StreamResult> _preloadedStreams = <String, StreamResult>{};
  final Set<String> _preloadingEpisodeIds = <String>{};
  final Map<String, Duration> _sessionEpisodePositions = <String, Duration>{};
  bool _hasSavedOnExit = false;
  DateTime? _lastMediaSessionSyncAt;
  late int _currentStreamIndex;
  late int _currentChannelIndex;
  int? _currentEpisodeIndex;
  String? _currentEpisodeId;
  String? _currentEpisodeName;
  int _selectedSubtitleIndex = -1;
  final List<SubtitleTrack> _localSubtitles = [];
  List<mk.SubtitleTrack> _embeddedSubtitles = const [];
  mk.SubtitleTrack _activeSubtitleTrack = mk.SubtitleTrack.no();
  mk.SubtitleTrack? _lastEnabledSubtitleTrack;
  String? _secondarySubtitleId;
  List<SubtitleCue> _primaryCues = const [];
  List<SubtitleCue> _secondaryCues = const [];
  double _ccFontSize = 32.0;

  bool _osdVisible = true;
  bool _isPlaying = false;
  bool _isBuffering = false;
  bool _isSwitchingEpisode = false;
  bool _isOpeningMedia = false;
  bool _isResolvingInitialStream = false;
  bool _hasCompletedCurrentEpisode = false;
  Duration? _pendingSeekTarget;
  int _pendingSeekAttempts = 0;
  DateTime? _lastPendingSeekAt;
  Timer? _pendingSeekRetryTimer;
  bool _androidMpvConfigured = false;
  Duration _lastValidPosition = Duration.zero;
  bool _hasRetriedCurrentStream = false;
  bool _isLocked = false;
  bool _isFullscreen = false;
  bool _isMuted = false;
  bool _pipSupported = false;
  bool _isInPipMode = false;
  bool _isSpeedBoostActive = false;
  bool _isPortraitOrientation = false;
  double _speedBeforeBoost = 1.0;

  double _playbackSpeed = 1.0;
  _VideoAspectPreset _aspectPreset = _VideoAspectPreset.contain;
  double _volume = 100.0;
  double _volumeBeforeMute = 100.0;
  double _brightness = 1.0;
  int? _autoNextCountdown;
  String? _hudMessage;
  Offset? _lastDoubleTapPosition;
  _VerticalDragMode? _verticalDragMode;

  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  String? _playbackError;
  bool _isScrubbing = false;
  Duration? _scrubPreviewPosition;
  Duration? _activeSeekTarget;
  DateTime? _activeSeekExpiresAt;
  Duration? _preSeekOriginPosition;
  Timer? _stalePreSeekGuardTimer;
  bool _isSeekCommandInFlight = false;
  Duration? _queuedSeekTarget;
  int _cumulativeRelativeSeekSeconds = 0;
  DateTime? _lastRelativeSeekTapAt;
  Timer? _seekDebounceTimer;
  Timer? _relativeSeekDebounceTimer;
  DateTime? _lastSeekAt;

  Duration get _displayPosition {
    if (_isScrubbing && _scrubPreviewPosition != null) {
      return _scrubPreviewPosition!;
    }
    if (_activeSeekTarget != null) {
      return _activeSeekTarget!;
    }
    return _position;
  }

  bool get _isIptv => widget.channels.isNotEmpty;

  bool get _isAudioOnly =>
      !_isIptv &&
      (widget.mediaType == 'audiobook' || (_activeStream?.isAudio ?? false));

  bool get _isMobilePlatform =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  bool get _hasNextEpisode =>
      !_isIptv &&
      _activePluginId != null &&
      _currentEpisodeIndex != null &&
      _currentEpisodeIndex! + 1 < _episodes.length;

  IptvChannel? get _activeChannel {
    if (!_isIptv || widget.channels.isEmpty) return null;
    final idx = _currentChannelIndex.clamp(0, widget.channels.length - 1);
    return widget.channels[idx];
  }

  StreamSource? get _activeStream {
    if (_streams.isEmpty) return null;
    final idx = _currentStreamIndex.clamp(0, _streams.length - 1);
    return _streams[idx];
  }

  String get _displayTitle {
    if (_isIptv) {
      return _activeChannel?.name ?? widget.title;
    }
    if (_currentEpisodeName != null && _currentEpisodeName!.trim().isNotEmpty) {
      return '${widget.title} • $_currentEpisodeName';
    }
    return widget.title;
  }

  String? get _displaySubtitle {
    if (_isIptv) {
      return _activeChannel?.group;
    }
    return _activeStream?.quality;
  }

  void _applyPreferredOrientations(List<DeviceOrientation> orientations) {
    try {
      unawaited(
        SystemChrome.setPreferredOrientations(orientations).catchError((_) {}),
      );
    } catch (_) {
      // Ignore on platforms or test harnesses without orientation support.
    }
  }

  void _applySystemUiMode(SystemUiMode mode) {
    try {
      unawaited(SystemChrome.setEnabledSystemUIMode(mode).catchError((_) {}));
    } catch (_) {
      // Ignore on platforms or test harnesses without system UI support.
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _db = ref.read(appDatabaseProvider);
    _pluginRepo = ref.read(pluginRepositoryProvider);
    _isMuted = ref.read(appMuteProvider);
    _streams = List<StreamSource>.of(widget.streams);
    _episodes = List<Episode>.of(widget.episodes);
    _activePluginId = widget.pluginId;
    _activeItemId = widget.itemId;
    _currentChannelIndex = widget.channels.isEmpty
        ? 0
        : widget.initialIndex.clamp(0, widget.channels.length - 1);
    _currentStreamIndex = _streams.isEmpty
        ? 0
        : widget.initialIndex.clamp(0, _streams.length - 1);
    _triedStreamIndices.add(_currentStreamIndex);
    _currentEpisodeIndex = widget.initialEpisodeIndex;
    DeviceControl.isInPipMode.addListener(_onPipModeChanged);
    DeviceControl.setMediaActionHandler(_handleMediaAction);
    unawaited(_initPipSupport());
    if (_currentEpisodeIndex == null &&
        _episodes.isNotEmpty &&
        widget.episodeId != null) {
      final matched = _episodes.indexWhere(
        (ep) => ep.id == widget.episodeId,
      );
      if (matched >= 0) {
        _currentEpisodeIndex = matched;
      }
    }
    _currentEpisodeId = widget.episodeId;
    _currentEpisodeName = widget.episodeName;
    if (widget.initialPositionSeconds > 0) {
      final initial = Duration(seconds: widget.initialPositionSeconds);
      _position = initial;
      _lastValidPosition = initial;
      _pendingSeekTarget = initial;
      if (_currentEpisodeId != null) {
        _sessionEpisodePositions[_currentEpisodeId!] = initial;
      }
    }

    if (_isMobilePlatform && !_isAudioOnly) {
      _isFullscreen = true;
      _applyPreferredOrientations(const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      _applySystemUiMode(SystemUiMode.immersiveSticky);
    }

    _initPlayer();
    _startHistoryTimer();
    _scheduleOsdHide();
  }

  void _handleInterceptedSurfaceZeroSeek() {
    if (!mounted) return;
    final player = _player;
    if (player == null) return;
    if (_pendingSeekTarget != null) {
      _tryApplyPendingSeek(player, force: true);
    }
  }

  void _initPlayer() {
    try {
      final player = widget.playerFactory?.call() ??
          AndroidSafePlayer(
            onInterceptedZeroSeek: _handleInterceptedSurfaceZeroSeek,
          );
      if (player is AndroidSafePlayer) {
        player.onInterceptedZeroSeek ??= _handleInterceptedSurfaceZeroSeek;
      }
      final controller = widget.videoControllerFactory != null
          ? widget.videoControllerFactory!(player)
          : mkv.VideoController(
              player,
              configuration: mkv.VideoControllerConfiguration(
                enableHardwareAcceleration:
                    defaultTargetPlatform != TargetPlatform.linux,
              ),
            );
      _player = player;
      _videoController = controller;

      _subscriptions.add(
        player.stream.playing.listen((playing) {
          if (!mounted) return;
          setState(() {
            _isPlaying = playing;
            if (playing && _playbackError != null) {
              _playbackError = null;
            }
          });
          if (playing) {
            _stallTimer?.cancel();
            _scheduleOsdHide();
            _tryApplyPendingSeek(player);
          } else {
            _osdTimer?.cancel();
            if (!_isOpeningMedia &&
                !_isResolvingInitialStream &&
                !_isSwitchingEpisode &&
                !_isIptv &&
                _effectiveResumePosition > Duration.zero) {
              unawaited(_saveHistory(invalidateProvider: true));
            }
          }
          _syncMediaSession(force: true);
        }),
      );
      _subscriptions.add(
        player.stream.position.listen((position) {
          if (!mounted || _isScrubbing) return;
          final pending = _pendingSeekTarget;
          if (pending != null) {
            final minLanded = _minLandedPositionForTarget(pending);
            if (position > Duration.zero && position >= minLanded) {
              _clearPendingSeek();
            } else if (_duration > Duration.zero &&
                pending > _duration + const Duration(seconds: 15) &&
                position > const Duration(seconds: 5)) {
              // Stale saved resume exceeded actual media length; release lock.
              _clearPendingSeek();
            } else {
              // Ignore pre-seek 0:00:xx emissions while waiting for resume seek to land.
              if (!_isBuffering && !_isOpeningMedia && _duration > Duration.zero) {
                _tryApplyPendingSeek(player);
              }
              return;
            }
          }
          final preOrigin = _preSeekOriginPosition;
          if (preOrigin != null &&
              (_stalePreSeekGuardTimer?.isActive ?? false) &&
              (position - preOrigin).abs() <= const Duration(seconds: 3)) {
            return;
          }
          final activeSeek = _activeSeekTarget;
          if (activeSeek != null) {
            final now = DateTime.now();
            final landed =
                (position - activeSeek).abs() <= const Duration(seconds: 4);
            final expired = _activeSeekExpiresAt != null &&
                now.isAfter(_activeSeekExpiresAt!) &&
                !_isBuffering &&
                !_isSeekCommandInFlight;
            if (landed || expired) {
              _activeSeekTarget = null;
              _activeSeekExpiresAt = null;
            } else {
              // Hold optimistic seek position so slider does not snap back.
              return;
            }
          }
          if (position == Duration.zero &&
              (_isOpeningMedia || _lastValidPosition > Duration.zero)) {
            return;
          }
          if (position > Duration.zero) {
            _hasCompletedCurrentEpisode = false;
            _lastValidPosition = position;
            if (_currentEpisodeId != null) {
              _sessionEpisodePositions[_currentEpisodeId!] = position;
            }
            if (position > const Duration(seconds: 5)) {
              _hasRetriedCurrentStream = false;
            }
            if (position > const Duration(seconds: 10)) {
              _preloadNextEpisodeIfReady();
            }
          }
          setState(() {
            if (_playbackError != null &&
                _isPlaying &&
                position != _position &&
                !_isOpeningMedia) {
              _playbackError = null;
            }
            _position = position;
          });
          _syncMediaSession();
        }),
      );
      _subscriptions.add(
        player.stream.duration.listen((duration) {
          if (!mounted) return;
          setState(() => _duration = duration);
          _tryApplyPendingSeek(player);
        }),
      );
      _subscriptions.add(
        player.stream.buffering.listen((buffering) {
          if (!mounted) return;
          setState(() => _isBuffering = buffering);
          if (!buffering) {
            _tryApplyPendingSeek(player);
          }
          if (buffering && !_isOpeningMedia && !_isIptv && _streams.length > 1) {
            _stallTimer?.cancel();
            _stallTimer = Timer(const Duration(seconds: 12), () {
              if (!mounted || !_isBuffering || _isOpeningMedia) return;
              unawaited(_tryAutoFallback('Kết nối chậm hoặc nguồn bị treo'));
            });
          } else {
            _stallTimer?.cancel();
          }
        }),
      );
      _subscriptions.add(
        player.stream.completed.listen((completed) {
          if (!mounted) return;
          if (completed) {
            final resumeAt = _effectiveResumePosition;
            final isPrematureEof = !_isIptv &&
                _duration > const Duration(minutes: 2) &&
                resumeAt > const Duration(seconds: 30) &&
                (_duration - resumeAt) > const Duration(seconds: 30);
            if (isPrematureEof) {
              unawaited(_tryAutoFallback('Kết nối bị gián đoạn giữa chừng'));
              return;
            }
            _hasCompletedCurrentEpisode = true;
            unawaited(_saveHistory(invalidateProvider: true));
            if (_sleepAfterCurrentEpisode) {
              unawaited(_executeSleepTimerAction());
            } else {
              _maybeStartAutoNext();
            }
          } else {
            _cancelAutoNext();
          }
        }),
      );
      _subscriptions.add(
        player.stream.error.listen((error) {
          if (!mounted || error.trim().isEmpty) return;
          if (_isScrubbing) return;
          final lastSeek = _lastSeekAt;
          if (lastSeek != null &&
              DateTime.now().difference(lastSeek) < const Duration(seconds: 2)) {
            return;
          }
          _cancelAutoNext();
          unawaited(_tryAutoFallback(error));
        }),
      );
      _subscriptions.add(
        player.stream.tracks.listen((tracks) {
          if (!mounted) return;
          setState(() {
            _embeddedSubtitles = tracks.subtitle
                .where((t) => t.id != 'auto' && t.id != 'no')
                .toList();
          });
        }),
      );
      _subscriptions.add(
        player.stream.track.listen((track) {
          if (!mounted) return;
          setState(() {
            _activeSubtitleTrack = track.subtitle;
            if (track.subtitle.id != 'no') {
              _lastEnabledSubtitleTrack = track.subtitle;
            }
          });
        }),
      );

      if (_isIptv || _streams.isNotEmpty) {
        unawaited(_openCurrentMedia());
      } else if (widget.initialStreamFuture != null ||
          (_activePluginId != null && _currentEpisodeId != null)) {
        unawaited(_resolveInitialStreamsAndOpen());
      }
    } catch (error) {
      _playerError = error;
    }
  }

  Future<void> _resolveInitialStreamsAndOpen({bool forceFetch = false}) async {
    setState(() {
      _isResolvingInitialStream = true;
      _playbackError = null;
    });
    try {
      final Future<StreamResult> future;
      if (!forceFetch && widget.initialStreamFuture != null) {
        future = widget.initialStreamFuture!;
      } else if (_activePluginId != null && _currentEpisodeId != null) {
        future = _pluginRepo.getStream(_activePluginId!, _currentEpisodeId!);
      } else {
        setState(() {
          _isResolvingInitialStream = false;
          _playbackError = 'Không có nguồn phát hợp lệ.';
        });
        return;
      }
      final result = await future;
      if (!mounted) return;
      if (result.streams.isEmpty) {
        setState(() {
          _isResolvingInitialStream = false;
          _playbackError = 'Không tìm thấy luồng phát cho tập này.';
        });
        return;
      }
      setState(() {
        _streams = List<StreamSource>.of(result.streams);
        _currentStreamIndex = 0;
        _triedStreamIndices
          ..clear()
          ..add(0);
        _isResolvingInitialStream = false;
      });
      await _openCurrentMedia();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isResolvingInitialStream = false;
        _playbackError = error is PluginExecutionException
            ? error.message
            : error.toString();
      });
    }
  }

  void _clearPendingSeek() {
    _pendingSeekRetryTimer?.cancel();
    _pendingSeekRetryTimer = null;
    _pendingSeekTarget = null;
    _pendingSeekAttempts = 0;
    _lastPendingSeekAt = null;
  }

  void _clearActiveSeekLock() {
    _activeSeekTarget = null;
    _activeSeekExpiresAt = null;
    _preSeekOriginPosition = null;
    _stalePreSeekGuardTimer?.cancel();
    _queuedSeekTarget = null;
  }

  Future<void> _dispatchPlayerSeek(Duration target, {Duration? origin}) async {
    final player = _player;
    if (player == null) return;
    if (origin != null && (target - origin).abs() > const Duration(seconds: 4)) {
      _preSeekOriginPosition = origin;
      _stalePreSeekGuardTimer?.cancel();
      _stalePreSeekGuardTimer = Timer(const Duration(milliseconds: 600), () {
        _preSeekOriginPosition = null;
      });
    }
    final now = DateTime.now();
    _lastSeekAt = now;
    _activeSeekTarget = target;
    _activeSeekExpiresAt = now.add(const Duration(milliseconds: 1800));
    if (_isSeekCommandInFlight) {
      _queuedSeekTarget = target;
      return;
    }
    _isSeekCommandInFlight = true;
    try {
      var current = target;
      while (true) {
        _queuedSeekTarget = null;
        await seekPlayerTo(player, current);
        final next = _queuedSeekTarget;
        if (next == null || !mounted) break;
        current = next;
        final nextNow = DateTime.now();
        _lastSeekAt = nextNow;
        _activeSeekTarget = current;
        _activeSeekExpiresAt = nextNow.add(const Duration(milliseconds: 1800));
      }
      if (mounted &&
          !_isIptv &&
          !_isScrubbing &&
          _pendingSeekTarget == null &&
          current > Duration.zero) {
        unawaited(_saveHistory());
      }
    } catch (_) {
      // Ignore transient seek command failures; fatal stream errors emit via stream.error.
    } finally {
      _isSeekCommandInFlight = false;
    }
  }

  Duration _minLandedPositionForTarget(Duration target) {
    if (target <= const Duration(seconds: 2)) {
      return const Duration(milliseconds: 500);
    }
    final toleranceSeconds = (target.inSeconds ~/ 3).clamp(2, 8);
    final candidate = target - Duration(seconds: toleranceSeconds);
    return candidate > const Duration(seconds: 1)
        ? candidate
        : const Duration(seconds: 1);
  }

  Duration _clampPendingTargetToDuration(Duration target) {
    if (_duration <= const Duration(seconds: 30)) {
      return target;
    }
    if (target >= _duration - const Duration(seconds: 3) &&
        target <= _duration + const Duration(seconds: 15)) {
      final safe = _duration - const Duration(seconds: 5);
      return safe > Duration.zero ? safe : target;
    }
    return target;
  }

  void _tryApplyPendingSeek(mk.Player player, {bool force = false}) {
    final rawTarget = _pendingSeekTarget;
    if (rawTarget == null || rawTarget <= Duration.zero) return;
    if (_duration <= Duration.zero) return;
    final target = _clampPendingTargetToDuration(rawTarget);
    if (target >= _duration) return;
    if (target != rawTarget) {
      _pendingSeekTarget = target;
    }
    final minLanded = _minLandedPositionForTarget(target);
    if (player.state.position > Duration.zero &&
        player.state.position >= minLanded) {
      // Native `Media(start: ...)` already landed near target; skip redundant seek.
      _clearPendingSeek();
      return;
    }
    if (_pendingSeekAttempts >= 6) return;
    final lastAt = _lastPendingSeekAt;
    if (!force &&
        lastAt != null &&
        DateTime.now().difference(lastAt) <
            const Duration(milliseconds: 900)) {
      return;
    }
    _pendingSeekAttempts++;
    final now = DateTime.now();
    _lastPendingSeekAt = now;
    _lastSeekAt = now;
    unawaited(_dispatchPlayerSeek(target));

    _pendingSeekRetryTimer?.cancel();
    if (_pendingSeekAttempts < 6) {
      _pendingSeekRetryTimer = Timer(
        const Duration(milliseconds: 1200),
        () {
          if (!mounted || _pendingSeekTarget == null || _isBuffering) return;
          _tryApplyPendingSeek(player, force: true);
        },
      );
    }
  }

  Future<void> _openCurrentMedia({
    Duration? resumeAt,
    bool stopBeforeOpen = false,
  }) async {
    final player = _player;
    if (player == null) return;

    setState(() {
      _playbackError = null;
      _isOpeningMedia = true;
      _embeddedSubtitles = const [];
      _secondarySubtitleId = null;
      _primaryCues = const [];
      _secondaryCues = const [];
    });

    try {
      if (!_androidMpvConfigured) {
        _androidMpvConfigured = true;
        await configureAndroidMpvPlayer(player);
      }
      if (stopBeforeOpen) {
        try {
          await player.stop();
        } catch (_) {
          // Ignore stop errors on uninitialized/mocked players.
        }
      }
      if (_isIptv) {
        final channel = _activeChannel;
        if (channel == null) return;
        _activeSubtitleTrack = mk.SubtitleTrack.no();
        await player.open(
          mk.Media(channel.streamUrl, httpHeaders: channel.headers),
        );
      } else {
        final source = _activeStream;
        if (source == null) return;
        if (source.isEmbed) {
          _activeSubtitleTrack = mk.SubtitleTrack.no();
          return;
        }
        if (resumeAt != null && resumeAt > Duration.zero) {
          _pendingSeekTarget = resumeAt;
          _pendingSeekAttempts = 0;
          _lastPendingSeekAt = null;
        }
        final resumeTarget = _pendingSeekTarget;
        _clearActiveSeekLock();
        await player.open(
          mk.Media(
            source.url,
            httpHeaders: source.headers,
            start: (resumeTarget != null && resumeTarget > Duration.zero)
                ? resumeTarget
                : null,
          ),
        );

        if (_playbackSpeed != 1.0) {
          await player.setRate(_playbackSpeed);
        }

        if (source.subtitles.isNotEmpty) {
          final subIndex =
              (_selectedSubtitleIndex >= 0 &&
                  _selectedSubtitleIndex < source.subtitles.length)
              ? _selectedSubtitleIndex
              : 0;
          _selectedSubtitleIndex = subIndex;
          final sub = source.subtitles[subIndex];
          final track = mk.SubtitleTrack.uri(
            sub.url,
            title: sub.label,
            language: sub.lang,
          );
          _activeSubtitleTrack = track;
          _lastEnabledSubtitleTrack = track;
          await player.setSubtitleTrack(track);
        } else {
          _selectedSubtitleIndex = -1;
          _activeSubtitleTrack = mk.SubtitleTrack.no();
          await player.setSubtitleTrack(mk.SubtitleTrack.no());
        }
      }

      if (_isMuted || _volume != 100.0) {
        await player.setVolume(_isMuted ? 0 : _volume);
      }
    } catch (error) {
      if (mounted) {
        await _tryAutoFallback(error.toString());
      }
    } finally {
      if (mounted) {
        setState(() => _isOpeningMedia = false);
        if (_pendingSeekTarget != null) {
          _tryApplyPendingSeek(player);
        }
      }
    }
  }

  void _startHistoryTimer() {
    if (_activePluginId == null || (!_isIptv && _activeItemId == null)) {
      return;
    }
    _historyTimer = Timer.periodic(_historySaveInterval, (_) {
      unawaited(_saveHistory(invalidateProvider: true));
    });
  }

  Future<void> _saveHistory({bool invalidateProvider = false}) async {
    final pluginId = _activePluginId;
    if (pluginId == null) return;

    try {
      if (_isIptv) {
        final channel = _activeChannel;
        if (channel == null) return;
        await _db.upsertHistory(
          pluginId: pluginId,
          itemId: channel.id,
          type: widget.mediaType ?? 'iptv',
          title: channel.name,
          posterUrl: channel.logoUrl,
          lastEpisodeOrChapterId: channel.id,
          lastEpisodeOrChapterName: channel.group,
          positionSeconds: 0,
        );
      } else {
        final itemId = _activeItemId;
        if (itemId == null) return;
        final savedSeconds = _hasCompletedCurrentEpisode
            ? 0
            : (_activeSeekTarget ?? _effectiveResumePosition).inSeconds;
        await _db.upsertHistory(
          pluginId: pluginId,
          itemId: itemId,
          type: widget.mediaType ?? 'movie',
          title: widget.title,
          posterUrl: widget.posterUrl,
          lastEpisodeOrChapterId: _currentEpisodeId,
          lastEpisodeOrChapterName: _currentEpisodeName,
          positionSeconds: savedSeconds,
        );
      }

      if (invalidateProvider && mounted) {
        ref.invalidate(historyListProvider);
      }
    } catch (_) {
      // Avoid crashing playback if local DB write fails during teardown.
    }
  }

  void _scheduleOsdHide() {
    _osdTimer?.cancel();
    if (_isAudioOnly || _isLocked || !_osdVisible || !_isPlaying) return;
    _osdTimer = Timer(_osdAutoHideDelay, () {
      if (!mounted) return;
      setState(() => _osdVisible = false);
      _playerFocusNode.requestFocus();
    });
  }

  void _toggleOsd() {
    if (_isLocked) return;
    setState(() => _osdVisible = !_osdVisible);
    if (_osdVisible) {
      _scheduleOsdHide();
    } else {
      _osdTimer?.cancel();
      _playerFocusNode.requestFocus();
    }
  }

  void _revealOsd() {
    if (_isLocked) return;
    if (!_osdVisible) {
      setState(() => _osdVisible = true);
    }
    _scheduleOsdHide();
  }

  void _showHud(String message) {
    _hudTimer?.cancel();
    setState(() => _hudMessage = message);
    _hudTimer = Timer(_hudDisplayDuration, () {
      if (!mounted) return;
      setState(() => _hudMessage = null);
    });
  }

  void _maybeStartAutoNext() {
    if (!_hasNextEpisode || _isSwitchingEpisode || _playbackError != null) {
      return;
    }
    if (_autoNextTimer?.isActive == true) {
      return;
    }
    _autoNextTimer?.cancel();
    setState(() => _autoNextCountdown = _autoNextSeconds);
    _autoNextTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted || _autoNextCountdown == null) {
        timer.cancel();
        return;
      }
      if (_autoNextCountdown! <= 1) {
        timer.cancel();
        _autoNextTimer = null;
        final nextIndex = (_currentEpisodeIndex ?? -1) + 1;
        setState(() => _autoNextCountdown = null);
        if (nextIndex >= 0 && nextIndex < _episodes.length) {
          unawaited(_switchToEpisode(nextIndex));
        }
      } else {
        setState(() => _autoNextCountdown = _autoNextCountdown! - 1);
      }
    });
  }

  void _cancelAutoNext() {
    _autoNextTimer?.cancel();
    _autoNextTimer = null;
    if (_autoNextCountdown != null && mounted) {
      setState(() => _autoNextCountdown = null);
    } else {
      _autoNextCountdown = null;
    }
  }

  Future<void> _togglePlayPause() async {
    _revealOsd();
    final player = _player;
    if (player == null) {
      setState(() => _isPlaying = !_isPlaying);
      return;
    }
    await player.playOrPause();
  }

  Future<void> _seekRelative(Duration offset, {bool showHud = false}) async {
    _revealOsd();
    final base = _activeSeekTarget ?? _position;
    var target = base + offset;
    if (target < Duration.zero) {
      target = Duration.zero;
    }
    if (_duration > Duration.zero && target > _duration) {
      target = _duration;
    }
    final now = DateTime.now();
    final deltaSeconds = offset.inSeconds;
    final isContinuingBurst = _lastRelativeSeekTapAt != null &&
        now.difference(_lastRelativeSeekTapAt!) <
            const Duration(milliseconds: 900) &&
        ((_cumulativeRelativeSeekSeconds > 0 && deltaSeconds > 0) ||
            (_cumulativeRelativeSeekSeconds < 0 && deltaSeconds < 0));
    _cumulativeRelativeSeekSeconds = isContinuingBurst
        ? _cumulativeRelativeSeekSeconds + deltaSeconds
        : deltaSeconds;
    _lastRelativeSeekTapAt = now;

    if (showHud && _cumulativeRelativeSeekSeconds != 0) {
      final sign = _cumulativeRelativeSeekSeconds > 0 ? '+' : '';
      _showHud('$sign${_cumulativeRelativeSeekSeconds}s');
    }

    final isRapidBurst = _relativeSeekDebounceTimer?.isActive ?? false;
    _lastSeekAt = now;
    _clearPendingSeek();
    _activeSeekTarget = target;
    _activeSeekExpiresAt = now.add(const Duration(milliseconds: 1800));
    setState(() {
      _playbackError = null;
      _hasCompletedCurrentEpisode = false;
      _position = target;
      if (target > Duration.zero) {
        _lastValidPosition = target;
      }
    });
    _relativeSeekDebounceTimer?.cancel();
    if (!isRapidBurst) {
      // Single tap seeks immediately; subsequent rapid taps within 220ms
      // coalesce into one trailing seek to avoid flooding libmpv.
      unawaited(_dispatchPlayerSeek(target, origin: base));
      _relativeSeekDebounceTimer = Timer(
        const Duration(milliseconds: 220),
        () {},
      );
      return;
    }
    _relativeSeekDebounceTimer = Timer(const Duration(milliseconds: 220), () {
      if (!mounted) return;
      unawaited(_dispatchPlayerSeek(_activeSeekTarget ?? _position, origin: base));
    });
  }

  Future<void> _switchChannel(int delta) async {
    if (widget.channels.length <= 1) return;
    _cancelAutoNext();
    _revealOsd();
    final count = widget.channels.length;
    final nextIndex = (_currentChannelIndex + delta + count) % count;
    setState(() {
      _currentChannelIndex = nextIndex;
      _position = Duration.zero;
      _duration = Duration.zero;
    });
    await _openCurrentMedia();
    await _saveHistory(invalidateProvider: true);
  }

  void _preloadNextEpisodeIfReady() {
    if (_isIptv || _isOpeningMedia || _isSwitchingEpisode) return;
    final pluginId = _activePluginId;
    final currentIdx = _currentEpisodeIndex;
    if (pluginId == null ||
        currentIdx == null ||
        currentIdx + 1 >= _episodes.length) {
      return;
    }
    final nextEp = _episodes[currentIdx + 1];
    if (_preloadedStreams.containsKey(nextEp.id) ||
        _preloadingEpisodeIds.contains(nextEp.id)) {
      return;
    }
    _preloadingEpisodeIds.add(nextEp.id);
    unawaited(
      _pluginRepo.getStream(pluginId, nextEp.id).then((result) {
        if (mounted && result.streams.isNotEmpty) {
          _preloadedStreams[nextEp.id] = result;
        }
      }).catchError((_) {
        // Best-effort preload; ignore errors until user switches episode.
      }).whenComplete(() {
        _preloadingEpisodeIds.remove(nextEp.id);
      }),
    );
  }

  Future<void> _switchToEpisode(int targetIndex) async {
    if (_episodes.isEmpty ||
        _activePluginId == null ||
        _isSwitchingEpisode ||
        targetIndex < 0 ||
        targetIndex >= _episodes.length ||
        targetIndex == _currentEpisodeIndex) {
      return;
    }

    _cancelAutoNext();
    _revealOsd();
    if (_currentEpisodeId != null) {
      _sessionEpisodePositions[_currentEpisodeId!] = _hasCompletedCurrentEpisode
          ? Duration.zero
          : _effectiveResumePosition;
    }
    final nextEpisode = _episodes[targetIndex];
    final savedSessionPos =
        _sessionEpisodePositions[nextEpisode.id] ?? Duration.zero;
    final preloaded = _preloadedStreams.remove(nextEpisode.id);
    setState(() => _isSwitchingEpisode = true);
    try {
      final result = preloaded ??
          await _pluginRepo.getStream(
            _activePluginId!,
            nextEpisode.id,
          );
      if (!mounted) return;
      setState(() {
        _currentEpisodeIndex = targetIndex;
        _currentEpisodeId = nextEpisode.id;
        _currentEpisodeName = nextEpisode.name;
        _streams = List<StreamSource>.of(result.streams);
        _currentStreamIndex = 0;
        _triedStreamIndices
          ..clear()
          ..add(0);
        _selectedSubtitleIndex = -1;
        _position = savedSessionPos;
        _lastValidPosition = savedSessionPos;
        _duration = Duration.zero;
        _hasCompletedCurrentEpisode = false;
        _clearActiveSeekLock();
        _clearPendingSeek();
        if (savedSessionPos > Duration.zero) {
          _pendingSeekTarget = savedSessionPos;
        }
        _hasRetriedCurrentStream = false;
        _isSwitchingEpisode = false;
      });
      await _openCurrentMedia(
        resumeAt: savedSessionPos > Duration.zero ? savedSessionPos : null,
        stopBeforeOpen: true,
      );
      await _saveHistory(invalidateProvider: true);
      _syncMediaSession(force: true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isSwitchingEpisode = false;
        _playbackError = error.toString();
      });
    }
  }

  Future<void> _switchEpisode(int delta) async {
    if (_episodes.length <= 1 || _currentEpisodeIndex == null) {
      return;
    }
    await _switchToEpisode(_currentEpisodeIndex! + delta);
  }

  void _handleTrackStep(int delta) {
    if (_isIptv) {
      unawaited(_switchChannel(delta));
    } else if (_episodes.length > 1) {
      unawaited(_switchEpisode(delta));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      unawaited(_saveHistory());
    }
    if (state == AppLifecycleState.paused) {
      final allowBackground = ref.read(playerBackgroundAudioProvider);
      if (!allowBackground && !_isInPipMode && _isPlaying) {
        unawaited(_player?.pause() ?? Future.value());
      } else {
        _syncMediaSession(force: true);
      }
    } else if (state == AppLifecycleState.resumed) {
      _syncMediaSession(force: true);
    }
  }

  void _syncMediaSession({bool force = false}) {
    if (!_isMobilePlatform || _player == null) return;
    final now = DateTime.now();
    if (!force &&
        _lastMediaSessionSyncAt != null &&
        now.difference(_lastMediaSessionSyncAt!) < const Duration(seconds: 2)) {
      return;
    }
    _lastMediaSessionSyncAt = now;
    unawaited(
      DeviceControl.updateMediaSession(
        title: _displayTitle,
        subtitle: _displaySubtitle ?? '',
        isPlaying: _isPlaying,
        positionMs: _position.inMilliseconds,
        durationMs: _duration.inMilliseconds,
        speed: _playbackSpeed,
      ),
    );
  }

  void _handleMediaAction(String action, int? positionMs) {
    if (!mounted) return;
    final player = _player;
    switch (action) {
      case 'play':
        unawaited(player?.play() ?? Future.value());
      case 'pause':
        unawaited(player?.pause() ?? Future.value());
      case 'next':
        _handleTrackStep(1);
      case 'previous':
        _handleTrackStep(-1);
      case 'seekTo':
        if (positionMs != null && player != null) {
          final target = Duration(milliseconds: positionMs);
          setState(() {
            _position = target;
            if (target > Duration.zero) {
              _lastValidPosition = target;
            }
          });
          unawaited(_dispatchPlayerSeek(target));
        }
      case 'stop':
        unawaited(player?.pause() ?? Future.value());
    }
  }

  Duration get _effectiveResumePosition =>
      _position > Duration.zero ? _position : _lastValidPosition;

  Future<void> _tryAutoFallback(String reason) async {
    if (!mounted) return;
    _stallTimer?.cancel();
    final resumeAt = _effectiveResumePosition;
    if (!_isIptv && _streams.length > 1) {
      _triedStreamIndices.add(_currentStreamIndex);
      final nextIdx = List<int>.generate(_streams.length, (i) => i)
          .firstWhere((i) => !_triedStreamIndices.contains(i), orElse: () => -1);
      if (nextIdx >= 0) {
        final label = _streams[nextIdx].quality ?? 'Server ${nextIdx + 1}';
        setState(() {
          _currentStreamIndex = nextIdx;
          _triedStreamIndices.add(nextIdx);
          _playbackError = null;
        });
        _showHud('Nguồn lỗi, đang tự chuyển sang $label...');
        await _openCurrentMedia(resumeAt: resumeAt, stopBeforeOpen: true);
        return;
      }
    } else if (!_isIptv &&
        !_hasRetriedCurrentStream &&
        resumeAt > const Duration(seconds: 5)) {
      _hasRetriedCurrentStream = true;
      _showHud('Kết nối bị gián đoạn, đang tải lại...');
      await _openCurrentMedia(resumeAt: resumeAt, stopBeforeOpen: true);
      return;
    }
    if (mounted) {
      setState(() => _playbackError = reason);
    }
  }

  Future<void> _showSourceSwitchSheet() async {
    if (_isIptv || widget.title.trim().isEmpty) return;
    _osdTimer?.cancel();
    final result = await showModalBottomSheet<SwitchedSourceResult>(
      context: context,
      isScrollControlled: true,
      builder: (_) => PlayerSourceSwitchSheet(
        title: widget.title,
        currentPluginId: _activePluginId,
        currentEpisodeName: _currentEpisodeName,
      ),
    );
    if (!mounted || result == null) {
      _scheduleOsdHide();
      return;
    }
    final resumeAt = _effectiveResumePosition;
    setState(() {
      _activePluginId = result.pluginId;
      _activeItemId = result.itemId;
      _episodes = result.episodes;
      _currentEpisodeIndex = result.episodeIndex;
      _currentEpisodeId = result.episodeId;
      _currentEpisodeName = result.episodeName;
      _streams = result.streams;
      _currentStreamIndex = 0;
      _triedStreamIndices
        ..clear()
        ..add(0);
      _playbackError = null;
      _selectedSubtitleIndex = -1;
    });
    _showHud('Đã chuyển sang ${result.pluginName}');
    await _openCurrentMedia(resumeAt: resumeAt, stopBeforeOpen: true);
    await _saveHistory(invalidateProvider: true);
    _syncMediaSession(force: true);
  }

  Future<void> _selectQuality(int index) async {
    if (index < 0 || index >= _streams.length || index == _currentStreamIndex) {
      return;
    }
    final resumeAt = _effectiveResumePosition;
    setState(() {
      _currentStreamIndex = index;
    });
    await _openCurrentMedia(resumeAt: resumeAt);
  }

  bool get _isCcEnabled => _activeSubtitleTrack.id != 'no';

  String _ccTrackLabel(mk.SubtitleTrack track) {
    final title = track.title?.trim();
    final lang = track.language?.trim();
    if (title != null && title.isNotEmpty) {
      return (lang != null && lang.isNotEmpty && !title.contains(lang))
          ? '$title ($lang)'
          : title;
    }
    if (lang != null && lang.isNotEmpty) {
      return lang.toUpperCase();
    }
    return 'Track ${track.id}';
  }

  List<_CcTrackOption> _availableCcTracks() {
    final options = <_CcTrackOption>[];
    final knownUris = <String>{};

    final external = _activeStream?.subtitles ?? const <SubtitleTrack>[];
    for (var i = 0; i < external.length; i++) {
      final sub = external[i];
      knownUris.add(sub.url);
      final label =
          sub.lang != null && sub.lang!.trim().isNotEmpty
              ? '${sub.label} (${sub.lang})'
              : sub.label;
      options.add(
        _CcTrackOption(
          id: 'ext:${sub.url}',
          label: label,
          externalIndex: i,
          track: mk.SubtitleTrack.uri(
            sub.url,
            title: sub.label,
            language: sub.lang,
          ),
        ),
      );
    }

    for (final sub in _localSubtitles) {
      knownUris.add(sub.url);
      options.add(
        _CcTrackOption(
          id: 'local:${sub.url}',
          label: '${sub.label} (Local)',
          track: mk.SubtitleTrack.uri(
            sub.url,
            title: sub.label,
            language: sub.lang,
          ),
        ),
      );
    }

    for (final emb in _embeddedSubtitles) {
      if (knownUris.contains(emb.id)) continue;
      options.add(
        _CcTrackOption(
          id: 'emb:${emb.id}',
          label: '${_ccTrackLabel(emb)} (Embedded)',
          isEmbedded: true,
          track: emb,
        ),
      );
    }

    return options;
  }

  bool get _isDualCcActive =>
      _isCcEnabled &&
      _secondarySubtitleId != null &&
      _secondaryCues.isNotEmpty;

  String _ccButtonLabel() {
    if (!_isCcEnabled) return 'CC';
    final options = _availableCcTracks();
    String primaryLabel = _activeSubtitleTrack.id == 'auto'
        ? 'Auto'
        : _ccTrackLabel(_activeSubtitleTrack);
    for (final opt in options) {
      if (opt.track.id == _activeSubtitleTrack.id) {
        primaryLabel = opt.label;
        break;
      }
    }
    if (_secondarySubtitleId != null) {
      for (final opt in options) {
        if (opt.track.id == _secondarySubtitleId) {
          return '$primaryLabel + ${opt.label}';
        }
      }
    }
    return primaryLabel;
  }

  Future<void> _loadDualSubtitleCues() async {
    final secondaryId = _secondarySubtitleId;
    if (secondaryId == null || !_isCcEnabled) {
      if (mounted) {
        setState(() {
          _primaryCues = const [];
          _secondaryCues = const [];
        });
      }
      return;
    }

    final dio = ref.read(dioProvider);
    final headers = _activeStream?.headers ?? const <String, String>{};
    List<SubtitleCue> nextPrimary = const [];
    List<SubtitleCue> nextSecondary = const [];

    try {
      nextSecondary = await SubtitleParser.loadFromSource(
        secondaryId,
        dio: dio,
        headers: headers,
      );
    } catch (_) {
      nextSecondary = const [];
    }

    final primaryId = _activeSubtitleTrack.id;
    if (primaryId != 'no' &&
        primaryId != 'auto' &&
        (primaryId.startsWith('http://') ||
            primaryId.startsWith('https://') ||
            primaryId.startsWith('/') ||
            primaryId.startsWith('file://'))) {
      try {
        nextPrimary = await SubtitleParser.loadFromSource(
          primaryId,
          dio: dio,
          headers: headers,
        );
      } catch (_) {
        nextPrimary = const [];
      }
    }

    if (!mounted || _secondarySubtitleId != secondaryId) return;
    setState(() {
      _primaryCues = nextPrimary;
      _secondaryCues = nextSecondary;
    });
  }

  Future<void> _selectCcTrack(
    mk.SubtitleTrack track, {
    int externalIndex = -1,
    String? hudLabel,
  }) async {
    setState(() {
      _selectedSubtitleIndex = externalIndex;
      _activeSubtitleTrack = track;
      if (track.id == 'no') {
        _primaryCues = const [];
      } else {
        _lastEnabledSubtitleTrack = track;
      }
    });
    _showHud(
      track.id == 'no'
          ? 'CC: Off'
          : 'CC: ${hudLabel ?? (track.id == 'auto' ? 'Auto' : _ccTrackLabel(track))}',
    );
    final player = _player;
    if (player != null) {
      await player.setSubtitleTrack(track);
    }
    if (_secondarySubtitleId != null) {
      await _loadDualSubtitleCues();
    }
  }

  Future<void> _selectSecondaryCc(_CcTrackOption? option) async {
    if (option == null) {
      setState(() {
        _secondarySubtitleId = null;
        _primaryCues = const [];
        _secondaryCues = const [];
      });
      _showHud('Song ngữ: Tắt');
      return;
    }

    setState(() {
      _secondarySubtitleId = option.track.id;
    });
    _showHud('Song ngữ: ${option.label}');
    await _loadDualSubtitleCues();
  }

  Future<void> _toggleCc() async {
    _revealOsd();
    if (_isCcEnabled) {
      await _selectCcTrack(mk.SubtitleTrack.no());
      return;
    }

    final options = _availableCcTracks();
    final remembered = _lastEnabledSubtitleTrack;
    if (remembered != null && remembered.id != 'no') {
      final matched = options.where((o) => o.track.id == remembered.id);
      if (matched.isNotEmpty) {
        final opt = matched.first;
        await _selectCcTrack(
          opt.track,
          externalIndex: opt.externalIndex,
          hudLabel: opt.label,
        );
        return;
      }
      await _selectCcTrack(remembered);
      return;
    }

    if (options.isNotEmpty) {
      final first = options.first;
      await _selectCcTrack(
        first.track,
        externalIndex: first.externalIndex,
        hudLabel: first.label,
      );
      return;
    }

    await _showSubtitleSelector();
  }

  Future<void> _pickLocalSubtitleFile() async {
    String? path;
    if (widget.pickSubtitleFile != null) {
      path = await widget.pickSubtitleFile!();
    } else {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['srt', 'vtt', 'ass', 'ssa', 'sub'],
      );
      path = result?.files.single.path;
    }
    if (!mounted || path == null || path.trim().isEmpty) return;

    final fileName = p.basename(path);
    final alreadyAdded = _localSubtitles.any((s) => s.url == path);
    if (!alreadyAdded) {
      setState(() {
        _localSubtitles.add(SubtitleTrack(url: path!, label: fileName));
      });
    }
    await _selectCcTrack(
      mk.SubtitleTrack.uri(path, title: fileName),
      hudLabel: fileName,
    );
  }

  Future<void> _showQualitySelector() async {
    if (_streams.isEmpty) return;
    _osdTimer?.cancel();
    final selected = await showDialog<int>(
      context: context,
      builder: (dialogContext) {
        return SimpleDialog(
          title: const Text('Select Quality / Server'),
          children: [
            for (var i = 0; i < _streams.length; i++)
              SimpleDialogOption(
                onPressed: () => Navigator.of(dialogContext).pop(i),
                child: Row(
                  children: [
                    Icon(
                      i == _currentStreamIndex
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                      size: 18,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        _streams[i].quality?.trim().isNotEmpty == true
                            ? _streams[i].quality!
                            : 'Stream ${i + 1}',
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
    if (selected != null) {
      await _selectQuality(selected);
    }
    _scheduleOsdHide();
  }

  Future<void> _showSubtitleSelector() async {
    _osdTimer?.cancel();
    final options = _availableCcTracks();
    final dualOptions = options.where((o) => !o.isEmbedded).toList();
    final action = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            return SimpleDialog(
              title: const Text('Closed Captions (CC)'),
              children: [
                SimpleDialogOption(
                  onPressed: () => Navigator.of(dialogContext).pop('off'),
                  child: Row(
                    children: [
                      Icon(
                        !_isCcEnabled
                            ? Icons.radio_button_checked
                            : Icons.radio_button_unchecked,
                        size: 18,
                      ),
                      const SizedBox(width: 12),
                      const Text('Off'),
                    ],
                  ),
                ),
                for (var i = 0; i < options.length; i++)
                  SimpleDialogOption(
                    onPressed: () =>
                        Navigator.of(dialogContext).pop('track:$i'),
                    child: Row(
                      children: [
                        Icon(
                          _isCcEnabled &&
                                  options[i].track.id ==
                                      _activeSubtitleTrack.id
                              ? Icons.radio_button_checked
                              : Icons.radio_button_unchecked,
                          size: 18,
                        ),
                        const SizedBox(width: 12),
                        Expanded(child: Text(options[i].label)),
                      ],
                    ),
                  ),
                SimpleDialogOption(
                  key: const Key('cc-option-auto'),
                  onPressed: () => Navigator.of(dialogContext).pop('auto'),
                  child: Row(
                    children: [
                      Icon(
                        _activeSubtitleTrack.id == 'auto'
                            ? Icons.radio_button_checked
                            : Icons.radio_button_unchecked,
                        size: 18,
                      ),
                      const SizedBox(width: 12),
                      const Text('CC Auto'),
                    ],
                  ),
                ),
                if (dualOptions.length >= 2) ...[
                  const Divider(),
                  const Padding(
                    padding: EdgeInsets.fromLTRB(24, 6, 24, 4),
                    child: Text(
                      'Song ngữ (Phụ đề 2)',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  SimpleDialogOption(
                    key: const Key('cc-dual-off'),
                    onPressed: () =>
                        Navigator.of(dialogContext).pop('dual:off'),
                    child: Row(
                      children: [
                        Icon(
                          _secondarySubtitleId == null
                              ? Icons.radio_button_checked
                              : Icons.radio_button_unchecked,
                          size: 18,
                        ),
                        const SizedBox(width: 12),
                        const Text('Tắt (1 ngôn ngữ)'),
                      ],
                    ),
                  ),
                  for (var i = 0; i < dualOptions.length; i++)
                    SimpleDialogOption(
                      key: Key('cc-dual-$i'),
                      onPressed: () =>
                          Navigator.of(dialogContext).pop('dual:$i'),
                      child: Row(
                        children: [
                          Icon(
                            _secondarySubtitleId == dualOptions[i].track.id
                                ? Icons.radio_button_checked
                                : Icons.radio_button_unchecked,
                            size: 18,
                          ),
                          const SizedBox(width: 12),
                          Expanded(child: Text(dualOptions[i].label)),
                        ],
                      ),
                    ),
                ],
                const Divider(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 4),
                  child: Row(
                    children: [
                      const Text('CC Size:'),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Wrap(
                          spacing: 6,
                          children: [
                            for (final size in _ccFontSizes)
                              ChoiceChip(
                                label: Text('${size.toInt()}'),
                                selected: _ccFontSize == size,
                                onSelected: (_) {
                                  setState(() => _ccFontSize = size);
                                  setDialogState(() {});
                                },
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        );
      },
    );

    if (action == 'off') {
      await _selectCcTrack(mk.SubtitleTrack.no());
    } else if (action == 'auto') {
      await _selectCcTrack(mk.SubtitleTrack.auto(), hudLabel: 'Auto');
    } else if (action == 'dual:off') {
      await _selectSecondaryCc(null);
    } else if (action != null && action.startsWith('dual:')) {
      final idx = int.tryParse(action.substring('dual:'.length));
      if (idx != null && idx >= 0 && idx < dualOptions.length) {
        await _selectSecondaryCc(dualOptions[idx]);
      }
    } else if (action != null && action.startsWith('track:')) {
      final idx = int.tryParse(action.substring('track:'.length));
      if (idx != null && idx >= 0 && idx < options.length) {
        final opt = options[idx];
        await _selectCcTrack(
          opt.track,
          externalIndex: opt.externalIndex,
          hudLabel: opt.label,
        );
      }
    }
    _scheduleOsdHide();
  }

  Future<void> _showSpeedSelector() async {
    _osdTimer?.cancel();
    final selected = await showDialog<double>(
      context: context,
      builder: (dialogContext) {
        return SimpleDialog(
          title: const Text('Playback Speed'),
          children: [
            for (final speed in _playbackSpeeds)
              SimpleDialogOption(
                onPressed: () => Navigator.of(dialogContext).pop(speed),
                child: Row(
                  children: [
                    Icon(
                      speed == _playbackSpeed
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                      size: 18,
                    ),
                    const SizedBox(width: 12),
                    Text('${speed}x'),
                  ],
                ),
              ),
          ],
        );
      },
    );
    if (selected != null && mounted) {
      setState(() => _playbackSpeed = selected);
      await _player?.setRate(selected);
      if (mounted) {
        _showHud('Speed: ${selected}x');
      }
    }
    _scheduleOsdHide();
  }

  void _cycleAspectPreset() {
    const presets = _VideoAspectPreset.values;
    final next = presets[(_aspectPreset.index + 1) % presets.length];
    setState(() => _aspectPreset = next);
    _showHud('Aspect: ${next.label}');
    _scheduleOsdHide();
  }

  Future<void> _showEpisodesSheet() async {
    if (_episodes.isEmpty) return;
    _osdTimer?.cancel();
    final selectedIndex = await showPlayerEpisodesSheet(
      context,
      episodes: _episodes,
      currentEpisodeIndex: _currentEpisodeIndex,
    );
    if (!mounted) return;
    if (selectedIndex != null) {
      await _switchToEpisode(selectedIndex);
    }
    _scheduleOsdHide();
  }

  void _lockScreen() {
    _osdTimer?.cancel();
    setState(() {
      _isLocked = true;
      _osdVisible = false;
    });
  }

  void _unlockScreen() {
    setState(() {
      _isLocked = false;
      _osdVisible = true;
    });
    _scheduleOsdHide();
  }

  void _handleDoubleTap(double viewportWidth) {
    if (_isLocked || _isIptv || _lastDoubleTapPosition == null) return;
    if (_lastDoubleTapPosition!.dx < viewportWidth / 2) {
      unawaited(_seekRelative(const Duration(seconds: -10), showHud: true));
    } else {
      unawaited(_seekRelative(_seekStep, showHud: true));
    }
  }

  void _handleVerticalDragStart(
    DragStartDetails details,
    double viewportWidth,
  ) {
    if (_isLocked) return;
    _verticalDragMode = details.localPosition.dx < viewportWidth / 2
        ? _VerticalDragMode.brightness
        : _VerticalDragMode.volume;
  }

  void _handleVerticalDragUpdate(
    DragUpdateDetails details,
    double viewportHeight,
  ) {
    if (_isLocked || _verticalDragMode == null || viewportHeight <= 0) return;
    final deltaRatio = -details.delta.dy / (viewportHeight * 0.6);
    if (_verticalDragMode == _VerticalDragMode.volume) {
      final nextVolume = (_volume + deltaRatio * 100).clamp(0.0, 100.0);
      setState(() {
        _volume = nextVolume;
        _isMuted = nextVolume == 0;
      });
      unawaited(_player?.setVolume(nextVolume));
      _showHud('Volume: ${nextVolume.round()}%');
    } else {
      final nextBrightness = (_brightness + deltaRatio * 0.8).clamp(0.2, 1.0);
      setState(() => _brightness = nextBrightness);
      _showHud('Brightness: ${(nextBrightness * 100).round()}%');
    }
  }

  void _handleVerticalDragEnd(DragEndDetails _) {
    _verticalDragMode = null;
  }

  void _toggleMute() {
    if (_isLocked) return;
    if (_isMuted || _volume == 0) {
      final restored = _volumeBeforeMute > 0 ? _volumeBeforeMute : 100.0;
      setState(() {
        _isMuted = false;
        _volume = restored;
      });
      unawaited(_player?.setVolume(restored));
      _showHud('Volume: ${restored.round()}%');
    } else {
      _volumeBeforeMute = _volume;
      setState(() {
        _isMuted = true;
        _volume = 0;
      });
      unawaited(_player?.setVolume(0));
      _showHud('Muted');
    }
  }

  void _setVolume(double value) {
    final clamped = value.clamp(0.0, 100.0);
    setState(() {
      if (clamped > 0) {
        _volumeBeforeMute = clamped;
      }
      _volume = clamped;
      _isMuted = clamped == 0;
    });
    unawaited(_player?.setVolume(clamped));
  }

  IconData _volumeIconData() {
    if (_isMuted || _volume <= 0) return Icons.volume_off;
    if (_volume < 50) return Icons.volume_down;
    return Icons.volume_up;
  }

  void _toggleFullscreen() {
    if (_isLocked) return;
    final next = !_isFullscreen;
    setState(() => _isFullscreen = next);
    _applySystemUiMode(
      next ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
    );
    _showHud(next ? 'Fullscreen' : 'Exit Fullscreen');
  }

  void _cancelSleepTimer({bool showHud = true}) {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    setState(() {
      _sleepRemaining = null;
      _sleepAfterCurrentEpisode = false;
    });
    if (showHud) {
      _showHud('Đã tắt hẹn giờ');
    }
  }

  void _startSleepTimer(Duration duration, {required bool stopAndExit}) {
    _sleepTimer?.cancel();
    setState(() {
      _sleepTimerStopAndExit = stopAndExit;
      _sleepAfterCurrentEpisode = false;
      _sleepRemaining = duration;
    });
    _sleepTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _sleepRemaining == null) return;
      final remaining = _sleepRemaining! - const Duration(seconds: 1);
      if (remaining <= Duration.zero) {
        unawaited(_executeSleepTimerAction());
      } else {
        setState(() => _sleepRemaining = remaining);
      }
    });
    final actionText = stopAndExit ? 'tắt trình phát' : 'tạm dừng';
    _showHud('Hẹn giờ $actionText sau ${duration.inMinutes} phút');
  }

  void _startSleepAfterEpisode({required bool stopAndExit}) {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    setState(() {
      _sleepTimerStopAndExit = stopAndExit;
      _sleepRemaining = null;
      _sleepAfterCurrentEpisode = true;
    });
    final actionText = stopAndExit ? 'tắt trình phát' : 'tạm dừng';
    _showHud('Sẽ $actionText khi hết tập/chương hiện tại');
  }

  Future<void> _executeSleepTimerAction() async {
    final shouldStopAndExit = _sleepTimerStopAndExit;
    _sleepTimer?.cancel();
    _sleepTimer = null;
    if (mounted) {
      setState(() {
        _sleepRemaining = null;
        _sleepAfterCurrentEpisode = false;
      });
    }
    _cancelAutoNext();
    await _player?.pause();
    _syncMediaSession(force: true);
    unawaited(_saveHistory());
    if (shouldStopAndExit) {
      unawaited(DeviceControl.stopMediaSession());
      if (mounted) {
        unawaited(Navigator.of(context).maybePop());
      }
    } else if (mounted) {
      _showHud('Đã tạm dừng theo hẹn giờ ngủ');
    }
  }

  bool get _hasActiveSleepTimer =>
      _sleepAfterCurrentEpisode || _sleepRemaining != null;

  String _sleepTimerButtonLabel() {
    if (_sleepAfterCurrentEpisode) return 'Hết tập';
    final remaining = _sleepRemaining;
    if (remaining == null) return 'Hẹn giờ';
    return _formatDuration(remaining);
  }

  Future<void> _showSleepTimerSheet() async {
    _osdTimer?.cancel();
    final isTv = DeviceLayout.resolve(context) == DeviceLayoutMode.tv;
    var stopAndExit = _sleepTimerStopAndExit;

    Widget buildSheetContent(
      BuildContext sheetContext,
      void Function(void Function()) setSheetState,
    ) {
      const presets = <int>[15, 30, 45, 60, 90];
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Hẹn giờ tắt / tạm dừng',
            style: Theme.of(sheetContext).textTheme.titleMedium,
          ),
          const SizedBox(height: 10),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment<bool>(
                value: false,
                icon: Icon(Icons.pause_circle_outline),
                label: Text('Tạm dừng'),
              ),
              ButtonSegment<bool>(
                value: true,
                icon: Icon(Icons.power_settings_new),
                label: Text('Tắt hẳn'),
              ),
            ],
            selected: <bool>{stopAndExit},
            onSelectionChanged: (selection) {
              if (selection.isEmpty) return;
              setSheetState(() => stopAndExit = selection.first);
              setState(() => _sleepTimerStopAndExit = stopAndExit);
            },
          ),
          const SizedBox(height: 12),
          for (final minutes in presets)
            ListTile(
              dense: !isTv,
              leading: const Icon(Icons.timer_outlined),
              title: Text('$minutes phút'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                _startSleepTimer(
                  Duration(minutes: minutes),
                  stopAndExit: stopAndExit,
                );
              },
            ),
          if (!_isIptv)
            ListTile(
              dense: !isTv,
              leading: const Icon(Icons.skip_next_outlined),
              title: const Text('Hết tập / chương hiện tại'),
              trailing:
                  _sleepAfterCurrentEpisode ? const Icon(Icons.check) : null,
              onTap: () {
                Navigator.of(sheetContext).pop();
                _startSleepAfterEpisode(stopAndExit: stopAndExit);
              },
            ),
          if (_hasActiveSleepTimer)
            ListTile(
              dense: !isTv,
              leading: const Icon(Icons.timer_off_outlined),
              title: const Text('Tắt hẹn giờ'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                _cancelSleepTimer();
              },
            ),
        ],
      );
    }

    if (isTv) {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) {
          return StatefulBuilder(
            builder: (context, setSheetState) {
              return Dialog(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: buildSheetContent(dialogContext, setSheetState),
                  ),
                ),
              );
            },
          );
        },
      );
    } else {
      await showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (sheetContext) {
          return StatefulBuilder(
            builder: (context, setSheetState) {
              return SafeArea(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  child: buildSheetContent(sheetContext, setSheetState),
                ),
              );
            },
          );
        },
      );
    }
    _scheduleOsdHide();
  }

  Future<void> _initPipSupport() async {
    final supported = await DeviceControl.isPipSupported();
    if (!mounted) return;
    setState(() => _pipSupported = supported);
    if (supported && !_isAudioOnly) {
      await DeviceControl.setAutoPipOnLeave(true);
    }
  }

  void _onPipModeChanged() {
    final active = DeviceControl.isInPipMode.value;
    if (!mounted || _isInPipMode == active) return;
    setState(() => _isInPipMode = active);
  }

  Future<void> _enterPipMode() async {
    if (_isLocked || !_pipSupported || _isAudioOnly) return;
    await DeviceControl.enterPip();
  }

  void _toggleOrientation() {
    if (_isLocked || !_isMobilePlatform) return;
    final nextPortrait = !_isPortraitOrientation;
    setState(() => _isPortraitOrientation = nextPortrait);
    if (nextPortrait) {
      _applyPreferredOrientations([
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
      ]);
      _showHud('Portrait');
    } else {
      _applyPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      _showHud('Landscape');
    }
    _scheduleOsdHide();
  }

  void _startSpeedBoost() {
    if (_isLocked || _isInPipMode || _isSpeedBoostActive) return;
    _speedBeforeBoost = _playbackSpeed;
    setState(() => _isSpeedBoostActive = true);
    unawaited(_player?.setRate(2.0));
  }

  void _endSpeedBoost() {
    if (!_isSpeedBoostActive) return;
    setState(() => _isSpeedBoostActive = false);
    unawaited(_player?.setRate(_speedBeforeBoost));
  }

  Future<void> _handleBack() async {
    _historyTimer?.cancel();
    _hasSavedOnExit = true;
    unawaited(_player?.pause() ?? Future.value());
    await _saveHistory(invalidateProvider: true);
    if (!mounted) return;
    final router = GoRouter.maybeOf(context);
    if (router != null && router.canPop()) {
      router.pop();
    } else {
      Navigator.of(context).maybePop();
    }
  }

  String _formatDuration(Duration duration) {
    final totalSeconds = duration.inSeconds < 0 ? 0 : duration.inSeconds;
    final hours = totalSeconds ~/ 3600;
    final minutes = ((totalSeconds % 3600) ~/ 60).toString().padLeft(2, '0');
    final seconds = (totalSeconds % 60).toString().padLeft(2, '0');
    if (hours > 0) {
      return '$hours:$minutes:$seconds';
    }
    return '$minutes:$seconds';
  }

  @override
  void dispose() {
    _historyTimer?.cancel();
    _osdTimer?.cancel();
    _autoNextTimer?.cancel();
    _hudTimer?.cancel();
    _stallTimer?.cancel();
    _sleepTimer?.cancel();
    _seekDebounceTimer?.cancel();
    _relativeSeekDebounceTimer?.cancel();
    _pendingSeekRetryTimer?.cancel();
    _stalePreSeekGuardTimer?.cancel();
    for (final sub in _subscriptions) {
      sub.cancel();
    }
    WidgetsBinding.instance.removeObserver(this);
    DeviceControl.setMediaActionHandler(null);
    unawaited(DeviceControl.stopMediaSession());
    if (_isMobilePlatform) {
      _applyPreferredOrientations(DeviceOrientation.values);
    }
    DeviceControl.isInPipMode.removeListener(_onPipModeChanged);
    unawaited(DeviceControl.setAutoPipOnLeave(false));
    if (_isFullscreen || _isMobilePlatform) {
      _applySystemUiMode(SystemUiMode.edgeToEdge);
    }
    if (!_hasSavedOnExit) {
      _hasSavedOnExit = true;
      unawaited(_saveHistory());
    }
    _player?.dispose();
    _playerFocusNode.dispose();
    _playPauseFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final canSwitchPrevNext = _isIptv
        ? widget.channels.length > 1
        : _episodes.length > 1 && _activePluginId != null;

    return PopScope(
      canPop: !_isLocked,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          if (!_hasSavedOnExit) {
            _hasSavedOnExit = true;
            _historyTimer?.cancel();
            unawaited(_player?.pause() ?? Future.value());
            unawaited(_saveHistory(invalidateProvider: true));
          }
          return;
        }
        if (_isLocked) {
          _showHud('Màn hình đang khóa');
        }
      },
      child: Shortcuts(
      shortcuts: <ShortcutActivator, Intent>{
        const SingleActivator(LogicalKeyboardKey.select):
            const _ToggleOsdIntent(),
        const SingleActivator(LogicalKeyboardKey.enter):
            const _ToggleOsdIntent(),
        const SingleActivator(LogicalKeyboardKey.numpadEnter):
            const _ToggleOsdIntent(),
        const SingleActivator(LogicalKeyboardKey.space):
            const _ToggleOsdIntent(),
        const SingleActivator(LogicalKeyboardKey.arrowLeft):
            const _SeekRelativeIntent(Duration(seconds: -10)),
        const SingleActivator(LogicalKeyboardKey.arrowRight):
            const _SeekRelativeIntent(_seekStep),
        const SingleActivator(LogicalKeyboardKey.arrowUp):
            const _SwitchTrackIntent(-1),
        const SingleActivator(LogicalKeyboardKey.arrowDown): _osdVisible
            ? const _FocusOsdControlsIntent()
            : const _SwitchTrackIntent(1),
        const SingleActivator(LogicalKeyboardKey.mediaPlayPause):
            const _PlayPauseIntent(),
        const SingleActivator(LogicalKeyboardKey.keyM):
            const _ToggleMuteIntent(),
        const SingleActivator(LogicalKeyboardKey.keyF):
            const _ToggleFullscreenIntent(),
        const SingleActivator(LogicalKeyboardKey.keyC):
            const _ToggleCcIntent(),
        const SingleActivator(LogicalKeyboardKey.escape):
            const _BackOrHideOsdIntent(),
        const SingleActivator(LogicalKeyboardKey.goBack):
            const _BackOrHideOsdIntent(),
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          _ToggleOsdIntent: CallbackAction<_ToggleOsdIntent>(
            onInvoke: (_) {
              if (!_isLocked) {
                _toggleOsd();
              }
              return null;
            },
          ),
          _SeekRelativeIntent: CallbackAction<_SeekRelativeIntent>(
            onInvoke: (intent) {
              if (!_isLocked) {
                unawaited(_seekRelative(intent.offset));
              }
              return null;
            },
          ),
          _SwitchTrackIntent: CallbackAction<_SwitchTrackIntent>(
            onInvoke: (intent) {
              if (!_isLocked) {
                _handleTrackStep(intent.delta);
              }
              return null;
            },
          ),
          _PlayPauseIntent: CallbackAction<_PlayPauseIntent>(
            onInvoke: (_) {
              if (!_isLocked) {
                unawaited(_togglePlayPause());
              }
              return null;
            },
          ),
          _FocusOsdControlsIntent: CallbackAction<_FocusOsdControlsIntent>(
            onInvoke: (_) {
              if (!_isLocked && _osdVisible) {
                _playPauseFocusNode.requestFocus();
                _scheduleOsdHide();
              }
              return null;
            },
          ),
          _ToggleMuteIntent: CallbackAction<_ToggleMuteIntent>(
            onInvoke: (_) {
              _toggleMute();
              return null;
            },
          ),
          _ToggleFullscreenIntent: CallbackAction<_ToggleFullscreenIntent>(
            onInvoke: (_) {
              _toggleFullscreen();
              return null;
            },
          ),
          _ToggleCcIntent: CallbackAction<_ToggleCcIntent>(
            onInvoke: (_) {
              if (!_isLocked) {
                unawaited(_toggleCc());
              }
              return null;
            },
          ),
          _BackOrHideOsdIntent: CallbackAction<_BackOrHideOsdIntent>(
            onInvoke: (_) {
              if (_isLocked) {
                return null;
              }
              if (_osdVisible) {
                setState(() => _osdVisible = false);
                _playerFocusNode.requestFocus();
              } else {
                unawaited(_handleBack());
              }
              return null;
            },
          ),
        },
        child: Focus(
          focusNode: _playerFocusNode,
          autofocus: true,
          child: Scaffold(
            backgroundColor: Colors.black,
            body: (!_isIptv && (_activeStream?.isEmbed ?? false))
                ? _buildEmbedPlayerBody(context)
                : LayoutBuilder(
              builder: (context, constraints) {
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: (_isLocked || _isInPipMode) ? null : _toggleOsd,
                      onDoubleTapDown: (_isLocked || _isInPipMode)
                          ? null
                          : (details) =>
                                _lastDoubleTapPosition = details.localPosition,
                      onDoubleTap: (_isLocked || _isInPipMode)
                          ? null
                          : () => _handleDoubleTap(constraints.maxWidth),
                      onLongPressStart: (_isLocked || _isInPipMode || _isIptv || _isAudioOnly)
                          ? null
                          : (_) => _startSpeedBoost(),
                      onLongPressEnd: (_) => _endSpeedBoost(),
                      onLongPressCancel: _endSpeedBoost,
                      onVerticalDragStart: (_isLocked || _isInPipMode)
                          ? null
                          : (details) => _handleVerticalDragStart(
                              details,
                              constraints.maxWidth,
                            ),
                      onVerticalDragUpdate: (_isLocked || _isInPipMode)
                          ? null
                          : (details) => _handleVerticalDragUpdate(
                              details,
                              constraints.maxHeight,
                            ),
                      onVerticalDragEnd: (_isLocked || _isInPipMode)
                          ? null
                          : _handleVerticalDragEnd,
                      child: _buildVideoSurface(),
                    ),
                    if ((_isResolvingInitialStream ||
                            _isOpeningMedia ||
                            _isBuffering ||
                            _isSwitchingEpisode) &&
                        _playbackError == null)
                      IgnorePointer(
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const CircularProgressIndicator(),
                              if (_isResolvingInitialStream ||
                                  _isSwitchingEpisode) ...[
                                const SizedBox(height: 12),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.black54,
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  child: Text(
                                    _pendingSeekTarget != null &&
                                            _pendingSeekTarget! > Duration.zero
                                        ? 'Đang mở tiếp tại ${_formatDuration(_pendingSeekTarget!)}...'
                                        : 'Đang lấy nguồn phát...',
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    if (_isDualCcActive) _buildDualSubtitleOverlay(),
                    if (_isSpeedBoostActive && !_isInPipMode)
                      Positioned(
                        top: 24,
                        left: 0,
                        right: 0,
                        child: Center(
                          child: Container(
                            key: const Key('player-speed-boost-pill'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black87,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.fast_forward,
                                  color: Colors.white,
                                  size: 16,
                                ),
                                SizedBox(width: 6),
                                Text(
                                  '2.0x',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 250),
                      switchInCurve: Curves.easeOut,
                      switchOutCurve: Curves.easeIn,
                      child: (_osdVisible && !_isLocked && !_isInPipMode)
                          ? IgnorePointer(
                              ignoring: !_osdVisible || _isLocked || _isInPipMode,
                              child: _buildOsdOverlay(
                                context,
                                canSwitchPrevNext: canSwitchPrevNext,
                              ),
                            )
                          : const SizedBox.shrink(
                              key: Key('player-osd-hidden'),
                            ),
                    ),
                    if (_autoNextCountdown != null && !_isLocked && !_isInPipMode)
                      _buildAutoNextBanner(context),
                    if (_playbackError != null && !_isInPipMode)
                      _buildErrorOverlay(context),
                    if (_hudMessage != null && !_isInPipMode)
                      _buildTransientHud(),
                    if (_isLocked && !_isInPipMode) _buildUnlockButton(),
                  ],
                );
              },
            ),
          ),
        ),
      ),
      ),
    );
  }

  Widget _buildDualSubtitleOverlay() {
    final primaryText = _primaryCues.isNotEmpty
        ? SubtitleParser.findTextAt(_primaryCues, _position)
        : null;
    final secondaryText = SubtitleParser.findTextAt(_secondaryCues, _position);
    if ((primaryText == null || primaryText.isEmpty) &&
        (secondaryText == null || secondaryText.isEmpty)) {
      return const SizedBox.shrink();
    }

    final baseFontSize = (_ccFontSize * 0.65).clamp(14.0, 32.0);
    return Positioned(
      left: 24,
      right: 24,
      bottom: _osdVisible ? 124 : 24,
      child: IgnorePointer(
        child: Center(
          child: Container(
            key: const Key('player-dual-cc-overlay'),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xB8000000),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (primaryText != null && primaryText.isNotEmpty)
                  Text(
                    primaryText,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: baseFontSize,
                      height: 1.35,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                if (primaryText != null &&
                    primaryText.isNotEmpty &&
                    secondaryText != null &&
                    secondaryText.isNotEmpty)
                  const SizedBox(height: 4),
                if (secondaryText != null && secondaryText.isNotEmpty)
                  Text(
                    secondaryText,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: const Color(0xFFFFE082),
                      fontSize: (baseFontSize * 0.92).clamp(13.0, 28.0),
                      height: 1.35,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmbedPlayerBody(BuildContext context) {
    final source = _activeStream!;
    final episodeTitle = _currentEpisodeName;
    final headerTitle = episodeTitle != null && episodeTitle.isNotEmpty
        ? '${widget.title} • $episodeTitle'
        : widget.title;

    return SafeArea(
      child: Column(
        children: [
          Container(
            height: 48,
            color: const Color(0xFF111111),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              children: [
                IconButton(
                  tooltip: 'Quay lại',
                  onPressed: () => unawaited(_handleBack()),
                  icon: const Icon(Icons.arrow_back, color: Colors.white),
                ),
                Expanded(
                  child: Text(
                    headerTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (_streams.length > 1)
                  TextButton.icon(
                    key: const Key('embed-server-button'),
                    onPressed: _showQualitySelector,
                    icon: const Icon(Icons.dns_outlined,
                        size: 18, color: Colors.white70),
                    label: Text(
                      source.quality ?? 'Server ${_currentStreamIndex + 1}',
                      style: const TextStyle(color: Colors.white),
                    ),
                  ),
                if (_episodes.length > 1)
                  TextButton.icon(
                    key: const Key('embed-episodes-button'),
                    onPressed: _showEpisodesSheet,
                    icon: const Icon(Icons.playlist_play,
                        size: 20, color: Colors.white70),
                    label: const Text(
                      'Tập phim',
                      style: TextStyle(color: Colors.white),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                EmbedWebViewPlayer(
                  url: source.url,
                  headers: source.headers,
                ),
                if (_isSwitchingEpisode)
                  const Center(child: CircularProgressIndicator()),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAudioSurface(BuildContext context) {
    final theme = Theme.of(context);
    final isTv = DeviceLayout.resolve(context) == DeviceLayoutMode.tv;
    final coverSize = isTv ? 220.0 : 188.0;
    final posterUrl = widget.posterUrl?.trim();
    final hasPoster = posterUrl != null && posterUrl.isNotEmpty;

    return Container(
      key: const Key('audio-player-surface'),
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: const Alignment(0, -0.25),
          radius: 1.05,
          colors: [
            theme.colorScheme.primary.withValues(alpha: 0.16),
            const Color(0xFF0E1522),
            const Color(0xFF080B10),
          ],
        ),
      ),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 64, 24, 140),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: coverSize,
                height: coverSize,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  color: const Color(0xFF162235),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.12),
                    width: 1,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: theme.colorScheme.primary.withValues(alpha: 0.28),
                      blurRadius: 34,
                      spreadRadius: 2,
                    ),
                  ],
                ),
                clipBehavior: Clip.antiAlias,
                child: hasPoster
                    ? Image.network(
                        posterUrl,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => Icon(
                          Icons.headphones_rounded,
                          size: 64,
                          color: theme.colorScheme.primary,
                        ),
                      )
                    : Icon(
                        Icons.headphones_rounded,
                        size: 64,
                        color: theme.colorScheme.primary,
                      ),
              ),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: theme.colorScheme.primary.withValues(alpha: 0.45),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.graphic_eq_rounded,
                      size: 14,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      'AUDIO',
                      style: TextStyle(
                        color: theme.colorScheme.primary,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Text(
                _displayTitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (_displaySubtitle != null &&
                  _displaySubtitle!.trim().isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  _displaySubtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: Colors.white70,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildVideoSurface() {
    if (_isAudioOnly) {
      return _buildAudioSurface(context);
    }
    Widget surface;
    if (_videoController != null) {
      final video = mkv.Video(
        controller: _videoController!,
        controls: mkv.NoVideoControls,
        fit: _aspectPreset == _VideoAspectPreset.ratio16x9
            ? BoxFit.fill
            : _aspectPreset.fit,
        subtitleViewConfiguration: mkv.SubtitleViewConfiguration(
          visible: _isCcEnabled && !(_isDualCcActive && _primaryCues.isNotEmpty),
          style: TextStyle(
            height: 1.4,
            fontSize: _ccFontSize,
            color: Colors.white,
            backgroundColor: const Color(0xAA000000),
          ),
          padding: EdgeInsets.fromLTRB(
            16,
            0,
            16,
            (_osdVisible ? 120 : 24) +
                (_isDualCcActive && _primaryCues.isEmpty ? 48 : 0),
          ),
        ),
      );
      surface = _aspectPreset == _VideoAspectPreset.ratio16x9
          ? Center(
              child: AspectRatio(aspectRatio: 16 / 9, child: video),
            )
          : Center(child: video);
    } else {
      final placeholder = Container(
        color: Colors.black,
        alignment: Alignment.center,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.ondemand_video, size: 56, color: Colors.white54),
            const SizedBox(height: 12),
            Text(
              _displayTitle,
              style: const TextStyle(color: Colors.white70, fontSize: 16),
              textAlign: TextAlign.center,
            ),
            if (_playerError != null) ...[
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text(
                  'Video backend unavailable: $_playerError',
                  style: const TextStyle(color: Colors.white38, fontSize: 12),
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ],
        ),
      );
      surface = _aspectPreset == _VideoAspectPreset.ratio16x9
          ? Center(
              child: AspectRatio(aspectRatio: 16 / 9, child: placeholder),
            )
          : placeholder;
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        surface,
        if (_isSwitchingEpisode || _isOpeningMedia)
          const ColoredBox(color: Colors.black),
        if (_brightness < 1.0)
          IgnorePointer(
            child: Container(
              key: const Key('player-brightness-overlay'),
              color: Colors.black.withValues(
                alpha: (1.0 - _brightness).clamp(0.0, 0.8),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildTransientHud() {
    return IgnorePointer(
      child: Center(
        child: Container(
          key: const Key('player-transient-hud'),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0xCC000000),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: Colors.white24),
          ),
          child: Text(
            _hudMessage ?? '',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAutoNextBanner(BuildContext context) {
    final currentIdx = _currentEpisodeIndex;
    final hasNext =
        currentIdx != null &&
        currentIdx + 1 >= 0 &&
        currentIdx + 1 < _episodes.length;
    if (!hasNext) return const SizedBox.shrink();

    final nextEpisode = _episodes[currentIdx + 1];
    final seconds = _autoNextCountdown ?? _autoNextSeconds;

    return Positioned(
      right: 20,
      bottom: _osdVisible ? 140 : 24,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Material(
          key: const Key('player-auto-next-banner'),
          color: const Color(0xEE181A20),
          borderRadius: BorderRadius.circular(14),
          elevation: 8,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Up next: ${nextEpisode.name}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Playing next episode in ${seconds}s',
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FilledButton(
                      onPressed: () {
                        _cancelAutoNext();
                        unawaited(_switchToEpisode(currentIdx + 1));
                      },
                      child: const Text('Play Now'),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: _cancelAutoNext,
                      child: const Text('Cancel'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildErrorOverlay(BuildContext context) {
    return Center(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 420),
        margin: const EdgeInsets.all(24),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        decoration: BoxDecoration(
          color: Colors.black87,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.white12),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.error_outline,
                  color: Colors.amberAccent,
                  size: 20,
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Stream Error',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                IconButton(
                  key: const Key('player-error-close-button'),
                  tooltip: 'Dismiss',
                  color: Colors.white70,
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(() => _playbackError = null),
                  icon: const Icon(Icons.close, size: 18),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Playback error: $_playbackError',
              style: const TextStyle(color: Colors.white70),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                FilledButton.icon(
                  onPressed: () => unawaited(
                    (!_isIptv &&
                            _streams.isEmpty &&
                            _activePluginId != null &&
                            _currentEpisodeId != null)
                        ? _resolveInitialStreamsAndOpen(forceFetch: true)
                        : _openCurrentMedia(
                            resumeAt: _effectiveResumePosition,
                            stopBeforeOpen: true,
                          ),
                  ),
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('Retry'),
                ),
                if (_streams.length > 1)
                  OutlinedButton.icon(
                    onPressed: _showQualitySelector,
                    icon: const Icon(Icons.high_quality, size: 18),
                    label: const Text('Switch Quality / Server'),
                  ),
                if (!_isIptv && widget.title.trim().isNotEmpty)
                  OutlinedButton.icon(
                    key: const Key('player-error-switch-source-button'),
                    onPressed: _showSourceSwitchSheet,
                    icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                    label: const Text('Đổi nguồn khác'),
                  ),
                TextButton(
                  key: const Key('player-error-dismiss-button'),
                  onPressed: () => setState(() => _playbackError = null),
                  child: const Text('Dismiss'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildUnlockButton() {
    return Positioned(
      left: 16,
      top: 0,
      bottom: 0,
      child: Center(
        child: SafeArea(
          child: IconButton.filledTonal(
            key: const Key('player-unlock-button'),
            tooltip: 'Unlock screen',
            onPressed: _unlockScreen,
            icon: const Icon(Icons.lock_open),
          ),
        ),
      ),
    );
  }

  void _cycleControlsAlignment() {
    final current = ref.read(playerControlsAlignmentProvider);
    final next = switch (current) {
      'center' => 'right',
      'right' => 'left',
      _ => 'center',
    };
    unawaited(
      ref.read(playerControlsAlignmentProvider.notifier).setValue(next),
    );
    final label = switch (next) {
      'left' => 'Nút phát: Bên trái',
      'right' => 'Nút phát: Bên phải',
      _ => 'Nút phát: Ở giữa',
    };
    _showHud(label);
    _scheduleOsdHide();
  }

  void _showMobileMoreOptionsSheet() {
    _osdTimer?.cancel();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF171A21),
      showDragHandle: true,
      builder: (sheetContext) {
        final alignment = ref.read(playerControlsAlignmentProvider);
        final alignmentLabel = switch (alignment) {
          'left' => 'Bên trái',
          'right' => 'Bên phải',
          _ => 'Ở giữa',
        };
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!_isIptv)
                  ListTile(
                    key: const Key('player-more-speed-item'),
                    leading: const Icon(Icons.speed, color: Colors.white),
                    title: const Text(
                      'Tốc độ phát',
                      style: TextStyle(color: Colors.white),
                    ),
                    trailing: Text(
                      '${_playbackSpeed}x',
                      style: const TextStyle(color: Colors.white70),
                    ),
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      _showSpeedSelector();
                    },
                  ),
                if (!_isAudioOnly)
                  ListTile(
                    key: const Key('player-more-aspect-item'),
                    leading: const Icon(Icons.aspect_ratio, color: Colors.white),
                    title: const Text(
                      'Tỷ lệ khung hình',
                      style: TextStyle(color: Colors.white),
                    ),
                    trailing: Text(
                      _aspectPreset.label,
                      style: const TextStyle(color: Colors.white70),
                    ),
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      _cycleAspectPreset();
                    },
                  ),
                if (! _isAudioOnly && ref.read(playerBackgroundAudioProvider))
                  ListTile(
                    key: const Key('player-more-sleep-item'),
                    leading: Icon(
                      _hasActiveSleepTimer
                          ? Icons.bedtime
                          : Icons.bedtime_outlined,
                      color: Colors.white,
                    ),
                    title: const Text(
                      'Hẹn giờ tắt',
                      style: TextStyle(color: Colors.white),
                    ),
                    trailing: Text(
                      _sleepTimerButtonLabel(),
                      style: const TextStyle(color: Colors.white70),
                    ),
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      _showSleepTimerSheet();
                    },
                  ),
                if (!_isAudioOnly)
                  ListTile(
                    key: const Key('player-more-import-cc-item'),
                    leading: const Icon(Icons.upload_file, color: Colors.white),
                    title: const Text(
                      'Nhập phụ đề (.srt, .vtt, .ass)',
                      style: TextStyle(color: Colors.white),
                    ),
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      unawaited(_pickLocalSubtitleFile());
                    },
                  ),
                ListTile(
                  key: const Key('player-more-mute-item'),
                  leading: Icon(_volumeIconData(), color: Colors.white),
                  title: Text(
                    _isMuted || _volume == 0 ? 'Bật tiếng' : 'Tắt tiếng',
                    style: const TextStyle(color: Colors.white),
                  ),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    _toggleMute();
                    _scheduleOsdHide();
                  },
                ),
                ListTile(
                  key: const Key('player-more-align-item'),
                  leading: const Icon(
                    Icons.align_horizontal_center,
                    color: Colors.white,
                  ),
                  title: const Text(
                    'Vị trí nút phát',
                    style: TextStyle(color: Colors.white),
                  ),
                  trailing: Text(
                    alignmentLabel,
                    style: const TextStyle(color: Colors.white70),
                  ),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    _cycleControlsAlignment();
                  },
                ),
                if (!_isAudioOnly)
                  ListTile(
                    key: const Key('player-more-fullscreen-item'),
                    leading: Icon(
                      _isFullscreen ? Icons.fullscreen_exit : Icons.fullscreen,
                      color: Colors.white,
                    ),
                    title: Text(
                      _isFullscreen ? 'Thoát toàn màn hình' : 'Toàn màn hình',
                      style: const TextStyle(color: Colors.white),
                    ),
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      _toggleFullscreen();
                    },
                  ),
              ],
            ),
          ),
        );
      },
    ).whenComplete(_scheduleOsdHide);
  }

  Widget _buildOsdOverlay(
    BuildContext context, {
    required bool canSwitchPrevNext,
  }) {
    final displayPos = _displayPosition;
    final maxSeconds = _duration.inSeconds > 0 ? _duration.inSeconds : 1;
    final sliderValue = displayPos.inSeconds.clamp(0, maxSeconds).toDouble();
    final isTv = DeviceLayout.resolve(context) == DeviceLayoutMode.tv;
    final isPhoneUi = _isMobilePlatform && !isTv;

    return Stack(
      key: const Key('player-osd-overlay'),
      fit: StackFit.expand,
      children: [
        const IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xCC000000),
                  Color(0x22000000),
                  Color(0x22000000),
                  Color(0xDD000000),
                ],
              ),
            ),
          ),
        ),
        SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: 'Back',
                      color: Colors.white,
                      onPressed: _handleBack,
                      icon: const Icon(Icons.arrow_back),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _displayTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                          if (_displaySubtitle != null &&
                              _displaySubtitle!.trim().isNotEmpty)
                            Text(
                              _displaySubtitle!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: Colors.white70),
                            ),
                        ],
                      ),
                    ),
                    if (_isIptv)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.primary,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: const Text(
                          'LIVE',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    if (!isPhoneUi)
                      IconButton(
                        key: const Key('player-controls-align-button'),
                        tooltip: 'Đổi vị trí nút phát (Trái / Giữa / Phải)',
                        color: Colors.white,
                        onPressed: _cycleControlsAlignment,
                        icon: Icon(
                          switch (ref.watch(playerControlsAlignmentProvider)) {
                            'left' => Icons.align_horizontal_left,
                            'right' => Icons.align_horizontal_right,
                            _ => Icons.align_horizontal_center,
                          },
                        ),
                      ),
                    if (!isPhoneUi && !_isAudioOnly)
                      IconButton(
                        key: const Key('player-cc-import-button'),
                        tooltip: 'Import subtitle (.srt, .vtt, .ass)',
                        color: Colors.white,
                        onPressed: () => unawaited(_pickLocalSubtitleFile()),
                        icon: const Icon(Icons.upload_file),
                      ),
                    if (_pipSupported && !_isAudioOnly)
                      IconButton(
                        key: const Key('player-pip-button'),
                        tooltip: 'Picture-in-Picture',
                        color: Colors.white,
                        onPressed: () => unawaited(_enterPipMode()),
                        icon: const Icon(Icons.picture_in_picture_alt),
                      ),
                    if (_isMobilePlatform && !_isAudioOnly)
                      IconButton(
                        key: const Key('player-orientation-button'),
                        tooltip: _isPortraitOrientation
                            ? 'Switch to Landscape'
                            : 'Switch to Portrait',
                        color: Colors.white,
                        onPressed: _toggleOrientation,
                        icon: const Icon(Icons.screen_rotation),
                      ),
                    if (!isPhoneUi && !_isAudioOnly)
                      IconButton(
                        key: const Key('player-fullscreen-button'),
                        tooltip: _isFullscreen
                            ? 'Exit Fullscreen (F)'
                            : 'Fullscreen (F)',
                        color: Colors.white,
                        onPressed: _toggleFullscreen,
                        icon: Icon(
                          _isFullscreen
                              ? Icons.fullscreen_exit
                              : Icons.fullscreen,
                        ),
                      ),
                    IconButton(
                      key: const Key('player-lock-button'),
                      tooltip: 'Lock screen',
                      color: Colors.white,
                      onPressed: _lockScreen,
                      icon: const Icon(Icons.lock_outline),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!_isIptv)
                      Row(
                        children: [
                          Text(
                            _formatDuration(displayPos),
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 12,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                          Expanded(
                            child: SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                trackHeight: 3,
                                thumbShape: const RoundSliderThumbShape(
                                  enabledThumbRadius: 6,
                                ),
                                overlayShape: const RoundSliderOverlayShape(
                                  overlayRadius: 14,
                                ),
                                activeTrackColor:
                                    Theme.of(context).colorScheme.primary,
                                inactiveTrackColor: Colors.white24,
                                thumbColor: Colors.white,
                              ),
                              child: Slider(
                                key: const Key('player-seek-slider'),
                                value: sliderValue,
                                max: maxSeconds.toDouble(),
                                onChangeStart: _duration.inSeconds > 0
                                    ? (_) {
                                        _seekDebounceTimer?.cancel();
                                        _osdTimer?.cancel();
                                        setState(() {
                                          _isScrubbing = true;
                                          _scrubPreviewPosition = displayPos;
                                        });
                                      }
                                    : null,
                                onChanged: _duration.inSeconds > 0
                                    ? (value) {
                                        final target = Duration(
                                          seconds: value.round(),
                                        );
                                        setState(() {
                                          _scrubPreviewPosition = target;
                                          _position = target;
                                        });
                                        final url = _activeStream?.url
                                                .trim()
                                                .toLowerCase() ??
                                            '';
                                        final isRemote =
                                            url.startsWith('http://') ||
                                            url.startsWith('https://');
                                        if (!isRemote) {
                                          _seekDebounceTimer?.cancel();
                                          _seekDebounceTimer = Timer(
                                            const Duration(milliseconds: 180),
                                            () {
                                              if (!mounted || !_isScrubbing) {
                                                return;
                                              }
                                              unawaited(
                                                _dispatchPlayerSeek(target),
                                              );
                                            },
                                          );
                                        }
                                      }
                                    : null,
                                onChangeEnd: _duration.inSeconds > 0
                                    ? (value) {
                                        _seekDebounceTimer?.cancel();
                                        final target = Duration(
                                          seconds: value.round(),
                                        );
                                        _clearPendingSeek();
                                        setState(() {
                                          _isScrubbing = false;
                                          _scrubPreviewPosition = null;
                                          _playbackError = null;
                                          _hasCompletedCurrentEpisode = false;
                                          _position = target;
                                          if (target > Duration.zero) {
                                            _lastValidPosition = target;
                                          }
                                        });
                                        unawaited(_dispatchPlayerSeek(target));
                                        _scheduleOsdHide();
                                      }
                                    : null,
                              ),
                            ),
                          ),
                          Text(
                            _formatDuration(_duration),
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 12,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    FocusTraversalGroup(
                      policy: OrderedTraversalPolicy(),
                      child: Builder(
                        builder: (context) {
                          final alignmentMode = ref.watch(
                            playerControlsAlignmentProvider,
                          );
                          final playbackWidgets = <Widget>[
                            if (canSwitchPrevNext)
                              IconButton(
                                tooltip: _isIptv
                                    ? 'Previous channel'
                                    : 'Previous episode',
                                color: Colors.white,
                                onPressed: () => _handleTrackStep(-1),
                                icon: const Icon(Icons.skip_previous),
                              ),
                            if (!_isIptv)
                              IconButton(
                                tooltip: 'Rewind 10 seconds',
                                color: Colors.white,
                                onPressed: () => unawaited(
                                  _seekRelative(const Duration(seconds: -10)),
                                ),
                                icon: const Icon(Icons.replay_10),
                              ),
                            FilledButton.icon(
                              focusNode: _playPauseFocusNode,
                              style: FilledButton.styleFrom(
                                backgroundColor: Colors.white,
                                foregroundColor: Colors.black,
                                minimumSize: const Size(0, 40),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 8,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(22),
                                ),
                              ),
                              onPressed: () => unawaited(_togglePlayPause()),
                              icon: Icon(
                                _isPlaying ? Icons.pause : Icons.play_arrow,
                              ),
                              label: Text(_isPlaying ? 'Pause' : 'Play'),
                            ),
                            if (!_isIptv)
                              IconButton(
                                tooltip: 'Forward 10 seconds',
                                color: Colors.white,
                                onPressed: () =>
                                    unawaited(_seekRelative(_seekStep)),
                                icon: const Icon(Icons.forward_10),
                              ),
                            if (canSwitchPrevNext)
                              IconButton(
                                tooltip: _isIptv
                                    ? 'Next channel'
                                    : 'Next episode',
                                color: Colors.white,
                                onPressed: () => _handleTrackStep(1),
                                icon: const Icon(Icons.skip_next),
                              ),
                          ];

                          final ghostButtonStyle = TextButton.styleFrom(
                            foregroundColor: Colors.white.withValues(alpha: 0.9),
                            minimumSize: const Size(0, 36),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                            textStyle: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                          );
                          final utilityWidgets = <Widget>[
                            if (!isPhoneUi)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    key: const Key('player-volume-button'),
                                    tooltip: _isMuted || _volume == 0
                                        ? 'Unmute'
                                        : 'Mute',
                                    color: Colors.white,
                                    onPressed: () {
                                      _toggleMute();
                                      _scheduleOsdHide();
                                    },
                                    icon: Icon(_volumeIconData(), size: 20),
                                  ),
                                  SizedBox(
                                    width: 88,
                                    child: SliderTheme(
                                      data: SliderTheme.of(context).copyWith(
                                        trackHeight: 2.5,
                                        thumbShape: const RoundSliderThumbShape(
                                          enabledThumbRadius: 5.5,
                                        ),
                                        overlayShape:
                                            const RoundSliderOverlayShape(
                                          overlayRadius: 12,
                                        ),
                                        activeTrackColor: Colors.white,
                                        inactiveTrackColor: Colors.white24,
                                        thumbColor: Colors.white,
                                      ),
                                      child: Slider(
                                        key: const Key('player-volume-slider'),
                                        value: _isMuted ? 0.0 : _volume,
                                        min: 0,
                                        max: 100,
                                        onChanged: (value) {
                                          _setVolume(value);
                                          _scheduleOsdHide();
                                        },
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            if (!isPhoneUi && !_isIptv)
                              TextButton.icon(
                                key: const Key('player-speed-button'),
                                style: ghostButtonStyle,
                                onPressed: _showSpeedSelector,
                                icon: const Icon(Icons.speed, size: 18),
                                label: Text('${_playbackSpeed}x'),
                              ),
                            if (_isAudioOnly ||
                                (!isPhoneUi &&
                                    ref.watch(playerBackgroundAudioProvider)))
                              TextButton.icon(
                                key: const Key('player-sleep-timer-button'),
                                style: ghostButtonStyle,
                                onPressed: _showSleepTimerSheet,
                                icon: Icon(
                                  _hasActiveSleepTimer
                                      ? Icons.bedtime
                                      : Icons.bedtime_outlined,
                                  size: 18,
                                ),
                                label: Text(_sleepTimerButtonLabel()),
                              ),
                            if (!isPhoneUi && !_isAudioOnly)
                              TextButton.icon(
                                key: const Key('player-aspect-button'),
                                style: ghostButtonStyle,
                                onPressed: _cycleAspectPreset,
                                icon: const Icon(Icons.aspect_ratio, size: 18),
                                label: Text(_aspectPreset.label),
                              ),
                            if (!_isIptv && _episodes.isNotEmpty)
                              TextButton.icon(
                                key: const Key('player-episodes-button'),
                                style: ghostButtonStyle,
                                onPressed: _showEpisodesSheet,
                                icon: const Icon(Icons.playlist_play, size: 18),
                                label: const Text('Episodes'),
                              ),
                            if (!_isIptv && _streams.isNotEmpty)
                              TextButton.icon(
                                style: ghostButtonStyle,
                                onPressed: _showQualitySelector,
                                icon: const Icon(Icons.high_quality, size: 18),
                                label: Text(
                                  _activeStream?.quality ?? 'Quality',
                                ),
                              ),
                            if (!_isIptv && widget.title.trim().isNotEmpty)
                              TextButton.icon(
                                key: const Key('player-switch-source-button'),
                                style: ghostButtonStyle,
                                onPressed: _showSourceSwitchSheet,
                                icon: const Icon(Icons.swap_horiz_rounded,
                                    size: 18),
                                label: const Text('Đổi nguồn'),
                              ),
                            if (!_isAudioOnly)
                              TextButton.icon(
                                key: const Key('player-cc-button'),
                                style: ghostButtonStyle,
                                onPressed: _showSubtitleSelector,
                                icon: Icon(
                                  _isCcEnabled
                                      ? Icons.closed_caption
                                      : Icons.closed_caption_off,
                                  size: 18,
                                ),
                                label: Text(_ccButtonLabel()),
                              ),
                            if (isPhoneUi)
                              TextButton.icon(
                                key: const Key('player-more-options-button'),
                                style: ghostButtonStyle,
                                onPressed: _showMobileMoreOptionsSheet,
                                icon: const Icon(Icons.tune_rounded, size: 18),
                                label: const Text('Thêm'),
                              ),
                          ];

                          if (isPhoneUi && alignmentMode == 'center') {
                            return Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  alignment: WrapAlignment.center,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: playbackWidgets,
                                ),
                                const SizedBox(height: 6),
                                SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      for (final w in utilityWidgets) ...[
                                        w,
                                        const SizedBox(width: 4),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                            );
                          }

                          if (alignmentMode == 'center') {
                            return Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              alignment: WrapAlignment.center,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                ...playbackWidgets,
                                ...utilityWidgets,
                              ],
                            );
                          }

                          final isLeft = alignmentMode == 'left';
                          return LayoutBuilder(
                            builder: (context, constraints) {
                              if (constraints.maxWidth >= 560) {
                                final playbackWrap = Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  alignment: isLeft
                                      ? WrapAlignment.start
                                      : WrapAlignment.end,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: playbackWidgets,
                                );
                                final utilityWrap = Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  alignment: isLeft
                                      ? WrapAlignment.end
                                      : WrapAlignment.start,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: utilityWidgets,
                                );
                                return Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: isLeft
                                      ? [
                                          Expanded(child: playbackWrap),
                                          const SizedBox(width: 12),
                                          Flexible(child: utilityWrap),
                                        ]
                                      : [
                                          Expanded(child: utilityWrap),
                                          const SizedBox(width: 12),
                                          Flexible(child: playbackWrap),
                                        ],
                                );
                              }

                              return Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Align(
                                    alignment: isLeft
                                        ? Alignment.centerLeft
                                        : Alignment.centerRight,
                                    child: Wrap(
                                      spacing: 6,
                                      runSpacing: 6,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: playbackWidgets,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Align(
                                    alignment: isLeft
                                        ? Alignment.centerRight
                                        : Alignment.centerLeft,
                                    child: Wrap(
                                      spacing: 6,
                                      runSpacing: 6,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: utilityWidgets,
                                    ),
                                  ),
                                ],
                              );
                            },
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
