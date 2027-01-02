import 'dart:async';
import 'dart:convert';

import 'package:claw_media/core/app_config/app_config_model.dart';
import 'package:claw_media/core/app_config/app_config_service.dart';
import 'package:claw_media/core/app_config/app_updater.dart';
import 'package:claw_media/core/debug/debug_telemetry.dart';
import 'package:claw_media/core/downloads/offline_download_service.dart';
import 'package:claw_media/core/network/doh_client.dart';
import 'package:claw_media/core/plugin_engine/js_plugin_runtime.dart';
import 'package:claw_media/core/plugin_engine/plugin_repository.dart';
import 'package:claw_media/core/repo_manager/full_backup_service.dart';
import 'package:claw_media/core/repo_manager/repo_manager_service.dart';
import 'package:claw_media/core/repo_manager/source_group_catalog.dart';
import 'package:claw_media/core/repo_manager/sync_bundle_service.dart';
import 'package:claw_media/core/repo_manager/source_repo_model.dart';
import 'package:claw_media/core/storage/app_database.dart';
import 'package:claw_media/core/storage/app_preferences.dart';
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

/// Global debug telemetry store recording API calls & logs when debug mode is on.
final debugTelemetryProvider = Provider<DebugTelemetry>((ref) {
  return DebugTelemetry.instance;
});

/// Shared DNS-over-HTTPS (DoH) resolver with in-memory TTL cache.
final dohResolverProvider = Provider<DohResolver>((ref) {
  return DohResolver();
});

/// Selected DNS-over-HTTPS mode (`'system'`, `'cloudflare'`, `'google'`, `'adguard'`).
final dnsModeProvider =
    StateNotifierProvider<PersistedStringNotifier, String>((ref) {
  return PersistedStringNotifier(
    prefs: ref.watch(appPreferencesProvider),
    key: AppPreferences.keyDnsMode,
    defaultValue: DohProviderMode.system.id,
  );
});

/// Shared Dio HTTP client configured with conservative defaults, optional DoH
/// resolution, and debug-mode API tracing.
final dioProvider = Provider<Dio>((ref) {
  final dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 20),
    ),
  );
  final resolver = ref.watch(dohResolverProvider);
  configureDioWithDoh(
    dio,
    () => DohProviderMode.fromId(ref.read(dnsModeProvider)),
    resolver,
  );
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) {
        if (DebugTelemetry.instance.enabled) {
          options.extra['_debugStartMs'] =
              DateTime.now().millisecondsSinceEpoch;
        }
        handler.next(options);
      },
      onResponse: (response, handler) {
        if (DebugTelemetry.instance.enabled) {
          final req = response.requestOptions;
          final startMs = req.extra['_debugStartMs'] as int?;
          final elapsed = startMs != null
              ? DateTime.now().millisecondsSinceEpoch - startMs
              : null;
          final reqHeaders = {
            for (final entry in req.headers.entries)
              entry.key: '${entry.value}',
          };
          final resHeaders = <String, String>{};
          response.headers.forEach((k, v) {
            resHeaders[k] = v.join(', ');
          });
          final resBody = DebugTelemetryEntry.formatPayload(response.data);
          final contentLenHeader = response.headers.value('content-length');
          final parsedBytes = contentLenHeader != null
              ? int.tryParse(contentLenHeader)
              : null;
          DebugTelemetry.instance.recordApi(
            method: req.method,
            url: req.uri.toString(),
            statusCode: response.statusCode,
            durationMs: elapsed,
            requestHeaders: reqHeaders,
            requestBody: DebugTelemetryEntry.formatPayload(req.data),
            responseHeaders: resHeaders,
            responseBody: resBody,
            responseBytes: parsedBytes ?? resBody.length,
          );
        }
        handler.next(response);
      },
      onError: (error, handler) {
        if (DebugTelemetry.instance.enabled) {
          final req = error.requestOptions;
          final startMs = req.extra['_debugStartMs'] as int?;
          final elapsed = startMs != null
              ? DateTime.now().millisecondsSinceEpoch - startMs
              : null;
          final reqHeaders = {
            for (final entry in req.headers.entries)
              entry.key: '${entry.value}',
          };
          final resHeaders = <String, String>{};
          error.response?.headers.forEach((k, v) {
            resHeaders[k] = v.join(', ');
          });
          final resBody =
              DebugTelemetryEntry.formatPayload(error.response?.data);
          DebugTelemetry.instance.recordApi(
            method: req.method,
            url: req.uri.toString(),
            statusCode: error.response?.statusCode,
            durationMs: elapsed,
            error: error.message ?? error.toString(),
            requestHeaders: reqHeaders,
            requestBody: DebugTelemetryEntry.formatPayload(req.data),
            responseHeaders: resHeaders,
            responseBody: resBody.isEmpty ? null : resBody,
            responseBytes: resBody.isEmpty ? null : utf8.encode(resBody).length,
          );
        }
        handler.next(error);
      },
    ),
  );
  return dio;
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
    ref.watch(appPreferencesProvider),
  );
});

/// Exports and imports cross-device QR / LAN sync bundles.
final syncBundleServiceProvider = Provider<SyncBundleService>((ref) {
  return SyncBundleService(
    ref.watch(appDatabaseProvider),
    ref.watch(repoManagerProvider),
    ref.watch(dioProvider),
  );
});

/// Exports and restores complete app data backups (repos, history, favorites, settings).
final fullBackupServiceProvider = Provider<FullBackupService>((ref) {
  return FullBackupService(
    ref.watch(appDatabaseProvider),
    ref.watch(syncBundleServiceProvider),
    ref.watch(appPreferencesProvider),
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

/// Manages offline downloads for audiobooks and media episodes.
final offlineDownloadServiceProvider =
    ChangeNotifierProvider<OfflineDownloadService>((ref) {
  return OfflineDownloadService(
    ref.watch(dioProvider),
    ref.watch(pluginRepositoryProvider),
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
/// [PluginType] and respecting [showExtendedSourcesProvider].
final enabledPluginsProvider =
    FutureProvider.family<List<PluginsCacheData>, PluginType?>((ref, type) async {
  final plugins =
      await ref.watch(repoManagerProvider).listEnabledPlugins(type: type);
  final showExtended = ref.watch(showExtendedSourcesProvider);
  if (showExtended) {
    return plugins;
  }
  final catalog = ref.watch(sourceGroupCatalogProvider);
  return [
    for (final plugin in plugins)
      if (!catalog.isExtendedPlugin(plugin)) plugin,
  ];
});

/// Lists all plugins from enabled repositories (including individually disabled
/// ones) for management in the Active Sources tab, respecting
/// [showExtendedSourcesProvider].
final availablePluginsProvider =
    FutureProvider.family<List<PluginsCacheData>, PluginType?>((ref, type) async {
  final plugins = await ref
      .watch(repoManagerProvider)
      .listPluginsFromEnabledRepos(type: type);
  final showExtended = ref.watch(showExtendedSourcesProvider);
  if (showExtended) {
    return plugins;
  }
  final catalog = ref.watch(sourceGroupCatalogProvider);
  return [
    for (final plugin in plugins)
      if (!catalog.isExtendedPlugin(plugin)) plugin,
  ];
});

/// Lightweight file-backed preferences store.
final appPreferencesProvider = Provider<AppPreferences>((ref) {
  return AppPreferences();
});

class PersistedBoolNotifier extends StateNotifier<bool> {
  PersistedBoolNotifier({
    required this._prefs,
    required this._key,
    bool initialValue = false,
    this._onChanged,
  }) : super(initialValue) {
    _load();
  }

  final AppPreferences _prefs;
  final String _key;
  final void Function(bool value)? _onChanged;
  bool _hasUserOverride = false;

  Future<void> _load() async {
    final saved = await _prefs.readBoolSetting(_key, defaultValue: state);
    if (!mounted || _hasUserOverride) return;
    state = saved;
    _onChanged?.call(saved);
  }

  Future<void> setEnabled(bool value) async {
    _hasUserOverride = true;
    state = value;
    _onChanged?.call(value);
    await _prefs.writeBoolSetting(_key, value);
  }
}

/// Controls visibility of extended community sources (hidden by default).
final showExtendedSourcesProvider =
    StateNotifierProvider<PersistedBoolNotifier, bool>((ref) {
  return PersistedBoolNotifier(
    prefs: ref.watch(appPreferencesProvider),
    key: AppPreferences.keyShowExtendedSources,
  );
});

/// Controls global debug mode (logging + live API overlay).
final debugModeProvider =
    StateNotifierProvider<PersistedBoolNotifier, bool>((ref) {
  return PersistedBoolNotifier(
    prefs: ref.watch(appPreferencesProvider),
    key: AppPreferences.keyDebugMode,
    onChanged: DebugTelemetry.instance.setEnabled,
  );
});

/// Controls app-wide default mute state for video playback.
final appMuteProvider =
    StateNotifierProvider<PersistedBoolNotifier, bool>((ref) {
  return PersistedBoolNotifier(
    prefs: ref.watch(appPreferencesProvider),
    key: AppPreferences.keyAppMute,
  );
});

/// Persisted string setting backed by [AppPreferences].
class PersistedStringNotifier extends StateNotifier<String> {
  PersistedStringNotifier({
    required AppPreferences prefs,
    required String key,
    required String defaultValue,
  }) : this._internal(prefs, key, defaultValue);

  PersistedStringNotifier._internal(
    this._prefs,
    this._key,
    this._defaultValue,
  ) : super(_defaultValue) {
    _hydrate();
  }

  final AppPreferences _prefs;
  final String _key;
  final String _defaultValue;

  Future<void> _hydrate() async {
    final saved = await _prefs.readStringSetting(
      _key,
      defaultValue: _defaultValue,
    );
    if (mounted && saved != state) {
      state = saved;
    }
  }

  Future<void> setValue(String value) async {
    state = value;
    await _prefs.writeStringSetting(_key, value);
  }
}

/// Preferred horizontal alignment (`'left'`, `'center'`, `'right'`) for
/// primary playback & seek buttons in [VideoPlayerScreen].
final playerControlsAlignmentProvider =
    StateNotifierProvider<PersistedStringNotifier, String>((ref) {
  return PersistedStringNotifier(
    prefs: ref.watch(appPreferencesProvider),
    key: AppPreferences.keyPlayerControlsAlignment,
    defaultValue: 'center',
  );
});

/// Allows video audio to continue playing in background / lock-screen.
final playerBackgroundAudioProvider =
    StateNotifierProvider<PersistedBoolNotifier, bool>((ref) {
  return PersistedBoolNotifier(
    prefs: ref.watch(appPreferencesProvider),
    key: AppPreferences.keyPlayerBackgroundAudio,
    initialValue: true,
  );
});

/// Loads the last persisted active plugin ID on app startup.
final savedActivePluginIdProvider = FutureProvider<String?>((ref) {
  return ref.watch(appPreferencesProvider).readActivePluginId();
});

/// Currently selected active plugin ID shared across Home and Sources screens.
final activePluginIdProvider = StateProvider<String?>((ref) => null);

/// Derives the active [PluginsCacheData] from [enabledPluginsProvider],
/// [activePluginIdProvider], and [savedActivePluginIdProvider], falling back to
/// the first enabled plugin when no ID is selected or the saved plugin is no
/// longer enabled.
final activePluginProvider = Provider<AsyncValue<PluginsCacheData?>>((ref) {
  final prefs = ref.watch(appPreferencesProvider);
  ref.listen<String?>(activePluginIdProvider, (previous, next) {
    if (previous != next) {
      unawaited(prefs.writeActivePluginId(next));
    }
  });

  final pluginsAsync = ref.watch(enabledPluginsProvider(null));
  final selectedId = ref.watch(activePluginIdProvider);
  final savedIdAsync =
      selectedId == null ? ref.watch(savedActivePluginIdProvider) : null;

  if (selectedId == null && savedIdAsync != null && savedIdAsync.isLoading) {
    return const AsyncValue.loading();
  }

  final effectiveId = selectedId ?? savedIdAsync?.valueOrNull;
  return pluginsAsync.whenData((plugins) {
    if (plugins.isEmpty) {
      return null;
    }
    if (effectiveId != null) {
      for (final plugin in plugins) {
        if (plugin.pluginId == effectiveId) {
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

const String fallbackAppVersion = '1.0.28';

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

/// Returns the ordered list of Android ABIs supported by the current device.
final deviceSupportedAbisProvider = FutureProvider<List<String>>((ref) async {
  return ref.watch(appUpdaterProvider).getSupportedAbis();
});

/// Reads the user's remembered Android APK build preference
/// (`'arm64-v8a'`, `'armeabi-v7a'`, `'universal'`, or `''` if unset).
final updateAbiPreferenceProvider = FutureProvider<String>((ref) async {
  return ref.watch(appPreferencesProvider).readStringSetting(
        AppPreferences.keyUpdateAbiPreference,
      );
});

/// Checks remote app configuration on startup and returns [AppUpdateInfo] if a
/// strictly newer semantic version is available. Also cleans up any already-
/// installed cached APK installers on startup.
final appUpdateCheckProvider = FutureProvider<AppUpdateInfo?>((ref) async {
  final currentVersion = await ref.watch(appVersionProvider.future);
  unawaited(
    ref.read(appUpdaterProvider).cleanupCachedApks(
          currentVersion: currentVersion,
          maxAge: AppUpdater.defaultStaleApkAge,
        ),
  );

  final service = ref.watch(appConfigServiceProvider);
  final config = await service.fetchIfConfigured();
  final update = config?.appUpdate;
  if (update == null) {
    return null;
  }

  if (!service.isNewerVersion(update.latestVersion, currentVersion)) {
    return null;
  }
  return update;
});

/// Checks enabled repositories for new or version-updated sources, excluding
/// extended/adult sources when [showExtendedSourcesProvider] is `false`.
final sourceUpdateCheckProvider =
    FutureProvider<SourceUpdateSummary>((ref) async {
  final includeExtended = ref.watch(showExtendedSourcesProvider);
  return ref
      .watch(repoManagerProvider)
      .checkForSourceUpdates(includeExtended: includeExtended);
});
