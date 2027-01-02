import 'dart:async';

import 'package:claw_media/app/providers.dart';
import 'package:claw_media/core/player/android_mpv_config.dart';
import 'package:claw_media/core/player/android_safe_player.dart';
import 'package:claw_media/core/plugin_engine/plugin_repository.dart';
import 'package:claw_media/features/player/video_player_screen.dart';
import 'package:claw_media/shared/adaptive_ui/media_poster_image.dart';
import 'package:claw_media/shared/models/media_models.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart' as mk;
import 'package:media_kit_video/media_kit_video.dart' as mkv;

/// TikTok-style vertical swipe video feed for `short` plugins and extended
/// video sources.
///
/// Uses a single active `media_kit` [mk.Player] to keep memory usage low while
/// preloading stream URLs for upcoming items in the background.
class ShortFeedView extends ConsumerStatefulWidget {
  const ShortFeedView({
    super.key,
    required this.pluginId,
    required this.pluginName,
    this.initialItems = const [],
    this.initialCategories = const [],
    this.initialCategoryId,
    this.initialPage = 1,
    this.initialHasNext = false,
    this.initialIndex = 0,
    this.onExit,
    this.playerFactory,
    this.videoControllerFactory,
  });

  final String pluginId;
  final String pluginName;
  final List<MediaItem> initialItems;
  final List<MediaCategory> initialCategories;
  final String? initialCategoryId;
  final int initialPage;
  final bool initialHasNext;
  final int initialIndex;
  final VoidCallback? onExit;
  final mk.Player Function()? playerFactory;
  final mkv.VideoController? Function(mk.Player player)? videoControllerFactory;

  @override
  ConsumerState<ShortFeedView> createState() => _ShortFeedViewState();
}

class _ShortFeedViewState extends ConsumerState<ShortFeedView>
    with WidgetsBindingObserver {
  late final PageController _pageController;
  late final PluginRepository _pluginRepo;

  mk.Player? _player;
  mkv.VideoController? _videoController;
  final List<StreamSubscription<dynamic>> _subscriptions = [];

  List<MediaCategory> _categories = const [];
  String? _selectedCategoryId;
  List<MediaItem> _items = const [];
  int _currentPage = 1;
  bool _hasNext = false;
  bool _isLoadingFeed = false;
  bool _isLoadingMore = false;
  Object? _feedError;

  int _currentIndex = 0;
  int _playRequestToken = 0;
  bool _isResolvingStream = false;
  bool _isBuffering = false;
  bool _isPlaying = false;
  bool _isMuted = false;
  bool _autoNext = true;
  bool _isExpandedFit = false;
  bool _isSpeedBoostActive = false;
  bool _isScrubbing = false;
  double? _scrubValueSeconds;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  Duration? _activeSeekTarget;
  DateTime? _activeSeekExpiresAt;
  Duration? _preSeekOriginPosition;
  Timer? _stalePreSeekGuardTimer;
  bool _isSeekCommandInFlight = false;
  Duration? _queuedSeekTarget;
  int _cumulativeSeekSeconds = 0;
  String? _playbackError;
  bool _showPlayPauseFeedback = false;
  Timer? _feedbackTimer;
  String? _seekIndicatorText;
  Timer? _seekIndicatorTimer;
  Offset? _doubleTapDownPosition;

  List<StreamSource> _activeStreams = const [];
  int _activeStreamIndex = 0;

  final Map<String, List<StreamSource>> _streamCache = {};
  final Map<String, Future<List<StreamSource>>> _streamInFlight = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pluginRepo = ref.read(pluginRepositoryProvider);
    _isMuted = ref.read(appMuteProvider);
    _categories = widget.initialCategories;
    _selectedCategoryId = widget.initialCategoryId;
    _items = List<MediaItem>.from(widget.initialItems);
    _currentPage = widget.initialPage;
    _hasNext = widget.initialHasNext;
    _currentIndex = _items.isEmpty
        ? 0
        : widget.initialIndex.clamp(0, _items.length - 1);
    _pageController = PageController(initialPage: _currentIndex);

    _initPlayer();
    if (_items.isEmpty) {
      unawaited(_loadInitialFeed());
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(_playIndex(_currentIndex));
        if (_categories.isEmpty) {
          unawaited(_loadCategoriesOnly());
        }
      });
    }
  }

  @override
  void didUpdateWidget(covariant ShortFeedView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pluginId != widget.pluginId) {
      _streamCache.clear();
      _streamInFlight.clear();
      _categories = widget.initialCategories;
      _selectedCategoryId = widget.initialCategoryId;
      _items = List<MediaItem>.from(widget.initialItems);
      _currentPage = widget.initialPage;
      _hasNext = widget.initialHasNext;
      _currentIndex = 0;
      if (_pageController.hasClients) {
        _pageController.jumpToPage(0);
      }
      if (_items.isEmpty) {
        unawaited(_loadInitialFeed());
      } else {
        unawaited(_playIndex(0));
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      unawaited(_player?.pause());
    }
  }

  void _initPlayer() {
    try {
      final player = widget.playerFactory?.call() ?? AndroidSafePlayer();
      final controller = widget.videoControllerFactory != null
          ? widget.videoControllerFactory!(player)
          : (kIsWeb
                ? null
                : mkv.VideoController(
                    player,
                    configuration: mkv.VideoControllerConfiguration(
                      enableHardwareAcceleration:
                          defaultTargetPlatform != TargetPlatform.linux,
                    ),
                  ));

      _player = player;
      _videoController = controller;
      unawaited(
        configureAndroidMpvPlayer(
          player,
          cacheSecs: 20,
          demuxerMaxBytes: '32MiB',
          demuxerMaxBackBytes: '16MiB',
          readaheadSecs: 15,
        ),
      );

      _subscriptions.add(
        player.stream.playing.listen((playing) {
          if (!mounted) return;
          setState(() => _isPlaying = playing);
        }),
      );
      _subscriptions.add(
        player.stream.buffering.listen((buffering) {
          if (!mounted) return;
          setState(() => _isBuffering = buffering);
        }),
      );
      _subscriptions.add(
        player.stream.position.listen((position) {
          if (!mounted || _isScrubbing) return;
          final preOrigin = _preSeekOriginPosition;
          if (preOrigin != null &&
              (_stalePreSeekGuardTimer?.isActive ?? false) &&
              (position - preOrigin).abs() <= const Duration(seconds: 3)) {
            return;
          }
          final activeSeek = _activeSeekTarget;
          if (activeSeek != null) {
            final landed =
                (position - activeSeek).abs() <= const Duration(seconds: 4);
            final expired = _activeSeekExpiresAt != null &&
                DateTime.now().isAfter(_activeSeekExpiresAt!) &&
                !_isBuffering &&
                !_isSeekCommandInFlight;
            if (landed || expired) {
              _activeSeekTarget = null;
              _activeSeekExpiresAt = null;
            } else {
              return;
            }
          }
          setState(() => _position = position);
        }),
      );
      _subscriptions.add(
        player.stream.duration.listen((duration) {
          if (!mounted) return;
          setState(() => _duration = duration);
        }),
      );
      _subscriptions.add(
        player.stream.completed.listen((completed) {
          if (!mounted || !completed) return;
          if (_autoNext) {
            unawaited(_advanceToNext());
          } else {
            final activePlayer = _player;
            if (activePlayer != null) {
              unawaited(seekPlayerTo(activePlayer, Duration.zero));
              unawaited(activePlayer.play());
            }
          }
        }),
      );
      _subscriptions.add(
        player.stream.error.listen((error) {
          if (!mounted || error.trim().isEmpty) return;
          unawaited(_handlePlaybackError(error));
        }),
      );
    } catch (error) {
      _playbackError = error.toString();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _feedbackTimer?.cancel();
    _seekIndicatorTimer?.cancel();
    _stalePreSeekGuardTimer?.cancel();
    for (final sub in _subscriptions) {
      unawaited(sub.cancel());
    }
    _subscriptions.clear();
    _pageController.dispose();
    unawaited(_player?.dispose());
    super.dispose();
  }

  Future<void> _loadCategoriesOnly() async {
    try {
      final categories = await _pluginRepo.getCategories(widget.pluginId);
      if (!mounted) return;
      setState(() {
        _categories = categories;
        _selectedCategoryId ??=
            categories.isNotEmpty ? categories.first.id : null;
      });
    } catch (_) {
      // Categories are optional for plugins.
    }
  }

  Future<void> _loadInitialFeed({String? categoryId}) async {
    setState(() {
      _isLoadingFeed = true;
      _feedError = null;
      _playbackError = null;
      _items = const [];
      _currentPage = 1;
      _hasNext = false;
      _currentIndex = 0;
    });
    try {
      final categoriesFuture = _categories.isEmpty
          ? _pluginRepo.getCategories(widget.pluginId).catchError(
                (_) => const <MediaCategory>[],
              )
          : Future.value(_categories);

      final categories = await categoriesFuture;
      final resolvedCategoryId = categoryId ??
          _selectedCategoryId ??
          (categories.isNotEmpty ? categories.first.id : null);

      final pageResult = await _pluginRepo.getHome(
        widget.pluginId,
        page: 1,
        categoryId: resolvedCategoryId,
      );

      if (!mounted) return;
      setState(() {
        _categories = categories;
        _selectedCategoryId = resolvedCategoryId;
        _items = pageResult.items;
        _hasNext = pageResult.hasNext;
        _currentPage = 1;
        _isLoadingFeed = false;
      });

      if (_pageController.hasClients) {
        _pageController.jumpToPage(0);
      }
      if (_items.isNotEmpty) {
        unawaited(_playIndex(0));
      } else {
        unawaited(_player?.stop());
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _feedError = error;
        _isLoadingFeed = false;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_isLoadingMore || !_hasNext) return;
    setState(() => _isLoadingMore = true);
    try {
      final nextPage = _currentPage + 1;
      final result = await _pluginRepo.getHome(
        widget.pluginId,
        page: nextPage,
        categoryId: _selectedCategoryId,
      );
      if (!mounted) return;
      final existingIds = _items.map((e) => e.id).toSet();
      final newItems = result.items
          .where((e) => !existingIds.contains(e.id))
          .toList(growable: false);
      setState(() {
        _currentPage = nextPage;
        _hasNext = result.hasNext;
        _items = [..._items, ...newItems];
        _isLoadingMore = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoadingMore = false);
    }
  }

  Future<List<StreamSource>> _resolveStreamsForItem(MediaItem item) {
    final cached = _streamCache[item.id];
    if (cached != null && cached.isNotEmpty) {
      return Future.value(cached);
    }
    final inFlight = _streamInFlight[item.id];
    if (inFlight != null) {
      return inFlight;
    }

    final future = () async {
      try {
        try {
          final direct = await _pluginRepo.getStream(widget.pluginId, item.id);
          if (direct.streams.isNotEmpty) {
            _streamCache[item.id] = direct.streams;
            return direct.streams;
          }
        } catch (_) {
          // Fall back to getDetail -> getStream for plugins where item.id != episode.id.
        }

        final detail = await _pluginRepo.getDetail(widget.pluginId, item.id);
        for (final server in detail.servers) {
          for (final ep in server.episodes) {
            final result = await _pluginRepo.getStream(widget.pluginId, ep.id);
            if (result.streams.isNotEmpty) {
              _streamCache[item.id] = result.streams;
              return result.streams;
            }
          }
        }
        throw Exception('Không tìm thấy luồng phát cho video này');
      } finally {
        _streamInFlight.remove(item.id);
      }
    }();

    _streamInFlight[item.id] = future;
    return future;
  }

  void _preloadAdjacent(int index) {
    for (var offset = 1; offset <= 2; offset++) {
      final target = index + offset;
      if (target < _items.length) {
        unawaited(
          _resolveStreamsForItem(_items[target]).catchError(
            (_) => const <StreamSource>[],
          ),
        );
      }
    }
    if (_hasNext && !_isLoadingMore && index >= _items.length - 3) {
      unawaited(_loadMore());
    }
  }

  Future<void> _playIndex(int index) async {
    if (index < 0 || index >= _items.length) return;
    final token = ++_playRequestToken;
    final item = _items[index];

    final wasBoosted = _isSpeedBoostActive;
    setState(() {
      _currentIndex = index;
      _isResolvingStream = true;
      _playbackError = null;
      _isSpeedBoostActive = false;
      _position = Duration.zero;
      _duration = Duration.zero;
      _activeSeekTarget = null;
      _activeSeekExpiresAt = null;
      _preSeekOriginPosition = null;
      _stalePreSeekGuardTimer?.cancel();
      _queuedSeekTarget = null;
      _cumulativeSeekSeconds = 0;
      _activeStreams = const [];
      _activeStreamIndex = 0;
    });

    if (wasBoosted) {
      unawaited(_player?.setRate(1.0));
    }

    try {
      await _player?.stop();
    } catch (_) {}

    _preloadAdjacent(index);

    try {
      final streams = await _resolveStreamsForItem(item);
      if (!mounted || token != _playRequestToken) return;

      final playable = streams.where((s) => !s.isEmbed).toList(growable: false);
      if (playable.isEmpty) {
        setState(() {
          _isResolvingStream = false;
          _playbackError =
              'Nguồn này chỉ trả về trình phát nhúng (embed), không hỗ trợ phát trực tiếp.';
        });
        return;
      }

      setState(() {
        _activeStreams = playable;
        _activeStreamIndex = 0;
        _isResolvingStream = false;
      });

      await _openStreamAt(0, token: token);
    } catch (error) {
      if (!mounted || token != _playRequestToken) return;
      setState(() {
        _isResolvingStream = false;
        _playbackError = error.toString();
      });
    }
  }

  Future<void> _openStreamAt(int streamIndex, {required int token}) async {
    final player = _player;
    if (player == null ||
        streamIndex < 0 ||
        streamIndex >= _activeStreams.length) {
      return;
    }
    final source = _activeStreams[streamIndex];
    try {
      await player.open(mk.Media(source.url, httpHeaders: source.headers));
      if (!mounted || token != _playRequestToken) return;
      if (_isMuted) {
        await player.setVolume(0);
      }
    } catch (error) {
      if (!mounted || token != _playRequestToken) return;
      await _handlePlaybackError(error.toString());
    }
  }

  Future<void> _handlePlaybackError(String error) async {
    if (_activeStreamIndex + 1 < _activeStreams.length) {
      final nextIndex = _activeStreamIndex + 1;
      setState(() {
        _activeStreamIndex = nextIndex;
        _playbackError = null;
      });
      await _openStreamAt(nextIndex, token: _playRequestToken);
      return;
    }
    if (!mounted) return;
    setState(() {
      _playbackError = error;
    });
  }

  Future<void> _goToPrevious() async {
    if (!mounted || !_pageController.hasClients) return;
    if (_currentIndex > 0) {
      await _pageController.previousPage(
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Future<void> _advanceToNext() async {
    if (!mounted || !_pageController.hasClients) return;
    if (_currentIndex + 1 < _items.length) {
      await _pageController.nextPage(
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    } else if (_hasNext) {
      await _loadMore();
      if (mounted && _currentIndex + 1 < _items.length) {
        await _pageController.nextPage(
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
        );
      }
    }
  }

  Future<void> _dispatchSeek(Duration target, {Duration? origin}) async {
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
    _activeSeekTarget = target;
    _activeSeekExpiresAt = now.add(const Duration(milliseconds: 1600));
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
        _activeSeekTarget = current;
        _activeSeekExpiresAt =
            DateTime.now().add(const Duration(milliseconds: 1600));
      }
    } catch (_) {
      // Ignore transient seek failures while switching or buffering.
    } finally {
      _isSeekCommandInFlight = false;
    }
  }

  void _seekRelative(Duration offset) {
    final player = _player;
    if (player == null || _duration <= Duration.zero) return;
    final base = _activeSeekTarget ?? _position;
    final rawTarget = base + offset;
    final target = rawTarget < Duration.zero
        ? Duration.zero
        : (rawTarget > _duration ? _duration : rawTarget);
    setState(() => _position = target);
    unawaited(_dispatchSeek(target, origin: base));
  }

  void _triggerSeekWithFeedback(Duration offset) {
    if (_player == null || _duration <= Duration.zero) return;
    final wasIndicatorActive = _seekIndicatorTimer?.isActive ?? false;
    _seekRelative(offset);
    _seekIndicatorTimer?.cancel();
    final delta = offset.inSeconds;
    final isContinuing = wasIndicatorActive &&
        ((_cumulativeSeekSeconds > 0 && delta > 0) ||
            (_cumulativeSeekSeconds < 0 && delta < 0));
    _cumulativeSeekSeconds =
        isContinuing ? _cumulativeSeekSeconds + delta : delta;
    final shown = _cumulativeSeekSeconds;
    setState(() {
      _seekIndicatorText = shown < 0 ? '${shown}s' : '+${shown}s';
    });
    _seekIndicatorTimer = Timer(const Duration(milliseconds: 750), () {
      if (!mounted) return;
      setState(() {
        _seekIndicatorText = null;
        _cumulativeSeekSeconds = 0;
      });
    });
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.pageDown) {
      unawaited(_advanceToNext());
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.pageUp) {
      unawaited(_goToPrevious());
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.space ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.select) {
      _togglePlayPause();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      _triggerSeekWithFeedback(const Duration(seconds: -10));
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      _triggerSeekWithFeedback(const Duration(seconds: 10));
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyM) {
      _toggleMute();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _togglePlayPause() {
    final player = _player;
    if (player == null) return;
    if (_isPlaying) {
      unawaited(player.pause());
    } else {
      unawaited(player.play());
    }
    _feedbackTimer?.cancel();
    setState(() => _showPlayPauseFeedback = true);
    _feedbackTimer = Timer(const Duration(milliseconds: 650), () {
      if (mounted) {
        setState(() => _showPlayPauseFeedback = false);
      }
    });
  }

  void _toggleMute() {
    final nextMuted = !_isMuted;
    setState(() => _isMuted = nextMuted);
    unawaited(_player?.setVolume(nextMuted ? 0 : 100));
  }

  void _startSpeedBoost() {
    if (_isSpeedBoostActive) return;
    setState(() => _isSpeedBoostActive = true);
    unawaited(_player?.setRate(2.0));
  }

  void _endSpeedBoost() {
    if (!_isSpeedBoostActive) return;
    setState(() => _isSpeedBoostActive = false);
    unawaited(_player?.setRate(1.0));
  }

  Future<void> _toggleFavorite(MediaItem item) async {
    final db = ref.read(appDatabaseProvider);
    final added = await db.toggleFavorite(
      pluginId: widget.pluginId,
      itemId: item.id,
      type: item.type ?? 'short',
      title: item.title,
      posterUrl: item.posterUrl,
    );
    ref.invalidate(favoritesListProvider);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 1),
          content: Text(
            added ? 'Đã thêm vào Yêu thích' : 'Đã xóa khỏi Yêu thích',
          ),
        ),
      );
  }

  Future<void> _openCategoryPicker() async {
    if (_categories.isEmpty) return;
    final picked = await showModalBottomSheet<MediaCategory>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: Text(
                  'Chọn danh mục',
                  style: Theme.of(sheetContext).textTheme.titleMedium,
                ),
              ),
              for (final cat in _categories)
                ListTile(
                  leading: Icon(
                    cat.id == _selectedCategoryId
                        ? Icons.check_circle
                        : Icons.circle_outlined,
                  ),
                  title: Text(cat.name),
                  selected: cat.id == _selectedCategoryId,
                  onTap: () => Navigator.of(sheetContext).pop(cat),
                ),
            ],
          ),
        );
      },
    );
    if (picked != null && picked.id != _selectedCategoryId && mounted) {
      setState(() => _selectedCategoryId = picked.id);
      await _loadInitialFeed(categoryId: picked.id);
    }
  }

  Future<void> _openQualityPicker() async {
    if (_activeStreams.length <= 1) return;
    final picked = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: Text(
                  'Chất lượng video',
                  style: Theme.of(sheetContext).textTheme.titleMedium,
                ),
              ),
              for (var i = 0; i < _activeStreams.length; i++)
                ListTile(
                  leading: Icon(
                    i == _activeStreamIndex
                        ? Icons.check_circle
                        : Icons.circle_outlined,
                  ),
                  title: Text(_activeStreams[i].quality ?? 'Mặc định'),
                  selected: i == _activeStreamIndex,
                  onTap: () => Navigator.of(sheetContext).pop(i),
                ),
            ],
          ),
        );
      },
    );
    if (picked != null && picked != _activeStreamIndex && mounted) {
      final resumeAt = _position;
      setState(() => _activeStreamIndex = picked);
      await _openStreamAt(picked, token: _playRequestToken);
      final activePlayer = _player;
      if (resumeAt > Duration.zero && activePlayer != null) {
        await seekPlayerTo(activePlayer, resumeAt);
      }
    }
  }

  void _openDetail(MediaItem item) {
    unawaited(_player?.pause());
    final encodedId = Uri.encodeComponent(item.id);
    GoRouter.maybeOf(context)?.push('/movie/${widget.pluginId}/$encodedId');
  }

  Future<void> _openFullscreenPlayer(MediaItem item) async {
    if (_activeStreams.isEmpty) return;
    await _player?.pause();
    if (!mounted) return;
    await GoRouter.maybeOf(context)?.push(
      '/player',
      extra: VideoPlayerArgs(
        title: item.title,
        streams: _activeStreams,
        initialIndex: _activeStreamIndex,
        pluginId: widget.pluginId,
        itemId: item.id,
        posterUrl: item.posterUrl,
        mediaType: item.type ?? 'movie',
        initialPositionSeconds: _position.inSeconds,
      ),
    );
  }

  String _formatDuration(Duration d) {
    final totalSeconds = d.inSeconds.clamp(0, 86400);
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;
    if (hours > 0) {
      return '$hours:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
    }
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  String? get _selectedCategoryName {
    for (final cat in _categories) {
      if (cat.id == _selectedCategoryId) {
        return cat.name;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoadingFeed) {
      return const ColoredBox(
        color: Colors.black,
        child: Center(
          child: CircularProgressIndicator(color: Colors.white),
        ),
      );
    }

    if (_feedError != null) {
      return ColoredBox(
        color: Colors.black,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.error_outline, color: Colors.white70, size: 42),
                const SizedBox(height: 12),
                Text(
                  'Không thể tải danh sách video:\n$_feedError',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () => _loadInitialFeed(),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Thử lại'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (_items.isEmpty) {
      return ColoredBox(
        color: Colors.black,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.videocam_off_outlined,
                  color: Colors.white54, size: 44),
              const SizedBox(height: 12),
              const Text(
                'Không có video nào trong danh mục này.',
                style: TextStyle(color: Colors.white70),
              ),
              if (_categories.isNotEmpty) ...[
                const SizedBox(height: 12),
                FilledButton.tonal(
                  onPressed: _openCategoryPicker,
                  child: const Text('Đổi danh mục'),
                ),
              ],
            ],
          ),
        ),
      );
    }

    return Focus(
      key: const Key('short-feed-focus'),
      autofocus: true,
      onKeyEvent: _handleKeyEvent,
      child: ColoredBox(
        color: Colors.black,
        child: Stack(
        fit: StackFit.expand,
        children: [
          PageView.builder(
            key: const Key('short-feed-pageview'),
            controller: _pageController,
            scrollDirection: Axis.vertical,
            itemCount: _items.length,
            onPageChanged: (index) => unawaited(_playIndex(index)),
            itemBuilder: (context, index) {
              final item = _items[index];
              final isActive = index == _currentIndex;
              return _buildFeedPage(item, isActive: isActive);
            },
          ),
          // Top overlay: Back button (if standalone) & Category selector
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(
                  children: [
                    if (widget.onExit != null)
                      IconButton(
                        key: const Key('short-feed-exit'),
                        onPressed: widget.onExit,
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.black45,
                          foregroundColor: Colors.white,
                        ),
                        icon: const Icon(Icons.arrow_back),
                      ),
                    if (widget.onExit != null) const SizedBox(width: 8),
                    if (_categories.isNotEmpty)
                      ActionChip(
                        key: const Key('short-feed-category-chip'),
                        backgroundColor: Colors.black54,
                        side: const BorderSide(color: Colors.white24),
                        avatar: const Icon(
                          Icons.category_outlined,
                          size: 16,
                          color: Colors.white,
                        ),
                        label: Text(
                          '${_selectedCategoryName ?? 'Danh mục'} ▾',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        onPressed: _openCategoryPicker,
                      ),
                    const Spacer(),
                    if (_items.isNotEmpty) ...[
                      IconButton(
                        key: const Key('short-feed-fit-button'),
                        tooltip: _isExpandedFit ? 'Vừa khung' : 'Tràn viền',
                        onPressed: () =>
                            setState(() => _isExpandedFit = !_isExpandedFit),
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.black45,
                          foregroundColor: Colors.white,
                        ),
                        icon: Icon(
                          _isExpandedFit
                              ? Icons.fit_screen
                              : Icons.aspect_ratio,
                        ),
                      ),
                      const SizedBox(width: 6),
                      IconButton(
                        key: const Key('short-feed-fullscreen-button'),
                        tooltip: 'Toàn màn hình',
                        onPressed: _activeStreams.isEmpty
                            ? null
                            : () => unawaited(
                                  _openFullscreenPlayer(
                                    _items[_currentIndex.clamp(
                                      0,
                                      _items.length - 1,
                                    )],
                                  ),
                                ),
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.black45,
                          foregroundColor: Colors.white,
                        ),
                        icon: const Icon(Icons.fullscreen),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black45,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          '${_currentIndex + 1}/${_items.length}${_hasNext ? '+' : ''}',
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
          ),
        ],
      ),
      ),
    );
  }

  Widget _buildFeedPage(MediaItem item, {required bool isActive}) {
    final controller = _videoController;
    final favorites = ref.watch(favoritesListProvider).valueOrNull ?? const [];
    final isFavorited = favorites.any(
      (entry) => entry.pluginId == widget.pluginId && entry.itemId == item.id,
    );
    final durationSeconds = _duration.inSeconds.toDouble();
    final effectivePos = _activeSeekTarget ?? _position;
    final currentSeconds = _isScrubbing
        ? (_scrubValueSeconds ?? effectivePos.inSeconds.toDouble())
        : effectivePos.inSeconds.toDouble();
    final clampedSeconds = durationSeconds > 0
        ? currentSeconds.clamp(0.0, durationSeconds)
        : 0.0;

    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: isActive ? _togglePlayPause : null,
            onDoubleTapDown: isActive
                ? (details) => _doubleTapDownPosition = details.localPosition
                : null,
            onDoubleTap: isActive
                ? () {
                    final width = MediaQuery.sizeOf(context).width;
                    final tapX = _doubleTapDownPosition?.dx ?? width * 0.5;
                    final offset = tapX < width * 0.5
                        ? const Duration(seconds: -10)
                        : const Duration(seconds: 10);
                    _triggerSeekWithFeedback(offset);
                  }
                : null,
            onLongPressStart: isActive ? (_) => _startSpeedBoost() : null,
            onLongPressEnd: isActive ? (_) => _endSpeedBoost() : null,
            onLongPressCancel: isActive ? _endSpeedBoost : null,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (item.posterUrl != null && item.posterUrl!.isNotEmpty)
                  MediaPosterImage(
                    posterUrl: item.posterUrl,
                    fallbackIcon: Icons.smart_display_outlined,
                    headers: item.posterHeaders,
                    borderRadius: BorderRadius.zero,
                  ),
                if (isActive && controller != null && _playbackError == null)
                  SizedBox.expand(
                    child: mkv.Video(
                      controller: controller,
                      fit: _isExpandedFit ? BoxFit.cover : BoxFit.contain,
                      controls: mkv.NoVideoControls,
                    ),
                  ),
              ],
            ),
          ),
        ),
          // Subtle bottom gradient for readability
          const Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 220,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, Colors.black87],
                  ),
                ),
              ),
            ),
          ),
          // 2.0x speed boost pill (long-press TikTok style)
          if (isActive && _isSpeedBoostActive)
            Positioned(
              top: 64,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  key: const Key('short-feed-speed-boost-pill'),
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
          if (isActive && _seekIndicatorText != null)
            Center(
              child: Container(
                key: const Key('short-feed-seek-feedback-pill'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: Colors.black87,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _seekIndicatorText!.startsWith('-')
                          ? Icons.replay_10
                          : Icons.forward_10,
                      color: Colors.white,
                      size: 20,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _seekIndicatorText!,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          // Loading / Buffering indicator
          if (isActive &&
              (_isResolvingStream || _isBuffering) &&
              _playbackError == null)
            const Center(
              child: CircularProgressIndicator(color: Colors.white),
            ),
          // Play/Pause tap feedback
          if (isActive &&
              (_showPlayPauseFeedback ||
                  (!_isPlaying &&
                      !_isResolvingStream &&
                      !_isBuffering &&
                      _playbackError == null)))
            Center(
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: const BoxDecoration(
                  color: Colors.black54,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  _isPlaying ? Icons.pause : Icons.play_arrow,
                  color: Colors.white,
                  size: 44,
                ),
              ),
            ),
          // Error overlay
          if (isActive && _playbackError != null)
            Center(
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 28),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.black87,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.white24),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.warning_amber_rounded,
                        color: Colors.amber, size: 36),
                    const SizedBox(height: 8),
                    Text(
                      _playbackError!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white70, fontSize: 13),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      children: [
                        FilledButton.tonal(
                          onPressed: () => unawaited(_playIndex(_currentIndex)),
                          child: const Text('Thử lại'),
                        ),
                        FilledButton(
                          onPressed: () => unawaited(_advanceToNext()),
                          child: const Text('Video tiếp'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          // Right-side action rail
          if (isActive)
            Positioned(
              right: 12,
              bottom: 84,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _ActionRailButton(
                    key: const Key('short-feed-favorite-button'),
                    icon: isFavorited ? Icons.favorite : Icons.favorite_border,
                    iconColor: isFavorited ? Colors.redAccent : null,
                    label: isFavorited ? 'Đã thích' : 'Yêu thích',
                    onTap: () => unawaited(_toggleFavorite(item)),
                  ),
                  const SizedBox(height: 14),
                  _ActionRailButton(
                    icon: _isMuted ? Icons.volume_off : Icons.volume_up,
                    label: _isMuted ? 'Tắt tiếng' : 'Âm thanh',
                    onTap: _toggleMute,
                  ),
                  const SizedBox(height: 14),
                  _ActionRailButton(
                    icon: _autoNext ? Icons.skip_next : Icons.repeat_one,
                    label: _autoNext ? 'Tự chuyển' : 'Lặp lại',
                    onTap: () => setState(() => _autoNext = !_autoNext),
                  ),
                  if (_activeStreams.length > 1) ...[
                    const SizedBox(height: 14),
                    _ActionRailButton(
                      icon: Icons.high_quality_outlined,
                      label: _activeStreams[_activeStreamIndex].quality ?? 'HD',
                      onTap: _openQualityPicker,
                    ),
                  ],
                  const SizedBox(height: 14),
                  _ActionRailButton(
                    icon: Icons.open_in_full,
                    label: 'Chi tiết',
                    onTap: () => _openDetail(item),
                  ),
                ],
              ),
            ),
          // Bottom metadata + seek bar
          Positioned(
            left: 14,
            right: isActive ? 74 : 14,
            bottom: 24,
            child: SafeArea(
              top: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    widget.pluginName,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    item.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (isActive && durationSeconds > 0) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        IconButton(
                          key: const Key('short-feed-rewind-10s-button'),
                          tooltip: 'Tua lùi 10s',
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 32,
                            minHeight: 32,
                          ),
                          visualDensity: VisualDensity.compact,
                          onPressed: () => _triggerSeekWithFeedback(
                            const Duration(seconds: -10),
                          ),
                          icon: const Icon(
                            Icons.replay_10,
                            color: Colors.white,
                            size: 22,
                          ),
                        ),
                        Expanded(
                          child: SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              trackHeight: 2.5,
                              thumbShape: const RoundSliderThumbShape(
                                enabledThumbRadius: 6,
                              ),
                              overlayShape: const RoundSliderOverlayShape(
                                overlayRadius: 12,
                              ),
                              activeTrackColor: Colors.white,
                              inactiveTrackColor: Colors.white30,
                              thumbColor: Colors.white,
                            ),
                            child: Slider(
                              value: clampedSeconds,
                              min: 0,
                              max: durationSeconds,
                              onChangeStart: (v) {
                                setState(() {
                                  _isScrubbing = true;
                                  _scrubValueSeconds = v;
                                });
                              },
                              onChanged: (v) {
                                setState(() => _scrubValueSeconds = v);
                              },
                              onChangeEnd: (v) {
                                final origin = _position;
                                final target = Duration(seconds: v.round());
                                setState(() {
                                  _isScrubbing = false;
                                  _scrubValueSeconds = null;
                                  _position = target;
                                });
                                unawaited(_dispatchSeek(target, origin: origin));
                              },
                            ),
                          ),
                        ),
                        IconButton(
                          key: const Key('short-feed-forward-10s-button'),
                          tooltip: 'Tua tới 10s',
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 32,
                            minHeight: 32,
                          ),
                          visualDensity: VisualDensity.compact,
                          onPressed: () => _triggerSeekWithFeedback(
                            const Duration(seconds: 10),
                          ),
                          icon: const Icon(
                            Icons.forward_10,
                            color: Colors.white,
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '${_formatDuration(Duration(seconds: clampedSeconds.round()))} / ${_formatDuration(_duration)}',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
    );
  }
}

class _ActionRailButton extends StatelessWidget {
  const _ActionRailButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.iconColor,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: const BoxDecoration(
                color: Colors.black45,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: iconColor ?? Colors.white, size: 24),
            ),
            const SizedBox(height: 3),
            Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.w500,
                shadows: [Shadow(color: Colors.black, blurRadius: 4)],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
