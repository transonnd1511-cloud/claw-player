import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter/foundation.dart';

/// Supported DNS-over-HTTPS (DoH) resolver modes.
enum DohProviderMode {
  system('system', 'Hệ thống (Mặc định)', null),
  cloudflare('cloudflare', 'Cloudflare (1.1.1.1)', 'https://1.1.1.1/dns-query'),
  google('google', 'Google (8.8.8.8)', 'https://8.8.8.8/resolve'),
  adguard('adguard', 'AdGuard DNS', 'https://dns.adguard-dns.com/resolve');

  const DohProviderMode(this.id, this.label, this.endpoint);

  final String id;
  final String label;
  final String? endpoint;

  static DohProviderMode fromId(String? raw) {
    final normalized = (raw ?? '').trim().toLowerCase();
    for (final mode in values) {
      if (mode.id == normalized) return mode;
    }
    return DohProviderMode.system;
  }
}

class _CachedDnsEntry {
  const _CachedDnsEntry({
    required this.address,
    required this.expiresAt,
  });

  final InternetAddress address;
  final DateTime expiresAt;
}

/// Lightweight DNS-over-HTTPS (DoH) A-record resolver with in-memory TTL
/// caching and safe fallback to system DNS when unavailable or blocked.
class DohResolver {
  DohResolver({Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 4),
                receiveTimeout: const Duration(seconds: 4),
                headers: const <String, dynamic>{
                  'Accept': 'application/dns-json',
                },
              ),
            );

  final Dio _dio;
  final Map<String, _CachedDnsEntry> _cache = <String, _CachedDnsEntry>{};

  static const int _maxCacheEntries = 200;

  /// Resolves [host] to an IPv4 [InternetAddress] using [mode], or returns
  /// `null` when [mode] is [DohProviderMode.system], [host] is local/IP, or
  /// the DoH query fails.
  Future<InternetAddress?> resolveHost(
    String host,
    DohProviderMode mode,
  ) async {
    final endpoint = mode.endpoint;
    if (endpoint == null) return null;

    final trimmed = host.trim().toLowerCase();
    if (trimmed.isEmpty ||
        trimmed == 'localhost' ||
        trimmed.endsWith('.local') ||
        InternetAddress.tryParse(trimmed) != null) {
      return null;
    }

    final cacheKey = '${mode.id}:$trimmed';
    final now = DateTime.now();
    final cached = _cache[cacheKey];
    if (cached != null) {
      if (now.isBefore(cached.expiresAt)) {
        return cached.address;
      }
      _cache.remove(cacheKey);
    }

    try {
      final response = await _dio.get<dynamic>(
        endpoint,
        queryParameters: <String, dynamic>{
          'name': trimmed,
          'type': 'A',
        },
        options: Options(
          headers: const <String, dynamic>{'Accept': 'application/dns-json'},
        ),
      );
      if (response.statusCode == null ||
          response.statusCode! < 200 ||
          response.statusCode! >= 300) {
        return null;
      }
      final parsed = parseDnsJsonResponse(response.data);
      if (parsed == null) return null;

      if (_cache.length >= _maxCacheEntries) {
        _cache.remove(_cache.keys.first);
      }
      _cache[cacheKey] = _CachedDnsEntry(
        address: parsed.address,
        expiresAt: now.add(Duration(seconds: parsed.ttlSeconds)),
      );
      return parsed.address;
    } catch (_) {
      return null;
    }
  }

  /// Parses a standard DNS-JSON (`application/dns-json`) payload and returns
  /// the first valid non-loopback IPv4 A record with bounded TTL.
  @visibleForTesting
  static ({InternetAddress address, int ttlSeconds})? parseDnsJsonResponse(
    dynamic raw,
  ) {
    dynamic payload = raw;
    if (payload is String) {
      payload = jsonDecode(payload);
    }
    if (payload is! Map) return null;
    final answers = payload['Answer'];
    if (answers is! List) return null;

    for (final entry in answers) {
      if (entry is! Map) continue;
      final type = entry['type'];
      if (type != 1) continue;
      final data = entry['data']?.toString().trim();
      if (data == null || data.isEmpty) continue;
      final addr = InternetAddress.tryParse(data);
      if (addr == null ||
          addr.type != InternetAddressType.IPv4 ||
          addr.isLoopback ||
          data == '0.0.0.0') {
        continue;
      }
      final rawTtl = entry['TTL'];
      final ttl = rawTtl is int ? rawTtl.clamp(30, 300) : 120;
      return (address: addr, ttlSeconds: ttl);
    }
    return null;
  }

  void clearCache() => _cache.clear();
}

/// Attaches [DohResolver] to [dio]'s [IOHttpClientAdapter] via
/// `HttpClient.connectionFactory`, preserving TLS SNI and certificate checks.
Future<ConnectionTask<Socket>> _connectSocket(
  Object host,
  int port, {
  required bool isHttps,
  required String tlsHost,
}) async {
  final task = await Socket.startConnect(host, port);
  if (!isHttps) {
    return task;
  }
  return ConnectionTask.fromSocket(
    task.socket.then(
      (plain) => SecureSocket.secure(plain, host: tlsHost),
    ),
    task.cancel,
  );
}

void configureDioWithDoh(
  Dio dio,
  DohProviderMode Function() modeGetter,
  DohResolver resolver,
) {
  if (kIsWeb) return;
  final adapter = dio.httpClientAdapter;
  if (adapter is! IOHttpClientAdapter) return;

  adapter.createHttpClient = () {
    final client = HttpClient();
    client.connectionFactory =
        (Uri uri, String? proxyHost, int? proxyPort) async {
      final mode = modeGetter();
      final isHttps = uri.scheme.toLowerCase() == 'https';
      final port = uri.hasPort ? uri.port : (isHttps ? 443 : 80);

      if (proxyHost != null) {
        return Socket.startConnect(proxyHost, proxyPort ?? port);
      }

      if (mode != DohProviderMode.system) {
        final resolved = await resolver.resolveHost(uri.host, mode);
        if (resolved != null) {
          return _connectSocket(
            resolved,
            port,
            isHttps: isHttps,
            tlsHost: uri.host,
          );
        }
      }

      return _connectSocket(
        uri.host,
        port,
        isHttps: isHttps,
        tlsHost: uri.host,
      );
    };
    return client;
  };
}
