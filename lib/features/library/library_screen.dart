import 'package:claw_media/app/providers.dart';
import 'package:claw_media/core/downloads/offline_download_service.dart';
import 'package:claw_media/core/storage/app_database.dart';
import 'package:claw_media/features/home/home_sections_view.dart';
import 'package:claw_media/features/player/video_player_screen.dart';
import 'package:claw_media/features/reader/comic_reader_screen.dart';
import 'package:claw_media/shared/adaptive_ui/tv_focus_card.dart';
import 'package:claw_media/shared/models/media_models.dart';
import 'package:drift/drift.dart' hide Column;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Displays persisted playback/reading History (with episode/chapter and
/// resume position) and Favorites, with single-item remove and clear-all
/// actions.
class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  String? _selectedType;

  static const List<({String? type, String label})> _typeFilters = [
    (type: null, label: 'All'),
    (type: 'movie', label: 'Movie'),
    (type: 'comic', label: 'Comic'),
    (type: 'novel', label: 'Novel'),
    (type: 'audiobook', label: 'Sách nói'),
    (type: 'iptv', label: 'IPTV'),
    (type: 'sports', label: 'Sports'),
  ];

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _openItem(
    BuildContext context, {
    required String pluginId,
    required String itemId,
    required String type,
  }) {
    final router = GoRouter.maybeOf(context);
    if (router == null) return;
    router.push(buildMediaDetailRoute(pluginId, itemId, type));
  }

  Future<void> _removeHistoryEntry(WidgetRef ref, HistoryEntry entry) async {
    final db = ref.read(appDatabaseProvider);
    await (db.delete(db.historyEntries)
          ..where(
            (t) =>
                t.pluginId.equals(entry.pluginId) &
                t.itemId.equals(entry.itemId),
          ))
        .go();
    ref.invalidate(historyListProvider);
  }

  Future<void> _clearHistory(WidgetRef ref) async {
    final db = ref.read(appDatabaseProvider);
    await db.delete(db.historyEntries).go();
    ref.invalidate(historyListProvider);
  }

  Future<void> _removeFavoriteEntry(WidgetRef ref, FavoriteEntry entry) async {
    final db = ref.read(appDatabaseProvider);
    await (db.delete(db.favoriteEntries)
          ..where(
            (t) =>
                t.pluginId.equals(entry.pluginId) &
                t.itemId.equals(entry.itemId),
          ))
        .go();
    ref.invalidate(favoritesListProvider);
  }

  Future<void> _clearFavorites(WidgetRef ref) async {
    final db = ref.read(appDatabaseProvider);
    await db.delete(db.favoriteEntries).go();
    ref.invalidate(favoritesListProvider);
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Library'),
          bottom: const TabBar(
            tabs: [
              Tab(icon: Icon(Icons.history), text: 'History'),
              Tab(icon: Icon(Icons.favorite_outline), text: 'Favorites'),
              Tab(icon: Icon(Icons.download_done_outlined), text: 'Offline'),
            ],
          ),
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
              child: TextField(
                key: const Key('library-search-input'),
                controller: _searchController,
                onChanged: (value) =>
                    setState(() => _searchQuery = value.trim().toLowerCase()),
                decoration: InputDecoration(
                  hintText: 'Filter library by title or source...',
                  prefixIcon: const Icon(Icons.search),
                  isDense: true,
                  border: const OutlineInputBorder(),
                  suffixIcon: _searchQuery.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear filter',
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _searchQuery = '');
                          },
                          icon: const Icon(Icons.clear),
                        ),
                ),
              ),
            ),
            SizedBox(
              height: 40,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: _typeFilters.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final filter = _typeFilters[index];
                  return ChoiceChip(
                    label: Text(filter.label),
                    selected: _selectedType == filter.type,
                    onSelected: (_) =>
                        setState(() => _selectedType = filter.type),
                  );
                },
              ),
            ),
            Expanded(
              child: TabBarView(
                children: [
                  _HistoryTab(
                    searchQuery: _searchQuery,
                    selectedType: _selectedType,
                    onOpen: (entry) => _openItem(
                      context,
                      pluginId: entry.pluginId,
                      itemId: entry.itemId,
                      type: entry.type,
                    ),
                    onRemove: (entry) => _removeHistoryEntry(ref, entry),
                    onClear: () => _clearHistory(ref),
                  ),
                  _FavoritesTab(
                    searchQuery: _searchQuery,
                    selectedType: _selectedType,
                    onOpen: (entry) => _openItem(
                      context,
                      pluginId: entry.pluginId,
                      itemId: entry.itemId,
                      type: entry.type,
                    ),
                    onRemove: (entry) => _removeFavoriteEntry(ref, entry),
                    onClear: () => _clearFavorites(ref),
                  ),
                  _OfflineTab(
                    searchQuery: _searchQuery,
                    selectedType: _selectedType,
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

class _HistoryTab extends ConsumerWidget {
  const _HistoryTab({
    required this.searchQuery,
    required this.selectedType,
    required this.onOpen,
    required this.onRemove,
    required this.onClear,
  });

  final String searchQuery;
  final String? selectedType;
  final ValueChanged<HistoryEntry> onOpen;
  final ValueChanged<HistoryEntry> onRemove;
  final VoidCallback onClear;

  String _formatHistoryProgress(HistoryEntry entry) {
    if (entry.positionSeconds <= 0) return '';
    switch (entry.type) {
      case 'comic':
        return 'Trang ${entry.positionSeconds + 1}';
      case 'novel':
      case 'iptv':
        return '';
      default:
        final formatted = _formatPosition(entry.positionSeconds);
        return formatted.isEmpty ? '' : 'Resume $formatted';
    }
  }
  String _formatPosition(int seconds) {
    if (seconds <= 0) return '';
    final duration = Duration(seconds: seconds);
    final hours = duration.inHours;
    final minutes = (duration.inMinutes % 60).toString().padLeft(2, '0');
    final secs = (duration.inSeconds % 60).toString().padLeft(2, '0');
    if (hours > 0) {
      return '$hours:$minutes:$secs';
    }
    return '$minutes:$secs';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final historyAsync = ref.watch(historyListProvider);
    final showExtended = ref.watch(showExtendedSourcesProvider);
    final catalog = ref.watch(sourceGroupCatalogProvider);

    return historyAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => Center(child: Text('Failed to load history: $error')),
      data: (entries) {
        final visibleEntries = showExtended
            ? entries
            : entries
                .where((e) => !catalog.isExtendedPluginId(e.pluginId))
                .toList();
        if (visibleEntries.isEmpty) {
          return const Center(
            child: Text('No watch or reading history yet.'),
          );
        }

        final filtered = visibleEntries.where((entry) {
          if (selectedType != null && entry.type != selectedType) {
            return false;
          }
          if (searchQuery.isNotEmpty) {
            final matchesTitle =
                entry.title.toLowerCase().contains(searchQuery);
            final matchesPlugin =
                entry.pluginId.toLowerCase().contains(searchQuery);
            if (!matchesTitle && !matchesPlugin) return false;
          }
          return true;
        }).toList();

        if (filtered.isEmpty) {
          return const Center(
            child: Text('No history items match your filter.'),
          );
        }

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Row(
                children: [
                  Text(
                    '${filtered.length} item(s)',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: onClear,
                    icon: const Icon(Icons.delete_sweep_outlined),
                    label: const Text('Clear History'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: filtered.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final entry = filtered[index];
                  final positionLabel = _formatHistoryProgress(entry);
                  final progressParts = <String>[
                    entry.type.toUpperCase(),
                    if (entry.lastEpisodeOrChapterName != null &&
                        entry.lastEpisodeOrChapterName!.trim().isNotEmpty)
                      entry.lastEpisodeOrChapterName!,
                    if (positionLabel.isNotEmpty) positionLabel,
                  ];

                  return Dismissible(
                    key: ValueKey('history-${entry.pluginId}-${entry.itemId}'),
                    direction: DismissDirection.endToStart,
                    background: Container(
                      alignment: Alignment.centerRight,
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.errorContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        Icons.delete_outline,
                        color: Theme.of(context).colorScheme.onErrorContainer,
                      ),
                    ),
                    onDismissed: (_) => onRemove(entry),
                    child: TvFocusCard(
                      onTap: () => onOpen(entry),
                      child: Card(
                        margin: EdgeInsets.zero,
                        child: ListTile(
                          leading: _PosterThumbnail(
                            posterUrl: entry.posterUrl,
                            type: entry.type,
                          ),
                          title: Text(
                            entry.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            progressParts.join(' • '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: IconButton(
                            tooltip: 'Remove from history',
                            onPressed: () => onRemove(entry),
                            icon: const Icon(Icons.close),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

class _FavoritesTab extends ConsumerWidget {
  const _FavoritesTab({
    required this.searchQuery,
    required this.selectedType,
    required this.onOpen,
    required this.onRemove,
    required this.onClear,
  });

  final String searchQuery;
  final String? selectedType;
  final ValueChanged<FavoriteEntry> onOpen;
  final ValueChanged<FavoriteEntry> onRemove;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final favoritesAsync = ref.watch(favoritesListProvider);
    final showExtended = ref.watch(showExtendedSourcesProvider);
    final catalog = ref.watch(sourceGroupCatalogProvider);

    return favoritesAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) =>
          Center(child: Text('Failed to load favorites: $error')),
      data: (entries) {
        final visibleEntries = showExtended
            ? entries
            : entries
                .where((e) => !catalog.isExtendedPluginId(e.pluginId))
                .toList();
        if (visibleEntries.isEmpty) {
          return const Center(
            child: Text('No favorites saved yet.'),
          );
        }

        final filtered = visibleEntries.where((entry) {
          if (selectedType != null && entry.type != selectedType) {
            return false;
          }
          if (searchQuery.isNotEmpty) {
            final matchesTitle =
                entry.title.toLowerCase().contains(searchQuery);
            final matchesPlugin =
                entry.pluginId.toLowerCase().contains(searchQuery);
            if (!matchesTitle && !matchesPlugin) return false;
          }
          return true;
        }).toList();

        if (filtered.isEmpty) {
          return const Center(
            child: Text('No favorites match your filter.'),
          );
        }

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Row(
                children: [
                  Text(
                    '${filtered.length} favorite(s)',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: onClear,
                    icon: const Icon(Icons.delete_sweep_outlined),
                    label: const Text('Clear Favorites'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: filtered.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final entry = filtered[index];
                  return Dismissible(
                    key: ValueKey('fav-${entry.pluginId}-${entry.itemId}'),
                    direction: DismissDirection.endToStart,
                    background: Container(
                      alignment: Alignment.centerRight,
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.errorContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        Icons.delete_outline,
                        color: Theme.of(context).colorScheme.onErrorContainer,
                      ),
                    ),
                    onDismissed: (_) => onRemove(entry),
                    child: TvFocusCard(
                      onTap: () => onOpen(entry),
                      child: Card(
                        margin: EdgeInsets.zero,
                        child: ListTile(
                          leading: _PosterThumbnail(
                            posterUrl: entry.posterUrl,
                            type: entry.type,
                          ),
                          title: Text(
                            entry.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            '${entry.type.toUpperCase()} • ${entry.pluginId}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: IconButton(
                            tooltip: 'Remove from favorites',
                            onPressed: () => onRemove(entry),
                            icon: const Icon(
                              Icons.favorite,
                              color: Colors.redAccent,
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

class _PosterThumbnail extends StatelessWidget {
  const _PosterThumbnail({
    required this.posterUrl,
    required this.type,
  });

  final String? posterUrl;
  final String type;

  @override
  Widget build(BuildContext context) {
    final icon = switch (type) {
      'movie' => Icons.movie_outlined,
      'comic' => Icons.menu_book_outlined,
      'novel' => Icons.auto_stories_outlined,
      'audiobook' => Icons.headphones_outlined,
      'iptv' => Icons.live_tv_outlined,
      _ => Icons.bookmark_outline,
    };

    if (posterUrl == null || posterUrl!.trim().isEmpty) {
      return CircleAvatar(child: Icon(icon));
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: Image.network(
        posterUrl!,
        width: 44,
        height: 56,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => CircleAvatar(child: Icon(icon)),
      ),
    );
  }
}

class _OfflineTab extends ConsumerWidget {
  const _OfflineTab({
    required this.searchQuery,
    required this.selectedType,
  });

  final String searchQuery;
  final String? selectedType;

  String _formatSize(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    if (bytes >= 1024) {
      return '${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    return '$bytes B';
  }

  Future<void> _playOffline(
    BuildContext context,
    WidgetRef ref,
    OfflineDownloadItem item,
  ) async {
    List<HistoryEntry> historyEntries;
    try {
      historyEntries = await ref.read(appDatabaseProvider).getHistory();
    } catch (_) {
      historyEntries =
          ref.read(historyListProvider).valueOrNull ?? const <HistoryEntry>[];
    }
    var savedPosition = 0;
    for (final entry in historyEntries) {
      if (entry.pluginId == item.pluginId &&
          entry.itemId == item.itemId &&
          (entry.lastEpisodeOrChapterId == item.episodeId ||
              (entry.lastEpisodeOrChapterName != null &&
                  entry.lastEpisodeOrChapterName!.trim().toLowerCase() ==
                      item.episodeName.trim().toLowerCase()))) {
        savedPosition = entry.positionSeconds;
        break;
      }
    }

    if (item.mediaType == 'comic') {
      final content = await ref
          .read(offlineDownloadServiceProvider)
          .readOfflineComicChapter(item.pluginId, item.itemId, item.episodeId);
      if (!context.mounted) return;
      final router = GoRouter.maybeOf(context);
      if (content != null) {
        final args = ComicReaderArgs(
          pluginId: item.pluginId,
          itemId: item.itemId,
          itemTitle: item.title,
          posterUrl: item.posterUrl,
          chapters: [Chapter(id: item.episodeId, name: item.episodeName)],
          initialChapterIndex: 0,
          initialContent: content,
          initialPageIndex: savedPosition,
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
        router?.push(
          buildMediaDetailRoute(item.pluginId, item.itemId, 'comic'),
        );
      }
      return;
    }

    final args = VideoPlayerArgs(
      title: item.title,
      streams: [
        StreamSource(
          url: item.localPath,
          quality: 'Offline',
        ),
      ],
      pluginId: item.pluginId,
      itemId: item.itemId,
      episodeId: item.episodeId,
      episodeName: item.episodeName,
      posterUrl: item.posterUrl,
      mediaType: item.mediaType,
      initialPositionSeconds: savedPosition,
    );
    if (!context.mounted) return;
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
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final service = ref.watch(offlineDownloadServiceProvider);
    final all = service.downloads;
    if (all.isEmpty) {
      return const Center(
        child: Text('Chưa có sách nói hoặc tập nào được tải offline.'),
      );
    }

    final filtered = all.where((item) {
      if (selectedType != null && item.mediaType != selectedType) {
        return false;
      }
      if (searchQuery.isNotEmpty) {
        final matchesTitle = item.title.toLowerCase().contains(searchQuery);
        final matchesEp =
            item.episodeName.toLowerCase().contains(searchQuery);
        if (!matchesTitle && !matchesEp) return false;
      }
      return true;
    }).toList();

    if (filtered.isEmpty) {
      return const Center(
        child: Text('Không có mục offline nào khớp bộ lọc.'),
      );
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Row(
            children: [
              Text(
                '${filtered.length} tệp offline',
                style: Theme.of(context).textTheme.labelLarge,
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: () => service.clearAll(),
                icon: const Icon(Icons.delete_sweep_outlined),
                label: const Text('Xóa tất cả'),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: filtered.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final item = filtered[index];
              return Card(
                child: TvFocusCard(
                  onTap: () => _playOffline(context, ref, item),
                  child: ListTile(
                    leading: _PosterThumbnail(
                      posterUrl: item.posterUrl,
                      type: item.mediaType,
                    ),
                    title: Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      '${item.episodeName} • ${_formatSize(item.sizeBytes)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: IconButton(
                      tooltip: 'Xóa bản offline',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => service.deleteDownload(
                        item.pluginId,
                        item.itemId,
                        item.episodeId,
                      ),
                    ),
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
