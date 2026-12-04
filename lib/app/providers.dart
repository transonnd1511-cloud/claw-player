import 'dart:convert';

import 'package:claw_media/core/app_config/app_config_model.dart';
import 'package:claw_media/core/app_config/app_config_service.dart';
import 'package:claw_media/core/app_config/app_updater.dart';
import 'package:claw_media/core/plugin_engine/js_plugin_runtime.dart';
import 'package:claw_media/core/plugin_engine/plugin_repository.dart';
import 'package:claw_media/core/repo_manager/repo_manager_service.dart';
import 'package:claw_media/core/repo_manager/source_group_catalog.dart';
import 'package:claw_media/core/repo_manager/source_repo_model.dart';
import 'package:claw_media/core/storage/app_database.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

const String defaultAppConfigUrl =
    'https://raw.githubusercontent.com/transonnd1511-cloud/claw-player/feat/claw-media-v1/app_config.json';

String _resolveAppConfigUrl() {
  const envUrl = String.fromEnvironment('APP_CONFIG_URL');
  if (envUrl.trim().isNotEmpty) {
    return envUrl.trim();
  }
  try {
    if (dotenv.isInitialized) {
      final dotenvUrl = dotenv.env['APP_CONFIG_URL']?.trim();
      if (dotenvUrl != null && dotenvUrl.isNotEmpty) {
        return dotenvUrl;
      }
    }
  } catch (_) {
    // Ignore dotenv errors in isolated test runs.
  }
  return defaultAppConfigUrl;
}

/// Singleton Drift SQLite database provider.
final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase.open();
  ref.onDispose(db.close);
  return db;
});

/// Shared Dio HTTP client configured with conservative defaults.
final dioProvider = Provider<Dio>((ref) {
  return Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 20),
    ),
  );
});

/// Remote app configuration and update checker service.
final appConfigServiceProvider = Provider<AppConfigService>((ref) {
  return AppConfigService(
    ref.watch(dioProvider),
    configUrl: _resolveAppConfigUrl(),
  );
});

/// Downloads and triggers installation for app updates.
final appUpdaterProvider = Provider<AppUpdater>((ref) {
  return AppUpdater(ref.watch(dioProvider));
});

/// Source repository synchronization and plugin cache manager.
final repoManagerProvider = Provider<RepoManagerService>((ref) {
  return RepoManagerService(
    ref.watch(appDatabaseProvider),
    ref.watch(dioProvider),
  );
});

/// QuickJS runtime executing JS plugins with the Claw host bridge.
final jsPluginRuntimeProvider = Provider<JsPluginRuntime>((ref) {
  return JsPluginRuntime(dio: ref.watch(dioProvider));
});

/// Unified media/IPTV execution dispatcher.
final pluginRepositoryProvider = Provider<PluginRepository>((ref) {
  return PluginRepository(
    ref.watch(repoManagerProvider),
    ref.watch(jsPluginRuntimeProvider),
  );
});

/// Lists all registered external source repositories ordered by name.
final repositoriesListProvider = FutureProvider<List<Repository>>((ref) {
  return ref.watch(repoManagerProvider).listRepositories();
});

/// Resolves display group definitions and plugin->group mappings from enabled
/// repositories, falling back cleanly to core [PluginType] labels.
final sourceGroupCatalogProvider = Provider<SourceGroupCatalog>((ref) {
  final repos = ref.watch(repositoriesListProvider).valueOrNull ?? const [];
  return SourceGroupCatalog.fromRepositories(repos);
});

/// Lists enabled plugins across enabled repositories, optionally filtered by
/// [PluginType].
final enabledPluginsProvider =
    FutureProvider.family<List<PluginsCacheData>, PluginType?>((ref, type) {
  return ref.watch(repoManagerProvider).listEnabledPlugins(type: type);
});

/// Lists all plugins from enabled repositories (including individually disabled
/// ones) for management in the Active Sources tab.
final availablePluginsProvider =
    FutureProvider.family<List<PluginsCacheData>, PluginType?>((ref, type) {
  return ref
      .watch(repoManagerProvider)
      .listPluginsFromEnabledRepos(type: type);
});

/// Currently selected active plugin ID shared across Home and Sources screens.
final activePluginIdProvider = StateProvider<String?>((ref) => null);

/// Derives the active [PluginsCacheData] from [enabledPluginsProvider] and
/// [activePluginIdProvider], falling back to the first enabled plugin when no
/// ID is selected or the selected plugin is no longer enabled.
final activePluginProvider = Provider<AsyncValue<PluginsCacheData?>>((ref) {
  final pluginsAsync = ref.watch(enabledPluginsProvider(null));
  final activeId = ref.watch(activePluginIdProvider);
  return pluginsAsync.whenData((plugins) {
    if (plugins.isEmpty) {
      return null;
    }
    if (activeId != null) {
      for (final plugin in plugins) {
        if (plugin.pluginId == activeId) {
          return plugin;
        }
      }
    }
    return plugins.first;
  });
});

/// Lists all cached plugins belonging to a specific repository URL, falling
/// back to parsing `rawManifestJson` when the plugins table has no entries.
final repoPluginsProvider =
    FutureProvider.family<List<PluginsCacheData>, String>((ref, repoUrl) async {
  final db = ref.watch(appDatabaseProvider);
  final rows = await (db.select(db.pluginsCache)
        ..where((t) => t.repoUrl.equals(repoUrl))
        ..orderBy([(t) => OrderingTerm.asc(t.name)]))
      .get();
  if (rows.isNotEmpty) {
    return rows;
  }

  final repos = await ref.watch(repositoriesListProvider.future);
  Repository? match;
  for (final repo in repos) {
    if (repo.url == repoUrl) {
      match = repo;
      break;
    }
  }
  if (match == null) {
    return const [];
  }

  try {
    final decoded = jsonDecode(match.rawManifestJson);
    if (decoded is Map) {
      final parsed = SourceRepo.fromJson(
        Map<String, dynamic>.from(decoded),
        sourceUrl: match.url,
      );
      return [
        for (final plugin in parsed.plugins)
          PluginsCacheData(
            repoUrl: match.url,
            pluginId: plugin.id,
            name: plugin.name,
            type: plugin.type.name,
            format: plugin.format.name,
            version: plugin.version,
            iconUrl: plugin.iconUrl,
            entryUrl: plugin.entryUrl,
            scriptPayload: '',
            defaultConfigJson: jsonEncode(plugin.config),
            overrideConfigJson: null,
            enabled: true,
          ),
      ];
    }
  } catch (_) {
    // Ignore malformed fallback manifest JSON.
  }
  return const [];
});

/// Lists playback and reading history ordered by most recently updated.
final historyListProvider = FutureProvider<List<HistoryEntry>>((ref) {
  return ref.watch(appDatabaseProvider).getHistory();
});

/// Lists saved favorite items ordered by most recently added.
final favoritesListProvider = FutureProvider<List<FavoriteEntry>>((ref) {
  return ref.watch(appDatabaseProvider).getFavorites();
});

const String fallbackAppVersion = '1.0.3';

/// Resolves the running app semantic version (`X.Y.Z`), falling back to
/// [fallbackAppVersion] in headless/test environments.
final appVersionProvider = FutureProvider<String>((ref) async {
  var currentVersion = fallbackAppVersion;
  try {
    final packageInfo = await PackageInfo.fromPlatform();
    if (packageInfo.version.trim().isNotEmpty) {
      currentVersion = packageInfo.version;
    }
  } catch (_) {
    // Fallback to default version in headless/test environments.
  }
  return currentVersion;
});

/// Checks remote app configuration on startup and returns [AppUpdateInfo] if a
/// strictly newer semantic version is available.
final appUpdateCheckProvider = FutureProvider<AppUpdateInfo?>((ref) async {
  final service = ref.watch(appConfigServiceProvider);
  final config = await service.fetchIfConfigured();
  final update = config?.appUpdate;
  if (update == null) {
    return null;
  }

  final currentVersion = await ref.watch(appVersionProvider.future);
  if (!service.isNewerVersion(update.latestVersion, currentVersion)) {
    return null;
  }
  return update;
});
