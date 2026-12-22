import 'dart:async';

import 'package:claw_media/app/providers.dart';
import 'package:claw_media/core/repo_manager/source_group_catalog.dart';
import 'package:claw_media/core/repo_manager/source_repo_model.dart';
import 'package:claw_media/core/storage/app_database.dart';
import 'package:claw_media/core/storage/app_preferences.dart';
import 'package:claw_media/shared/adaptive_ui/device_layout.dart';
import 'package:claw_media/shared/adaptive_ui/media_poster_image.dart';
import 'package:claw_media/shared/adaptive_ui/tv_focus_card.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class _SearchResultHit {
  const _SearchResultHit({
    required this.plugin,
    required this.id,
    required this.title,
    this.posterUrl,
    this.posterHeaders = const {},
    this.subtitle,
    this.rating,
    this.badge,
  });

  final PluginsCacheData plugin;
  final String id;
  final String title;
  final String? posterUrl;
  final Map<String, String> posterHeaders;
  final String? subtitle;
  final double? rating;
  final String? badge;
}

/// Cross-source search screen supporting filtering by [PluginType], targeting
/// a specific plugin or all enabled plugins of the selected type, and rendering
/// results in a D-pad focusable `TvFocusCard` grid.
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final TextEditingController _queryController = TextEditingController();

  String? _selectedGroupId;
  String? _selectedPluginId; // null = search across all enabled plugins

  bool _isSearching = false;
  bool _isLoadingMore = false;
  bool _hasSearched = false;
  int _page = 1;
  bool _canLoadMore = false;
  List<_SearchResultHit> _results = const [];
  List<String> _pluginErrors = const [];
  List<String> _recentQueries = const [];

  @override
  void initState() {
    super.initState();
    _loadRecentQueries();
  }

  Future<void> _loadRecentQueries() async {
    final prefs = ref.read(appPreferencesProvider);
    final saved = await prefs.readStringListSetting(
      AppPreferences.keySearchHistory,
    );
    if (!mounted) return;
    setState(() => _recentQueries = saved);
  }

  Future<void> _recordSearchQuery(String query) async {
    final updated = <String>[
      query,
      ..._recentQueries.where((q) => q.toLowerCase() != query.toLowerCase()),
    ].take(12).toList();
    setState(() => _recentQueries = updated);
    await ref.read(appPreferencesProvider).writeStringListSetting(
          AppPreferences.keySearchHistory,
          updated,
        );
  }

  Future<void> _removeRecentQuery(String query) async {
    final updated = _recentQueries.where((q) => q != query).toList();
    setState(() => _recentQueries = updated);
    await ref.read(appPreferencesProvider).writeStringListSetting(
          AppPreferences.keySearchHistory,
          updated,
        );
  }

  Future<void> _clearRecentQueries() async {
    setState(() => _recentQueries = const []);
    await ref.read(appPreferencesProvider).writeStringListSetting(
          AppPreferences.keySearchHistory,
          const [],
        );
  }

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  List<PluginsCacheData> _filterByGroup(
    List<PluginsCacheData> plugins,
    SourceGroupCatalog catalog,
  ) {
    if (_selectedGroupId == null) {
      return plugins;
    }
    return plugins
        .where((p) => catalog.groupIdFor(p) == _selectedGroupId)
        .toList();
  }

  Future<void> _runSearch({bool loadMore = false}) async {
    final query = _queryController.text.trim();
    if (query.isEmpty) {
      return;
    }
    if (!loadMore) {
      unawaited(_recordSearchQuery(query));
    }

    final allEnabled =
        ref.read(enabledPluginsProvider(null)).valueOrNull ?? const [];
    final catalog = ref.read(sourceGroupCatalogProvider);
    final matchingByGroup = _filterByGroup(allEnabled, catalog);
    final targets = _selectedPluginId == null
        ? matchingByGroup
        : matchingByGroup
            .where((p) => p.pluginId == _selectedPluginId)
            .toList();

    if (targets.isEmpty) {
      setState(() {
        _hasSearched = true;
        _results = const [];
        _pluginErrors = const ['No enabled sources match the current filter.'];
        _canLoadMore = false;
      });
      return;
    }

    final nextPage = loadMore ? _page + 1 : 1;
    setState(() {
      if (loadMore) {
        _isLoadingMore = true;
      } else {
        _isSearching = true;
        _hasSearched = true;
        _results = const [];
        _pluginErrors = const [];
        _canLoadMore = false;
        _page = 1;
      }
    });

    final repo = ref.read(pluginRepositoryProvider);
    final hits = <_SearchResultHit>[];
    final errors = <String>[];
    var hasNext = false;

    for (final plugin in targets) {
      try {
        if (plugin.type == PluginType.iptv.name) {
          if (!loadMore) {
            final channels = await repo.getChannels(plugin.pluginId);
            final lowerQuery = query.toLowerCase();
            for (final channel in channels) {
              if (channel.name.toLowerCase().contains(lowerQuery) ||
                  channel.group.toLowerCase().contains(lowerQuery)) {
                hits.add(
                  _SearchResultHit(
                    plugin: plugin,
                    id: channel.id,
                    title: channel.name,
                    posterUrl: channel.logoUrl,
                    subtitle: channel.group,
                  ),
                );
              }
            }
          }
        } else {
          final pageResult = await repo.search(
            plugin.pluginId,
            query,
            page: nextPage,
          );
          if (targets.length == 1 && pageResult.hasNext) {
            hasNext = true;
          }
          for (final item in pageResult.items) {
            hits.add(
              _SearchResultHit(
                plugin: plugin,
                id: item.id,
                title: item.title,
                posterUrl: item.posterUrl,
                posterHeaders: item.posterHeaders,
                subtitle: item.subtitle,
                rating: item.rating,
                badge: item.badge,
              ),
            );
          }
        }
      } catch (error) {
        errors.add('${plugin.name}: $error');
      }
    }

    if (!mounted) return;
    setState(() {
      _page = nextPage;
      _results = loadMore ? [..._results, ...hits] : hits;
      _pluginErrors = errors;
      _canLoadMore = targets.length == 1 && hasNext;
      _isSearching = false;
      _isLoadingMore = false;
    });
  }

  void _openHit(_SearchResultHit hit) {
    final router = GoRouter.maybeOf(context);
    if (router == null) return;
    final encodedId = Uri.encodeComponent(hit.id);
    switch (hit.plugin.type) {
      case 'movie':
      case 'bilingual':
      case 'short':
        router.push('/movie/${hit.plugin.pluginId}/$encodedId');
        break;
      case 'sports':
        router.push('/sports/${hit.plugin.pluginId}/$encodedId');
        break;
      case 'iptv':
        router.push('/iptv/${hit.plugin.pluginId}');
        break;
      default:
        router.push('/reader/${hit.plugin.pluginId}/$encodedId');
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final pluginsAsync = ref.watch(enabledPluginsProvider(null));
    final allPlugins = pluginsAsync.valueOrNull ?? const <PluginsCacheData>[];
    final groupCatalog = ref.watch(sourceGroupCatalogProvider);
    final groups = groupCatalog.resolveGroupsForPlugins(allPlugins);
    final filteredPlugins = _filterByGroup(allPlugins, groupCatalog);

    final validSelectedPluginId = filteredPlugins.any(
      (p) => p.pluginId == _selectedPluginId,
    )
        ? _selectedPluginId
        : null;

    return Scaffold(
      appBar: AppBar(title: const Text('Search')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _queryController,
                        textInputAction: TextInputAction.search,
                        onSubmitted: (_) => _runSearch(),
                        decoration: InputDecoration(
                          hintText: 'Search movies, comics, novels, IPTV...',
                          prefixIcon: const Icon(Icons.search),
                          border: const OutlineInputBorder(),
                          suffixIcon: _queryController.text.isNotEmpty
                              ? IconButton(
                                  tooltip: 'Clear',
                                  onPressed: () {
                                    _queryController.clear();
                                    setState(() {});
                                  },
                                  icon: const Icon(Icons.clear),
                                )
                              : null,
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      height: 52,
                      child: FilledButton(
                        onPressed: _isSearching ? null : () => _runSearch(),
                        child: const Text('Search'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ChoiceChip(
                      label: const Text('All'),
                      selected: _selectedGroupId == null,
                      onSelected: (_) => setState(() {
                        _selectedGroupId = null;
                        _selectedPluginId = null;
                      }),
                    ),
                    for (final group in groups)
                      ChoiceChip(
                        label: Text(group.name),
                        selected: _selectedGroupId == group.id,
                        onSelected: (_) => setState(() {
                          _selectedGroupId = group.id;
                          _selectedPluginId = null;
                        }),
                      ),
                    const SizedBox(width: 8),
                    DropdownButton<String?>(
                      value: validSelectedPluginId,
                      hint: const Text('All enabled sources'),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('All enabled sources'),
                        ),
                        for (final plugin in filteredPlugins)
                          DropdownMenuItem<String?>(
                            value: plugin.pluginId,
                            child: Text(plugin.name),
                          ),
                      ],
                      onChanged: (value) {
                        setState(() => _selectedPluginId = value);
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (_pluginErrors.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Material(
                color: Theme.of(context).colorScheme.errorContainer,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Text(
                    _pluginErrors.join('\n'),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onErrorContainer,
                        ),
                  ),
                ),
              ),
            ),
          const Divider(height: 1),
          Expanded(
            child: _buildResultsBody(filteredPlugins),
          ),
        ],
      ),
    );
  }

  Widget _buildResultsBody(List<PluginsCacheData> filteredPlugins) {
    if (_isSearching) {
      return const Center(child: CircularProgressIndicator());
    }

    if (!_hasSearched) {
      if (_recentQueries.isNotEmpty) {
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                const Icon(Icons.history, size: 18),
                const SizedBox(width: 8),
                Text(
                  'Recent Searches',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const Spacer(),
                TextButton(
                  onPressed: _clearRecentQueries,
                  child: const Text('Clear'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final recent in _recentQueries)
                  InputChip(
                    key: ValueKey('recent-search-$recent'),
                    label: Text(recent),
                    onPressed: () {
                      _queryController.text = recent;
                      _runSearch();
                    },
                    onDeleted: () => _removeRecentQuery(recent),
                  ),
              ],
            ),
            const SizedBox(height: 24),
            Text(
              filteredPlugins.isEmpty
                  ? 'Enable a source repository first in Sources, then search here.'
                  : 'Enter a keyword to search across ${filteredPlugins.length} enabled source(s).',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
          ],
        );
      }
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            filteredPlugins.isEmpty
                ? 'Enable a source repository first in Sources, then search here.'
                : 'Enter a keyword to search across ${filteredPlugins.length} enabled source(s).',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
        ),
      );
    }

    if (_results.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('No results found.'),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => _runSearch(),
              icon: const Icon(Icons.refresh),
              label: const Text('Retry'),
            ),
          ],
        ),
      );
    }

    final mode = DeviceLayout.resolve(context);
    final horizontalPadding = DeviceLayout.horizontalPadding(context);
    final maxExtent = switch (mode) {
      DeviceLayoutMode.tv => 168.0,
      DeviceLayoutMode.desktop => 156.0,
      DeviceLayoutMode.mobile => 132.0,
    };

    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            horizontalPadding,
            12,
            horizontalPadding,
            16,
          ),
          sliver: SliverGrid(
            gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: maxExtent,
              childAspectRatio: 0.65,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
            ),
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                final hit = _results[index];
                return TvFocusCard(
                  autofocus: index == 0,
                  onTap: () => _openHit(hit),
                  child: Container(
                    decoration: BoxDecoration(
                      color:
                          Theme.of(context).colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: MediaPosterImage(
                            posterUrl: hit.posterUrl,
                            headers: hit.posterHeaders,
                            fallbackIcon: _fallbackIconForType(hit.plugin.type),
                            rating: hit.rating,
                            badge: hit.badge,
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                hit.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodyMedium
                                    ?.copyWith(fontWeight: FontWeight.w600),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                hit.subtitle != null &&
                                        hit.subtitle!.trim().isNotEmpty
                                    ? '${hit.plugin.name} • ${hit.subtitle}'
                                    : hit.plugin.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context)
                                    .textTheme
                                    .labelSmall
                                    ?.copyWith(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                    ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
              childCount: _results.length,
            ),
          ),
        ),
        if (_canLoadMore)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              child: Center(
                child: FilledButton.tonalIcon(
                  onPressed: _isLoadingMore
                      ? null
                      : () => _runSearch(loadMore: true),
                  icon: _isLoadingMore
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.expand_more),
                  label: Text(_isLoadingMore ? 'Loading...' : 'Load more'),
                ),
              ),
            ),
          ),
      ],
    );
  }

  IconData _fallbackIconForType(String type) {
    return switch (type) {
      'movie' => Icons.movie_outlined,
      'comic' => Icons.menu_book_outlined,
      'novel' => Icons.auto_stories_outlined,
      'iptv' => Icons.live_tv_outlined,
      'bilingual' => Icons.translate,
      'sports' => Icons.sports_soccer,
      _ => Icons.extension_outlined,
    };
  }
}
