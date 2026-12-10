import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:claw_media/core/repo_manager/repo_manager_service.dart';
import 'package:claw_media/core/storage/app_database.dart';
import 'package:dio/dio.dart';

/// Serializable repository entry included in a cross-device [SyncBundle].
class SyncRepoEntry {
  const SyncRepoEntry({
    required this.url,
    required this.isEnabled,
  });

  factory SyncRepoEntry.fromJson(Map<String, dynamic> json) {
    return SyncRepoEntry(
      url: (json['url'] ?? '').toString().trim(),
      isEnabled: json['isEnabled'] is bool ? json['isEnabled'] as bool : true,
    );
  }

  final String url;
  final bool isEnabled;

  Map<String, dynamic> toJson() => {
        'url': url,
        'isEnabled': isEnabled,
      };
}

/// Serializable plugin override & enabled state included in a [SyncBundle].
class SyncPluginEntry {
  const SyncPluginEntry({
    required this.repoUrl,
    required this.pluginId,
    required this.isEnabled,
    this.overrideConfig,
  });

  factory SyncPluginEntry.fromJson(Map<String, dynamic> json) {
    final rawOverride = json['overrideConfig'];
    Map<String, dynamic>? overrideMap;
    if (rawOverride is Map) {
      overrideMap = rawOverride.map((k, v) => MapEntry(k.toString(), v));
    }
    return SyncPluginEntry(
      repoUrl: (json['repoUrl'] ?? '').toString().trim(),
      pluginId: (json['pluginId'] ?? '').toString().trim(),
      isEnabled: json['isEnabled'] is bool ? json['isEnabled'] as bool : true,
      overrideConfig: overrideMap,
    );
  }

  final String repoUrl;
  final String pluginId;
  final bool isEnabled;
  final Map<String, dynamic>? overrideConfig;

  Map<String, dynamic> toJson() => {
        'repoUrl': repoUrl,
        'pluginId': pluginId,
        'isEnabled': isEnabled,
        if (overrideConfig != null && overrideConfig!.isNotEmpty)
          'overrideConfig': overrideConfig,
      };
}

/// Portable snapshot of installed source repositories and plugin config
/// overrides shared across devices via QR code or LAN transfer.
class SyncBundle {
  const SyncBundle({
    this.schemaVersion = 1,
    required this.repos,
    required this.pluginConfigs,
  });

  factory SyncBundle.fromJson(Map<String, dynamic> json) {
    final rawRepos = json['repos'];
    final rawConfigs = json['pluginConfigs'];
    return SyncBundle(
      schemaVersion: json['schemaVersion'] is int
          ? json['schemaVersion'] as int
          : 1,
      repos: rawRepos is List
          ? [
              for (final item in rawRepos)
                if (item is Map)
                  SyncRepoEntry.fromJson(
                    item.map((k, v) => MapEntry(k.toString(), v)),
                  ),
            ].where((r) => r.url.isNotEmpty).toList()
          : const [],
      pluginConfigs: rawConfigs is List
          ? [
              for (final item in rawConfigs)
                if (item is Map)
                  SyncPluginEntry.fromJson(
                    item.map((k, v) => MapEntry(k.toString(), v)),
                  ),
            ].where((p) => p.repoUrl.isNotEmpty && p.pluginId.isNotEmpty).toList()
          : const [],
    );
  }

  final int schemaVersion;
  final List<SyncRepoEntry> repos;
  final List<SyncPluginEntry> pluginConfigs;

  Map<String, dynamic> toJson() => {
        'schemaVersion': schemaVersion,
        'repos': [for (final r in repos) r.toJson()],
        'pluginConfigs': [for (final p in pluginConfigs) p.toJson()],
      };
}

/// Candidate repositories and customized plugins available to export.
class SyncExportCandidates {
  const SyncExportCandidates({
    required this.repos,
    required this.plugins,
  });

  final List<Repository> repos;
  final List<PluginsCacheData> plugins;
}

/// Summary returned after applying a [SyncBundle] locally.
class SyncImportResult {
  const SyncImportResult({
    required this.addedRepos,
    required this.updatedPlugins,
    this.errors = const [],
  });

  final int addedRepos;
  final int updatedPlugins;
  final List<String> errors;
}

/// Exports, encodes, decodes, and imports [SyncBundle] payloads for QR and LAN
/// sharing across Android, Android TV, and Desktop.
class SyncBundleService {
  SyncBundleService(this._db, this._repoManager, this._dio);

  static const String qrUriPrefix = 'clawmedia://sync?d=';

  final AppDatabase _db;
  final RepoManagerService _repoManager;
  final Dio _dio;

  /// Stable composite key identifying a plugin entry within a repository.
  static String pluginKey(String repoUrl, String pluginId) =>
      '$repoUrl::$pluginId';

  /// Lists all installed repositories and all plugins that have a custom
  /// override config or are disabled, so the user can choose which to share.
  Future<SyncExportCandidates> listExportCandidates() async {
    final repos = await _db.select(_db.repositories).get();
    final allPlugins = await _db.select(_db.pluginsCache).get();
    final customPlugins = <PluginsCacheData>[];
    for (final plugin in allPlugins) {
      final rawOverride = plugin.overrideConfigJson;
      var hasOverride = false;
      if (rawOverride != null && rawOverride.trim().isNotEmpty) {
        try {
          final decoded = jsonDecode(rawOverride);
          if (decoded is Map && decoded.isNotEmpty) {
            hasOverride = true;
          }
        } catch (_) {
          // Ignore malformed override JSON.
        }
      }
      if (hasOverride || !plugin.enabled) {
        customPlugins.add(plugin);
      }
    }
    return SyncExportCandidates(repos: repos, plugins: customPlugins);
  }

  /// Exports installed repos and customized plugin states/overrides,
  /// optionally filtered by [selectedRepoUrls] and [selectedPluginKeys].
  Future<SyncBundle> exportBundle({
    Set<String>? selectedRepoUrls,
    Set<String>? selectedPluginKeys,
  }) async {
    final repos = await _db.select(_db.repositories).get();
    final allPlugins = await _db.select(_db.pluginsCache).get();

    final pluginConfigs = <SyncPluginEntry>[];
    for (final plugin in allPlugins) {
      if (selectedPluginKeys != null &&
          !selectedPluginKeys.contains(pluginKey(plugin.repoUrl, plugin.pluginId))) {
        continue;
      }
      Map<String, dynamic>? overrideMap;
      final rawOverride = plugin.overrideConfigJson;
      if (rawOverride != null && rawOverride.trim().isNotEmpty) {
        try {
          final decoded = jsonDecode(rawOverride);
          if (decoded is Map) {
            overrideMap = decoded.map((k, v) => MapEntry(k.toString(), v));
          }
        } catch (_) {
          // Skip malformed stored override JSON.
        }
      }
      final hasOverride = overrideMap != null && overrideMap.isNotEmpty;
      if (hasOverride || !plugin.enabled) {
        pluginConfigs.add(
          SyncPluginEntry(
            repoUrl: plugin.repoUrl,
            pluginId: plugin.pluginId,
            isEnabled: plugin.enabled,
            overrideConfig: overrideMap,
          ),
        );
      }
    }

    return SyncBundle(
      repos: [
        for (final r in repos)
          if (selectedRepoUrls == null || selectedRepoUrls.contains(r.url))
            SyncRepoEntry(url: r.url, isEnabled: r.enabled),
      ],
      pluginConfigs: pluginConfigs,
    );
  }

  /// Compresses [bundle] into a compact `clawmedia://sync?d=...` QR payload.
  static String encodeQrPayload(SyncBundle bundle) {
    final jsonBytes = utf8.encode(jsonEncode(bundle.toJson()));
    final gzipped = gzip.encode(jsonBytes);
    final b64 = base64UrlEncode(gzipped).replaceAll('=', '');
    return '$qrUriPrefix$b64';
  }

  /// Parses either a `clawmedia://sync?d=...` QR string or raw JSON into a
  /// [SyncBundle]. Throws [FormatException] if invalid.
  static SyncBundle decodeQrPayload(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('Dữ liệu đồng bộ trống.');
    }

    if (trimmed.startsWith('{')) {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map) {
        return SyncBundle.fromJson(
          decoded.map((k, v) => MapEntry(k.toString(), v)),
        );
      }
      throw const FormatException('JSON đồng bộ không hợp lệ.');
    }

    String? encodedPart;
    if (trimmed.startsWith(qrUriPrefix)) {
      encodedPart = trimmed.substring(qrUriPrefix.length);
    } else {
      final uri = Uri.tryParse(trimmed);
      if (uri != null &&
          uri.scheme == 'clawmedia' &&
          uri.host == 'sync' &&
          uri.queryParameters.containsKey('d')) {
        encodedPart = uri.queryParameters['d'];
      }
    }

    if (encodedPart == null || encodedPart.isEmpty) {
      throw const FormatException('Mã QR không đúng định dạng Claw Media.');
    }

    final padded = encodedPart.padRight(
      encodedPart.length + ((4 - encodedPart.length % 4) % 4),
      '=',
    );
    final bytes = base64Url.decode(padded);
    final jsonText = utf8.decode(gzip.decode(bytes));
    final decoded = jsonDecode(jsonText);
    if (decoded is! Map) {
      throw const FormatException('Gói dữ liệu đồng bộ không hợp lệ.');
    }
    return SyncBundle.fromJson(
      decoded.map((k, v) => MapEntry(k.toString(), v)),
    );
  }

  /// Checks whether [raw] is a LAN sync receiver URL (`http://.../sync?token=...`).
  static bool isLanSyncUrl(String raw) {
    final uri = Uri.tryParse(raw.trim());
    return uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.path == '/sync' &&
        (uri.queryParameters['token']?.isNotEmpty ?? false);
  }

  /// Applies [bundle] by adding missing repositories and restoring plugin
  /// `overrideConfigJson` and enabled states, optionally filtered by
  /// [selectedRepoUrls] and [selectedPluginKeys].
  Future<SyncImportResult> importBundle(
    SyncBundle bundle, {
    Set<String>? selectedRepoUrls,
    Set<String>? selectedPluginKeys,
  }) async {
    final existingRepos = await _db.select(_db.repositories).get();
    final existingUrls = {for (final r in existingRepos) r.url};
    var addedRepos = 0;
    var updatedPlugins = 0;
    final errors = <String>[];

    for (final repo in bundle.repos) {
      if (selectedRepoUrls != null && !selectedRepoUrls.contains(repo.url)) {
        continue;
      }
      try {
        if (!existingUrls.contains(repo.url)) {
          await _repoManager.addRepository(repo.url);
          addedRepos++;
        }
        await _repoManager.toggleRepository(repo.url, repo.isEnabled);
      } catch (e) {
        errors.add('${repo.url}: $e');
      }
    }

    for (final cfg in bundle.pluginConfigs) {
      final key = pluginKey(cfg.repoUrl, cfg.pluginId);
      if (selectedPluginKeys != null && !selectedPluginKeys.contains(key)) {
        continue;
      }
      try {
        if (cfg.overrideConfig != null && cfg.overrideConfig!.isNotEmpty) {
          await _repoManager.saveConfigOverride(
            cfg.repoUrl,
            cfg.pluginId,
            cfg.overrideConfig!,
          );
        }
        await _repoManager.togglePlugin(cfg.repoUrl, cfg.pluginId, cfg.isEnabled);
        updatedPlugins++;
      } catch (e) {
        errors.add('${cfg.pluginId}: $e');
      }
    }

    return SyncImportResult(
      addedRepos: addedRepos,
      updatedPlugins: updatedPlugins,
      errors: errors,
    );
  }

  /// Pushes a [SyncBundle] (filtered by [selectedRepoUrls] and
  /// [selectedPluginKeys] when provided) to a LAN receiver URL.
  Future<void> pushBundleToLanUrl(
    String lanUrl, {
    Set<String>? selectedRepoUrls,
    Set<String>? selectedPluginKeys,
  }) async {
    final bundle = await exportBundle(
      selectedRepoUrls: selectedRepoUrls,
      selectedPluginKeys: selectedPluginKeys,
    );
    final response = await _dio.post<dynamic>(
      lanUrl,
      data: jsonEncode(bundle.toJson()),
      options: Options(
        headers: {'Content-Type': 'application/json'},
        sendTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 15),
      ),
    );
    final code = response.statusCode ?? 0;
    if (code < 200 || code >= 300) {
      throw Exception('LAN receiver returned HTTP $code');
    }
  }
}

/// Ephemeral local HTTP server allowing Smart TV / Desktop devices without a
/// camera to display a QR code and receive a [SyncBundle] over LAN Wi-Fi.
class SyncLanServer {
  HttpServer? _server;
  String? _listenUrl;

  String? get listenUrl => _listenUrl;
  bool get isRunning => _server != null;

  /// Starts listening on an ephemeral LAN port and invokes [onBundleReceived]
  /// when a valid payload is POSTed with the matching token.
  Future<String> start({
    required Future<void> Function(SyncBundle bundle) onBundleReceived,
  }) async {
    await stop();
    final server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    _server = server;
    final token = _randomToken();

    final ip = await _resolveLanIp() ?? '127.0.0.1';
    final url = 'http://$ip:${server.port}/sync?token=$token';
    _listenUrl = url;

    unawaited(
      _serveRequests(server, token, onBundleReceived),
    );
    return url;
  }

  Future<void> _serveRequests(
    HttpServer server,
    String expectedToken,
    Future<void> Function(SyncBundle bundle) onBundleReceived,
  ) async {
    await for (final request in server) {
      try {
        if (request.uri.path != '/sync' ||
            request.uri.queryParameters['token'] != expectedToken) {
          request.response
            ..statusCode = HttpStatus.forbidden
            ..write('Forbidden');
          await request.response.close();
          continue;
        }

        if (request.method == 'GET') {
          request.response
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.html
            ..write(_buildFallbackHtmlPage(expectedToken));
          await request.response.close();
          continue;
        }

        if (request.method == 'POST') {
          final body = await utf8.decoder.bind(request).join();
          final bundle = SyncBundleService.decodeQrPayload(body);
          await onBundleReceived(bundle);
          request.response
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({'ok': true}));
          await request.response.close();
          continue;
        }

        request.response
          ..statusCode = HttpStatus.methodNotAllowed
          ..write('Method not allowed');
        await request.response.close();
      } catch (e) {
        try {
          request.response
            ..statusCode = HttpStatus.badRequest
            ..write('Invalid payload: $e');
          await request.response.close();
        } catch (_) {}
      }
    }
  }

  Future<void> stop() async {
    final server = _server;
    _server = null;
    _listenUrl = null;
    if (server != null) {
      await server.close(force: true);
    }
  }

  static String _randomToken() {
    final rng = Random.secure();
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    return List.generate(12, (_) => chars[rng.nextInt(chars.length)]).join();
  }

  static Future<String?> _resolveLanIp() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          if (!addr.isLoopback &&
              (addr.address.startsWith('192.168.') ||
                  addr.address.startsWith('10.') ||
                  addr.address.startsWith('172.'))) {
            return addr.address;
          }
        }
      }
      for (final iface in interfaces) {
        if (iface.addresses.isNotEmpty) {
          return iface.addresses.first.address;
        }
      }
    } catch (_) {}
    return null;
  }

  static String _buildFallbackHtmlPage(String token) {
    return '''
<!DOCTYPE html>
<html lang="vi">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width,initial-scale=1" />
<title>Claw Media — Gửi cấu hình</title>
<style>
  body { background:#0B0F17; color:#F1F5F9; font-family:system-ui,sans-serif; padding:20px; max-width:520px; margin:auto; }
  textarea { width:100%; height:160px; background:#161E2E; color:#F1F5F9; border:1px solid #28354D; border-radius:8px; padding:10px; box-sizing:border-box; }
  button { margin-top:12px; width:100%; padding:12px; background:#0284C7; color:#fff; border:0; border-radius:8px; font-weight:600; font-size:15px; }
  #msg { margin-top:12px; font-size:14px; }
</style>
</head>
<body>
  <h3>Gửi Repo & Config sang thiết bị</h3>
  <p>Dán mã <code>clawmedia://sync?d=...</code> hoặc JSON cấu hình vào ô dưới rồi bấm Gửi:</p>
  <textarea id="data" placeholder="clawmedia://sync?d=..."></textarea>
  <button onclick="send()">Gửi sang thiết bị</button>
  <div id="msg"></div>
<script>
async function send() {
  const val = document.getElementById('data').value.trim();
  const msg = document.getElementById('msg');
  if (!val) { msg.textContent = 'Vui lòng dán dữ liệu trước.'; return; }
  msg.textContent = 'Đang gửi...';
  try {
    const r = await fetch('/sync?token=$token', { method:'POST', body: val });
    msg.textContent = r.ok ? 'Đã gửi thành công!' : ('Lỗi: ' + await r.text());
  } catch (e) { msg.textContent = 'Lỗi kết nối: ' + e; }
}
</script>
</body>
</html>
''';
  }
}
