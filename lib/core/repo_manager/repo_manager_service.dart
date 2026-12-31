import 'dart:convert';

import 'package:claw_media/core/repo_manager/source_repo_model.dart';
import 'package:claw_media/core/storage/app_database.dart';
import 'package:claw_media/core/storage/app_preferences.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

/// Describes a newly added or version-updated plugin detected in a repository.
class PluginVersionChange {
  const PluginVersionChange({
    required this.repoUrl,
    required this.repoName,
    required this.pluginId,
    required this.pluginName,
    required this.newVersion,
    this.oldVersion,
    required this.isNewSource,
    required this.isExtended,
  });

  final String repoUrl;
  final String repoName;
  final String pluginId;
  final String pluginName;
  final String? oldVersion;
  final String newVersion;
  final bool isNewSource;
  final bool isExtended;

  String get versionLabel =>
      isNewSource || oldVersion == null || oldVersion!.isEmpty
          ? 'Mới • v$newVersion'
          : 'v$oldVersion → v$newVersion';
}

/// Aggregated summary of available source updates across enabled repositories.
class SourceUpdateSummary {
  const SourceUpdateSummary({
    required this.changes,
    required this.checkedRepos,
  });

  static const SourceUpdateSummary empty = SourceUpdateSummary(
    changes: <PluginVersionChange>[],
    checkedRepos: 0,
  );

  final List<PluginVersionChange> changes;
  final int checkedRepos;

  List<PluginVersionChange> visibleChanges({required bool includeExtended}) {
    if (includeExtended) return changes;
    return [
      for (final c in changes)
        if (!c.isExtended) c,
    ];
  }

  bool hasUpdates({required bool includeExtended}) =>
      visibleChanges(includeExtended: includeExtended).isNotEmpty;
}

/// Manages source repositories, ETag-cached manifest synchronization, cached
/// plugin payloads, and per-plugin config overrides.
class RepoManagerService {
  RepoManagerService(this._db, this._dio, [this._preferences]);

  final AppDatabase _db;
  final Dio _dio;
  final AppPreferences? _preferences;

  /// Fetches and parses a repository manifest at [url] without downloading
  /// individual plugin payloads yet.
  Future<({SourceRepo repo, String rawManifestJson, String? etag})>
      fetchRepositoryManifest(
    String url, {
    bool forceRefresh = false,
  }) async {
    final response = await _dio.get<dynamic>(
      url,
      options: Options(
        headers: forceRefresh
            ? const <String, dynamic>{'Cache-Control': 'no-cache'}
            : null,
      ),
    );
    final jsonMap = _decodeJsonMap(response.data);
    final repo = SourceRepo.fromJson(jsonMap, sourceUrl: url);
    return (
      repo: repo,
      rawManifestJson: jsonEncode(jsonMap),
      etag: response.headers.value('etag'),
    );
  }

  /// Downloads only the selected [enabledPluginIds] (or all plugins when
  /// omitted) for an already-fetched [repo] manifest and persists it.
  Future<SourceRepo> persistFetchedRepository({
    required String url,
    required SourceRepo repo,
    required String rawManifestJson,
    required String? etag,
    Set<String>? enabledPluginIds,
  }) async {
    final skipIds = enabledPluginIds == null
        ? const <String>{}
        : {
            for (final p in repo.plugins)
              if (!enabledPluginIds.contains(p.id)) p.id,
          };
    final payloads = await _downloadPluginPayloads(
      repo.plugins,
      skipPluginIds: skipIds,
    );

    await _persistRepository(
      url: url,
      repo: repo,
      rawManifestJson: rawManifestJson,
      etag: etag,
      payloads: payloads,
      syncedAt: DateTime.now(),
      enabledPluginIds: enabledPluginIds,
    );
    return repo;
  }

  /// Fetches the repository manifest at [url], validates it against
  /// [SourceRepo], downloads each plugin's entry payload (or only
  /// [enabledPluginIds] when provided), and persists both the repository
  /// metadata and cached plugins.
  Future<SourceRepo> addRepository(
    String url, {
    Set<String>? enabledPluginIds,
  }) async {
    final fetched = await fetchRepositoryManifest(url);
    return persistFetchedRepository(
      url: url,
      repo: fetched.repo,
      rawManifestJson: fetched.rawManifestJson,
      etag: fetched.etag,
      enabledPluginIds: enabledPluginIds,
    );
  }

  /// Synchronizes an already-registered repository at [url] using HTTP
  /// `If-None-Match` when an ETag is stored.
  ///
  /// Returns `null` if [url] is not registered. On `304 Not Modified`, updates
  /// `lastSyncedAt` and returns the cached [SourceRepo] without wiping plugin
  /// cache or overrides. When [forceRefresh] is `true`, bypasses `If-None-Match`
  /// and re-downloads all plugin scripts. On `200`, refreshes manifest, ETag,
  /// and payloads while preserving existing `overrideConfigJson`.
  bool _isEnvVersionLocked() {
    const defineFlag = String.fromEnvironment('LOCK_PLUGIN_VERSION');
    if (defineFlag.isNotEmpty) {
      return defineFlag.toLowerCase() == 'true';
    }
    try {
      if (dotenv.isInitialized) {
        return (dotenv.env['LOCK_PLUGIN_VERSION'] ?? '').toLowerCase() ==
            'true';
      }
    } catch (_) {
      // Ignore dotenv errors in isolated test runs.
    }
    return false;
  }

  Future<SourceRepo?> syncRepository(
    String url, {
    bool forceRefresh = false,
    Set<String>? enabledPluginIds,
  }) async {
    final existing = await (_db.select(_db.repositories)
          ..where((t) => t.url.equals(url)))
        .getSingleOrNull();
    if (existing == null) {
      return null;
    }

    var cachedLockVersion = false;
    try {
      final cachedRepo = SourceRepo.fromJson(
        _decodeJsonMap(existing.rawManifestJson),
        sourceUrl: url,
      );
      cachedLockVersion = cachedRepo.lockVersion;
    } catch (_) {
      cachedLockVersion = false;
    }

    final effectiveForce =
        forceRefresh || _isEnvVersionLocked() || cachedLockVersion;

    final headers = <String, dynamic>{
      if (!effectiveForce &&
          existing.etag != null &&
          existing.etag!.isNotEmpty)
        'If-None-Match': existing.etag!,
      if (effectiveForce) 'Cache-Control': 'no-cache',
    };

    final response = await _dio.get<dynamic>(
      url,
      options: Options(
        headers: headers,
        validateStatus: (status) =>
            status == 304 || (status != null && status >= 200 && status < 300),
      ),
    );

    final now = DateTime.now();

    if (response.statusCode == 304) {
      await (_db.update(_db.repositories)..where((t) => t.url.equals(url)))
          .write(RepositoriesCompanion(lastSyncedAt: Value(now)));
      final cachedJson = _decodeJsonMap(existing.rawManifestJson);
      return SourceRepo.fromJson(cachedJson, sourceUrl: url);
    }

    final jsonMap = _decodeJsonMap(response.data);
    final repo = SourceRepo.fromJson(jsonMap, sourceUrl: url);
    final newEtag = response.headers.value('etag');
    final existingPlugins = await (_db.select(_db.pluginsCache)
          ..where((t) => t.repoUrl.equals(url)))
        .get();
    final skipIds = enabledPluginIds != null
        ? {
            for (final p in repo.plugins)
              if (!enabledPluginIds.contains(p.id)) p.id,
          }
        : {
            for (final p in existingPlugins)
              if (!p.enabled) p.pluginId,
          };
    final existingPayloads = {
      for (final p in existingPlugins) p.pluginId: p.scriptPayload,
    };
    final payloads = await _downloadPluginPayloads(
      repo.plugins,
      bypassCache: effectiveForce || repo.lockVersion,
      skipPluginIds: skipIds,
      fallbackPayloads: existingPayloads,
    );

    await _persistRepository(
      url: url,
      repo: repo,
      rawManifestJson: jsonEncode(jsonMap),
      etag: newEtag,
      payloads: payloads,
      syncedAt: now,
      existingEnabled: existing.enabled,
      enabledPluginIds: enabledPluginIds,
    );

    return repo;
  }

  /// Deletes the repository at [url] and all of its cached plugins.
  Future<void> removeRepository(String url) async {
    await _db.transaction(() async {
      await (_db.delete(_db.pluginsCache)..where((t) => t.repoUrl.equals(url)))
          .go();
      await (_db.delete(_db.repositories)..where((t) => t.url.equals(url))).go();
    });
    final savedOrder = await _readRepoOrder();
    if (savedOrder.contains(url)) {
      await saveRepositoryOrder(
        savedOrder.where((entry) => entry != url).toList(),
      );
    }
  }

  /// Enables or disables the repository at [url].
  Future<void> toggleRepository(String url, bool enabled) {
    return (_db.update(_db.repositories)..where((t) => t.url.equals(url)))
        .write(RepositoriesCompanion(enabled: Value(enabled)));
  }

  /// Enables or disables a single cached plugin keyed by `(repoUrl, pluginId)`.
  ///
  /// When enabling a plugin whose [scriptPayload] is empty (e.g. skipped while
  /// disabled), downloads its `entryUrl` on demand first.
  Future<void> togglePlugin(String repoUrl, String pluginId, bool enabled) async {
    String? downloadedPayload;
    if (enabled) {
      final current = await (_db.select(_db.pluginsCache)
            ..where(
              (t) => t.repoUrl.equals(repoUrl) & t.pluginId.equals(pluginId),
            ))
          .getSingleOrNull();
      if (current != null && current.scriptPayload.isEmpty) {
        downloadedPayload = await _downloadSinglePayload(
          current.entryUrl,
          pluginId: current.pluginId,
        );
      }
    }

    await (_db.update(_db.pluginsCache)
          ..where(
            (t) => t.repoUrl.equals(repoUrl) & t.pluginId.equals(pluginId),
          ))
        .write(
      PluginsCacheCompanion(
        enabled: Value(enabled),
        scriptPayload: downloadedPayload != null
            ? Value(downloadedPayload)
            : const Value.absent(),
      ),
    );
  }

  Future<List<String>> _readRepoOrder() async {
    return await _preferences?.readStringListSetting(AppPreferences.keyRepoOrder) ??
        const <String>[];
  }

  /// Persists the preferred display order of repository URLs.
  Future<void> saveRepositoryOrder(List<String> orderedUrls) async {
    final seen = <String>{};
    final deduped = [
      for (final url in orderedUrls)
        if (url.isNotEmpty && seen.add(url)) url,
    ];
    await _preferences?.writeStringListSetting(
      AppPreferences.keyRepoOrder,
      deduped,
    );
  }

  List<T> _sortByRepoOrder<T>(
    List<T> items,
    String Function(T) repoUrlOf,
    List<String> savedOrder,
  ) {
    if (savedOrder.isEmpty || items.length < 2) {
      return items;
    }
    final rankByUrl = <String, int>{
      for (var i = 0; i < savedOrder.length; i++) savedOrder[i]: i,
    };
    final indexed = items.indexed.toList();
    indexed.sort((a, b) {
      final rankA = rankByUrl[repoUrlOf(a.$2)] ?? savedOrder.length;
      final rankB = rankByUrl[repoUrlOf(b.$2)] ?? savedOrder.length;
      if (rankA != rankB) {
        return rankA.compareTo(rankB);
      }
      return a.$1.compareTo(b.$1);
    });
    return [for (final entry in indexed) entry.$2];
  }

  /// Lists all registered repositories ordered by saved preference, falling
  /// back to alphabetical [Repository.repoName] order.
  Future<List<Repository>> listRepositories() async {
    final repos = await (_db.select(_db.repositories)
          ..orderBy([(t) => OrderingTerm.asc(t.repoName)]))
        .get();
    final savedOrder = await _readRepoOrder();
    return _sortByRepoOrder(repos, (r) => r.url, savedOrder);
  }

  /// Lists all cached plugins whose parent repository is enabled, optionally
  /// filtered by [type]. Includes individually disabled plugins so the UI can
  /// toggle them back on.
  Future<List<PluginsCacheData>> listPluginsFromEnabledRepos({
    PluginType? type,
  }) async {
    final query = _db.select(_db.pluginsCache).join([
      innerJoin(
        _db.repositories,
        _db.repositories.url.equalsExp(_db.pluginsCache.repoUrl),
      ),
    ])
      ..where(
        _db.repositories.enabled.equals(true) &
            (type != null
                ? _db.pluginsCache.type.equals(type.name)
                : const Constant(true)),
      )
      ..orderBy([OrderingTerm.asc(_db.pluginsCache.name)]);

    final rows = await query.get();
    final plugins = rows.map((row) => row.readTable(_db.pluginsCache)).toList();
    final savedOrder = await _readRepoOrder();
    return _sortByRepoOrder(plugins, (p) => p.repoUrl, savedOrder);
  }

  /// Lists cached plugins whose parent repository and plugin entry are both
  /// enabled, optionally filtered by [type].
  Future<List<PluginsCacheData>> listEnabledPlugins({PluginType? type}) async {
    final query = _db.select(_db.pluginsCache).join([
      innerJoin(
        _db.repositories,
        _db.repositories.url.equalsExp(_db.pluginsCache.repoUrl),
      ),
    ])
      ..where(
        _db.repositories.enabled.equals(true) &
            _db.pluginsCache.enabled.equals(true) &
            (type != null
                ? _db.pluginsCache.type.equals(type.name)
                : const Constant(true)),
      )
      ..orderBy([OrderingTerm.asc(_db.pluginsCache.name)]);

    final rows = await query.get();
    final plugins = rows.map((row) => row.readTable(_db.pluginsCache)).toList();
    final savedOrder = await _readRepoOrder();
    return _sortByRepoOrder(plugins, (p) => p.repoUrl, savedOrder);
  }

  /// Looks up a cached plugin by [pluginId].
  Future<PluginsCacheData?> getPlugin(String pluginId) {
    return (_db.select(_db.pluginsCache)
          ..where((t) => t.pluginId.equals(pluginId))
          ..limit(1))
        .getSingleOrNull();
  }

  /// Saves user configuration overrides for `(repoUrl, pluginId)`.
  Future<void> saveConfigOverride(
    String repoUrl,
    String pluginId,
    Map<String, dynamic> overrideConfig,
  ) {
    return (_db.update(_db.pluginsCache)
          ..where(
            (t) => t.repoUrl.equals(repoUrl) & t.pluginId.equals(pluginId),
          ))
        .write(
      PluginsCacheCompanion(
        overrideConfigJson: Value(jsonEncode(overrideConfig)),
      ),
    );
  }

  /// Merges `defaultConfigJson` with `overrideConfigJson`, giving precedence to
  /// override keys.
  Map<String, dynamic> getEffectivePluginConfig(PluginsCacheData plugin) {
    final defaults = _decodeOptionalJsonMap(plugin.defaultConfigJson);
    final overrides = _decodeOptionalJsonMap(plugin.overrideConfigJson);
    return {
      ...defaults,
      ...overrides,
    };
  }

  Future<String> _downloadSinglePayload(
    String entryUrl, {
    required String pluginId,
    bool bypassCache = false,
  }) async {
    final response = await _dio.get<String>(
      entryUrl,
      options: Options(
        responseType: ResponseType.plain,
        headers: bypassCache
            ? const <String, dynamic>{'Cache-Control': 'no-cache'}
            : null,
      ),
    );
    final body = response.data;
    if (body == null) {
      throw FormatException(
        'Empty payload downloaded for plugin "$pluginId"',
      );
    }
    return body;
  }

  Future<Map<String, String>> _downloadPluginPayloads(
    List<PluginManifest> plugins, {
    bool bypassCache = false,
    Set<String> skipPluginIds = const {},
    Map<String, String> fallbackPayloads = const {},
  }) async {
    final payloads = <String, String>{};
    for (final plugin in plugins) {
      if (skipPluginIds.contains(plugin.id)) {
        payloads[plugin.id] = fallbackPayloads[plugin.id] ?? '';
        continue;
      }
      payloads[plugin.id] = await _downloadSinglePayload(
        plugin.entryUrl,
        pluginId: plugin.id,
        bypassCache: bypassCache,
      );
    }
    return payloads;
  }

  Future<void> _persistRepository({
    required String url,
    required SourceRepo repo,
    required String rawManifestJson,
    required String? etag,
    required Map<String, String> payloads,
    required DateTime syncedAt,
    bool? existingEnabled,
    Set<String>? enabledPluginIds,
  }) {
    return _db.transaction(() async {
      final currentRepo = existingEnabled == null
          ? await (_db.select(_db.repositories)
                ..where((t) => t.url.equals(url)))
              .getSingleOrNull()
          : null;
      final repoEnabled = existingEnabled ?? currentRepo?.enabled ?? true;

      final existingPlugins = await (_db.select(_db.pluginsCache)
            ..where((t) => t.repoUrl.equals(url)))
          .get();
      final preservedById = {
        for (final plugin in existingPlugins) plugin.pluginId: plugin,
      };

      await _db.into(_db.repositories).insertOnConflictUpdate(
            RepositoriesCompanion(
              url: Value(url),
              repoId: Value(repo.repoId),
              repoName: Value(repo.repoName),
              author: Value(repo.author),
              etag: Value(etag),
              enabled: Value(repoEnabled),
              lastSyncedAt: Value(syncedAt),
              rawManifestJson: Value(rawManifestJson),
            ),
          );

      await (_db.delete(_db.pluginsCache)..where((t) => t.repoUrl.equals(url)))
          .go();

      if (repo.plugins.isNotEmpty) {
        await _db.batch((batch) {
          batch.insertAll(
            _db.pluginsCache,
            [
              for (final plugin in repo.plugins)
                PluginsCacheCompanion.insert(
                  repoUrl: url,
                  pluginId: plugin.id,
                  name: plugin.name,
                  type: plugin.type.name,
                  format: plugin.format.name,
                  version: plugin.version,
                  iconUrl: Value(plugin.iconUrl),
                  entryUrl: plugin.entryUrl,
                  scriptPayload: payloads[plugin.id]!,
                  defaultConfigJson: jsonEncode(plugin.config),
                  overrideConfigJson: Value(
                    preservedById[plugin.id]?.overrideConfigJson,
                  ),
                  enabled: Value(
                    enabledPluginIds != null
                        ? enabledPluginIds.contains(plugin.id)
                        : (preservedById[plugin.id]?.enabled ?? true),
                  ),
                ),
            ],
          );
        });
      }
    });
  }

  Map<String, dynamic> _decodeJsonMap(dynamic raw) {
    dynamic decoded = raw;
    if (decoded is String) {
      decoded = jsonDecode(decoded);
    }
    if (decoded is Map<String, dynamic>) {
      return decoded;
    }
    if (decoded is Map) {
      return Map<String, dynamic>.from(decoded);
    }
    throw const FormatException('Expected JSON object for repository manifest');
  }

  Map<String, dynamic> _decodeOptionalJsonMap(String? raw) {
    if (raw == null || raw.trim().isEmpty) {
      return const {};
    }
    final decoded = jsonDecode(raw);
    if (decoded is Map<String, dynamic>) {
      return decoded;
    }
    if (decoded is Map) {
      return Map<String, dynamic>.from(decoded);
    }
    return const {};
  }

  bool _isRepoExtendedFromRaw(String repoUrl, String rawManifestJson) {
    if (repoUrl.contains('source_repo_2')) {
      return true;
    }
    try {
      final decoded = _decodeOptionalJsonMap(rawManifestJson);
      return decoded['isExtended'] == true ||
          decoded['isAdult'] == true ||
          decoded['nsfw'] == true;
    } catch (_) {
      return false;
    }
  }

  ({bool repoExtended, Set<String> extendedPluginIds})
      _extractExtendedFlags(String repoUrl, String rawManifestJson) {
    final extendedPluginIds = <String>{};
    var repoExtended = repoUrl.contains('source_repo_2');
    try {
      final decoded = _decodeOptionalJsonMap(rawManifestJson);
      repoExtended = repoExtended ||
          decoded['isExtended'] == true ||
          decoded['isAdult'] == true ||
          decoded['nsfw'] == true;
      final rawPlugins = decoded['plugins'];
      if (rawPlugins is List) {
        for (final entry in rawPlugins) {
          if (entry is! Map) continue;
          final id = entry['id']?.toString().trim();
          if (id == null || id.isEmpty) continue;
          final pluginExtended = repoExtended ||
              entry['isExtended'] == true ||
              entry['isAdult'] == true ||
              entry['nsfw'] == true;
          if (pluginExtended) {
            extendedPluginIds.add(id);
          }
        }
      }
    } catch (_) {
      // Ignore malformed manifest JSON when checking flags.
    }
    return (repoExtended: repoExtended, extendedPluginIds: extendedPluginIds);
  }

  /// Checks enabled repositories for newly added or version-updated plugins.
  ///
  /// When [includeExtended] is `false`, extended/adult repositories and plugins
  /// are skipped and excluded so regular users never receive notifications.
  Future<SourceUpdateSummary> checkForSourceUpdates({
    bool includeExtended = false,
  }) async {
    final repos = await listRepositories();
    final enabledRepos = repos.where((r) => r.enabled).toList();
    if (enabledRepos.isEmpty) {
      return SourceUpdateSummary.empty;
    }

    final changes = <PluginVersionChange>[];
    var checkedRepos = 0;

    for (final repo in enabledRepos) {
      if (!includeExtended &&
          _isRepoExtendedFromRaw(repo.url, repo.rawManifestJson)) {
        continue;
      }

      try {
        final fetched = await fetchRepositoryManifest(repo.url);
        checkedRepos++;
        final flags =
            _extractExtendedFlags(repo.url, fetched.rawManifestJson);
        if (!includeExtended && flags.repoExtended) {
          continue;
        }

        final cachedPlugins = await (_db.select(_db.pluginsCache)
              ..where((t) => t.repoUrl.equals(repo.url)))
            .get();
        final cachedById = <String, PluginsCacheData>{
          for (final p in cachedPlugins) p.pluginId: p,
        };

        for (final remotePlugin in fetched.repo.plugins) {
          final isExtended = flags.repoExtended ||
              flags.extendedPluginIds.contains(remotePlugin.id);
          if (!includeExtended && isExtended) {
            continue;
          }

          final cached = cachedById[remotePlugin.id];
          if (cached == null) {
            changes.add(
              PluginVersionChange(
                repoUrl: repo.url,
                repoName: fetched.repo.repoName,
                pluginId: remotePlugin.id,
                pluginName: remotePlugin.name,
                newVersion: remotePlugin.version,
                isNewSource: true,
                isExtended: isExtended,
              ),
            );
          } else if (cached.version.trim() != remotePlugin.version.trim()) {
            changes.add(
              PluginVersionChange(
                repoUrl: repo.url,
                repoName: fetched.repo.repoName,
                pluginId: remotePlugin.id,
                pluginName: remotePlugin.name,
                oldVersion: cached.version,
                newVersion: remotePlugin.version,
                isNewSource: false,
                isExtended: isExtended,
              ),
            );
          }
        }
      } catch (_) {
        // Best-effort per repository so one unreachable host doesn't block others.
      }
    }

    return SourceUpdateSummary(
      changes: changes,
      checkedRepos: checkedRepos,
    );
  }
}
