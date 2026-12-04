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
  });

  static const SourceGroupCatalog empty = SourceGroupCatalog._(
    groupLabels: <String, String>{},
    declaredGroupOrder: <String>[],
    pluginGroupByKey: <String, String>{},
  );

  static const Map<String, String> defaultTypeLabels = <String, String>{
    'movie': 'Movie',
    'comic': 'Comic',
    'novel': 'Novel',
    'iptv': 'IPTV',
    'bilingual': 'Song ngữ',
  };

  factory SourceGroupCatalog.fromRepositories(List<Repository> repositories) {
    final groupLabels = <String, String>{};
    final declaredGroupOrder = <String>[];
    final pluginGroupByKey = <String, String>{};

    for (final repo in repositories) {
      if (!repo.enabled) {
        continue;
      }
      try {
        final decoded = jsonDecode(repo.rawManifestJson);
        if (decoded is! Map) {
          continue;
        }
        final parsed = SourceRepo.fromJson(
          Map<String, dynamic>.from(decoded),
          sourceUrl: repo.url,
        );
        for (final group in parsed.groups) {
          if (!groupLabels.containsKey(group.id)) {
            groupLabels[group.id] = group.name;
            declaredGroupOrder.add(group.id);
          }
        }
        for (final plugin in parsed.plugins) {
          final groupId = plugin.group?.trim();
          if (groupId != null && groupId.isNotEmpty) {
            pluginGroupByKey[_pluginKey(repo.url, plugin.id)] = groupId;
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
    );
  }

  final Map<String, String> _groupLabels;
  final List<String> _declaredGroupOrder;
  final Map<String, String> _pluginGroupByKey;

  static String _pluginKey(String repoUrl, String pluginId) =>
      '$repoUrl\n$pluginId';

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
