import 'dart:convert';

import 'package:claw_media/core/plugin_engine/host_bridge.dart';
import 'package:claw_media/core/plugin_engine/iptv_parser.dart';
import 'package:claw_media/core/plugin_engine/js_plugin_runtime.dart';
import 'package:claw_media/core/repo_manager/repo_manager_service.dart';
import 'package:claw_media/core/storage/app_database.dart';
import 'package:claw_media/shared/models/json_validation.dart';
import 'package:claw_media/shared/models/media_models.dart';

/// Wraps any lookup, runtime, timeout, or schema validation failure thrown
/// while executing a plugin method, preserving captured logs and HTTP traces.
class PluginExecutionException implements Exception {
  const PluginExecutionException(
    this.pluginId,
    this.functionName,
    this.message, {
    this.logs = const [],
    this.httpTraces = const [],
    this.cause,
  });

  final String pluginId;
  final String functionName;
  final String message;
  final List<PluginLogEntry> logs;
  final List<HttpTraceEntry> httpTraces;
  final Object? cause;

  @override
  String toString() =>
      'PluginExecutionException($pluginId.$functionName): $message';
}

class _CachedDetailEntry {
  const _CachedDetailEntry({required this.detail, required this.expiresAt});

  final MediaDetail detail;
  final DateTime expiresAt;
}

/// Unified dispatcher and fault-isolation boundary for executing cached JS
/// and native IPTV (`m3u` / `json`) plugins.
class PluginRepository {
  PluginRepository(this._repoManager, this._jsRuntime);

  final RepoManagerService _repoManager;
  final JsPluginRuntime _jsRuntime;
  final Map<String, _CachedDetailEntry> _detailCache = {};
  static const Duration _detailCacheTtl = Duration(minutes: 5);
  static const int _maxDetailCacheEntries = 40;

  /// Fetches the home listing for [pluginId] at [page], optionally filtered by
  /// [categoryId].
  Future<PagedMediaResult> getHome(
    String pluginId, {
    int page = 1,
    String? categoryId,
  }) {
    return _executeJsModel(
      pluginId: pluginId,
      functionName: 'getHome',
      args: [page, ?categoryId],
      parse: (data) => PagedMediaResult.fromJson(asJsonMap(data, 'root')),
    );
  }

  /// Fetches optional category tabs for [pluginId] from JS plugins.
  ///
  /// Gracefully returns an empty list if the plugin is non-JS, does not export
  /// `getCategories`, or returns `null`.
  Future<List<MediaCategory>> getCategories(String pluginId) {
    return _executeOptionalJsList(
      pluginId: pluginId,
      functionName: 'getCategories',
      parse: MediaCategory.listFromPayload,
    );
  }

  /// Fetches optional home sections for [pluginId] from JS plugins.
  ///
  /// Gracefully returns an empty list if the plugin is non-JS, does not export
  /// `getHomeSections`, or returns `null`.
  Future<List<MediaSection>> getHomeSections(String pluginId) {
    return _executeOptionalJsList(
      pluginId: pluginId,
      functionName: 'getHomeSections',
      parse: MediaSection.listFromPayload,
    );
  }

  Future<List<T>> _executeOptionalJsList<T>({
    required String pluginId,
    required String functionName,
    required List<T> Function(dynamic data) parse,
  }) async {
    try {
      final plugin = await _requirePlugin(pluginId, functionName);
      if (plugin.format != 'js') {
        return const [];
      }
      return await _executeJsWithPlugin(
        plugin: plugin,
        functionName: functionName,
        args: const [],
        parse: parse,
      );
    } on PluginExecutionException catch (error) {
      if (error.cause is PluginRuntimeException &&
          _isMissingExportError(error.message)) {
        return const [];
      }
      rethrow;
    } catch (error) {
      if (error is PluginRuntimeException &&
          _isMissingExportError(error.message)) {
        return const [];
      }
      throw _wrapError(
        pluginId: pluginId,
        functionName: functionName,
        error: error,
      );
    }
  }

  bool _isMissingExportError(String message) {
    final lower = message.toLowerCase();
    return lower.contains('not exported') ||
        lower.contains('not a function') ||
        lower.contains('undefined');
  }

  /// Searches [pluginId] for [query] at [page].
  Future<PagedMediaResult> search(
    String pluginId,
    String query, {
    int page = 1,
  }) {
    return _executeJsModel(
      pluginId: pluginId,
      functionName: 'search',
      args: [query, page],
      parse: (data) => PagedMediaResult.fromJson(asJsonMap(data, 'root')),
    );
  }

  /// Fetches item metadata and episode/chapter lists for [id] from [pluginId],
  /// using a short-lived in-memory cache to make repeat opens instantaneous.
  Future<MediaDetail> getDetail(String pluginId, String id) async {
    final cacheKey = '$pluginId::$id';
    final now = DateTime.now();
    final cached = _detailCache[cacheKey];
    if (cached != null && now.isBefore(cached.expiresAt)) {
      return cached.detail;
    }
    _detailCache.remove(cacheKey);

    final detail = await _executeJsModel(
      pluginId: pluginId,
      functionName: 'getDetail',
      args: [id],
      parse: (data) => MediaDetail.fromJson(asJsonMap(data, 'root')),
    );
    if (_detailCache.length >= _maxDetailCacheEntries) {
      _detailCache.remove(_detailCache.keys.first);
    }
    _detailCache[cacheKey] = _CachedDetailEntry(
      detail: detail,
      expiresAt: now.add(_detailCacheTtl),
    );
    return detail;
  }

  /// Resolves playable streams for [episodeId] from a movie plugin [pluginId].
  Future<StreamResult> getStream(String pluginId, String episodeId) {
    return _executeJsModel(
      pluginId: pluginId,
      functionName: 'getStream',
      args: [episodeId],
      parse: (data) => StreamResult.fromJson(asJsonMap(data, 'root')),
    );
  }

  /// Fetches chapter images or text/HTML content for [chapterId] from a comic
  /// or novel plugin [pluginId].
  Future<ChapterContent> getChapter(String pluginId, String chapterId) {
    return _executeJsModel(
      pluginId: pluginId,
      functionName: 'getChapter',
      args: [chapterId],
      parse: (data) => ChapterContent.fromJson(asJsonMap(data, 'root')),
    );
  }

  /// Loads IPTV channels from [pluginId], dispatching `m3u`/`json` payloads to
  /// [IptvParser] and `js` plugins to [JsPluginRuntime].
  Future<List<IptvChannel>> getChannels(String pluginId) async {
    const functionName = 'getChannels';
    try {
      final plugin = await _requirePlugin(pluginId, functionName);
      switch (plugin.format) {
        case 'm3u':
          return IptvParser.parseM3u(plugin.scriptPayload);
        case 'json':
          return IptvParser.parseJson(plugin.scriptPayload);
        case 'js':
          return await _executeJsWithPlugin(
            plugin: plugin,
            functionName: functionName,
            args: const [],
            parse: _parseJsChannels,
          );
        default:
          throw PluginExecutionException(
            pluginId,
            functionName,
            'Unsupported plugin format "${plugin.format}".',
          );
      }
    } on PluginExecutionException {
      rethrow;
    } catch (error) {
      throw _wrapError(
        pluginId: pluginId,
        functionName: functionName,
        error: error,
      );
    }
  }

  Future<PluginsCacheData> _requirePlugin(
    String pluginId,
    String functionName,
  ) async {
    final plugin = await _repoManager.getPlugin(pluginId);
    if (plugin == null) {
      throw PluginExecutionException(
        pluginId,
        functionName,
        'Plugin "$pluginId" was not found.',
      );
    }
    return plugin;
  }

  Future<T> _executeJsModel<T>({
    required String pluginId,
    required String functionName,
    required List<dynamic> args,
    required T Function(dynamic data) parse,
  }) async {
    try {
      final plugin = await _requirePlugin(pluginId, functionName);
      if (plugin.format != 'js') {
        throw PluginExecutionException(
          pluginId,
          functionName,
          'Plugin "$pluginId" with format "${plugin.format}" does not support "$functionName".',
        );
      }
      return await _executeJsWithPlugin(
        plugin: plugin,
        functionName: functionName,
        args: args,
        parse: parse,
      );
    } on PluginExecutionException {
      rethrow;
    } catch (error) {
      throw _wrapError(
        pluginId: pluginId,
        functionName: functionName,
        error: error,
      );
    }
  }

  Future<T> _executeJsWithPlugin<T>({
    required PluginsCacheData plugin,
    required String functionName,
    required List<dynamic> args,
    required T Function(dynamic data) parse,
  }) async {
    final config = _repoManager.getEffectivePluginConfig(plugin);
    final result = await _jsRuntime.execute(
      script: plugin.scriptPayload,
      config: config,
      functionName: functionName,
      args: args,
      timeout: _resolveTimeout(config),
    );
    if (result.configOverrides.isNotEmpty) {
      final existingOverrides = _decodeOverrideMap(plugin.overrideConfigJson);
      final merged = <String, dynamic>{
        ...existingOverrides,
        ...result.configOverrides,
      };
      try {
        await _repoManager.saveConfigOverride(
          plugin.repoUrl,
          plugin.pluginId,
          merged,
        );
      } catch (_) {
        // Best-effort persistence; never fail the active plugin call.
      }
    }
    try {
      return parse(result.data);
    } catch (error) {
      throw _wrapError(
        pluginId: plugin.pluginId,
        functionName: functionName,
        error: error,
        logs: result.logs,
        httpTraces: result.httpTraces,
      );
    }
  }

  Map<String, dynamic> _decodeOverrideMap(String? rawJson) {
    if (rawJson == null || rawJson.trim().isEmpty) {
      return const {};
    }
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is Map) {
        return decoded.map((k, v) => MapEntry(k.toString(), v));
      }
    } catch (_) {
      // Ignore malformed stored override JSON.
    }
    return const {};
  }

  List<IptvChannel> _parseJsChannels(dynamic data) {
    if (data is List) {
      return List<IptvChannel>.unmodifiable([
        for (var i = 0; i < data.length; i++)
          IptvChannel.fromJson(asJsonMap(data[i], 'channels[$i]')),
      ]);
    }
    final root = asJsonMap(data, 'root');
    return parseModelList(
      root,
      'channels',
      (item, _) => IptvChannel.fromJson(item),
    );
  }

  Duration _resolveTimeout(Map<String, dynamic> config) {
    final timeoutMs = config['timeoutMs'];
    if (timeoutMs is int && timeoutMs > 0) {
      return Duration(milliseconds: timeoutMs);
    }
    final timeoutSeconds = config['timeoutSeconds'];
    if (timeoutSeconds is int && timeoutSeconds > 0) {
      return Duration(seconds: timeoutSeconds);
    }
    return const Duration(seconds: 15);
  }

  PluginExecutionException _wrapError({
    required String pluginId,
    required String functionName,
    required Object error,
    List<PluginLogEntry> logs = const [],
    List<HttpTraceEntry> httpTraces = const [],
  }) {
    if (error is PluginExecutionException) {
      return error;
    }
    final message = switch (error) {
      PluginRuntimeException(:final message) => message,
      PluginTimeoutException(:final message) => message ?? error.toString(),
      SchemaValidationException() => error.toString(),
      _ => error.toString(),
    };
    return PluginExecutionException(
      pluginId,
      functionName,
      message,
      logs: logs,
      httpTraces: httpTraces,
      cause: error,
    );
  }
}
