import 'dart:async';

import 'package:claw_media/app/providers.dart';
import 'package:claw_media/core/plugin_engine/plugin_repository.dart';
import 'package:claw_media/core/storage/app_database.dart';
import 'package:claw_media/features/player/video_player_screen.dart';
import 'package:claw_media/shared/adaptive_ui/device_layout.dart';
import 'package:claw_media/shared/adaptive_ui/skeleton_loader.dart';
import 'package:claw_media/shared/adaptive_ui/tv_focus_card.dart';
import 'package:claw_media/shared/models/media_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Displays movie metadata, favorite status, episode server selector, and
/// D-pad focusable episode grid, resolving streams via [PluginRepository]
/// and persisting watch history before opening [VideoPlayerScreen].
class MovieDetailScreen extends ConsumerStatefulWidget {
  const MovieDetailScreen({
    super.key,
    required this.pluginId,
    required this.itemId,
    this.title,
    this.posterUrl,
  });

  final String pluginId;
  final String itemId;
  final String? title;
  final String? posterUrl;

  @override
  ConsumerState<MovieDetailScreen> createState() => _MovieDetailScreenState();
}

class _MovieDetailScreenState extends ConsumerState<MovieDetailScreen> {
  static const int _episodeRangeSize = 50;

  bool _isLoading = true;
  Object? _error;
  MediaDetail? _detail;
  int _selectedServerIndex = 0;
  int _selectedEpisodeRangeIndex = 0;
  bool _didAutoSelectHistoryRange = false;
  final TextEditingController _episodeSearchController = TextEditingController();

  bool _isFavorite = false;
  bool _isTogglingFavorite = false;
  bool _isDownloadingAll = false;
  HistoryEntry? _historyEntry;
  String? _resolvingEpisodeId;

  static String _normalizeEpisodeName(String raw) {
    return raw.trim().toLowerCase().replaceAllMapped(
          RegExp(r'\b0+(\d+)'),
          (m) => m.group(1)!,
        );
  }

  static bool _matchesHistoryEpisode(HistoryEntry? entry, Episode episode) {
    if (entry == null) return false;
    if (entry.lastEpisodeOrChapterId != null &&
        entry.lastEpisodeOrChapterId == episode.id) {
      return true;
    }
    final savedName = entry.lastEpisodeOrChapterName;
    if (savedName != null && savedName.trim().isNotEmpty) {
      return _normalizeEpisodeName(savedName) ==
          _normalizeEpisodeName(episode.name);
    }
    return false;
  }

  String _resolvedMediaType() {
    final plugins =
        ref.read(availablePluginsProvider(null)).valueOrNull ?? const [];
    for (final p in plugins) {
      if (p.pluginId == widget.pluginId && p.type.trim().isNotEmpty) {
        return p.type;
      }
    }
    return 'movie';
  }

  @override
  void initState() {
    super.initState();
    _loadInitial();
  }

  @override
  void dispose() {
    _episodeSearchController.dispose();
    super.dispose();
  }

  void _syncRangeToHistory() {
    if (_didAutoSelectHistoryRange) return;
    final detail = _detail;
    final history = _historyEntry;
    if (detail == null || history == null || detail.servers.isEmpty) return;

    final activeServerIndex =
        _selectedServerIndex.clamp(0, detail.servers.length - 1);
    final episodes = detail.servers[activeServerIndex].episodes;
    final idx = episodes.indexWhere((e) => _matchesHistoryEpisode(history, e));
    if (idx >= 0) {
      _selectedEpisodeRangeIndex = idx ~/ _episodeRangeSize;
      _didAutoSelectHistoryRange = true;
    }
  }

  Future<void> _loadInitial() async {
    await Future.wait([
      _loadDetail(),
      _loadLocalMetadata(),
    ]);
  }

  Future<void> _loadLocalMetadata() async {
    final db = ref.read(appDatabaseProvider);
    try {
      final fav = await db.isFavorite(widget.pluginId, widget.itemId);
      final entries = await db.getHistory();
      HistoryEntry? history;
      for (final entry in entries) {
        if (entry.pluginId == widget.pluginId &&
            entry.itemId == widget.itemId) {
          history = entry;
          break;
        }
      }
      if (!mounted) return;
      setState(() {
        _isFavorite = fav;
        _historyEntry = history;
        _syncRangeToHistory();
      });
    } catch (_) {
      // Ignore local metadata lookup errors so detail loading continues.
    }
  }

  Future<void> _loadDetail() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final detail = await ref
          .read(pluginRepositoryProvider)
          .getDetail(widget.pluginId, widget.itemId);
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _selectedServerIndex = 0;
        _selectedEpisodeRangeIndex = 0;
        _syncRangeToHistory();
        _isLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _isLoading = false;
      });
    }
  }

  Future<void> _toggleFavorite() async {
    if (_isTogglingFavorite) return;
    final detail = _detail;
    final effectiveTitle = detail?.title ?? widget.title ?? widget.itemId;
    final effectivePoster = detail?.posterUrl ?? widget.posterUrl;

    setState(() => _isTogglingFavorite = true);
    try {
      final nextState = await ref.read(appDatabaseProvider).toggleFavorite(
            pluginId: widget.pluginId,
            itemId: widget.itemId,
            type: _resolvedMediaType(),
            title: effectiveTitle,
            posterUrl: effectivePoster,
          );
      ref.invalidate(favoritesListProvider);
      if (!mounted) return;
      setState(() {
        _isFavorite = nextState;
        _isTogglingFavorite = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _isTogglingFavorite = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to update favorite: $error')),
      );
    }
  }

  Future<void> _playEpisode(
    Episode episode,
    int episodeIndex,
    List<Episode> serverEpisodes,
  ) async {
    if (_resolvingEpisodeId != null) return;
    final detail = _detail;
    if (detail == null) return;

    setState(() => _resolvingEpisodeId = episode.id);
    try {
      final mediaType = _resolvedMediaType();
      final downloadService = ref.read(offlineDownloadServiceProvider);
      final offlineItem = downloadService.getDownloadedEpisode(
        widget.pluginId,
        widget.itemId,
        episode.id,
      );

      final List<StreamSource> streams;
      Future<StreamResult>? initialStreamFuture;
      if (offlineItem != null) {
        streams = [
          StreamSource(
            url: offlineItem.localPath,
            quality: 'Offline',
          ),
        ];
      } else {
        streams = const [];
        final repo = ref.read(pluginRepositoryProvider);
        initialStreamFuture = Future<StreamResult>.sync(
          () => repo.getStream(widget.pluginId, episode.id),
        );
        // Guard against unhandled async rejection if caller unmounts before player awaits.
        unawaited(initialStreamFuture.then((_) {}, onError: (_) {}));
      }
      if (!mounted) return;

      final db = ref.read(appDatabaseProvider);
      HistoryEntry? latestHistory = _historyEntry;
      try {
        final entries = await db.getHistory();
        for (final entry in entries) {
          if (entry.pluginId == widget.pluginId &&
              entry.itemId == widget.itemId) {
            latestHistory = entry;
            break;
          }
        }
        _historyEntry = latestHistory;
      } catch (_) {
        // Fall back to cached _historyEntry if fresh query fails.
      }
      if (!mounted) return;

      final resumeSeconds = _matchesHistoryEpisode(latestHistory, episode)
          ? latestHistory!.positionSeconds
          : 0;
      final posterUrl = detail.posterUrl ?? widget.posterUrl;

      await db.upsertHistory(
            pluginId: widget.pluginId,
            itemId: widget.itemId,
            type: mediaType,
            title: detail.title,
            posterUrl: posterUrl,
            lastEpisodeOrChapterId: episode.id,
            lastEpisodeOrChapterName: episode.name,
            positionSeconds: resumeSeconds,
          );
      ref.invalidate(historyListProvider);
      if (!mounted) return;

      final args = VideoPlayerArgs(
        title: detail.title,
        streams: streams,
        pluginId: widget.pluginId,
        itemId: widget.itemId,
        episodeId: episode.id,
        episodeName: episode.name,
        posterUrl: posterUrl,
        mediaType: mediaType,
        initialPositionSeconds: resumeSeconds,
        episodes: serverEpisodes,
        initialEpisodeIndex: episodeIndex,
        initialStreamFuture: initialStreamFuture,
      );

      setState(() => _resolvingEpisodeId = null);

      final router = GoRouter.maybeOf(context);
      if (router != null) {
        await router.push('/player', extra: args);
      } else {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => VideoPlayerScreen.fromArgs(args),
          ),
        );
      }
      if (mounted) {
        await _loadLocalMetadata();
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _resolvingEpisodeId = null);
      final message = error is PluginExecutionException
          ? error.message
          : error.toString();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to load stream: $message')),
      );
    }
  }

  Future<void> _handleEpisodeDownloadAction(Episode episode) async {
    final detail = _detail;
    if (detail == null) return;
    final downloadService = ref.read(offlineDownloadServiceProvider);
    if (downloadService.isDownloading(
      widget.pluginId,
      widget.itemId,
      episode.id,
    )) {
      downloadService.cancelDownload(widget.pluginId, widget.itemId, episode.id);
      return;
    }

    final existing = downloadService.getDownloadedEpisode(
      widget.pluginId,
      widget.itemId,
      episode.id,
    );
    if (existing != null) {
      await downloadService.deleteDownload(
        widget.pluginId,
        widget.itemId,
        episode.id,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Đã xóa bản offline: ${episode.name}')),
        );
      }
      return;
    }

    try {
      await downloadService.downloadEpisode(
        pluginId: widget.pluginId,
        itemId: widget.itemId,
        title: detail.title,
        episodeId: episode.id,
        episodeName: episode.name,
        posterUrl: detail.posterUrl ?? widget.posterUrl,
        mediaType: _resolvedMediaType(),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Đã tải xong offline: ${episode.name}')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Tải thất bại (${episode.name}): $e')),
        );
      }
    }
  }

  Future<void> _downloadAllEpisodes(List<Episode> episodes) async {
    if (_isDownloadingAll || episodes.isEmpty) return;
    final detail = _detail;
    if (detail == null) return;
    setState(() => _isDownloadingAll = true);
    final downloadService = ref.read(offlineDownloadServiceProvider);
    var successCount = 0;
    try {
      for (final ep in episodes) {
        if (!mounted) break;
        if (downloadService.getDownloadedEpisode(
              widget.pluginId,
              widget.itemId,
              ep.id,
            ) !=
            null) {
          successCount++;
          continue;
        }
        try {
          await downloadService.downloadEpisode(
            pluginId: widget.pluginId,
            itemId: widget.itemId,
            title: detail.title,
            episodeId: ep.id,
            episodeName: ep.name,
            posterUrl: detail.posterUrl ?? widget.posterUrl,
            mediaType: _resolvedMediaType(),
          );
          successCount++;
        } catch (_) {
          // Continue remaining episodes on individual failure.
        }
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Đã tải offline $successCount/${episodes.length} phần.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isDownloadingAll = false);
    }
  }

  void _openPlayground() {
    final router = GoRouter.maybeOf(context);
    router?.push('/playground?pluginId=${Uri.encodeComponent(widget.pluginId)}');
  }

  @override
  Widget build(BuildContext context) {
    final appBarTitle = _detail?.title ?? widget.title ?? 'Movie Detail';

    return Scaffold(
      extendBodyBehindAppBar: _detail != null && !_isLoading && _error == null,
      appBar: AppBar(
        backgroundColor: _detail != null && !_isLoading && _error == null
            ? Colors.transparent
            : null,
        flexibleSpace: _detail != null && !_isLoading && _error == null
            ? Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Theme.of(context)
                          .scaffoldBackgroundColor
                          .withValues(alpha: 0.85),
                      Colors.transparent,
                    ],
                  ),
                ),
              )
            : null,
        title: Text(
          appBarTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 220),
        switchInCurve: Curves.easeOut,
        switchOutCurve: Curves.easeIn,
        child: _buildBody(context),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_isLoading) {
      return const DetailSkeletonView(key: ValueKey('movie-detail-skeleton'));
    }

    if (_error != null) {
      return KeyedSubtree(
        key: const ValueKey('movie-detail-error'),
        child: _DetailErrorState(
          error: _error!,
          onRetry: _loadDetail,
          onOpenPlayground: _openPlayground,
        ),
      );
    }

    final detail = _detail;
    if (detail == null) {
      return const Center(
        key: ValueKey('movie-detail-empty'),
        child: Text('Không có dữ liệu chi tiết.'),
      );
    }

    final mode = DeviceLayout.resolve(context);
    final isWide =
        mode != DeviceLayoutMode.mobile ||
        MediaQuery.sizeOf(context).width >= DeviceLayout.mobileBreakpoint;

    final servers = detail.servers;
    final activeServerIndex = servers.isEmpty
        ? 0
        : _selectedServerIndex.clamp(0, servers.length - 1);
    final episodes =
        servers.isEmpty ? const <Episode>[] : servers[activeServerIndex].episodes;

    final searchQuery = _episodeSearchController.text.trim().toLowerCase();
    final isFiltering = searchQuery.isNotEmpty;
    final hasRanges = !isFiltering && episodes.length > _episodeRangeSize;
    final rangeCount = hasRanges
        ? (episodes.length + _episodeRangeSize - 1) ~/ _episodeRangeSize
        : 1;
    final activeRangeIndex = hasRanges
        ? _selectedEpisodeRangeIndex.clamp(0, rangeCount - 1)
        : 0;
    final rangeStart = activeRangeIndex * _episodeRangeSize;
    final rangeEnd =
        (rangeStart + _episodeRangeSize).clamp(0, episodes.length);

    final visibleIndices = isFiltering
        ? [
            for (var i = 0; i < episodes.length; i++)
              if (episodes[i].name.toLowerCase().contains(searchQuery) ||
                  '${i + 1}'.contains(searchQuery))
                i,
          ]
        : [
            for (var i = rangeStart; i < rangeEnd; i++) i,
          ];

    VoidCallback? onPlayPrimary;
    VoidCallback? onResumeHistory;
    String primaryPlayLabel = 'Phát ngay';
    if (servers.isNotEmpty) {
      var targetServerIndex = activeServerIndex;
      var targetIndex = 0;
      var matchedHistory = false;
      final lastId = _historyEntry?.lastEpisodeOrChapterId;
      final rawLastName = _historyEntry?.lastEpisodeOrChapterName;
      final lastName = rawLastName == null || rawLastName.trim().isEmpty
          ? null
          : _normalizeEpisodeName(rawLastName);

      int findIn(List<Episode> list) {
        if (lastId != null) {
          final byId = list.indexWhere((e) => e.id == lastId);
          if (byId >= 0) return byId;
        }
        if (lastName != null && lastName.isNotEmpty) {
          final byName = list.indexWhere(
            (e) => _normalizeEpisodeName(e.name) == lastName,
          );
          if (byName >= 0) return byName;
        }
        return -1;
      }

      var found = findIn(episodes);
      if (found < 0 && (lastId != null || (lastName != null && lastName.isNotEmpty))) {
        for (var s = 0; s < servers.length; s++) {
          if (s == activeServerIndex) continue;
          final idx = findIn(servers[s].episodes);
          if (idx >= 0) {
            targetServerIndex = s;
            found = idx;
            break;
          }
        }
      }

      final targetEpisodes = servers[targetServerIndex].episodes;
      if (found >= 0 && found < targetEpisodes.length) {
        targetIndex = found;
        matchedHistory = true;
        primaryPlayLabel = 'Tiếp tục • ${targetEpisodes[found].name}';
      }
      if (targetEpisodes.isNotEmpty) {
        onPlayPrimary = _resolvingEpisodeId != null
            ? null
            : () => _playEpisode(
                  targetEpisodes[targetIndex],
                  targetIndex,
                  targetEpisodes,
                );
        if (matchedHistory) {
          onResumeHistory = onPlayPrimary;
        }
      }
    }

    final horizontalPadding = DeviceLayout.horizontalPadding(context);
    final topInset = MediaQuery.paddingOf(context).top;
    final backdropUrl = detail.posterUrl ?? widget.posterUrl;

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Stack(
            children: [
              if (backdropUrl != null && backdropUrl.trim().isNotEmpty)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: (isWide ? 290.0 : 260.0) + topInset,
                  child: Opacity(
                    opacity: 0.34,
                    child: Image.network(
                      backdropUrl,
                      headers: detail.posterHeaders.isEmpty
                          ? null
                          : detail.posterHeaders,
                      fit: BoxFit.cover,
                      alignment: Alignment.topCenter,
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    ),
                  ),
                ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: (isWide ? 294.0 : 264.0) + topInset,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Theme.of(context)
                            .scaffoldBackgroundColor
                            .withValues(alpha: 0.45),
                        Theme.of(context)
                            .scaffoldBackgroundColor
                            .withValues(alpha: 0.82),
                        Theme.of(context).scaffoldBackgroundColor,
                      ],
                      stops: const [0.0, 0.65, 1.0],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  horizontalPadding,
                  topInset + 56,
                  horizontalPadding,
                  12,
                ),
                child: _MovieHeaderSection(
                  detail: detail,
                  fallbackPosterUrl: widget.posterUrl,
                  isWide: isWide,
                  isFavorite: _isFavorite,
                  isTogglingFavorite: _isTogglingFavorite,
                  onToggleFavorite: _toggleFavorite,
                  historyEntry: _historyEntry,
                  onPlayPrimary: onPlayPrimary,
                  primaryPlayLabel: primaryPlayLabel,
                  onResumeHistory: onResumeHistory,
                ),
              ),
            ],
          ),
        ),
        if (servers.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Servers',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (var i = 0; i < servers.length; i++) ...[
                          ChoiceChip(
                            label: Text(servers[i].name),
                            selected: i == activeServerIndex,
                            onSelected: (_) {
                              setState(() {
                                _selectedServerIndex = i;
                                _selectedEpisodeRangeIndex = 0;
                              });
                            },
                          ),
                          const SizedBox(width: 8),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _resolvedMediaType() == 'audiobook'
                              ? 'Phần nghe (${episodes.length})'
                              : 'Episodes (${episodes.length})',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      if (episodes.isNotEmpty)
                        TextButton.icon(
                          onPressed: _isDownloadingAll
                              ? null
                              : () => _downloadAllEpisodes(episodes),
                          icon: _isDownloadingAll
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.download_for_offline_outlined,
                                  size: 18),
                          label: Text(
                            _isDownloadingAll ? 'Đang tải...' : 'Tải tất cả',
                          ),
                        ),
                    ],
                  ),
                  if (episodes.length > 20) ...[
                    const SizedBox(height: 8),
                    TextField(
                      key: const Key('movie-episode-search'),
                      controller: _episodeSearchController,
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: 'Tìm nhanh tập (VD: 50, 120)...',
                        prefixIcon: const Icon(Icons.search, size: 18),
                        suffixIcon: isFiltering
                            ? IconButton(
                                icon: const Icon(Icons.clear, size: 18),
                                onPressed: () => setState(
                                  () => _episodeSearchController.clear(),
                                ),
                              )
                            : null,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ],
                  if (hasRanges) ...[
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (var i = 0; i < rangeCount; i++) ...[
                            ChoiceChip(
                              key: Key('movie-episode-range-$i'),
                              label: Text(
                                '${i * _episodeRangeSize + 1}\u2013${((i + 1) * _episodeRangeSize).clamp(1, episodes.length)}',
                              ),
                              selected: i == activeRangeIndex,
                              onSelected: (_) {
                                setState(() => _selectedEpisodeRangeIndex = i);
                              },
                            ),
                            if (i < rangeCount - 1) const SizedBox(width: 8),
                          ],
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (visibleIndices.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  isFiltering
                      ? 'Không tìm thấy tập phù hợp.'
                      : 'No episodes available on this server.',
                ),
              ),
            )
          else
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                16,
                0,
                16,
                24 + MediaQuery.paddingOf(context).bottom,
              ),
              sliver: SliverGrid(
                gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: mode == DeviceLayoutMode.tv ? 148 : 164,
                  mainAxisExtent: 46,
                  crossAxisSpacing: 8,
                  mainAxisSpacing: 8,
                ),
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    final globalIndex = visibleIndices[index];
                    final episode = episodes[globalIndex];
                    final isResolving = _resolvingEpisodeId == episode.id;
                    final isLastWatched =
                        _matchesHistoryEpisode(_historyEntry, episode);
                    final downloadService =
                        ref.watch(offlineDownloadServiceProvider);
                    final isDownloading = downloadService.isDownloading(
                      widget.pluginId,
                      widget.itemId,
                      episode.id,
                    );
                    final progress = downloadService.getProgress(
                      widget.pluginId,
                      widget.itemId,
                      episode.id,
                    );
                    final isDownloaded = downloadService.getDownloadedEpisode(
                          widget.pluginId,
                          widget.itemId,
                          episode.id,
                        ) !=
                        null;

                    return TvFocusCard(
                      autofocus: index == 0,
                      onTap: _resolvingEpisodeId != null
                          ? null
                          : () => _playEpisode(episode, globalIndex, episodes),
                      child: Container(
                        decoration: BoxDecoration(
                          color: isLastWatched
                              ? Theme.of(context).colorScheme.primaryContainer
                              : Theme.of(context)
                                  .colorScheme
                                  .surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (isResolving)
                              const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            else
                              Icon(
                                isLastWatched
                                    ? Icons.play_circle_filled
                                    : Icons.play_arrow_rounded,
                                size: 16,
                                color: isLastWatched
                                    ? Theme.of(context)
                                        .colorScheme
                                        .onPrimaryContainer
                                    : Theme.of(context).colorScheme.primary,
                              ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                episode.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context)
                                    .textTheme
                                    .labelLarge
                                    ?.copyWith(
                                      color: isLastWatched
                                          ? Theme.of(context)
                                              .colorScheme
                                              .onPrimaryContainer
                                          : null,
                                    ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            InkWell(
                              onTap: () => _handleEpisodeDownloadAction(episode),
                              borderRadius: BorderRadius.circular(12),
                              child: Padding(
                                padding: const EdgeInsets.all(4),
                                child: isDownloading
                                    ? SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          value: progress?.fraction,
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : Icon(
                                        isDownloaded
                                            ? Icons.download_done_rounded
                                            : Icons.download_outlined,
                                        size: 17,
                                        color: isDownloaded
                                            ? Theme.of(context)
                                                .colorScheme
                                                .primary
                                            : Theme.of(context)
                                                .colorScheme
                                                .onSurfaceVariant,
                                      ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                  childCount: visibleIndices.length,
                ),
              ),
            ),
        ] else
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text('No servers or episodes available.'),
            ),
          ),
      ],
    );
  }
}

class _MovieHeaderSection extends StatelessWidget {
  const _MovieHeaderSection({
    required this.detail,
    this.fallbackPosterUrl,
    required this.isWide,
    required this.isFavorite,
    required this.isTogglingFavorite,
    required this.onToggleFavorite,
    this.historyEntry,
    this.onPlayPrimary,
    this.primaryPlayLabel = 'Phát ngay',
    this.onResumeHistory,
  });

  final MediaDetail detail;
  final String? fallbackPosterUrl;
  final bool isWide;
  final bool isFavorite;
  final bool isTogglingFavorite;
  final VoidCallback onToggleFavorite;
  final HistoryEntry? historyEntry;
  final VoidCallback? onPlayPrimary;
  final String primaryPlayLabel;
  final VoidCallback? onResumeHistory;

  static String _formatResumePosition(int seconds) {
    if (seconds <= 0) return '';
    final hours = seconds ~/ 3600;
    final minutes = ((seconds % 3600) ~/ 60).toString().padLeft(2, '0');
    final secs = (seconds % 60).toString().padLeft(2, '0');
    return hours > 0 ? '$hours:$minutes:$secs' : '$minutes:$secs';
  }

  @override
  Widget build(BuildContext context) {
    final posterUrl = detail.posterUrl ?? fallbackPosterUrl;
    final posterWidget = SizedBox(
      width: isWide ? 170 : 120,
      height: isWide ? 250 : 175,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: posterUrl != null && posterUrl.trim().isNotEmpty
            ? Image.network(
                posterUrl,
                headers: detail.posterHeaders.isEmpty
                    ? null
                    : detail.posterHeaders,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const _PosterPlaceholder(),
              )
            : const _PosterPlaceholder(),
      ),
    );

    final metadata = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          detail.title,
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
        ),
        if (detail.author != null && detail.author!.trim().isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            detail.author!,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
        ],
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (onPlayPrimary != null)
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFF8FAFC),
                  foregroundColor: const Color(0xFF0B0F17),
                ),
                onPressed: onPlayPrimary,
                icon: const Icon(Icons.play_arrow_rounded),
                label: Text(primaryPlayLabel),
              ),
            IconButton.filledTonal(
              key: const Key('movie-favorite-button'),
              tooltip: isFavorite ? 'Favorited' : 'Favorite',
              onPressed: isTogglingFavorite ? null : onToggleFavorite,
              icon: Icon(
                isFavorite ? Icons.favorite : Icons.favorite_border,
                color: isFavorite ? Theme.of(context).colorScheme.primary : null,
              ),
            ),
            if (detail.rating != null && detail.rating! > 0)
              Chip(
                avatar: const Icon(Icons.star, size: 16, color: Colors.amber),
                label: Text(
                  detail.ratingSource != null &&
                          detail.ratingSource!.trim().isNotEmpty
                      ? '${detail.rating!.toStringAsFixed(1)} (${detail.ratingSource!.trim()})'
                      : detail.rating!.toStringAsFixed(1),
                ),
              ),
            if (historyEntry?.lastEpisodeOrChapterName != null &&
                historyEntry!.lastEpisodeOrChapterName!.trim().isNotEmpty)
              Builder(
                builder: (context) {
                  final posLabel =
                      _formatResumePosition(historyEntry!.positionSeconds);
                  final chipLabel = posLabel.isEmpty
                      ? 'Last: ${historyEntry!.lastEpisodeOrChapterName!}'
                      : 'Last: ${historyEntry!.lastEpisodeOrChapterName!} • $posLabel';
                  return onResumeHistory != null
                      ? ActionChip(
                          key: const Key('movie-resume-chip'),
                          avatar: const Icon(Icons.history, size: 16),
                          label: Text(chipLabel),
                          onPressed: onResumeHistory,
                        )
                      : Chip(
                          avatar: const Icon(Icons.history, size: 16),
                          label: Text(chipLabel),
                        );
                },
              ),
          ],
        ),
        if (detail.tags.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final tag in detail.tags) Chip(label: Text(tag)),
            ],
          ),
        ],
        if (detail.description != null &&
            detail.description!.trim().isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            detail.description!,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ],
      ],
    );

    if (isWide) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          posterWidget,
          const SizedBox(width: 20),
          Expanded(child: metadata),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Center(child: posterWidget),
        const SizedBox(height: 16),
        metadata,
      ],
    );
  }
}

class _PosterPlaceholder extends StatelessWidget {
  const _PosterPlaceholder();

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Center(
        child: Icon(
          Icons.movie_outlined,
          size: 40,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _DetailErrorState extends StatelessWidget {
  const _DetailErrorState({
    required this.error,
    required this.onRetry,
    required this.onOpenPlayground,
  });

  final Object error;
  final VoidCallback onRetry;
  final VoidCallback onOpenPlayground;

  @override
  Widget build(BuildContext context) {
    final message = error is PluginExecutionException
        ? (error as PluginExecutionException).message
        : error.toString();

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.error_outline,
                size: 48,
                color: Theme.of(context).colorScheme.error,
              ),
              const SizedBox(height: 12),
              Text(
                'Failed to load movie details',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                maxLines: 5,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  FilledButton.icon(
                    onPressed: onRetry,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Retry'),
                  ),
                  OutlinedButton.icon(
                    onPressed: onOpenPlayground,
                    icon: const Icon(Icons.terminal),
                    label: const Text('Open in Playground'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
