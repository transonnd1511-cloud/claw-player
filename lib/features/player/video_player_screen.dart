import 'dart:async';

import 'package:claw_media/app/providers.dart';
import 'package:claw_media/core/plugin_engine/plugin_repository.dart';
import 'package:claw_media/core/storage/app_database.dart';
import 'package:claw_media/shared/models/media_models.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart' as mk;
import 'package:media_kit_video/media_kit_video.dart' as mkv;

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
}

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
    this.playerFactory,
    this.videoControllerFactory,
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
  final mk.Player Function()? playerFactory;
  final mkv.VideoController? Function(mk.Player player)? videoControllerFactory;

  @override
  ConsumerState<VideoPlayerScreen> createState() => _VideoPlayerScreenState();
}

class _VideoPlayerScreenState extends ConsumerState<VideoPlayerScreen> {
  static const Duration _seekStep = Duration(seconds: 10);
  static const Duration _osdAutoHideDelay = Duration(seconds: 5);
  static const Duration _historySaveInterval = Duration(seconds: 10);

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

  late List<StreamSource> _streams;
  late int _currentStreamIndex;
  late int _currentChannelIndex;
  int? _currentEpisodeIndex;
  String? _currentEpisodeId;
  String? _currentEpisodeName;
  int _selectedSubtitleIndex = -1;

  bool _osdVisible = true;
  bool _isPlaying = false;
  bool _isBuffering = false;
  bool _isSwitchingEpisode = false;
  bool _pendingInitialSeek = false;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  String? _playbackError;

  bool get _isIptv => widget.channels.isNotEmpty;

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

  @override
  void initState() {
    super.initState();
    _db = ref.read(appDatabaseProvider);
    _pluginRepo = ref.read(pluginRepositoryProvider);
    _streams = List<StreamSource>.of(widget.streams);
    _currentChannelIndex = widget.channels.isEmpty
        ? 0
        : widget.initialIndex.clamp(0, widget.channels.length - 1);
    _currentStreamIndex = _streams.isEmpty
        ? 0
        : widget.initialIndex.clamp(0, _streams.length - 1);
    _currentEpisodeIndex = widget.initialEpisodeIndex;
    _currentEpisodeId = widget.episodeId;
    _currentEpisodeName = widget.episodeName;
    if (widget.initialPositionSeconds > 0) {
      _position = Duration(seconds: widget.initialPositionSeconds);
      _pendingInitialSeek = true;
    }

    _initPlayer();
    _startHistoryTimer();
    _scheduleOsdHide();
  }

  void _initPlayer() {
    try {
      final player = widget.playerFactory?.call() ?? mk.Player();
      final controller = widget.videoControllerFactory != null
          ? widget.videoControllerFactory!(player)
          : mkv.VideoController(player);
      _player = player;
      _videoController = controller;

      _subscriptions.add(
        player.stream.playing.listen((playing) {
          if (!mounted) return;
          setState(() => _isPlaying = playing);
          if (playing) {
            _scheduleOsdHide();
          } else {
            _osdTimer?.cancel();
          }
        }),
      );
      _subscriptions.add(
        player.stream.position.listen((position) {
          if (!mounted) return;
          setState(() => _position = position);
        }),
      );
      _subscriptions.add(
        player.stream.duration.listen((duration) {
          if (!mounted) return;
          setState(() => _duration = duration);
          if (_pendingInitialSeek && duration > Duration.zero) {
            _pendingInitialSeek = false;
            final target = Duration(seconds: widget.initialPositionSeconds);
            if (target < duration) {
              player.seek(target);
            }
          }
        }),
      );
      _subscriptions.add(
        player.stream.buffering.listen((buffering) {
          if (!mounted) return;
          setState(() => _isBuffering = buffering);
        }),
      );
      _subscriptions.add(
        player.stream.error.listen((error) {
          if (!mounted || error.trim().isEmpty) return;
          setState(() => _playbackError = error);
        }),
      );

      unawaited(_openCurrentMedia());
    } catch (error) {
      _playerError = error;
    }
  }

  Future<void> _openCurrentMedia({Duration? resumeAt}) async {
    final player = _player;
    if (player == null) return;

    setState(() => _playbackError = null);

    try {
      if (_isIptv) {
        final channel = _activeChannel;
        if (channel == null) return;
        await player.open(
          mk.Media(
            channel.streamUrl,
            httpHeaders: channel.headers,
          ),
        );
      } else {
        final source = _activeStream;
        if (source == null) return;
        await player.open(
          mk.Media(
            source.url,
            httpHeaders: source.headers,
          ),
        );
        if (resumeAt != null && resumeAt > Duration.zero) {
          await player.seek(resumeAt);
        } else if (_pendingInitialSeek && widget.initialPositionSeconds > 0) {
          await player.seek(Duration(seconds: widget.initialPositionSeconds));
        }

        if (source.subtitles.isNotEmpty) {
          final subIndex = (_selectedSubtitleIndex >= 0 &&
                  _selectedSubtitleIndex < source.subtitles.length)
              ? _selectedSubtitleIndex
              : 0;
          _selectedSubtitleIndex = subIndex;
          final sub = source.subtitles[subIndex];
          await player.setSubtitleTrack(
            mk.SubtitleTrack.uri(
              sub.url,
              title: sub.label,
              language: sub.lang,
            ),
          );
        } else {
          _selectedSubtitleIndex = -1;
          await player.setSubtitleTrack(mk.SubtitleTrack.no());
        }
      }
    } catch (error) {
      if (mounted) {
        setState(() => _playbackError = error.toString());
      }
    }
  }

  void _startHistoryTimer() {
    if (widget.pluginId == null || (!_isIptv && widget.itemId == null)) {
      return;
    }
    _historyTimer = Timer.periodic(_historySaveInterval, (_) {
      unawaited(_saveHistory(invalidateProvider: true));
    });
  }

  Future<void> _saveHistory({bool invalidateProvider = false}) async {
    final pluginId = widget.pluginId;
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
        final itemId = widget.itemId;
        if (itemId == null) return;
        await _db.upsertHistory(
          pluginId: pluginId,
          itemId: itemId,
          type: widget.mediaType ?? 'movie',
          title: widget.title,
          posterUrl: widget.posterUrl,
          lastEpisodeOrChapterId: _currentEpisodeId,
          lastEpisodeOrChapterName: _currentEpisodeName,
          positionSeconds: _position.inSeconds,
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
    if (!_osdVisible || !_isPlaying) return;
    _osdTimer = Timer(_osdAutoHideDelay, () {
      if (!mounted) return;
      setState(() => _osdVisible = false);
      _playerFocusNode.requestFocus();
    });
  }

  void _toggleOsd() {
    setState(() => _osdVisible = !_osdVisible);
    if (_osdVisible) {
      _scheduleOsdHide();
    } else {
      _osdTimer?.cancel();
      _playerFocusNode.requestFocus();
    }
  }

  void _revealOsd() {
    if (!_osdVisible) {
      setState(() => _osdVisible = true);
    }
    _scheduleOsdHide();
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

  Future<void> _seekRelative(Duration offset) async {
    _revealOsd();
    var target = _position + offset;
    if (target < Duration.zero) {
      target = Duration.zero;
    }
    if (_duration > Duration.zero && target > _duration) {
      target = _duration;
    }
    setState(() => _position = target);
    await _player?.seek(target);
  }

  Future<void> _switchChannel(int delta) async {
    if (widget.channels.length <= 1) return;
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

  Future<void> _switchEpisode(int delta) async {
    if (widget.episodes.length <= 1 ||
        widget.pluginId == null ||
        _currentEpisodeIndex == null ||
        _isSwitchingEpisode) {
      return;
    }
    final nextIndex = _currentEpisodeIndex! + delta;
    if (nextIndex < 0 || nextIndex >= widget.episodes.length) {
      return;
    }

    _revealOsd();
    final nextEpisode = widget.episodes[nextIndex];
    setState(() => _isSwitchingEpisode = true);
    try {
      final result = await _pluginRepo.getStream(
        widget.pluginId!,
        nextEpisode.id,
      );
      if (!mounted) return;
      setState(() {
        _currentEpisodeIndex = nextIndex;
        _currentEpisodeId = nextEpisode.id;
        _currentEpisodeName = nextEpisode.name;
        _streams = List<StreamSource>.of(result.streams);
        _currentStreamIndex = 0;
        _selectedSubtitleIndex = -1;
        _position = Duration.zero;
        _duration = Duration.zero;
        _pendingInitialSeek = false;
        _isSwitchingEpisode = false;
      });
      await _openCurrentMedia();
      await _saveHistory(invalidateProvider: true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isSwitchingEpisode = false;
        _playbackError = error.toString();
      });
    }
  }

  void _handleTrackStep(int delta) {
    if (_isIptv) {
      unawaited(_switchChannel(delta));
    } else if (widget.episodes.length > 1) {
      unawaited(_switchEpisode(delta));
    }
  }

  Future<void> _selectQuality(int index) async {
    if (index < 0 || index >= _streams.length || index == _currentStreamIndex) {
      return;
    }
    final resumeAt = _position;
    setState(() {
      _currentStreamIndex = index;
      _pendingInitialSeek = false;
    });
    await _openCurrentMedia(resumeAt: resumeAt);
  }

  Future<void> _selectSubtitle(int index) async {
    final source = _activeStream;
    setState(() => _selectedSubtitleIndex = index);
    final player = _player;
    if (player == null) return;

    if (index < 0 || source == null || index >= source.subtitles.length) {
      await player.setSubtitleTrack(mk.SubtitleTrack.no());
      return;
    }
    final sub = source.subtitles[index];
    await player.setSubtitleTrack(
      mk.SubtitleTrack.uri(
        sub.url,
        title: sub.label,
        language: sub.lang,
      ),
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
    final subtitles = _activeStream?.subtitles ?? const <SubtitleTrack>[];
    _osdTimer?.cancel();
    final selected = await showDialog<int>(
      context: context,
      builder: (dialogContext) {
        return SimpleDialog(
          title: const Text('Select Subtitles'),
          children: [
            SimpleDialogOption(
              onPressed: () => Navigator.of(dialogContext).pop(-1),
              child: Row(
                children: [
                  Icon(
                    _selectedSubtitleIndex == -1
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                    size: 18,
                  ),
                  const SizedBox(width: 12),
                  const Text('Off'),
                ],
              ),
            ),
            for (var i = 0; i < subtitles.length; i++)
              SimpleDialogOption(
                onPressed: () => Navigator.of(dialogContext).pop(i),
                child: Row(
                  children: [
                    Icon(
                      i == _selectedSubtitleIndex
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                      size: 18,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        subtitles[i].lang != null &&
                                subtitles[i].lang!.trim().isNotEmpty
                            ? '${subtitles[i].label} (${subtitles[i].lang})'
                            : subtitles[i].label,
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
      await _selectSubtitle(selected);
    }
    _scheduleOsdHide();
  }

  Future<void> _handleBack() async {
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
    for (final sub in _subscriptions) {
      sub.cancel();
    }
    unawaited(_saveHistory());
    _player?.dispose();
    _playerFocusNode.dispose();
    _playPauseFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final canSwitchPrevNext = _isIptv
        ? widget.channels.length > 1
        : widget.episodes.length > 1 && widget.pluginId != null;

    return Shortcuts(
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
        const SingleActivator(LogicalKeyboardKey.arrowDown):
            _osdVisible
                ? const _FocusOsdControlsIntent()
                : const _SwitchTrackIntent(1),
        const SingleActivator(LogicalKeyboardKey.mediaPlayPause):
            const _PlayPauseIntent(),
        const SingleActivator(LogicalKeyboardKey.escape):
            const _BackOrHideOsdIntent(),
        const SingleActivator(LogicalKeyboardKey.goBack):
            const _BackOrHideOsdIntent(),
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          _ToggleOsdIntent: CallbackAction<_ToggleOsdIntent>(
            onInvoke: (_) {
              _toggleOsd();
              return null;
            },
          ),
          _SeekRelativeIntent: CallbackAction<_SeekRelativeIntent>(
            onInvoke: (intent) {
              unawaited(_seekRelative(intent.offset));
              return null;
            },
          ),
          _SwitchTrackIntent: CallbackAction<_SwitchTrackIntent>(
            onInvoke: (intent) {
              _handleTrackStep(intent.delta);
              return null;
            },
          ),
          _PlayPauseIntent: CallbackAction<_PlayPauseIntent>(
            onInvoke: (_) {
              unawaited(_togglePlayPause());
              return null;
            },
          ),
          _FocusOsdControlsIntent: CallbackAction<_FocusOsdControlsIntent>(
            onInvoke: (_) {
              if (_osdVisible) {
                _playPauseFocusNode.requestFocus();
                _scheduleOsdHide();
              }
              return null;
            },
          ),
          _BackOrHideOsdIntent: CallbackAction<_BackOrHideOsdIntent>(
            onInvoke: (_) {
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
            body: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _toggleOsd,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _buildVideoSurface(),
                  if (_isBuffering || _isSwitchingEpisode)
                    const Center(
                      child: CircularProgressIndicator(),
                    ),
                  if (_playbackError != null)
                    Center(
                      child: Container(
                        margin: const EdgeInsets.all(24),
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.black87,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          'Playback error: $_playbackError',
                          style: const TextStyle(color: Colors.white),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  if (_osdVisible)
                    _buildOsdOverlay(
                      context,
                      canSwitchPrevNext: canSwitchPrevNext,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildVideoSurface() {
    if (_videoController != null) {
      return Center(
        child: mkv.Video(
          controller: _videoController!,
          controls: mkv.NoVideoControls,
        ),
      );
    }

    return Container(
      color: Colors.black,
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.ondemand_video,
            size: 56,
            color: Colors.white54,
          ),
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
  }

  Widget _buildOsdOverlay(
    BuildContext context, {
    required bool canSwitchPrevNext,
  }) {
    final subtitles = _activeStream?.subtitles ?? const <SubtitleTrack>[];
    final maxSeconds = _duration.inSeconds > 0 ? _duration.inSeconds : 1;
    final sliderValue = _position.inSeconds.clamp(0, maxSeconds).toDouble();

    return Container(
      key: const Key('player-osd-overlay'),
      decoration: const BoxDecoration(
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
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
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
                          style:
                              Theme.of(context).textTheme.titleMedium?.copyWith(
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
                            style:
                                Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: Colors.white70,
                                    ),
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
                          _formatDuration(_position),
                          style: const TextStyle(color: Colors.white70),
                        ),
                        Expanded(
                          child: Slider(
                            value: sliderValue,
                            max: maxSeconds.toDouble(),
                            onChanged: _duration.inSeconds > 0
                                ? (value) {
                                    final target =
                                        Duration(seconds: value.round());
                                    setState(() => _position = target);
                                    _player?.seek(target);
                                    _scheduleOsdHide();
                                  }
                                : null,
                          ),
                        ),
                        Text(
                          _formatDuration(_duration),
                          style: const TextStyle(color: Colors.white70),
                        ),
                      ],
                    ),
                  FocusTraversalGroup(
                    policy: OrderedTraversalPolicy(),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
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
                            onPressed: () => unawaited(_seekRelative(_seekStep)),
                            icon: const Icon(Icons.forward_10),
                          ),
                        if (canSwitchPrevNext)
                          IconButton(
                            tooltip: _isIptv ? 'Next channel' : 'Next episode',
                            color: Colors.white,
                            onPressed: () => _handleTrackStep(1),
                            icon: const Icon(Icons.skip_next),
                          ),
                        if (!_isIptv && _streams.isNotEmpty)
                          OutlinedButton.icon(
                            onPressed: _showQualitySelector,
                            icon: const Icon(Icons.high_quality, size: 18),
                            label: Text(
                              _activeStream?.quality ?? 'Quality',
                            ),
                          ),
                        if (!_isIptv && subtitles.isNotEmpty)
                          OutlinedButton.icon(
                            onPressed: _showSubtitleSelector,
                            icon: const Icon(Icons.subtitles, size: 18),
                            label: Text(
                              _selectedSubtitleIndex >= 0 &&
                                      _selectedSubtitleIndex < subtitles.length
                                  ? subtitles[_selectedSubtitleIndex].label
                                  : 'Subtitles',
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
