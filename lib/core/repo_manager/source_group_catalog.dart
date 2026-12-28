import 'dart:convert';

import 'package:claw_media/core/repo_manager/source_repo_model.dart';
import 'package:claw_media/core/storage/app_database.dart';

/// Resolves display group IDs, labels, and ordering for plugins from enabled
/// [Repository] manifests (`groups` + `PluginManifest.group`), falling back to
/// each plugin's core [PluginType] when custom grouping is omitted.
class SourceGroupCatalog {
  const SourceGroupCatalog._({
    required this._groupLabels,
    required this._declaredGroupOrder,
    required this._pluginGroupByKey,
    required this._extendedPluginKeys,
    required this._hiddenContinueWatchingKeys,
  });

  static const SourceGroupCatalog empty = SourceGroupCatalog._(
    groupLabels: <String, String>{},
    declaredGroupOrder: <String>[],
    pluginGroupByKey: <String, String>{},
    extendedPluginKeys: <String>{},
    hiddenContinueWatchingKeys: <String>{},
  );

  static const Map<String, String> defaultTypeLabels = <String, String>{
    'movie': 'Movie',
    'comic': 'Comic',
    'novel': 'Novel',
    'iptv': 'IPTV',
    'bilingual': 'Song ngữ',
    'sports': 'Thể thao',
    'short': 'Shorts',
    'audiobook': 'Sách nói',
  };

  factory SourceGroupCatalog.fromRepositories(List<Repository> repositories) {
    final groupLabels = <String, String>{};
    final declaredGroupOrder = <String>[];
    final pluginGroupByKey = <String, String>{};
    final extendedPluginKeys = <String>{};
    final hiddenContinueWatchingKeys = <String>{};

    for (final repo in repositories) {
      if (!repo.enabled) {
        continue;
      }
      try {
        final decoded = jsonDecode(repo.rawManifestJson);
        if (decoded is! Map) {
          continue;
        }
        final repoExtended = decoded['isExtended'] == true ||
            decoded['isAdult'] == true ||
            decoded['nsfw'] == true;
        final repoShowInContinueWatching =
            decoded['showInContinueWatching'] is bool
                ? decoded['showInContinueWatching'] as bool
                : true;
        final rawGroups = decoded['groups'];
        if (rawGroups is List) {
          for (final g in rawGroups) {
            if (g is! Map) continue;
            final id = g['id']?.toString().trim();
            final name = g['name']?.toString().trim();
            if (id != null &&
                id.isNotEmpty &&
                name != null &&
                name.isNotEmpty &&
                !groupLabels.containsKey(id)) {
              groupLabels[id] = name;
              declaredGroupOrder.add(id);
            }
          }
        }
        final rawPlugins = decoded['plugins'];
        if (rawPlugins is List) {
          for (final p in rawPlugins) {
            if (p is! Map) continue;
            final pluginId = p['id']?.toString().trim();
            if (pluginId == null || pluginId.isEmpty) continue;
            final key = _pluginKey(repo.url, pluginId);
            final groupId = p['group']?.toString().trim();
            if (groupId != null && groupId.isNotEmpty) {
              pluginGroupByKey[key] = groupId;
            }
            final pluginExtended = repoExtended ||
                p['isExtended'] == true ||
                p['isAdult'] == true ||
                p['nsfw'] == true;
            if (pluginExtended) {
              extendedPluginKeys.add(key);
            }
            final pluginShowInContinueWatching =
                p['showInContinueWatching'] is bool
                    ? p['showInContinueWatching'] as bool
                    : repoShowInContinueWatching;
            if (!pluginShowInContinueWatching) {
              hiddenContinueWatchingKeys.add(key);
            }
          }
        }
      } catch (_) {
        // Ignore malformed repository manifests when building display groups.
      }
    }

    return SourceGroupCatalog._(
      groupLabels: Map.unmodifiable(groupLabels),
      declaredGroupOrder: List.unmodifiable(declaredGroupOrder),
      pluginGroupByKey: Map.unmodifiable(pluginGroupByKey),
      extendedPluginKeys: Set.unmodifiable(extendedPluginKeys),
      hiddenContinueWatchingKeys: Set.unmodifiable(hiddenContinueWatchingKeys),
    );
  }

  final Map<String, String> _groupLabels;
  final List<String> _declaredGroupOrder;
  final Map<String, String> _pluginGroupByKey;
  final Set<String> _extendedPluginKeys;
  final Set<String> _hiddenContinueWatchingKeys;

  static String _pluginKey(String repoUrl, String pluginId) =>
      '$repoUrl\n$pluginId';

  /// Whether [plugin] belongs to an extended source hidden by default.
  bool isExtendedPlugin(PluginsCacheData plugin) {
    return _extendedPluginKeys.contains(
      _pluginKey(plugin.repoUrl, plugin.pluginId),
    );
  }

  /// Whether any extended source matches [pluginId].
  bool isExtendedPluginId(String pluginId) {
    final suffix = '\n$pluginId';
    return _extendedPluginKeys.any((key) => key.endsWith(suffix));
  }

  /// Whether [plugin] should appear in the Home Continue Watching/Reading strip.
  /// Defaults to `true` unless `showInContinueWatching: false` is set in the
  /// repository or plugin manifest.
  bool showInContinueWatching(PluginsCacheData plugin) {
    return !_hiddenContinueWatchingKeys.contains(
      _pluginKey(plugin.repoUrl, plugin.pluginId),
    );
  }

  /// Whether history entries for [pluginId] should appear in the Home Continue
  /// Watching/Reading strip.
  bool showInContinueWatchingForPluginId(String pluginId) {
    final suffix = '\n$pluginId';
    return !_hiddenContinueWatchingKeys.any((key) => key.endsWith(suffix));
  }

  /// Effective group ID for [plugin], falling back to `plugin.type`.
  String groupIdFor(PluginsCacheData plugin) {
    return _pluginGroupByKey[_pluginKey(plugin.repoUrl, plugin.pluginId)] ??
        plugin.type;
  }

  /// Human-readable label for [groupId], falling back to [defaultTypeLabels]
  /// or [groupId] itself.
  String labelForGroup(String groupId) {
    return _groupLabels[groupId] ?? defaultTypeLabels[groupId] ?? groupId;
  }

  /// Ordered [SourceGroup]s covering all [plugins], preserving:
  /// 1. Group order declared in `source_repo.json` `groups`
  /// 2. Built-in [PluginType] order
  /// 3. Any extra custom group IDs in encounter order
  List<SourceGroup> resolveGroupsForPlugins(List<PluginsCacheData> plugins) {
    final activeIds = <String>{
      for (final plugin in plugins) groupIdFor(plugin),
    };
    final orderedIds = <String>[];
    final seen = <String>{};

    void addIfActive(String id) {
      if (activeIds.contains(id) && seen.add(id)) {
        orderedIds.add(id);
      }
    }

    for (final id in _declaredGroupOrder) {
      addIfActive(id);
    }
    for (final type in PluginType.values) {
      addIfActive(type.name);
    }
    for (final plugin in plugins) {
      addIfActive(groupIdFor(plugin));
    }

    return [
      for (final id in orderedIds)
        SourceGroup(id: id, name: labelForGroup(id)),
    ];
  }

  /// Groups [plugins] into an ordered map keyed by group ID.
  Map<String, List<PluginsCacheData>> groupPlugins(
    List<PluginsCacheData> plugins,
  ) {
    final groups = resolveGroupsForPlugins(plugins);
    final grouped = <String, List<PluginsCacheData>>{
      for (final group in groups) group.id: <PluginsCacheData>[],
    };
    for (final plugin in plugins) {
      final groupId = groupIdFor(plugin);
      grouped.putIfAbsent(groupId, () => <PluginsCacheData>[]).add(plugin);
    }
    return grouped;
  }
}
