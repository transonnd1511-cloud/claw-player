import 'dart:convert';

import 'package:claw_media/app/providers.dart';
import 'package:claw_media/core/repo_manager/source_repo_model.dart';
import 'package:claw_media/core/storage/app_database.dart';
import 'package:claw_media/features/repositories/qr_share_sheet.dart';
import 'package:claw_media/shared/adaptive_ui/plugin_logo_avatar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Manages active media/IPTV sources (with content-type filtering and active
/// source selection) as well as external `source_repo.json` repository URLs,
/// synchronization, per-plugin JSON configuration overrides, and Playground
/// access.
class RepositoriesScreen extends ConsumerStatefulWidget {
  const RepositoriesScreen({
    super.key,
    this.initialTabIndex = 0,
  });

  final int initialTabIndex;

  @override
  ConsumerState<RepositoriesScreen> createState() => _RepositoriesScreenState();
}

class _RepositoriesScreenState extends ConsumerState<RepositoriesScreen> {
  static const String defaultSourceRepoUrl =
      'https://raw.githubusercontent.com/transonnd1511-cloud/claw-player/sources/source_repo.json';
  static const String extendedSourceRepoUrl =
      'https://raw.githubusercontent.com/transonnd1511-cloud/claw-player/sources-extended/source_repo_2.json';
  static const String audiobookSourceRepoUrl =
      'https://raw.githubusercontent.com/transonnd1511-cloud/claw-player/sources/source_repo_3.json';

  final TextEditingController _urlController = TextEditingController();
  bool _isAdding = false;
  final Set<String> _syncingUrls = <String>{};
  String? _errorMessage;
  String? _selectedGroupFilter;
  bool _isReorderingRepos = false;

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  void _invalidatePluginProviders([String? repoUrl]) {
    ref.invalidate(repositoriesListProvider);
    ref.invalidate(enabledPluginsProvider);
    ref.invalidate(availablePluginsProvider);
    ref.invalidate(sourceUpdateCheckProvider);
    if (repoUrl != null) {
      ref.invalidate(repoPluginsProvider(repoUrl));
    }
  }

  Future<void> _reorderRepositories(
    List<Repository> repos,
    int oldIndex,
    int targetIndex,
  ) async {
    if (targetIndex == oldIndex ||
        oldIndex < 0 ||
        oldIndex >= repos.length ||
        targetIndex < 0 ||
        targetIndex >= repos.length) {
      return;
    }
    final ordered = List<Repository>.from(repos);
    final moved = ordered.removeAt(oldIndex);
    ordered.insert(targetIndex, moved);
    await ref
        .read(repoManagerProvider)
        .saveRepositoryOrder([for (final r in ordered) r.url]);
    _invalidatePluginProviders();
  }

  Future<void> _moveRepository(
    List<Repository> repos,
    int index,
    int delta,
  ) {
    final targetIndex = index + delta;
    return _reorderRepositories(repos, index, targetIndex);
  }

  Future<Set<String>?> _showPluginSelectionDialog(
    SourceRepo repo, {
    Set<String>? initialSelectedIds,
    Map<String, String>? oldVersionsById,
  }) async {
    final selected = <String>{
      if (initialSelectedIds != null)
        ...initialSelectedIds.where(
          (id) => repo.plugins.any((p) => p.id == id),
        )
      else
        for (final p in repo.plugins) p.id,
    };

    return showDialog<Set<String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final allSelected = selected.length == repo.plugins.length;
          return AlertDialog(
            title: Text(repo.repoName),
            content: SizedBox(
              width: 360,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Chọn nguồn cần nạp (${selected.length}/${repo.plugins.length})',
                          style: Theme.of(ctx).textTheme.bodySmall,
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          setDialogState(() {
                            if (allSelected) {
                              selected.clear();
                            } else {
                              selected
                                ..clear()
                                ..addAll(repo.plugins.map((p) => p.id));
                            }
                          });
                        },
                        child: Text(allSelected ? 'Bỏ chọn' : 'Chọn tất cả'),
                      ),
                    ],
                  ),
                  const Divider(height: 1),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 320),
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: repo.plugins.length,
                      itemBuilder: (ctx, index) {
                        final plugin = repo.plugins[index];
                        final checked = selected.contains(plugin.id);
                        return CheckboxListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          secondary: PluginLogoAvatar(
                            iconUrl: plugin.iconUrl,
                            type: plugin.type.name,
                            size: 28,
                            borderRadius: 6,
                          ),
                          value: checked,
                          title: Text(
                            plugin.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: () {
                            final oldVer = oldVersionsById?[plugin.id];
                            final typeLabel = plugin.type.name.toUpperCase();
                            if (oldVersionsById != null && oldVer == null) {
                              return Text(
                                '$typeLabel • Mới (v${plugin.version})',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: Theme.of(ctx).colorScheme.primary,
                                  fontWeight: FontWeight.w600,
                                ),
                              );
                            }
                            if (oldVer != null &&
                                oldVer.trim() != plugin.version.trim()) {
                              return Text(
                                '$typeLabel • v$oldVer → v${plugin.version}',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: Theme.of(ctx).colorScheme.primary,
                                  fontWeight: FontWeight.w600,
                                ),
                              );
                            }
                            return Text(
                              '$typeLabel • v${plugin.version}',
                              style: const TextStyle(fontSize: 11),
                            );
                          }(),
                          onChanged: (value) {
                            setDialogState(() {
                              if (value == true) {
                                selected.add(plugin.id);
                              } else {
                                selected.remove(plugin.id);
                              }
                            });
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Hủy'),
              ),
              FilledButton(
                key: const Key('repo-plugin-select-confirm'),
                onPressed: () => Navigator.of(ctx).pop(Set<String>.of(selected)),
                child: Text('Nạp (${selected.length})'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _addRepository() async {
    final rawInput = _urlController.text.trim();
    if (rawInput.isEmpty) {
      setState(() => _errorMessage = 'Please enter a source_repo.json URL.');
      return;
    }

    final url = switch (rawInput) {
      '0000' => defaultSourceRepoUrl,
      '7890' => extendedSourceRepoUrl,
      '1234' => audiobookSourceRepoUrl,
      _ => rawInput,
    };
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme || !uri.hasAuthority) {
      setState(() => _errorMessage = 'Please enter a valid HTTP/HTTPS URL.');
      return;
    }

    setState(() {
      _isAdding = true;
      _errorMessage = null;
    });

    try {
      final manager = ref.read(repoManagerProvider);
      final fetched = await manager.fetchRepositoryManifest(url);
      if (!mounted) return;

      Set<String>? selectedIds;
      if (fetched.repo.plugins.length > 1) {
        setState(() => _isAdding = false);
        selectedIds = await _showPluginSelectionDialog(fetched.repo);
        if (selectedIds == null || !mounted) {
          return;
        }
        setState(() => _isAdding = true);
      }

      final repo = await manager.persistFetchedRepository(
        url: url,
        repo: fetched.repo,
        rawManifestJson: fetched.rawManifestJson,
        etag: fetched.etag,
        enabledPluginIds: selectedIds,
      );
      _urlController.clear();
      _invalidatePluginProviders(url);
      final loadedCount = selectedIds?.length ?? repo.plugins.length;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Added "${repo.repoName}" ($loadedCount/${repo.plugins.length} plugins)',
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        setState(() => _errorMessage = 'Failed to add repository: $error');
      }
    } finally {
      if (mounted) {
        setState(() => _isAdding = false);
      }
    }
  }

  Future<void> _toggleRepository(Repository repo, bool enabled) async {
    try {
      await ref.read(repoManagerProvider).toggleRepository(repo.url, enabled);
      _invalidatePluginProviders(repo.url);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to update repository: $error')),
        );
      }
    }
  }

  Future<void> _togglePlugin(PluginsCacheData plugin, bool enabled) async {
    try {
      await ref
          .read(repoManagerProvider)
          .togglePlugin(plugin.repoUrl, plugin.pluginId, enabled);
      _invalidatePluginProviders(plugin.repoUrl);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to update source: $error')),
        );
      }
    }
  }

  Future<void> _syncRepository(Repository repo) async {
    setState(() => _syncingUrls.add(repo.url));
    try {
      final manager = ref.read(repoManagerProvider);
      final existingPlugins =
          await ref.read(repoPluginsProvider(repo.url).future);
      final oldVersionsById = <String, String>{
        for (final p in existingPlugins) p.pluginId: p.version,
      };
      final fetched = await manager.fetchRepositoryManifest(
        repo.url,
        forceRefresh: true,
      );
      if (!mounted) return;

      Set<String>? selectedIds;
      if (fetched.repo.plugins.length > 1) {
        final initialIds = {
          for (final p in existingPlugins)
            if (p.enabled) p.pluginId,
        };
        setState(() => _syncingUrls.remove(repo.url));
        selectedIds = await _showPluginSelectionDialog(
          fetched.repo,
          initialSelectedIds: initialIds,
          oldVersionsById: oldVersionsById,
        );
        if (selectedIds == null || !mounted) {
          return;
        }
        setState(() => _syncingUrls.add(repo.url));
      }

      final updated = await manager.syncRepository(
        repo.url,
        forceRefresh: true,
        enabledPluginIds: selectedIds,
      );
      _invalidatePluginProviders(repo.url);
      if (mounted) {
        final name = updated?.repoName ?? repo.repoName;
        final syncedPlugins = updated?.plugins ?? fetched.repo.plugins;
        final updatedDiffs = <String>[];
        var newCount = 0;
        for (final p in syncedPlugins) {
          final oldVer = oldVersionsById[p.id];
          if (oldVer == null) {
            newCount++;
          } else if (oldVer.trim() != p.version.trim()) {
            updatedDiffs.add('${p.name} v$oldVer → v${p.version}');
          }
        }
        final parts = <String>[
          if (updatedDiffs.isNotEmpty)
            'Cập nhật: ${updatedDiffs.take(3).join(', ')}${updatedDiffs.length > 3 ? '…' : ''}',
          if (newCount > 0) '$newCount nguồn mới',
        ];
        final msg = parts.isEmpty
            ? 'Synced "$name"'
            : 'Synced "$name" (${parts.join(' • ')})';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(msg)),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Sync failed: $error')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _syncingUrls.remove(repo.url));
      }
    }
  }

  Future<void> _deleteRepository(Repository repo) async {
    try {
      await ref.read(repoManagerProvider).removeRepository(repo.url);
      _invalidatePluginProviders(repo.url);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Delete failed: $error')),
        );
      }
    }
  }

  void _selectActivePlugin(PluginsCacheData plugin) {
    ref.read(activePluginIdProvider.notifier).state = plugin.pluginId;
    GoRouter.maybeOf(context)?.go('/home');
  }

  void _openPlayground({String? pluginId}) {
    final router = GoRouter.maybeOf(context);
    if (router == null) {
      return;
    }
    if (pluginId == null || pluginId.isEmpty) {
      router.push('/playground');
    } else {
      router.push('/playground?pluginId=${Uri.encodeComponent(pluginId)}');
    }
  }

  Future<void> _showEditConfigDialog(PluginsCacheData plugin) async {
    final defaultsPretty = _formatJsonOrEmpty(plugin.defaultConfigJson);
    final initialOverride = _formatJsonOrEmpty(plugin.overrideConfigJson);
    final saved = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => _EditPluginConfigDialog(
        pluginName: plugin.name,
        defaultsPretty: defaultsPretty,
        initialOverride: initialOverride,
      ),
    );

    if (saved != null) {
      await ref
          .read(repoManagerProvider)
          .saveConfigOverride(plugin.repoUrl, plugin.pluginId, saved);
      _invalidatePluginProviders(plugin.repoUrl);
    }
  }

  String _formatJsonOrEmpty(String? raw) {
    if (raw == null || raw.trim().isEmpty) {
      return '{}';
    }
    try {
      final decoded = jsonDecode(raw);
      return const JsonEncoder.withIndent('  ').convert(decoded);
    } catch (_) {
      return raw;
    }
  }

  @override
  Widget build(BuildContext context) {
    final reposAsync = ref.watch(repositoriesListProvider);
    final availablePluginsAsync = ref.watch(availablePluginsProvider(null));
    final activePlugin = ref.watch(activePluginProvider).valueOrNull;

    final repoNameByUrl = <String, String>{
      for (final repo in reposAsync.valueOrNull ?? const <Repository>[])
        repo.url: repo.repoName,
    };

    return DefaultTabController(
      length: 2,
      initialIndex: widget.initialTabIndex.clamp(0, 1),
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Sources & Repositories'),
          actions: [
            IconButton(
              key: const Key('sources-qr-share-button'),
              tooltip: 'Chia sẻ / Nhận qua QR',
              onPressed: () => showQrShareDialog(
                context: context,
                ref: ref,
                onSynced: _invalidatePluginProviders,
              ),
              icon: const Icon(Icons.qr_code_2_rounded),
            ),
            TextButton.icon(
              onPressed: () => _openPlayground(),
              icon: const Icon(Icons.terminal),
              label: const Text('Plugin Playground'),
            ),
            const SizedBox(width: 8),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Danh sách nguồn'),
              Tab(text: 'Repositories'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _buildActiveSourcesTab(
              context,
              enabledPluginsAsync: availablePluginsAsync,
              activePlugin: activePlugin,
              repoNameByUrl: repoNameByUrl,
            ),
            _buildRepositoriesTab(
              context,
              reposAsync: reposAsync,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActiveSourcesTab(
    BuildContext context, {
    required AsyncValue<List<PluginsCacheData>> enabledPluginsAsync,
    required PluginsCacheData? activePlugin,
    required Map<String, String> repoNameByUrl,
  }) {
    final theme = Theme.of(context);
    final groupCatalog = ref.watch(sourceGroupCatalogProvider);
    final allPlugins = enabledPluginsAsync.valueOrNull ?? const <PluginsCacheData>[];
    final groups = groupCatalog.resolveGroupsForPlugins(allPlugins);

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                ChoiceChip(
                  label: const Text('Tất cả'),
                  selected: _selectedGroupFilter == null,
                  onSelected: (_) => setState(() => _selectedGroupFilter = null),
                ),
                for (final group in groups) ...[
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: Text(group.name),
                    selected: _selectedGroupFilter == group.id,
                    onSelected: (_) =>
                        setState(() => _selectedGroupFilter = group.id),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: enabledPluginsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) => Center(
                child: Text('Failed to load active sources: $error'),
              ),
              data: (plugins) {
                if (plugins.isEmpty) {
                  return Builder(
                    builder: (tabContext) => Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.extension_off_outlined,
                            size: 48,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'Chưa có nguồn nào đang bật',
                            style: theme.textTheme.titleMedium,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Thêm hoặc bật Repository URL ở tab Repositories để chọn nguồn phát.',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 16),
                          FilledButton.icon(
                            onPressed: () =>
                                DefaultTabController.of(tabContext).animateTo(1),
                            icon: const Icon(Icons.add_link),
                            label: const Text('Quản lý Repositories'),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                final filtered = _selectedGroupFilter == null
                    ? plugins
                    : [
                        for (final plugin in plugins)
                          if (groupCatalog.groupIdFor(plugin) ==
                              _selectedGroupFilter)
                            plugin,
                      ];

                if (filtered.isEmpty) {
                  final filterLabel = _selectedGroupFilter == null
                      ? ''
                      : groupCatalog.labelForGroup(_selectedGroupFilter!);
                  return Center(
                    child: Text(
                      'Không có nguồn $filterLabel nào đang bật.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  );
                }

                return ListView.separated(
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final plugin = filtered[index];
                    return _ActiveSourceCard(
                      plugin: plugin,
                      repoName:
                          repoNameByUrl[plugin.repoUrl] ?? plugin.repoUrl,
                      isActive:
                          plugin.enabled &&
                          activePlugin?.pluginId == plugin.pluginId,
                      onSelect: () => _selectActivePlugin(plugin),
                      onToggle: (value) => _togglePlugin(plugin, value),
                      onEditConfig: () => _showEditConfigDialog(plugin),
                      onDebug: () => _openPlayground(pluginId: plugin.pluginId),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRepositoriesTab(
    BuildContext context, {
    required AsyncValue<List<Repository>> reposAsync,
  }) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Add External Source Repository',
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 12),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final isNarrow = constraints.maxWidth < 520;
                      final field = TextField(
                        controller: _urlController,
                        enabled: !_isAdding,
                        decoration: const InputDecoration(
                          labelText: 'source_repo.json URL',
                          hintText:
                              'https://raw.githubusercontent.com/.../source_repo.json (hoặc 0000)',
                          border: OutlineInputBorder(),
                          prefixIcon: Icon(Icons.link),
                        ),
                        keyboardType: TextInputType.url,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => _addRepository(),
                      );
                      final button = FilledButton.icon(
                        onPressed: _isAdding ? null : _addRepository,
                        icon: _isAdding
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.add),
                        label: const Text('Add Repo URL'),
                      );
                      if (isNarrow) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            field,
                            const SizedBox(height: 12),
                            button,
                          ],
                        );
                      }
                      return Row(
                        children: [
                          Expanded(child: field),
                          const SizedBox(width: 12),
                          SizedBox(height: 52, child: button),
                        ],
                      );
                    },
                  ),
                  if (_errorMessage != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _errorMessage!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: reposAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) => Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Failed to load repositories: $error'),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: () =>
                          ref.invalidate(repositoriesListProvider),
                      icon: const Icon(Icons.refresh),
                      label: const Text('Retry'),
                    ),
                  ],
                ),
              ),
              data: (repos) {
                if (repos.isEmpty) {
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.extension_off_outlined,
                          size: 48,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'No source repositories added yet',
                          style: theme.textTheme.titleMedium,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Paste any source_repo.json URL above or test scripts in the Plugin Playground.',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 16),
                        OutlinedButton.icon(
                          onPressed: () => _openPlayground(),
                          icon: const Icon(Icons.code),
                          label: const Text('Open Developer Playground'),
                        ),
                      ],
                    ),
                  );
                }

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (repos.length > 1)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(
                          children: [
                            Text(
                              'Danh sách Repo (${repos.length})',
                              style: theme.textTheme.labelLarge?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                            const Spacer(),
                            TextButton.icon(
                              key: const Key('repo-reorder-toggle-button'),
                              onPressed: () => setState(
                                () => _isReorderingRepos = !_isReorderingRepos,
                              ),
                              icon: Icon(
                                _isReorderingRepos
                                    ? Icons.check_rounded
                                    : Icons.swap_vert_rounded,
                                size: 18,
                              ),
                              label: Text(
                                _isReorderingRepos ? 'Xong' : 'Sắp xếp',
                              ),
                            ),
                          ],
                        ),
                      ),
                    Expanded(
                      child: ReorderableListView.builder(
                        buildDefaultDragHandles: false,
                        itemCount: repos.length,
                        onReorderItem: (oldIndex, newIndex) =>
                            _reorderRepositories(repos, oldIndex, newIndex),
                        itemBuilder: (context, index) {
                          final repo = repos[index];
                          return Padding(
                            key: ValueKey('repo-item-${repo.url}'),
                            padding: const EdgeInsets.only(bottom: 10),
                            child: _RepositoryTile(
                              repo: repo,
                              index: index,
                              canReorder: repos.length > 1,
                              showMoveButtons:
                                  _isReorderingRepos && repos.length > 1,
                              canMoveUp: index > 0,
                              canMoveDown: index < repos.length - 1,
                              onMoveUp: () =>
                                  _moveRepository(repos, index, -1),
                              onMoveDown: () =>
                                  _moveRepository(repos, index, 1),
                              isSyncing: _syncingUrls.contains(repo.url),
                              onToggle: (value) =>
                                  _toggleRepository(repo, value),
                              onSync: () => _syncRepository(repo),
                              onDelete: () => _deleteRepository(repo),
                              onEditConfig: _showEditConfigDialog,
                              onOpenPlayground: (pluginId) =>
                                  _openPlayground(pluginId: pluginId),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _ActiveSourceCard extends StatelessWidget {
  const _ActiveSourceCard({
    required this.plugin,
    required this.repoName,
    required this.isActive,
    required this.onSelect,
    required this.onToggle,
    required this.onEditConfig,
    required this.onDebug,
  });

  final PluginsCacheData plugin;
  final String repoName;
  final bool isActive;
  final VoidCallback onSelect;
  final ValueChanged<bool> onToggle;
  final VoidCallback onEditConfig;
  final VoidCallback onDebug;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Opacity(
      opacity: plugin.enabled ? 1.0 : 0.6,
      child: Card(
        key: ValueKey('active-source-card-${plugin.pluginId}'),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: isActive
                ? theme.colorScheme.primary
                : theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
            width: isActive ? 1.5 : 1,
          ),
        ),
        child: InkWell(
          onTap: plugin.enabled ? onSelect : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    PluginLogoAvatar(
                      iconUrl: plugin.iconUrl,
                      type: plugin.type,
                      size: 34,
                      borderRadius: 8,
                      highlighted: isActive,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 6,
                            runSpacing: 2,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                plugin.name,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: theme.colorScheme.secondaryContainer,
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: Text(
                                  plugin.type.toUpperCase(),
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    fontSize: 10,
                                    color:
                                        theme.colorScheme.onSecondaryContainer,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              if (isActive)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: theme.colorScheme.primary,
                                    borderRadius: BorderRadius.circular(5),
                                  ),
                                  child: Text(
                                    'Đang dùng',
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      fontSize: 10,
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 1),
                          Text(
                            '$repoName • v${plugin.version} • ${plugin.format.toUpperCase()}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontSize: 11,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Switch(
                      key: Key('source-toggle-${plugin.pluginId}'),
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      value: plugin.enabled,
                      onChanged: onToggle,
                    ),
                  ],
                ),
                const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  if (!isActive && plugin.enabled)
                    FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        minimumSize: const Size(0, 30),
                      ),
                      onPressed: onSelect,
                      icon: const Icon(Icons.play_arrow_rounded, size: 16),
                      label: const Text('Chọn', style: TextStyle(fontSize: 12)),
                    ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      minimumSize: const Size(0, 30),
                    ),
                    onPressed: onEditConfig,
                    icon: const Icon(Icons.tune, size: 16),
                    label: const Text('Cài đặt', style: TextStyle(fontSize: 12)),
                  ),
                  if (plugin.format == PluginFormat.js.name)
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        minimumSize: const Size(0, 30),
                      ),
                      onPressed: onDebug,
                      icon: const Icon(Icons.terminal, size: 16),
                      label: const Text('Debug', style: TextStyle(fontSize: 12)),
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
}

class _RepositoryTile extends ConsumerWidget {
  const _RepositoryTile({
    required this.repo,
    required this.index,
    required this.canReorder,
    required this.showMoveButtons,
    required this.canMoveUp,
    required this.canMoveDown,
    required this.onMoveUp,
    required this.onMoveDown,
    required this.isSyncing,
    required this.onToggle,
    required this.onSync,
    required this.onDelete,
    required this.onEditConfig,
    required this.onOpenPlayground,
  });

  final Repository repo;
  final int index;
  final bool canReorder;
  final bool showMoveButtons;
  final bool canMoveUp;
  final bool canMoveDown;
  final VoidCallback onMoveUp;
  final VoidCallback onMoveDown;
  final bool isSyncing;
  final ValueChanged<bool> onToggle;
  final VoidCallback onSync;
  final VoidCallback onDelete;
  final ValueChanged<PluginsCacheData> onEditConfig;
  final ValueChanged<String> onOpenPlayground;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pluginsAsync = ref.watch(repoPluginsProvider(repo.url));
    final theme = Theme.of(context);
    final syncedLabel = repo.lastSyncedAt != null
        ? 'Synced ${repo.lastSyncedAt!.toLocal().toString().split('.').first}'
        : 'Not synced';

    return Card(
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        initiallyExpanded: true,
        dense: true,
        tilePadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        childrenPadding: EdgeInsets.zero,
        leading: canReorder
            ? ReorderableDragStartListener(
                index: index,
                child: Tooltip(
                  message: 'Kéo để sắp xếp vị trí Repo',
                  child: Icon(
                    Icons.drag_indicator_rounded,
                    size: 20,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              )
            : null,
        title: Text(
          repo.repoName,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              repo.url,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(fontSize: 11),
            ),
            Text(
              repo.author != null && repo.author!.isNotEmpty
                  ? '${repo.author} • $syncedLabel'
                  : syncedLabel,
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 11,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showMoveButtons) ...[
              IconButton(
                key: Key('repo-move-up-${repo.url}'),
                tooltip: 'Di chuyển lên',
                visualDensity: VisualDensity.compact,
                onPressed: canMoveUp ? onMoveUp : null,
                icon: const Icon(Icons.arrow_upward_rounded, size: 18),
              ),
              IconButton(
                key: Key('repo-move-down-${repo.url}'),
                tooltip: 'Di chuyển xuống',
                visualDensity: VisualDensity.compact,
                onPressed: canMoveDown ? onMoveDown : null,
                icon: const Icon(Icons.arrow_downward_rounded, size: 18),
              ),
            ] else ...[
              Switch(
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                value: repo.enabled,
                onChanged: onToggle,
              ),
              IconButton(
                tooltip: 'Sync repository',
                visualDensity: VisualDensity.compact,
                onPressed: isSyncing ? null : onSync,
                icon: isSyncing
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh, size: 20),
              ),
              IconButton(
                tooltip: 'Delete repository',
                visualDensity: VisualDensity.compact,
                onPressed: onDelete,
                icon: const Icon(Icons.delete_outline, size: 20),
              ),
            ],
          ],
        ),
        children: [
          const Divider(height: 1),
          pluginsAsync.when(
            loading: () => const Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (error, _) => Padding(
              padding: const EdgeInsets.all(16),
              child: Text('Failed to load plugins: $error'),
            ),
            data: (plugins) {
              if (plugins.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('No plugins in this repository.'),
                );
              }
              return Column(
                children: [
                  for (final plugin in plugins)
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ListTile(
                          dense: true,
                          visualDensity: const VisualDensity(vertical: -2),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 0,
                          ),
                          leading: PluginLogoAvatar(
                            iconUrl: plugin.iconUrl,
                            type: plugin.type,
                            size: 28,
                            borderRadius: 6,
                          ),
                          title: Text(
                            plugin.name,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: Text(
                            '${plugin.type.toUpperCase()} • ${plugin.format.toUpperCase()} • v${plugin.version}',
                            style: const TextStyle(fontSize: 11),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(52, 0, 12, 6),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              children: [
                                OutlinedButton(
                                  style: OutlinedButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                    ),
                                    minimumSize: const Size(0, 28),
                                  ),
                                  onPressed: () => onEditConfig(plugin),
                                  child: const Text(
                                    'Edit Config',
                                    style: TextStyle(fontSize: 12),
                                  ),
                                ),
                                if (plugin.format == PluginFormat.js.name)
                                  TextButton(
                                    style: TextButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                      ),
                                      minimumSize: const Size(0, 28),
                                    ),
                                    onPressed: () =>
                                        onOpenPlayground(plugin.pluginId),
                                    child: const Text('Playground'),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _EditPluginConfigDialog extends StatefulWidget {
  const _EditPluginConfigDialog({
    required this.pluginName,
    required this.defaultsPretty,
    required this.initialOverride,
  });

  final String pluginName;
  final String defaultsPretty;
  final String initialOverride;

  @override
  State<_EditPluginConfigDialog> createState() =>
      _EditPluginConfigDialogState();
}

class _EditPluginConfigDialogState extends State<_EditPluginConfigDialog> {
  late final TextEditingController _controller;
  String? _validationError;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialOverride);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final raw = _controller.text.trim();
    if (raw.isEmpty) {
      Navigator.of(context).pop(<String, dynamic>{});
      return;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        setState(() {
          _validationError = 'Override must be a JSON object.';
        });
        return;
      }
      Navigator.of(context).pop(Map<String, dynamic>.from(decoded));
    } catch (error) {
      setState(() {
        _validationError = 'Invalid JSON: $error';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Edit Config: ${widget.pluginName}'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Default Config',
                style: Theme.of(context).textTheme.labelMedium,
              ),
              const SizedBox(height: 6),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: SelectableText(
                  widget.defaultsPretty,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'JSON Overrides (merged on top of defaults)',
                style: Theme.of(context).textTheme.labelMedium,
              ),
              const SizedBox(height: 6),
              TextField(
                key: const Key('plugin-config-override-field'),
                controller: _controller,
                maxLines: 6,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 13,
                ),
                decoration: InputDecoration(
                  border: const OutlineInputBorder(),
                  hintText: '{"baseUrl": "https://mirror.example"}',
                  errorText: _validationError,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Save'),
        ),
      ],
    );
  }
}
