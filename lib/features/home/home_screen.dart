import 'package:claw_media/app/providers.dart';
import 'package:claw_media/core/app_config/app_config_model.dart';
import 'package:claw_media/core/app_config/app_config_service.dart';
import 'package:claw_media/core/app_config/app_updater.dart';
import 'package:claw_media/core/plugin_engine/plugin_repository.dart';
import 'package:claw_media/core/repo_manager/repo_manager_service.dart';
import 'package:claw_media/core/repo_manager/source_repo_model.dart';
import 'package:claw_media/core/storage/app_database.dart';
import 'package:claw_media/core/storage/app_preferences.dart';
import 'package:claw_media/features/home/home_sections_view.dart';
import 'package:claw_media/features/home/source_picker_sheet.dart';
import 'package:claw_media/features/player/video_player_screen.dart';
import 'package:claw_media/features/short/short_feed_screen.dart';
import 'package:claw_media/features/short/short_feed_view.dart';
import 'package:claw_media/features/sports/sports_matches_view.dart';
import 'package:claw_media/shared/adaptive_ui/adaptive_scaffold.dart';
import 'package:claw_media/shared/adaptive_ui/device_layout.dart';
import 'package:claw_media/shared/adaptive_ui/media_poster_image.dart';
import 'package:claw_media/shared/adaptive_ui/plugin_logo_avatar.dart';
import 'package:claw_media/shared/adaptive_ui/skeleton_loader.dart';
import 'package:claw_media/shared/adaptive_ui/tv_focus_card.dart';
import 'package:claw_media/shared/models/media_models.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Unified viewing screen driven by [activePluginProvider]: displays a compact
/// active-source header with quick source switcher, plugin category chips,
/// sectioned `Khám phá` layout or paginated media grid, and inline IPTV channel
/// browser when the active source is IPTV.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen>
    with WidgetsBindingObserver {
  static const String _exploreCategoryId = '__explore__';

  final TextEditingController _iptvSearchController = TextEditingController();

  bool _isLoading = false;
  bool _isLoadingMore = false;
  String? _loadedPluginId;
  String? _loadedPluginFingerprint;
  Object? _error;

  int _currentPage = 1;
  bool _hasNext = false;
  List<MediaItem> _items = const [];
  List<IptvChannel> _channels = const [];
  String _selectedIptvGroup = 'All';
  String _iptvSearchQuery = '';
  List<MediaSection> _sections = const [];
  List<MediaCategory> _categories = const [];
  String? _selectedCategoryId;
  bool _updateBannerDismissed = false;
  bool _sourceUpdateBannerDismissed = false;
  bool _continueWatchingDismissed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(appUpdateCheckProvider);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _iptvSearchController.dispose();
    super.dispose();
  }

  PluginType _parsePluginType(String rawType) {
    for (final value in PluginType.values) {
      if (value.name == rawType) {
        return value;
      }
    }
    return PluginType.movie;
  }

  String _pluginFingerprint(PluginsCacheData plugin) {
    return '${plugin.version}:${plugin.type}:${plugin.scriptPayload.hashCode}:${plugin.overrideConfigJson ?? ''}';
  }

  void _ensureLoaded(PluginsCacheData? activePlugin) {
    if (activePlugin == null) {
      if (_loadedPluginId != null ||
          _items.isNotEmpty ||
          _channels.isNotEmpty ||
          _sections.isNotEmpty ||
          _categories.isNotEmpty ||
          _selectedCategoryId != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _iptvSearchController.clear();
          setState(() {
            _loadedPluginId = null;
            _loadedPluginFingerprint = null;
            _items = const [];
            _channels = const [];
            _selectedIptvGroup = 'All';
            _iptvSearchQuery = '';
            _sections = const [];
            _categories = const [];
            _selectedCategoryId = null;
            _error = null;
            _hasNext = false;
          });
        });
      }
      return;
    }

    final fingerprint = _pluginFingerprint(activePlugin);
    if (_loadedPluginId == activePlugin.pluginId &&
        _loadedPluginFingerprint == fingerprint) {
      return;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _loadInitial(activePlugin);
    });
  }

  Future<void> _loadInitial(PluginsCacheData plugin) async {
    final isSamePlugin = _loadedPluginId == plugin.pluginId;
    if (!isSamePlugin) {
      _iptvSearchController.clear();
    }
    setState(() {
      _loadedPluginId = plugin.pluginId;
      _loadedPluginFingerprint = _pluginFingerprint(plugin);
      _isLoading = true;
      _error = null;
      _currentPage = 1;
      _hasNext = false;
      _items = const [];
      _channels = const [];
      if (!isSamePlugin) {
        _selectedIptvGroup = 'All';
        _iptvSearchQuery = '';
        _sections = const [];
        _categories = const [];
        _selectedCategoryId = null;
      }
    });

    try {
      final repo = ref.read(pluginRepositoryProvider);
      if (plugin.type == PluginType.short.name) {
        if (!mounted || _loadedPluginId != plugin.pluginId) return;
        setState(() {
          _sections = const [];
          _categories = const [];
          _selectedCategoryId = null;
          _isLoading = false;
        });
      } else if (plugin.type == PluginType.iptv.name) {
        final channels = await repo.getChannels(plugin.pluginId);
        if (!mounted || _loadedPluginId != plugin.pluginId) return;
        setState(() {
          _sections = const [];
          _categories = const [];
          _selectedCategoryId = null;
          _channels = channels;
          _selectedIptvGroup = 'All';
          _isLoading = false;
        });
      } else {
        final categoriesFuture = repo
            .getCategories(plugin.pluginId)
            .catchError((_) => const <MediaCategory>[]);
        final sectionsFuture = plugin.type == PluginType.sports.name
            ? Future.value(const <MediaSection>[])
            : repo
                .getHomeSections(plugin.pluginId)
                .catchError((_) => const <MediaSection>[]);

        final categories = await categoriesFuture;
        final sections = await sectionsFuture;
        if (!mounted || _loadedPluginId != plugin.pluginId) return;

        final String? effectiveCategoryId;
        if (sections.isNotEmpty) {
          if (_selectedCategoryId == _exploreCategoryId) {
            effectiveCategoryId = _exploreCategoryId;
          } else if (_selectedCategoryId != null &&
              categories.any((c) => c.id == _selectedCategoryId)) {
            effectiveCategoryId = _selectedCategoryId;
          } else {
            effectiveCategoryId = _exploreCategoryId;
          }
        } else {
          final hasExistingSelection = _selectedCategoryId != null &&
              categories.any((c) => c.id == _selectedCategoryId);
          effectiveCategoryId = categories.isEmpty
              ? null
              : (hasExistingSelection
                  ? _selectedCategoryId
                  : categories.first.id);
        }

        if (sections.isNotEmpty && effectiveCategoryId == _exploreCategoryId) {
          setState(() {
            _sections = sections;
            _categories = categories;
            _selectedCategoryId = effectiveCategoryId;
            _items = const [];
            _hasNext = false;
            _isLoading = false;
          });
          return;
        }

        if (_sections != sections ||
            _categories != categories ||
            _selectedCategoryId != effectiveCategoryId) {
          setState(() {
            _sections = sections;
            _categories = categories;
            _selectedCategoryId = effectiveCategoryId;
          });
        }

        final pageResult = await repo.getHome(
          plugin.pluginId,
          page: 1,
          categoryId: effectiveCategoryId,
        );
        if (!mounted || _loadedPluginId != plugin.pluginId) return;
        setState(() {
          _items = pageResult.items;
          _hasNext = pageResult.hasNext;
          _isLoading = false;
        });
      }
    } catch (error) {
      if (!mounted || _loadedPluginId != plugin.pluginId) return;
      setState(() {
        _error = error;
        _isLoading = false;
      });
    }
  }

  Future<void> _selectCategoryId(
    PluginsCacheData plugin,
    String categoryId,
  ) async {
    if (_selectedCategoryId == categoryId && !_isLoading && _error == null) {
      return;
    }

    if (categoryId == _exploreCategoryId && _sections.isNotEmpty) {
      setState(() {
        _selectedCategoryId = _exploreCategoryId;
        _isLoading = false;
        _isLoadingMore = false;
        _error = null;
      });
      return;
    }

    setState(() {
      _selectedCategoryId = categoryId;
      _isLoading = true;
      _isLoadingMore = false;
      _error = null;
      _currentPage = 1;
      _hasNext = false;
      _items = const [];
    });

    try {
      final pageResult = await ref
          .read(pluginRepositoryProvider)
          .getHome(plugin.pluginId, page: 1, categoryId: categoryId);
      if (!mounted ||
          _loadedPluginId != plugin.pluginId ||
          _selectedCategoryId != categoryId) {
        return;
      }
      setState(() {
        _items = pageResult.items;
        _hasNext = pageResult.hasNext;
        _isLoading = false;
      });
    } catch (error) {
      if (!mounted ||
          _loadedPluginId != plugin.pluginId ||
          _selectedCategoryId != categoryId) {
        return;
      }
      setState(() {
        _error = error;
        _isLoading = false;
      });
    }
  }

  Future<void> _loadMore(PluginsCacheData plugin) async {
    if (_isLoadingMore ||
        !_hasNext ||
        plugin.type == PluginType.iptv.name) {
      return;
    }

    final nextPage = _currentPage + 1;
    final categoryId = _selectedCategoryId;
    setState(() => _isLoadingMore = true);
    try {
      final result = await ref
          .read(pluginRepositoryProvider)
          .getHome(plugin.pluginId, page: nextPage, categoryId: categoryId);
      if (!mounted ||
          _loadedPluginId != plugin.pluginId ||
          _selectedCategoryId != categoryId) {
        return;
      }
      setState(() {
        _currentPage = nextPage;
        _items = [..._items, ...result.items];
        _hasNext = result.hasNext;
        _isLoadingMore = false;
      });
    } catch (error) {
      if (!mounted ||
          _loadedPluginId != plugin.pluginId ||
          _selectedCategoryId != categoryId) {
        return;
      }
      setState(() => _isLoadingMore = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to load page $nextPage: $error')),
      );
    }
  }

  List<String> get _iptvGroups {
    final seen = <String>{};
    final groups = <String>['All'];
    for (final channel in _channels) {
      final group = channel.group.trim();
      if (group.isNotEmpty && seen.add(group)) {
        groups.add(group);
      }
    }
    return groups;
  }

  List<IptvChannel> get _filteredIptvChannels {
    final query = _iptvSearchQuery.trim().toLowerCase();
    return _channels.where((channel) {
      final matchesGroup = _selectedIptvGroup == 'All' ||
          channel.group.trim() == _selectedIptvGroup;
      if (!matchesGroup) return false;
      if (query.isEmpty) return true;
      return channel.name.toLowerCase().contains(query) ||
          channel.group.toLowerCase().contains(query);
    }).toList();
  }

  Future<void> _openIptvChannel(
    PluginsCacheData activePlugin,
    List<IptvChannel> channels,
    int index,
  ) async {
    if (index < 0 || index >= channels.length) return;
    final channel = channels[index];
    final args = VideoPlayerArgs(
      title: channel.name,
      channels: channels,
      initialIndex: index,
      pluginId: activePlugin.pluginId,
      itemId: channel.id,
      mediaType: 'iptv',
    );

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

  Future<void> _openSourceSelector(
    List<PluginsCacheData> plugins,
    PluginsCacheData activePlugin,
  ) {
    return showSourcePickerSheet(
      context: context,
      ref: ref,
      plugins: plugins,
      activePlugin: activePlugin,
      onManageSources: _goToSources,
    );
  }

  void _navigate(String location) {
    GoRouter.maybeOf(context)?.push(location);
  }

  void _goToSources() {
    GoRouter.maybeOf(context)?.go('/sources');
  }

  Future<void> _openGenresPicker(
    PluginsCacheData plugin,
    List<MediaCategory> extraCategories,
  ) async {
    final picked = await showDialog<MediaCategory>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Thể loại'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: 480,
              maxHeight: 360,
            ),
            child: SingleChildScrollView(
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final cat in extraCategories)
                    ChoiceChip(
                      label: Text(cat.name),
                      selected: _selectedCategoryId == cat.id,
                      onSelected: (_) => Navigator.of(dialogContext).pop(cat),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Đóng'),
            ),
          ],
        );
      },
    );

    if (picked != null && mounted) {
      await _selectCategoryId(plugin, picked.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final activePluginAsync = ref.watch(activePluginProvider);
    final allPlugins =
        ref.watch(enabledPluginsProvider(null)).valueOrNull ??
            const <PluginsCacheData>[];
    final updateAsync = ref.watch(appUpdateCheckProvider);
    final sourceUpdateAsync = ref.watch(sourceUpdateCheckProvider);
    final showExtended = ref.watch(showExtendedSourcesProvider);
    final isAppMuted = ref.watch(appMuteProvider);
    final historyAsync = ref.watch(historyListProvider);
    final catalog = ref.watch(sourceGroupCatalogProvider);
    final activePlugin = activePluginAsync.valueOrNull;

    if (activePluginAsync.hasValue) {
      _ensureLoaded(activePlugin);
    }

    final isSwitchingPlugin =
        activePlugin != null && _loadedPluginId != activePlugin.pluginId;
    final showCategoryChips = activePlugin != null &&
        !isSwitchingPlugin &&
        activePlugin.type != PluginType.iptv.name &&
        activePlugin.type != PluginType.sports.name &&
        activePlugin.type != PluginType.short.name &&
        (_sections.isNotEmpty || _categories.isNotEmpty);

    final hasMoreCategories = _categories.length > 7;
    final inlineCategories =
        hasMoreCategories ? _categories.take(6).toList() : _categories;
    final extraCategories = hasMoreCategories
        ? _categories.skip(6).toList()
        : const <MediaCategory>[];
    MediaCategory? selectedExtraCategory;
    if (hasMoreCategories) {
      for (final cat in extraCategories) {
        if (cat.id == _selectedCategoryId) {
          selectedExtraCategory = cat;
          break;
        }
      }
    }

    final showAppBarSourceSwitcher =
        activePlugin != null && !AdaptiveScaffoldScope.hasRailSwitcher(context);
    final showHomeVersionBadge =
        DeviceLayout.resolve(context) == DeviceLayoutMode.mobile;
    final groupCatalog = ref.watch(sourceGroupCatalogProvider);
    final appVersion =
        ref.watch(appVersionProvider).valueOrNull ?? fallbackAppVersion;

    final categoryBar = showCategoryChips
        ? SizedBox(
            height: 40,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.fromLTRB(
                DeviceLayout.horizontalPadding(context),
                0,
                DeviceLayout.horizontalPadding(context),
                8,
              ),
              child: Row(
                children: [
                  if (_sections.isNotEmpty) ...[
                    ChoiceChip(
                      label: const Text('Khám phá'),
                      selected: _selectedCategoryId == _exploreCategoryId,
                      onSelected: (_) =>
                          _selectCategoryId(activePlugin, _exploreCategoryId),
                    ),
                    const SizedBox(width: 8),
                  ],
                  for (final cat in inlineCategories) ...[
                    ChoiceChip(
                      label: Text(cat.name),
                      selected: _selectedCategoryId == cat.id,
                      onSelected: (_) =>
                          _selectCategoryId(activePlugin, cat.id),
                    ),
                    const SizedBox(width: 8),
                  ],
                  if (hasMoreCategories)
                    ChoiceChip(
                      key: const Key('home-genres-picker-chip'),
                      label: Text(
                        selectedExtraCategory != null
                            ? '${selectedExtraCategory.name} \u25BE'
                            : 'Thể loại \u25BE',
                      ),
                      selected: selectedExtraCategory != null,
                      onSelected: (_) =>
                          _openGenresPicker(activePlugin, extraCategories),
                    ),
                ],
              ),
            ),
          )
        : null;

    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        titleSpacing: showAppBarSourceSwitcher ? 12 : null,
        title: showAppBarSourceSwitcher
            ? _ActiveSourceHeader(
                pillKey: const Key('home-active-source-header'),
                plugin: activePlugin,
                typeLabel: groupCatalog.labelForGroup(
                  groupCatalog.groupIdFor(activePlugin),
                ),
                onTap: () => _openSourceSelector(
                  allPlugins.isEmpty ? [activePlugin] : allPlugins,
                  activePlugin,
                ),
              )
            : const Text('Claw Media'),
        actions: [
          if (activePlugin != null &&
              activePlugin.type == PluginType.movie.name &&
              (catalog.isExtendedPlugin(activePlugin) ||
                  catalog.isExtendedPluginId(activePlugin.pluginId)))
            IconButton(
              key: const Key('open-short-feed-button'),
              tooltip: 'Xem kiểu TikTok',
              onPressed: () {
                final encodedPluginId = Uri.encodeComponent(
                  activePlugin.pluginId,
                );
                GoRouter.maybeOf(context)?.push(
                  '/short/$encodedPluginId',
                  extra: ShortFeedArgs(
                    pluginName: activePlugin.name,
                    initialItems: _items,
                    initialCategories: _categories,
                    initialCategoryId: _selectedCategoryId == _exploreCategoryId
                        ? null
                        : _selectedCategoryId,
                    initialPage: _currentPage,
                    initialHasNext: _hasNext,
                  ),
                );
              },
              icon: const Icon(Icons.smart_display_outlined),
            ),
          if (showHomeVersionBadge)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Center(
                child: Text(
                  'v$appVersion',
                  key: const Key('home-version-badge'),
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        fontSize: 11,
                        letterSpacing: 0.2,
                        color: Theme.of(context)
                            .colorScheme
                            .onSurfaceVariant
                            .withValues(alpha: 0.55),
                      ),
                ),
              ),
            ),
          IconButton(
            key: const Key('open-settings-button'),
            tooltip: 'Cài đặt',
            onPressed: () => _navigate('/settings'),
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
        bottom: categoryBar == null
            ? null
            : PreferredSize(
                preferredSize: const Size.fromHeight(40),
                child: categoryBar,
              ),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (isAppMuted)
            _MutedWarningBanner(
              onUnmute: () =>
                  ref.read(appMuteProvider.notifier).setEnabled(false),
            ),
          if (!_updateBannerDismissed)
            updateAsync.maybeWhen(
              data: (update) => update == null
                  ? const SizedBox.shrink()
                  : _UpdateBanner(
                      update: update,
                      onDismiss: () =>
                          setState(() => _updateBannerDismissed = true),
                    ),
              orElse: () => const SizedBox.shrink(),
            ),
          if (!_sourceUpdateBannerDismissed)
            sourceUpdateAsync.maybeWhen(
              data: (summary) {
                final visibleChanges = summary.visibleChanges(
                  includeExtended: showExtended,
                );
                if (visibleChanges.isEmpty) {
                  return const SizedBox.shrink();
                }
                return _SourceUpdateBanner(
                  changes: visibleChanges,
                  onOpenRepositories: () =>
                      _navigate('/sources?tab=repositories'),
                  onDismiss: () =>
                      setState(() => _sourceUpdateBannerDismissed = true),
                );
              },
              orElse: () => const SizedBox.shrink(),
            ),
          if (!_continueWatchingDismissed &&
              activePlugin != null &&
              !_isLoading &&
              !isSwitchingPlugin &&
              _error == null &&
              !(_sections.isNotEmpty &&
                  _selectedCategoryId == _exploreCategoryId))
            historyAsync.maybeWhen(
              data: (entries) {
                final showExtended = ref.watch(showExtendedSourcesProvider);
                final activeIsExtended = catalog.isExtendedPlugin(activePlugin);
                final visibleEntries = entries
                    .where((e) {
                      final entryIsExtended =
                          catalog.isExtendedPluginId(e.pluginId);
                      if (activeIsExtended) {
                        return showExtended && entryIsExtended;
                      }
                      return !entryIsExtended &&
                          catalog.showInContinueWatchingForPluginId(e.pluginId);
                    })
                    .take(10)
                    .toList();
                return visibleEntries.isEmpty
                    ? const SizedBox.shrink()
                    : _ContinueWatchingStrip(
                        entries: visibleEntries,
                      onOpenEntry: (entry) {
                        if (entry.type == 'iptv') {
                          _navigate('/iptv/${entry.pluginId}');
                        } else {
                          _navigate(
                            buildMediaDetailRoute(
                              entry.pluginId,
                              entry.itemId,
                              entry.type,
                            ),
                          );
                        }
                      },
                      onViewAll: () => _navigate('/library'),
                      onDismiss: () => setState(
                        () => _continueWatchingDismissed = true,
                      ),
                    );
              },
              orElse: () => const SizedBox.shrink(),
            ),
          Expanded(
            child: activePluginAsync.when(
              loading: () => const HomeSkeletonView(),
              error: (error, _) => Center(
                child: Text('Không thể tải nguồn: $error'),
              ),
              data: (plugin) {
                Widget content;
                if (plugin == null) {
                  content = KeyedSubtree(
                    key: const ValueKey('home-empty-source'),
                    child: _EmptySourceState(onAddSource: _goToSources),
                  );
                } else if (_isLoading || isSwitchingPlugin) {
                  content = const HomeSkeletonView(
                    key: ValueKey('home-skeleton'),
                  );
                } else if (_error != null) {
                  content = KeyedSubtree(
                    key: const ValueKey('home-error'),
                    child: _PluginErrorState(
                      error: _error!,
                      onRetry: () => _loadInitial(plugin),
                      onOpenPlayground: () => _navigate(
                        '/playground?pluginId=${Uri.encodeComponent(plugin.pluginId)}',
                      ),
                    ),
                  );
                } else if (plugin.type == PluginType.short.name) {
                  content = KeyedSubtree(
                    key: ValueKey('home-short-${plugin.pluginId}'),
                    child: ShortFeedView(
                      pluginId: plugin.pluginId,
                      pluginName: plugin.name,
                    ),
                  );
                } else if (plugin.type == PluginType.iptv.name) {
                  content = KeyedSubtree(
                    key: ValueKey('home-iptv-${plugin.pluginId}'),
                    child: _buildIptvBrowser(plugin),
                  );
                } else if (plugin.type == PluginType.sports.name) {
                  content = RefreshIndicator(
                    key: ValueKey('home-sports-${plugin.pluginId}'),
                    onRefresh: () => _loadInitial(plugin),
                    child: SportsMatchesView(
                      pluginId: plugin.pluginId,
                      items: _items,
                      categories: _categories,
                      selectedCategoryId: _selectedCategoryId,
                      hasNext: _hasNext,
                      isLoadingMore: _isLoadingMore,
                      onSelectCategory: (categoryId) =>
                          _selectCategoryId(plugin, categoryId),
                      onLoadMore: () => _loadMore(plugin),
                      onOpenMatch: (item) => _navigate(
                        buildMediaDetailRoute(
                          plugin.pluginId,
                          item.id,
                          'sports',
                        ),
                      ),
                    ),
                  );
                } else if (_sections.isNotEmpty &&
                    _selectedCategoryId == _exploreCategoryId) {
                  content = RefreshIndicator(
                    key: ValueKey('home-sections-${plugin.pluginId}'),
                    onRefresh: () => _loadInitial(plugin),
                    child: HomeSectionsView(
                      activePlugin: plugin,
                      selectedType: _parsePluginType(plugin.type),
                      sections: _sections,
                      onNavigate: _navigate,
                      onSelectCategory: (categoryId) =>
                          _selectCategoryId(plugin, categoryId),
                    ),
                  );
                } else {
                  content = RefreshIndicator(
                    key: ValueKey(
                      'home-grid-${plugin.pluginId}-$_selectedCategoryId',
                    ),
                    onRefresh: () => _loadInitial(plugin),
                    child: _buildMediaGrid(plugin),
                  );
                }

                return AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  switchInCurve: Curves.easeOut,
                  switchOutCurve: Curves.easeIn,
                  child: content,
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMediaGrid(PluginsCacheData activePlugin) {
    if (_items.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('No items returned by this source.'),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => _loadInitial(activePlugin),
              icon: const Icon(Icons.refresh),
              label: const Text('Reload'),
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
                final item = _items[index];
                final effectiveType = item.type ?? activePlugin.type;
                final route = buildMediaDetailRoute(
                  activePlugin.pluginId,
                  item.id,
                  effectiveType,
                );
                return MediaPosterCard(
                  title: item.title,
                  subtitle: item.subtitle,
                  posterUrl: item.posterUrl,
                  posterHeaders: item.posterHeaders,
                  rating: item.rating,
                  badge: item.badge,
                  fallbackIcon: mediaFallbackIconForType(effectiveType),
                  autofocus: index == 0,
                  onTap: () => _navigate(route),
                );
              },
              childCount: _items.length,
            ),
          ),
        ),
        if (_hasNext)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              child: Center(
                child: FilledButton.tonalIcon(
                  onPressed:
                      _isLoadingMore ? null : () => _loadMore(activePlugin),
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

  Widget _buildIptvBrowser(PluginsCacheData activePlugin) {
    if (_channels.isEmpty) {
      return const Center(
        child: Text('No IPTV channels found.'),
      );
    }

    final groups = _iptvGroups;
    final filtered = _filteredIptvChannels;
    final mode = DeviceLayout.resolve(context);
    final maxExtent = mode == DeviceLayoutMode.tv ? 260.0 : 220.0;
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _iptvSearchController,
                  decoration: InputDecoration(
                    hintText: 'Search channels...',
                    prefixIcon: const Icon(Icons.search),
                    border: const OutlineInputBorder(),
                    isDense: true,
                    suffixIcon: _iptvSearchQuery.isNotEmpty
                        ? IconButton(
                            tooltip: 'Clear search',
                            onPressed: () {
                              _iptvSearchController.clear();
                              setState(() => _iptvSearchQuery = '');
                            },
                            icon: const Icon(Icons.clear),
                          )
                        : null,
                  ),
                  onChanged: (value) =>
                      setState(() => _iptvSearchQuery = value),
                ),
              ),
              const SizedBox(width: 12),
              FilledButton.icon(
                onPressed: () => _navigate('/iptv/${activePlugin.pluginId}'),
                icon: const Icon(Icons.live_tv),
                label: const Text('Open Live Player'),
              ),
            ],
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Row(
            children: [
              for (final group in groups) ...[
                ChoiceChip(
                  label: Text(group),
                  selected: _selectedIptvGroup == group,
                  onSelected: (_) =>
                      setState(() => _selectedIptvGroup = group),
                ),
                const SizedBox(width: 8),
              ],
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
          child: Text(
            '${filtered.length} channels',
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('No channels match the current filter.'),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        onPressed: () {
                          _iptvSearchController.clear();
                          setState(() {
                            _selectedIptvGroup = 'All';
                            _iptvSearchQuery = '';
                          });
                        },
                        child: const Text('Clear Filters'),
                      ),
                    ],
                  ),
                )
              : GridView.builder(
                  padding: const EdgeInsets.all(16),
                  gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: maxExtent,
                    childAspectRatio: 1.45,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                  ),
                  itemCount: filtered.length,
                  itemBuilder: (context, index) {
                    final channel = filtered[index];
                    final hasLogo = channel.logoUrl != null &&
                        channel.logoUrl!.trim().isNotEmpty;
                    return TvFocusCard(
                      autofocus: index == 0,
                      onTap: () =>
                          _openIptvChannel(activePlugin, filtered, index),
                      child: Container(
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(6),
                                  child: SizedBox(
                                    width: 32,
                                    height: 32,
                                    child: hasLogo
                                        ? Image.network(
                                            channel.logoUrl!,
                                            fit: BoxFit.contain,
                                            errorBuilder: (_, _, _) =>
                                                const _ChannelLogoFallback(),
                                          )
                                        : const _ChannelLogoFallback(),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    channel.group,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const Spacer(),
                            Text(
                              channel.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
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

class _ActiveSourceHeader extends StatelessWidget {
  const _ActiveSourceHeader({
    this.pillKey,
    required this.plugin,
    required this.typeLabel,
    required this.onTap,
  });

  final Key? pillKey;
  final PluginsCacheData plugin;
  final String typeLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Align(
      alignment: Alignment.centerLeft,
      child: Material(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
        shape: StadiumBorder(
          side: BorderSide(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: pillKey,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 5, 10, 5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                PluginLogoAvatar(
                  iconUrl: plugin.iconUrl,
                  type: plugin.type,
                  size: 24,
                  borderRadius: 12,
                  highlighted: true,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    plugin.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    typeLabel,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSecondaryContainer,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  Icons.expand_more,
                  size: 16,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ChannelLogoFallback extends StatelessWidget {
  const _ChannelLogoFallback();

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      child: const Center(
        child: Icon(Icons.live_tv_outlined, size: 18),
      ),
    );
  }
}

class _EmptySourceState extends StatelessWidget {
  const _EmptySourceState({
    required this.onAddSource,
  });

  final VoidCallback onAddSource;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.extension_outlined,
              size: 48,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
            Text(
              'No sources enabled',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              'Add or enable a source repository in Sources to start browsing.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: onAddSource,
              icon: const Icon(Icons.add_link),
              label: const Text('Chọn nguồn'),
            ),
          ],
        ),
      ),
    );
  }
}

class _PluginErrorState extends StatelessWidget {
  const _PluginErrorState({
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
                'Source execution failed',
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

class _MutedWarningBanner extends StatelessWidget {
  const _MutedWarningBanner({required this.onUnmute});

  final VoidCallback onUnmute;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      key: const Key('home-muted-warning'),
      padding: EdgeInsets.fromLTRB(
        DeviceLayout.horizontalPadding(context),
        6,
        DeviceLayout.horizontalPadding(context),
        2,
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: colorScheme.tertiaryContainer.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: colorScheme.tertiary.withValues(alpha: 0.25),
          ),
        ),
        child: Row(
          children: [
            Icon(
              Icons.volume_off_outlined,
              size: 16,
              color: colorScheme.onTertiaryContainer,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Âm thanh ứng dụng đang tắt',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colorScheme.onTertiaryContainer,
                      fontWeight: FontWeight.w500,
                    ),
              ),
            ),
            TextButton(
              key: const Key('home-unmute-button'),
              onPressed: onUnmute,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text('Bật lại'),
            ),
          ],
        ),
      ),
    );
  }
}

class _SourceUpdateBanner extends StatelessWidget {
  const _SourceUpdateBanner({
    required this.changes,
    required this.onOpenRepositories,
    required this.onDismiss,
  });

  final List<PluginVersionChange> changes;
  final VoidCallback onOpenRepositories;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final newCount = changes.where((c) => c.isNewSource).length;
    final updatedCount = changes.length - newCount;
    final summaryParts = <String>[
      if (newCount > 0) '$newCount nguồn mới',
      if (updatedCount > 0) '$updatedCount bản cập nhật',
    ];
    final preview = changes
        .take(3)
        .map((c) => '${c.pluginName} (${c.versionLabel})')
        .join(' • ');
    final suffix = changes.length > 3 ? ' (+${changes.length - 3})' : '';

    return Card(
      key: const Key('home-source-update-banner'),
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      color: theme.colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
        child: Row(
          children: [
            Icon(
              Icons.extension_rounded,
              color: theme.colorScheme.onSecondaryContainer,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Nguồn mới & Cập nhật (${summaryParts.join(' • ')})',
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: theme.colorScheme.onSecondaryContainer,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$preview$suffix',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSecondaryContainer,
                    ),
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: onOpenRepositories,
              child: const Text('Cập nhật'),
            ),
            IconButton(
              tooltip: 'Đóng',
              onPressed: onDismiss,
              icon: Icon(
                Icons.close,
                size: 18,
                color: theme.colorScheme.onSecondaryContainer,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _UpdateBanner extends ConsumerStatefulWidget {
  const _UpdateBanner({
    required this.update,
    required this.onDismiss,
  });

  final AppUpdateInfo update;
  final VoidCallback onDismiss;

  @override
  ConsumerState<_UpdateBanner> createState() => _UpdateBannerState();
}

class _UpdateBannerState extends ConsumerState<_UpdateBanner> {
  bool _isDownloading = false;
  double? _progress;

  Future<void> _handleUpdateTap(
    String fallbackUrl,
    List<AndroidBuildOption> buildOptions,
    String rememberedVariant,
  ) async {
    if (_isDownloading) return;

    var selectedUrl = fallbackUrl;
    if (buildOptions.length > 1) {
      final hasRemembered = buildOptions.any((o) => o.id == rememberedVariant);
      final initialId = hasRemembered
          ? rememberedVariant
          : buildOptions
                .firstWhere(
                  (o) => o.isRecommended,
                  orElse: () => buildOptions.first,
                )
                .id;

      final chosen = await showDialog<AndroidBuildOption>(
        context: context,
        builder: (dialogContext) {
          var selectedId = initialId;
          return StatefulBuilder(
            builder: (context, setDialogState) {
              return AlertDialog(
                title: const Text('Chọn phiên bản tải về'),
                content: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (hasRemembered)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text(
                            'Đã chọn sẵn phiên bản bạn dùng ở lần trước.',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                      RadioGroup<String>(
                        groupValue: selectedId,
                        onChanged: (value) {
                          if (value == null) return;
                          setDialogState(() => selectedId = value);
                        },
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: buildOptions.map((opt) {
                            final subtitleParts = <String>[opt.description];
                            if (opt.isRecommended) {
                              subtitleParts.add('Khuyên dùng cho thiết bị này');
                            }
                            return RadioListTile<String>(
                              value: opt.id,
                              contentPadding: EdgeInsets.zero,
                              title: Text(opt.label),
                              subtitle: Text(subtitleParts.join(' • ')),
                            );
                          }).toList(growable: false),
                        ),
                      ),
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    child: const Text('Huỷ'),
                  ),
                  FilledButton(
                    key: const Key('confirm-update-variant-button'),
                    onPressed: () {
                      final match = buildOptions.firstWhere(
                        (o) => o.id == selectedId,
                        orElse: () => buildOptions.first,
                      );
                      Navigator.of(dialogContext).pop(match);
                    },
                    child: const Text('Tải & Cập nhật'),
                  ),
                ],
              );
            },
          );
        },
      );
      if (!mounted || chosen == null) return;
      selectedUrl = chosen.url;
      await ref.read(appPreferencesProvider).writeStringSetting(
            AppPreferences.keyUpdateAbiPreference,
            chosen.id,
          );
      ref.invalidate(updateAbiPreferenceProvider);
    }

    await _startUpdate(selectedUrl);
  }

  Future<void> _startUpdate(String downloadUrl) async {
    if (_isDownloading) return;
    setState(() {
      _isDownloading = true;
      _progress = 0;
    });

    try {
      final status = await ref.read(appUpdaterProvider).downloadAndInstall(
        downloadUrl,
        version: widget.update.latestVersion,
        onProgress: (value) {
          if (!mounted) return;
          setState(() => _progress = value);
        },
      );
      if (!mounted) return;
      switch (status) {
        case AppUpdateInstallStatus.started:
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Đã tải xong, đang mở trình cài đặt...'),
            ),
          );
          break;
        case AppUpdateInstallStatus.permissionRequired:
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Vui lòng bật quyền cài đặt ứng dụng từ nguồn này rồi bấm Cập nhật lại.',
              ),
            ),
          );
          break;
        case AppUpdateInstallStatus.unsupportedPlatform:
          Clipboard.setData(ClipboardData(text: downloadUrl));
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Download URL copied: $downloadUrl')),
          );
          break;
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Tải bản cập nhật thất bại: $error')),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isDownloading = false;
          _progress = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final service = ref.watch(appConfigServiceProvider);
    final isTv = DeviceLayout.resolve(context) == DeviceLayoutMode.tv;
    final supportedAbis =
        ref.watch(deviceSupportedAbisProvider).valueOrNull ?? const <String>[];
    final rememberedVariant =
        ref.watch(updateAbiPreferenceProvider).valueOrNull ?? '';
    final buildOptions = Theme.of(context).platform == TargetPlatform.android
        ? service.resolveAndroidBuildOptions(
            widget.update,
            isAndroidTv: isTv,
            supportedAbis: supportedAbis,
          )
        : const <AndroidBuildOption>[];
    final downloadUrl = service.resolvePlatformDownloadUrl(
      widget.update,
      Theme.of(context).platform,
      isAndroidTv: isTv,
      supportedAbis: supportedAbis,
      preferredVariant: rememberedVariant,
    );
    final percentLabel = _progress != null
        ? '${(_progress! * 100).round()}%'
        : '';

    return Material(
      color: Theme.of(context).colorScheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(
                  Icons.system_update,
                  color: Theme.of(context).colorScheme.onPrimaryContainer,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Update available: v${widget.update.latestVersion}',
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          color: Theme.of(
                            context,
                          ).colorScheme.onPrimaryContainer,
                        ),
                      ),
                      if (widget.update.changelog != null &&
                          widget.update.changelog!.trim().isNotEmpty)
                        Text(
                          widget.update.changelog!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onPrimaryContainer,
                              ),
                        ),
                    ],
                  ),
                ),
                if (downloadUrl != null)
                  _isDownloading
                      ? Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Text(
                            percentLabel.isEmpty
                                ? 'Đang tải...'
                                : 'Đang tải $percentLabel',
                            style: Theme.of(context).textTheme.labelMedium
                                ?.copyWith(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onPrimaryContainer,
                                ),
                          ),
                        )
                      : FilledButton.tonal(
                          key: const Key('home-update-button'),
                          onPressed: () => _handleUpdateTap(
                            downloadUrl,
                            buildOptions,
                            rememberedVariant,
                          ),
                          child: const Text('Cập nhật'),
                        ),
                IconButton(
                  tooltip: 'Dismiss update banner',
                  onPressed: _isDownloading ? null : widget.onDismiss,
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            if (_isDownloading) ...[
              const SizedBox(height: 8),
              LinearProgressIndicator(value: _progress),
            ],
          ],
        ),
      ),
    );
  }
}

class _ContinueWatchingStrip extends StatelessWidget {
  const _ContinueWatchingStrip({
    required this.entries,
    required this.onOpenEntry,
    required this.onViewAll,
    required this.onDismiss,
  });

  final List<HistoryEntry> entries;
  final ValueChanged<HistoryEntry> onOpenEntry;
  final VoidCallback onViewAll;
  final VoidCallback onDismiss;

  String _formatMediaTime(int seconds) {
    final hours = seconds ~/ 3600;
    final mins = (seconds % 3600) ~/ 60;
    final secs = seconds % 60;
    if (hours > 0) {
      return '$hours:${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
    }
    return '${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
  }

  String _subtitleFor(HistoryEntry entry) {
    final ep = entry.lastEpisodeOrChapterName?.trim();
    final isTimedMedia = entry.type == 'movie' ||
        entry.type == 'audiobook' ||
        entry.type == 'bilingual' ||
        entry.type == 'short';
    String? progressText;
    if (isTimedMedia && entry.positionSeconds > 0) {
      progressText = _formatMediaTime(entry.positionSeconds);
    } else if (entry.type == 'comic' && entry.positionSeconds > 0) {
      progressText = 'Trang ${entry.positionSeconds + 1}';
    }

    if (ep != null && ep.isNotEmpty) {
      return progressText != null ? '$ep • $progressText' : ep;
    }
    if (progressText != null) {
      return progressText;
    }
    return entry.type.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final horizontalPadding = DeviceLayout.horizontalPadding(context);

    return Column(
      key: const Key('home-continue-watching'),
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            horizontalPadding,
            8,
            horizontalPadding,
            4,
          ),
          child: Row(
            children: [
              Icon(
                Icons.history_toggle_off,
                size: 18,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Tiếp tục xem / đọc',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              TextButton(
                onPressed: onViewAll,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                child: const Text('Lịch sử'),
              ),
              IconButton(
                key: const Key('home-continue-watching-dismiss'),
                tooltip: 'Ẩn',
                onPressed: onDismiss,
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(
                  minWidth: 32,
                  minHeight: 32,
                ),
                icon: Icon(
                  Icons.close,
                  size: 18,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 82,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
            itemCount: entries.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, index) {
              final entry = entries[index];
              return SizedBox(
                width: 210,
                child: Card(
                  margin: EdgeInsets.zero,
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => onOpenEntry(entry),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 56,
                          height: double.infinity,
                          child: MediaPosterImage(
                            posterUrl: entry.posterUrl,
                            fallbackIcon: mediaFallbackIconForType(entry.type),
                          ),
                        ),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  entry.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  _subtitleFor(entry),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 6),
      ],
    );
  }
}
