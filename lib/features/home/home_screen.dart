import 'package:claw_media/app/providers.dart';
import 'package:claw_media/core/app_config/app_config_model.dart';
import 'package:claw_media/core/plugin_engine/plugin_repository.dart';
import 'package:claw_media/core/repo_manager/source_repo_model.dart';
import 'package:claw_media/core/storage/app_database.dart';
import 'package:claw_media/features/home/home_sections_view.dart';
import 'package:claw_media/shared/adaptive_ui/device_layout.dart';
import 'package:claw_media/shared/adaptive_ui/tv_focus_card.dart';
import 'package:claw_media/shared/models/media_models.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Unified home feed with content-type tabs (`Movie`, `Comic`, `Novel`, `IPTV`),
/// active plugin source switcher, sectioned explore view, responsive
/// `TvFocusCard` grid, pagination, startup update banner, and fault-isolated
/// error recovery.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  static const String _exploreCategoryId = '__explore__';

  PluginType _selectedType = PluginType.movie;
  final Map<PluginType, String> _selectedPluginByType = {};

  bool _isLoading = false;
  bool _isLoadingMore = false;
  String? _loadedPluginId;
  String? _loadedPluginFingerprint;
  PluginType? _loadedType;
  Object? _error;

  int _currentPage = 1;
  bool _hasNext = false;
  List<MediaItem> _items = const [];
  List<IptvChannel> _channels = const [];
  List<MediaSection> _sections = const [];
  List<MediaCategory> _categories = const [];
  String? _selectedCategoryId;
  bool _updateBannerDismissed = false;

  static const _typeLabels = <PluginType, String>{
    PluginType.movie: 'Movie',
    PluginType.comic: 'Comic',
    PluginType.novel: 'Novel',
    PluginType.iptv: 'IPTV',
  };

  void _selectType(PluginType type) {
    if (_selectedType == type) {
      return;
    }
    setState(() {
      _selectedType = type;
      _items = const [];
      _channels = const [];
      _sections = const [];
      _categories = const [];
      _selectedCategoryId = null;
      _error = null;
      _currentPage = 1;
      _hasNext = false;
      _loadedPluginId = null;
      _loadedType = null;
    });
  }

  PluginsCacheData? _resolveActivePlugin(List<PluginsCacheData> plugins) {
    if (plugins.isEmpty) {
      return null;
    }
    final preferredId = _selectedPluginByType[_selectedType];
    if (preferredId != null) {
      for (final plugin in plugins) {
        if (plugin.pluginId == preferredId) {
          return plugin;
        }
      }
    }
    return plugins.first;
  }

  String _pluginFingerprint(PluginsCacheData plugin) {
    return '${plugin.version}:${plugin.scriptPayload.hashCode}:${plugin.overrideConfigJson ?? ''}';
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
          setState(() {
            _loadedPluginId = null;
            _loadedPluginFingerprint = null;
            _loadedType = _selectedType;
            _items = const [];
            _channels = const [];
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
        _loadedPluginFingerprint == fingerprint &&
        _loadedType == _selectedType) {
      return;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _loadInitial(activePlugin);
    });
  }

  Future<void> _loadInitial(PluginsCacheData plugin) async {
    final isSamePlugin =
        _loadedPluginId == plugin.pluginId && _loadedType == _selectedType;
    setState(() {
      _loadedPluginId = plugin.pluginId;
      _loadedPluginFingerprint = _pluginFingerprint(plugin);
      _loadedType = _selectedType;
      _isLoading = true;
      _error = null;
      _currentPage = 1;
      _hasNext = false;
      _items = const [];
      _channels = const [];
      if (!isSamePlugin) {
        _sections = const [];
        _categories = const [];
        _selectedCategoryId = null;
      }
    });

    try {
      final repo = ref.read(pluginRepositoryProvider);
      if (_selectedType == PluginType.iptv) {
        final channels = await repo.getChannels(plugin.pluginId);
        if (!mounted || _loadedPluginId != plugin.pluginId) return;
        setState(() {
          _sections = const [];
          _categories = const [];
          _selectedCategoryId = null;
          _channels = channels;
          _isLoading = false;
        });
      } else {
        final categoriesFuture = repo
            .getCategories(plugin.pluginId)
            .catchError((_) => const <MediaCategory>[]);
        final sectionsFuture = repo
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
    if (_isLoadingMore || !_hasNext || _selectedType == PluginType.iptv) {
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

  Future<void> _openSourceSelector(
    List<PluginsCacheData> plugins,
    PluginsCacheData? activePlugin,
  ) async {
    final selectedId = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Row(
                  children: [
                    Text(
                      'Select ${_typeLabels[_selectedType]} Source',
                      style: Theme.of(sheetContext).textTheme.titleMedium,
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: plugins.length,
                  itemBuilder: (context, index) {
                    final plugin = plugins[index];
                    final isSelected = plugin.pluginId == activePlugin?.pluginId;
                    return ListTile(
                      leading: Icon(
                        isSelected
                            ? Icons.check_circle
                            : Icons.extension_outlined,
                        color: isSelected
                            ? Theme.of(context).colorScheme.primary
                            : null,
                      ),
                      title: Text(plugin.name),
                      subtitle: Text(
                        '${plugin.format.toUpperCase()} • v${plugin.version}',
                      ),
                      onTap: () => Navigator.of(sheetContext).pop(plugin.pluginId),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );

    if (selectedId != null && selectedId != activePlugin?.pluginId) {
      setState(() {
        _selectedPluginByType[_selectedType] = selectedId;
        _loadedPluginId = null;
        _sections = const [];
        _categories = const [];
        _selectedCategoryId = null;
      });
      final match = plugins.firstWhere((p) => p.pluginId == selectedId);
      await _loadInitial(match);
    }
  }

  void _navigate(String location) {
    GoRouter.maybeOf(context)?.push(location);
  }

  void _goToSources() {
    final router = GoRouter.maybeOf(context);
    router?.go('/sources');
  }

  @override
  Widget build(BuildContext context) {
    final pluginsAsync = ref.watch(enabledPluginsProvider(_selectedType));
    final updateAsync = ref.watch(appUpdateCheckProvider);
    final plugins = pluginsAsync.valueOrNull ?? const <PluginsCacheData>[];
    final activePlugin = _resolveActivePlugin(plugins);

    if (pluginsAsync.hasValue) {
      _ensureLoaded(activePlugin);
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Claw Media'),
        actions: [
          if (activePlugin != null)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: OutlinedButton.icon(
                onPressed: () => _openSourceSelector(plugins, activePlugin),
                icon: const Icon(Icons.swap_horiz, size: 18),
                label: Text(activePlugin.name),
              ),
            ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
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
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                for (final type in PluginType.values) ...[
                  ChoiceChip(
                    label: Text(_typeLabels[type]!),
                    selected: _selectedType == type,
                    onSelected: (_) => _selectType(type),
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
          if (activePlugin != null &&
              _selectedType != PluginType.iptv &&
              (_sections.isNotEmpty || _categories.isNotEmpty))
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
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
                  for (final cat in _categories) ...[
                    ChoiceChip(
                      label: Text(cat.name),
                      selected: _selectedCategoryId == cat.id,
                      onSelected: (_) =>
                          _selectCategoryId(activePlugin, cat.id),
                    ),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
          const Divider(height: 1),
          Expanded(
            child: pluginsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) => Center(
                child: Text('Failed to load sources: $error'),
              ),
              data: (availablePlugins) {
                if (availablePlugins.isEmpty || activePlugin == null) {
                  return _EmptySourceState(
                    typeLabel: _typeLabels[_selectedType]!,
                    onAddSource: _goToSources,
                  );
                }

                if (_isLoading) {
                  return const Center(child: CircularProgressIndicator());
                }

                if (_error != null) {
                  return _PluginErrorState(
                    error: _error!,
                    onRetry: () => _loadInitial(activePlugin),
                    onOpenPlayground: () => _navigate(
                      '/playground?pluginId=${Uri.encodeComponent(activePlugin.pluginId)}',
                    ),
                  );
                }

                if (_selectedType == PluginType.iptv) {
                  return _buildIptvGrid(activePlugin);
                }

                if (_sections.isNotEmpty &&
                    _selectedCategoryId == _exploreCategoryId) {
                  return HomeSectionsView(
                    activePlugin: activePlugin,
                    selectedType: _selectedType,
                    sections: _sections,
                    onNavigate: _navigate,
                    onSelectCategory: (categoryId) =>
                        _selectCategoryId(activePlugin, categoryId),
                  );
                }

                return _buildMediaGrid(activePlugin);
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
    final maxExtent = mode == DeviceLayoutMode.tv ? 220.0 : 175.0;

    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.all(16),
          sliver: SliverGrid(
            gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: maxExtent,
              childAspectRatio: 0.64,
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
            ),
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                final item = _items[index];
                final effectiveType = item.type ?? _selectedType.name;
                final route = buildMediaDetailRoute(
                  activePlugin.pluginId,
                  item.id,
                  effectiveType,
                );
                return MediaPosterCard(
                  title: item.title,
                  subtitle: item.subtitle,
                  posterUrl: item.posterUrl,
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

  Widget _buildIptvGrid(PluginsCacheData activePlugin) {
    final mode = DeviceLayout.resolve(context);
    final maxExtent = mode == DeviceLayoutMode.tv ? 240.0 : 200.0;

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Row(
              children: [
                Text(
                  '${_channels.length} channels',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const Spacer(),
                FilledButton.icon(
                  onPressed: () => _navigate('/iptv/${activePlugin.pluginId}'),
                  icon: const Icon(Icons.live_tv),
                  label: const Text('Open Live Player'),
                ),
              ],
            ),
          ),
        ),
        if (_channels.isEmpty)
          const SliverFillRemaining(
            hasScrollBody: false,
            child: Center(child: Text('No IPTV channels found.')),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.all(16),
            sliver: SliverGrid(
              gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: maxExtent,
                childAspectRatio: 1.35,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
              ),
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  final channel = _channels[index];
                  return TvFocusCard(
                    autofocus: index == 0,
                    onTap: () => _navigate('/iptv/${activePlugin.pluginId}'),
                    child: Container(
                      decoration: BoxDecoration(
                        color: Theme.of(context)
                            .colorScheme
                            .surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.live_tv_outlined, size: 20),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  channel.group,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.labelSmall,
                                ),
                              ),
                            ],
                          ),
                          const Spacer(),
                          Text(
                            channel.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                        ],
                      ),
                    ),
                  );
                },
                childCount: _channels.length,
              ),
            ),
          ),
      ],
    );
  }
}

class _EmptySourceState extends StatelessWidget {
  const _EmptySourceState({
    required this.typeLabel,
    required this.onAddSource,
  });

  final String typeLabel;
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
              'No $typeLabel sources enabled',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              'Add an external source_repo.json URL in Sources to browse $typeLabel content.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: onAddSource,
              icon: const Icon(Icons.add_link),
              label: const Text('Manage Sources'),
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

class _UpdateBanner extends ConsumerWidget {
  const _UpdateBanner({
    required this.update,
    required this.onDismiss,
  });

  final AppUpdateInfo update;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final service = ref.watch(appConfigServiceProvider);
    final isTv = DeviceLayout.resolve(context) == DeviceLayoutMode.tv;
    final downloadUrl = service.resolvePlatformDownloadUrl(
      update,
      Theme.of(context).platform,
      isAndroidTv: isTv,
    );

    return Material(
      color: Theme.of(context).colorScheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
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
                    'Update available: v${update.latestVersion}',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          color: Theme.of(context).colorScheme.onPrimaryContainer,
                        ),
                  ),
                  if (update.changelog != null &&
                      update.changelog!.trim().isNotEmpty)
                    Text(
                      update.changelog!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: Theme.of(context)
                                .colorScheme
                                .onPrimaryContainer,
                          ),
                    ),
                ],
              ),
            ),
            if (downloadUrl != null)
              TextButton(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: downloadUrl));
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Download URL copied: $downloadUrl')),
                  );
                },
                child: const Text('Download'),
              ),
            IconButton(
              tooltip: 'Dismiss update banner',
              onPressed: onDismiss,
              icon: const Icon(Icons.close),
            ),
          ],
        ),
      ),
    );
  }
}
