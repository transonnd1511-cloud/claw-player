import 'dart:convert';

import 'package:claw_media/app/providers.dart';
import 'package:claw_media/core/repo_manager/source_repo_model.dart';
import 'package:claw_media/core/storage/app_database.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Manages external `source_repo.json` URLs, repository synchronization,
/// per-plugin JSON configuration overrides, and quick access to the Plugin
/// Playground.
class RepositoriesScreen extends ConsumerStatefulWidget {
  const RepositoriesScreen({super.key});

  @override
  ConsumerState<RepositoriesScreen> createState() => _RepositoriesScreenState();
}

class _RepositoriesScreenState extends ConsumerState<RepositoriesScreen> {
  final TextEditingController _urlController = TextEditingController();
  bool _isAdding = false;
  final Set<String> _syncingUrls = <String>{};
  String? _errorMessage;

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  void _invalidatePluginProviders([String? repoUrl]) {
    ref.invalidate(repositoriesListProvider);
    ref.invalidate(enabledPluginsProvider);
    if (repoUrl != null) {
      ref.invalidate(repoPluginsProvider(repoUrl));
    }
  }

  Future<void> _addRepository() async {
    final url = _urlController.text.trim();
    if (url.isEmpty) {
      setState(() => _errorMessage = 'Please enter a source_repo.json URL.');
      return;
    }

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
      final repo = await ref.read(repoManagerProvider).addRepository(url);
      _urlController.clear();
      _invalidatePluginProviders(url);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Added "${repo.repoName}" (${repo.plugins.length} plugins)',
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

  Future<void> _syncRepository(Repository repo) async {
    setState(() => _syncingUrls.add(repo.url));
    try {
      final updated = await ref
          .read(repoManagerProvider)
          .syncRepository(repo.url, forceRefresh: true);
      _invalidatePluginProviders(repo.url);
      if (mounted) {
        final name = updated?.repoName ?? repo.repoName;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Synced "$name"')),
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

  Future<void> _showEditConfigDialog(
    Repository repo,
    PluginsCacheData plugin,
  ) async {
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
          .saveConfigOverride(repo.url, plugin.pluginId, saved);
      _invalidatePluginProviders(repo.url);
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
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Sources & Repositories'),
        actions: [
          TextButton.icon(
            onPressed: () => _openPlayground(),
            icon: const Icon(Icons.terminal),
            label: const Text('Plugin Playground'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Padding(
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
                                'https://raw.githubusercontent.com/.../source_repo.json',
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

                  return ListView.separated(
                    itemCount: repos.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final repo = repos[index];
                      return _RepositoryTile(
                        repo: repo,
                        isSyncing: _syncingUrls.contains(repo.url),
                        onToggle: (value) => _toggleRepository(repo, value),
                        onSync: () => _syncRepository(repo),
                        onDelete: () => _deleteRepository(repo),
                        onEditConfig: (plugin) =>
                            _showEditConfigDialog(repo, plugin),
                        onOpenPlayground: (pluginId) =>
                            _openPlayground(pluginId: pluginId),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RepositoryTile extends ConsumerWidget {
  const _RepositoryTile({
    required this.repo,
    required this.isSyncing,
    required this.onToggle,
    required this.onSync,
    required this.onDelete,
    required this.onEditConfig,
    required this.onOpenPlayground,
  });

  final Repository repo;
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
        title: Text(repo.repoName),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              repo.url,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall,
            ),
            Text(
              repo.author != null && repo.author!.isNotEmpty
                  ? '${repo.author} • $syncedLabel'
                  : syncedLabel,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Switch(
              value: repo.enabled,
              onChanged: onToggle,
            ),
            IconButton(
              tooltip: 'Sync repository',
              onPressed: isSyncing ? null : onSync,
              icon: isSyncing
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh),
            ),
            IconButton(
              tooltip: 'Delete repository',
              onPressed: onDelete,
              icon: const Icon(Icons.delete_outline),
            ),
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
                    ListTile(
                      leading: CircleAvatar(
                        child: Icon(_iconForType(plugin.type)),
                      ),
                      title: Text(plugin.name),
                      subtitle: Text(
                        '${plugin.type.toUpperCase()} • ${plugin.format.toUpperCase()} • v${plugin.version}',
                      ),
                      trailing: Wrap(
                        spacing: 8,
                        children: [
                          OutlinedButton(
                            onPressed: () => onEditConfig(plugin),
                            child: const Text('Edit Config'),
                          ),
                          if (plugin.format == PluginFormat.js.name)
                            TextButton(
                              onPressed: () =>
                                  onOpenPlayground(plugin.pluginId),
                              child: const Text('Playground'),
                            ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  IconData _iconForType(String type) {
    switch (type) {
      case 'movie':
        return Icons.movie_outlined;
      case 'comic':
        return Icons.menu_book_outlined;
      case 'novel':
        return Icons.auto_stories_outlined;
      case 'iptv':
        return Icons.live_tv_outlined;
      default:
        return Icons.extension_outlined;
    }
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

