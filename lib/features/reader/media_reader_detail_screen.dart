import 'package:claw_media/app/providers.dart';
import 'package:claw_media/core/plugin_engine/plugin_repository.dart';
import 'package:claw_media/core/storage/app_database.dart';
import 'package:claw_media/features/reader/comic_reader_screen.dart';
import 'package:claw_media/features/reader/external_link_webview_screen.dart';
import 'package:claw_media/features/reader/novel_reader_screen.dart';
import 'package:claw_media/shared/adaptive_ui/device_layout.dart';
import 'package:claw_media/shared/adaptive_ui/skeleton_loader.dart';
import 'package:claw_media/shared/adaptive_ui/tv_focus_card.dart';
import 'package:claw_media/shared/models/media_models.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Displays comic or novel metadata, favorite status, asc/desc chapter sort
/// toggle, and D-pad focusable chapter list, resolving chapter content via
/// [PluginRepository] and persisting reading history before opening
/// [ComicReaderScreen] or [NovelReaderScreen].
class MediaReaderDetailScreen extends ConsumerStatefulWidget {
  const MediaReaderDetailScreen({
    super.key,
    required this.pluginId,
    required this.itemId,
    this.title,
    this.posterUrl,
    this.mediaType,
  });

  final String pluginId;
  final String itemId;
  final String? title;
  final String? posterUrl;
  final String? mediaType;

  @override
  ConsumerState<MediaReaderDetailScreen> createState() =>
      _MediaReaderDetailScreenState();
}

class _MediaReaderDetailScreenState
    extends ConsumerState<MediaReaderDetailScreen> {
  static const int _chapterRangeSize = 50;

  bool _isLoading = true;
  Object? _error;
  MediaDetail? _detail;

  bool _isFavorite = false;
  bool _isTogglingFavorite = false;
  bool _sortDescending = false;
  int _selectedChapterRangeIndex = 0;
  bool _didAutoSelectHistoryRange = false;
  final TextEditingController _chapterSearchController = TextEditingController();
  HistoryEntry? _historyEntry;
  String? _resolvingChapterId;

  @override
  void dispose() {
    _chapterSearchController.dispose();
    super.dispose();
  }

  List<Chapter> get _canonicalChapters {
    final chapters = _detail?.chapters ?? const <Chapter>[];
    return _normalizeAscendingChapters(chapters);
  }

  static final RegExp _keywordChapterNumRegex = RegExp(
    r'(?:chapter|chương|chuong|ch|tập|tap|ep|episode|trang|page)\s*[:.#-]?\s*(\d+(?:\.\d+)?)',
    caseSensitive: false,
  );
  static final RegExp _fallbackNumberRegex = RegExp(r'(\d+(?:\.\d+)?)');

  static double? _extractChapterNumber(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return null;
    final keywordMatch = _keywordChapterNumRegex.firstMatch(trimmed);
    if (keywordMatch != null) {
      return double.tryParse(keywordMatch.group(1)!);
    }
    final fallbackMatch = _fallbackNumberRegex.firstMatch(trimmed);
    if (fallbackMatch != null) {
      return double.tryParse(fallbackMatch.group(1)!);
    }
    return null;
  }

  static String? _extractChapterNumberLabel(String name) {
    final numVal = _extractChapterNumber(name);
    if (numVal == null) return null;
    if (numVal == numVal.truncateToDouble()) {
      return numVal.toInt().toString();
    }
    return numVal.toString();
  }

  static List<Chapter> _normalizeAscendingChapters(List<Chapter> chapters) {
    if (chapters.length < 2) return chapters;
    double? firstNum;
    for (final ch in chapters) {
      firstNum = _extractChapterNumber(ch.name);
      if (firstNum != null) break;
    }
    double? lastNum;
    for (var i = chapters.length - 1; i >= 0; i--) {
      lastNum = _extractChapterNumber(chapters[i].name);
      if (lastNum != null) break;
    }
    if (firstNum != null && lastNum != null && firstNum > lastNum) {
      return chapters.reversed.toList(growable: false);
    }
    return chapters;
  }

  static String _formatChapterRangeLabel(
    List<Chapter> displayedChapters,
    int rangeIndex,
  ) {
    final start = rangeIndex * _chapterRangeSize;
    final end = (start + _chapterRangeSize).clamp(0, displayedChapters.length);
    if (start >= end) return '';

    final firstLabel = _extractChapterNumberLabel(displayedChapters[start].name);
    final lastLabel =
        _extractChapterNumberLabel(displayedChapters[end - 1].name);
    if (firstLabel != null && lastLabel != null) {
      return firstLabel == lastLabel ? firstLabel : '$firstLabel\u2013$lastLabel';
    }
    return '${start + 1}\u2013$end';
  }

  void _syncRangeToHistory() {
    if (_didAutoSelectHistoryRange) return;
    final canonicalChapters = _canonicalChapters;
    final lastId = _historyEntry?.lastEpisodeOrChapterId;
    if (canonicalChapters.isEmpty || lastId == null) return;

    final displayed = _sortDescending
        ? canonicalChapters.reversed.toList()
        : canonicalChapters;
    final idx = displayed.indexWhere((c) => c.id == lastId);
    if (idx >= 0) {
      _selectedChapterRangeIndex = idx ~/ _chapterRangeSize;
      _didAutoSelectHistoryRange = true;
    }
  }

  String get _effectiveMediaType {
    final explicit = widget.mediaType?.trim();
    if (explicit != null && explicit.isNotEmpty) {
      return explicit;
    }
    final fromHistory = _historyEntry?.type.trim();
    if (fromHistory != null && fromHistory.isNotEmpty) {
      return fromHistory;
    }
    return 'comic';
  }

  @override
  void initState() {
    super.initState();
    _loadInitial();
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
        _selectedChapterRangeIndex = 0;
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
            type: _effectiveMediaType,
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

  Future<void> _openChapter(
    Chapter chapter,
    int canonicalIndex,
    List<Chapter> canonicalChapters,
  ) async {
    if (_resolvingChapterId != null) return;
    final detail = _detail;
    if (detail == null) return;

    setState(() => _resolvingChapterId = chapter.id);
    try {
      final content = await ref
          .read(pluginRepositoryProvider)
          .getChapter(widget.pluginId, chapter.id);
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

      final isSameChapter = latestHistory != null &&
          (latestHistory.lastEpisodeOrChapterId == chapter.id ||
              (latestHistory.lastEpisodeOrChapterName != null &&
                  latestHistory.lastEpisodeOrChapterName!.trim().toLowerCase() ==
                      chapter.name.trim().toLowerCase()));
      final resumeOffset = isSameChapter ? latestHistory.positionSeconds : 0;
      final posterUrl = detail.posterUrl ?? widget.posterUrl;

      await db.upsertHistory(
            pluginId: widget.pluginId,
            itemId: widget.itemId,
            type: content.type,
            title: detail.title,
            posterUrl: posterUrl,
            lastEpisodeOrChapterId: chapter.id,
            lastEpisodeOrChapterName: chapter.name,
            positionSeconds: resumeOffset,
          );
      ref.invalidate(historyListProvider);
      if (!mounted) return;

      setState(() => _resolvingChapterId = null);

      final router = GoRouter.maybeOf(context);
      if (content.type == 'comic') {
        final args = ComicReaderArgs(
          pluginId: widget.pluginId,
          itemId: widget.itemId,
          itemTitle: detail.title,
          posterUrl: posterUrl,
          chapters: canonicalChapters,
          initialChapterIndex: canonicalIndex,
          initialContent: content,
          initialPageIndex: resumeOffset,
        );
        if (router != null) {
          await router.push('/reader/comic', extra: args);
        } else {
          await Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => ComicReaderScreen.fromArgs(args),
            ),
          );
        }
      } else {
        final args = NovelReaderArgs(
          pluginId: widget.pluginId,
          itemId: widget.itemId,
          itemTitle: detail.title,
          posterUrl: posterUrl,
          chapters: canonicalChapters,
          initialChapterIndex: canonicalIndex,
          initialContent: content,
          initialScrollOffset: resumeOffset.toDouble(),
        );
        if (router != null) {
          await router.push('/reader/novel', extra: args);
        } else {
          await Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => NovelReaderScreen.fromArgs(args),
            ),
          );
        }
      }

      if (mounted) {
        await _loadLocalMetadata();
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _resolvingChapterId = null);
      final message = error is PluginExecutionException
          ? error.message
          : error.toString();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to load chapter: $message')),
      );
    }
  }

  void _openPlayground() {
    final router = GoRouter.maybeOf(context);
    router?.push('/playground?pluginId=${Uri.encodeComponent(widget.pluginId)}');
  }

  @override
  Widget build(BuildContext context) {
    final appBarTitle = _detail?.title ?? widget.title ?? 'Reader Detail';

    return Scaffold(
      appBar: AppBar(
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
      return const DetailSkeletonView(key: ValueKey('reader-detail-skeleton'));
    }

    if (_error != null) {
      return KeyedSubtree(
        key: const ValueKey('reader-detail-error'),
        child: _ReaderDetailErrorState(
          error: _error!,
          onRetry: _loadDetail,
          onOpenPlayground: _openPlayground,
        ),
      );
    }

    final detail = _detail;
    if (detail == null) {
      return const Center(
        key: ValueKey('reader-detail-empty'),
        child: Text('Không có dữ liệu chi tiết.'),
      );
    }

    final mode = DeviceLayout.resolve(context);
    final isWide =
        mode != DeviceLayoutMode.mobile ||
        MediaQuery.sizeOf(context).width >= DeviceLayout.mobileBreakpoint;

    final canonicalChapters = _canonicalChapters;
    final displayedChapters = _sortDescending
        ? canonicalChapters.reversed.toList()
        : canonicalChapters;
    final searchQuery = _chapterSearchController.text.trim().toLowerCase();
    final isFiltering = searchQuery.isNotEmpty;
    final hasRanges = !isFiltering && displayedChapters.length > _chapterRangeSize;
    final rangeCount = hasRanges
        ? (displayedChapters.length + _chapterRangeSize - 1) ~/ _chapterRangeSize
        : 1;
    final activeRangeIndex = hasRanges
        ? _selectedChapterRangeIndex.clamp(0, rangeCount - 1)
        : 0;
    final rangeStart = activeRangeIndex * _chapterRangeSize;
    final rangeEnd =
        (rangeStart + _chapterRangeSize).clamp(0, displayedChapters.length);

    final visibleDisplayIndices = isFiltering
        ? [
            for (var i = 0; i < displayedChapters.length; i++)
              if (displayedChapters[i].name.toLowerCase().contains(searchQuery) ||
                  '${i + 1}'.contains(searchQuery))
                i,
          ]
        : [
            for (var i = rangeStart; i < rangeEnd; i++) i,
          ];

    VoidCallback? onReadPrimary;
    VoidCallback? onResumeHistory;
    String primaryReadLabel = 'Đọc ngay';
    if (canonicalChapters.isNotEmpty) {
      var targetIndex = 0;
      var matchedHistory = false;
      final lastId = _historyEntry?.lastEpisodeOrChapterId;
      final lastName = _historyEntry?.lastEpisodeOrChapterName?.trim().toLowerCase();
      var found = -1;
      if (lastId != null) {
        found = canonicalChapters.indexWhere((c) => c.id == lastId);
      }
      if (found < 0 && lastName != null && lastName.isNotEmpty) {
        found = canonicalChapters.indexWhere(
          (c) => c.name.trim().toLowerCase() == lastName,
        );
      }
      if (found >= 0) {
        targetIndex = found;
        matchedHistory = true;
        primaryReadLabel = 'Đọc tiếp • ${canonicalChapters[found].name}';
      }
      onReadPrimary = _resolvingChapterId != null
          ? null
          : () => _openChapter(
                canonicalChapters[targetIndex],
                targetIndex,
                canonicalChapters,
              );
      if (matchedHistory) {
        onResumeHistory = onReadPrimary;
      }
    }

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: _ReaderHeaderSection(
              detail: detail,
              fallbackPosterUrl: widget.posterUrl,
              isWide: isWide,
              isFavorite: _isFavorite,
              isTogglingFavorite: _isTogglingFavorite,
              onToggleFavorite: _toggleFavorite,
              historyEntry: _historyEntry,
              onReadPrimary: onReadPrimary,
              primaryReadLabel: primaryReadLabel,
              onResumeHistory: onResumeHistory,
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      'Chapters (${canonicalChapters.length})',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const Spacer(),
                    OutlinedButton.icon(
                      key: const Key('chapter-sort-toggle'),
                      onPressed: canonicalChapters.length > 1
                          ? () => setState(() {
                                _sortDescending = !_sortDescending;
                                _selectedChapterRangeIndex = 0;
                              })
                          : null,
                      icon: const Icon(Icons.swap_vert, size: 18),
                      label: Text(_sortDescending ? 'Desc' : 'Asc'),
                    ),
                  ],
                ),
                if (canonicalChapters.length > 20) ...[
                  const SizedBox(height: 8),
                  TextField(
                    key: const Key('reader-chapter-search'),
                    controller: _chapterSearchController,
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: 'Tìm nhanh chương (VD: 100, 1120)...',
                      prefixIcon: const Icon(Icons.search, size: 18),
                      suffixIcon: isFiltering
                          ? IconButton(
                              icon: const Icon(Icons.clear, size: 18),
                              onPressed: () => setState(
                                () => _chapterSearchController.clear(),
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
                            key: Key('reader-chapter-range-$i'),
                            label: Text(
                              _formatChapterRangeLabel(displayedChapters, i),
                            ),
                            selected: i == activeRangeIndex,
                            onSelected: (_) {
                              setState(() => _selectedChapterRangeIndex = i);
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
        if (visibleDisplayIndices.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                isFiltering
                    ? 'Không tìm thấy chương phù hợp.'
                    : 'No chapters available.',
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
            sliver: SliverList.separated(
              itemCount: visibleDisplayIndices.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final displayIndex = visibleDisplayIndices[index];
                final chapter = displayedChapters[displayIndex];
                final canonicalIndex = _sortDescending
                    ? canonicalChapters.length - 1 - displayIndex
                    : displayIndex;
                final isResolving = _resolvingChapterId == chapter.id;
                final isLastRead =
                    _historyEntry?.lastEpisodeOrChapterId == chapter.id;

                return TvFocusCard(
                  autofocus: index == 0,
                  onTap: _resolvingChapterId != null
                      ? null
                      : () => _openChapter(
                            chapter,
                            canonicalIndex,
                            canonicalChapters,
                          ),
                  child: Container(
                    decoration: BoxDecoration(
                      color: isLastRead
                          ? Theme.of(context).colorScheme.primaryContainer
                          : Theme.of(context)
                              .colorScheme
                              .surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        if (isResolving)
                          const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        else
                          Icon(
                            isLastRead
                                ? Icons.bookmark_added
                                : Icons.menu_book_outlined,
                            size: 18,
                            color: isLastRead
                                ? Theme.of(context)
                                    .colorScheme
                                    .onPrimaryContainer
                                : Theme.of(context).colorScheme.primary,
                          ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            chapter.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context)
                                .textTheme
                                .bodyMedium
                                ?.copyWith(
                                  fontWeight: isLastRead
                                      ? FontWeight.w600
                                      : FontWeight.normal,
                                  color: isLastRead
                                      ? Theme.of(context)
                                          .colorScheme
                                          .onPrimaryContainer
                                      : null,
                                ),
                          ),
                        ),
                        if (chapter.updatedAt != null &&
                            chapter.updatedAt!.trim().isNotEmpty) ...[
                          const SizedBox(width: 8),
                          Text(
                            chapter.updatedAt!,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}

class _ReaderHeaderSection extends StatelessWidget {
  const _ReaderHeaderSection({
    required this.detail,
    this.fallbackPosterUrl,
    required this.isWide,
    required this.isFavorite,
    required this.isTogglingFavorite,
    required this.onToggleFavorite,
    this.historyEntry,
    this.onReadPrimary,
    this.primaryReadLabel = 'Đọc ngay',
    this.onResumeHistory,
  });

  final MediaDetail detail;
  final String? fallbackPosterUrl;
  final bool isWide;
  final bool isFavorite;
  final bool isTogglingFavorite;
  final VoidCallback onToggleFavorite;
  final HistoryEntry? historyEntry;
  final VoidCallback? onReadPrimary;
  final String primaryReadLabel;
  final VoidCallback? onResumeHistory;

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
                errorBuilder: (_, _, _) => const _ReaderPosterPlaceholder(),
              )
            : const _ReaderPosterPlaceholder(),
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
            if (onReadPrimary != null)
              FilledButton.icon(
                key: const Key('reader-primary-button'),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFF8FAFC),
                  foregroundColor: const Color(0xFF0B0F17),
                ),
                onPressed: onReadPrimary,
                icon: const Icon(Icons.menu_book_rounded),
                label: Text(primaryReadLabel),
              ),
            IconButton.filledTonal(
              key: const Key('reader-favorite-button'),
              tooltip: isFavorite ? 'Favorited' : 'Favorite',
              onPressed: isTogglingFavorite ? null : onToggleFavorite,
              icon: Icon(
                isFavorite ? Icons.favorite : Icons.favorite_border,
                color: isFavorite ? Theme.of(context).colorScheme.primary : null,
              ),
            ),
            if (historyEntry?.lastEpisodeOrChapterName != null &&
                historyEntry!.lastEpisodeOrChapterName!.trim().isNotEmpty)
              onResumeHistory != null
                  ? ActionChip(
                      key: const Key('reader-resume-chip'),
                      avatar: const Icon(Icons.history, size: 16),
                      label: Text('Last: ${historyEntry!.lastEpisodeOrChapterName!}'),
                      onPressed: onResumeHistory,
                    )
                  : Chip(
                      avatar: const Icon(Icons.history, size: 16),
                      label: Text('Last: ${historyEntry!.lastEpisodeOrChapterName!}'),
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
        if (detail.downloadLinks.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            'Tải xuống / Video gốc',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final link in detail.downloadLinks)
                Container(
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: Theme.of(context)
                          .colorScheme
                          .outlineVariant
                          .withValues(alpha: 0.45),
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      InkWell(
                        onTap: () async {
                          if (WebViewPlatform.instance == null) {
                            await Clipboard.setData(
                              ClipboardData(text: link.url),
                            );
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('Đã sao chép link: ${link.url}'),
                              ),
                            );
                            return;
                          }
                          await Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => ExternalLinkWebViewScreen(
                                title: link.label,
                                url: link.url,
                              ),
                            ),
                          );
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.download_rounded,
                                size: 17,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                link.label,
                                style: Theme.of(context)
                                    .textTheme
                                    .labelLarge
                                    ?.copyWith(fontWeight: FontWeight.w600),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Container(
                        width: 1,
                        height: 22,
                        color: Theme.of(context)
                            .colorScheme
                            .outlineVariant
                            .withValues(alpha: 0.4),
                      ),
                      IconButton(
                        tooltip: 'Sao chép link ${link.label}',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.copy_rounded, size: 16),
                        onPressed: () async {
                          await Clipboard.setData(ClipboardData(text: link.url));
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('Đã sao chép link: ${link.url}'),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
            ],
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

class _ReaderPosterPlaceholder extends StatelessWidget {
  const _ReaderPosterPlaceholder();

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Center(
        child: Icon(
          Icons.menu_book_outlined,
          size: 40,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _ReaderDetailErrorState extends StatelessWidget {
  const _ReaderDetailErrorState({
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
                'Failed to load reader details',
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
