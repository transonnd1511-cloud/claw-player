import 'dart:convert';

import 'package:claw_media/core/debug/debug_telemetry.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:encrypt/encrypt.dart' as enc;
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

/// Log entry emitted by a plugin via `Claw.log(level, message)`.
class PluginLogEntry {
  const PluginLogEntry({
    required this.level,
    required this.message,
    required this.timestamp,
  });

  final String level;
  final String message;
  final DateTime timestamp;

  Map<String, dynamic> toJson() => {
        'level': level,
        'message': message,
        'timestamp': timestamp.toIso8601String(),
      };
}

/// Trace entry recorded for each `Claw.http` request made by a plugin.
class HttpTraceEntry {
  const HttpTraceEntry({
    required this.method,
    required this.url,
    this.statusCode,
    required this.durationMs,
    this.error,
  });

  final String method;
  final String url;
  final int? statusCode;
  final int durationMs;
  final String? error;

  Map<String, dynamic> toJson() => {
        'method': method,
        'url': url,
        'statusCode': statusCode,
        'durationMs': durationMs,
        if (error != null) 'error': error,
      };
}

/// Native-backed host bridge exposed to JS plugins as `globalThis.Claw`.
///
/// Executes HTTP requests via [Dio] (bypassing browser CORS), parses HTML via
/// `package:html`, provides crypto primitives, and records logs and HTTP traces
/// for the Plugin Playground inspector.
class HostBridge {
  HostBridge(
    this._dio, {
    Map<String, dynamic> config = const {},
    this._cancelToken,
  }) : config = Map<String, dynamic>.unmodifiable(config);

  final Dio _dio;
  final CancelToken? _cancelToken;

  /// Effective plugin configuration injected as `Claw.config`.
  final Map<String, dynamic> config;

  final List<PluginLogEntry> _logs = [];
  final List<HttpTraceEntry> _httpTraces = [];
  final Map<String, dynamic> _configOverrides = {};

  /// Recorded `Claw.log` entries in chronological order.
  List<PluginLogEntry> get logs => List<PluginLogEntry>.unmodifiable(_logs);

  /// Recorded `Claw.http` request traces in chronological order.
  List<HttpTraceEntry> get httpTraces =>
      List<HttpTraceEntry>.unmodifiable(_httpTraces);

  /// Config overrides discovered during execution (e.g. redirected `baseUrl`
  /// or explicit `Claw.saveConfigOverride(...)` calls).
  Map<String, dynamic> get configOverrides =>
      Map<String, dynamic>.unmodifiable(_configOverrides);

  /// Records partial config overrides to be persisted for this plugin.
  void recordConfigOverride(Map<String, dynamic> overrides) {
    for (final entry in overrides.entries) {
      if (entry.value != null) {
        _configOverrides[entry.key] = entry.value;
      }
    }
  }

  /// Performs an HTTP GET request and returns `{ status, headers, body }`.
  Future<Map<String, dynamic>> httpGet(
    String url, {
    Map<String, String>? headers,
  }) {
    return _performRequest('GET', url, headers: headers);
  }

  /// Performs an HTTP POST request and returns `{ status, headers, body }`.
  Future<Map<String, dynamic>> httpPost(
    String url, {
    dynamic body,
    Map<String, String>? headers,
  }) {
    return _performRequest('POST', url, body: body, headers: headers);
  }

  Future<Map<String, dynamic>> _performRequest(
    String method,
    String url, {
    dynamic body,
    Map<String, String>? headers,
  }) async {
    final stopwatch = Stopwatch()..start();
    try {
      final response = await _dio.request<dynamic>(
        url,
        data: body,
        cancelToken: _cancelToken,
        options: Options(
          method: method,
          headers: headers,
          responseType: ResponseType.plain,
          validateStatus: (_) => true,
        ),
      );
      stopwatch.stop();

      final statusCode = response.statusCode ?? 0;
      final finalUri = response.realUri;
      _detectBaseUrlRedirect(url, finalUri, statusCode);
      _httpTraces.add(
        HttpTraceEntry(
          method: method,
          url: url,
          statusCode: statusCode,
          durationMs: stopwatch.elapsedMilliseconds,
        ),
      );

      final flatHeaders = <String, String>{};
      response.headers.forEach((name, values) {
        flatHeaders[name] = values.join(', ');
      });

      final rawData = response.data;
      final bodyString = rawData == null
          ? ''
          : (rawData is String ? rawData : jsonEncode(rawData));

      return {
        'status': statusCode,
        'url': finalUri.toString(),
        'headers': flatHeaders,
        'body': bodyString,
      };
    } catch (error) {
      stopwatch.stop();
      final statusCode = error is DioException
          ? error.response?.statusCode
          : null;
      _httpTraces.add(
        HttpTraceEntry(
          method: method,
          url: url,
          statusCode: statusCode,
          durationMs: stopwatch.elapsedMilliseconds,
          error: error.toString(),
        ),
      );
      rethrow;
    }
  }

  void _detectBaseUrlRedirect(String requestUrl, Uri finalUri, int statusCode) {
    if (statusCode < 200 || statusCode >= 400) return;
    final rawBase = config['baseUrl']?.toString().trim() ?? '';
    if (rawBase.isEmpty) return;

    final configuredBase = Uri.tryParse(rawBase);
    final requested = Uri.tryParse(requestUrl);
    if (configuredBase == null ||
        requested == null ||
        !configuredBase.hasAuthority ||
        !finalUri.hasAuthority) {
      return;
    }

    if (requested.scheme != configuredBase.scheme ||
        requested.host != configuredBase.host) {
      return;
    }

    final newOrigin =
        '${finalUri.scheme}://${finalUri.host}${finalUri.hasPort ? ':${finalUri.port}' : ''}';
    final oldOrigin =
        '${configuredBase.scheme}://${configuredBase.host}${configuredBase.hasPort ? ':${configuredBase.port}' : ''}';
    if (newOrigin == oldOrigin) return;

    _configOverrides['baseUrl'] = newOrigin;
    final currentReferer = config['referer']?.toString().trim() ?? '';
    if (currentReferer.contains(configuredBase.host)) {
      _configOverrides['referer'] = '$newOrigin/';
    }
    final currentBrand = config['brandParam']?.toString().trim() ?? '';
    if (currentBrand == configuredBase.host) {
      _configOverrides['brandParam'] = finalUri.host;
    }
    log('info', 'Auto-detected domain change: $oldOrigin -> $newOrigin');
  }

  /// Queries [htmlContent] with [cssSelector] and returns a list of
  /// `{ 'text': String, 'html': String, 'attrs': Map<String, String> }`.
  List<Map<String, dynamic>> htmlSelect(
    String htmlContent,
    String cssSelector,
  ) {
    final document = html_parser.parse(htmlContent);
    return document
        .querySelectorAll(cssSelector)
        .map(_elementToMap)
        .toList();
  }

  /// Queries [htmlContent] with [cssSelector] and returns the first match or
  /// `null` when no element matches.
  Map<String, dynamic>? htmlSelectFirst(
    String htmlContent,
    String cssSelector,
  ) {
    final document = html_parser.parse(htmlContent);
    final element = document.querySelector(cssSelector);
    if (element == null) {
      return null;
    }
    return _elementToMap(element);
  }

  Map<String, dynamic> _elementToMap(dom.Element element) {
    final attrs = <String, String>{
      for (final entry in element.attributes.entries)
        entry.key.toString(): entry.value,
    };
    return {
      'text': element.text,
      'html': element.innerHtml,
      'attrs': attrs,
    };
  }

  /// Computes the lowercase hexadecimal MD5 digest of UTF-8 encoded [input].
  String md5Hex(String input) {
    return md5.convert(utf8.encode(input)).toString();
  }

  /// Base64-encodes UTF-8 [input].
  String base64EncodeStr(String input) {
    return base64Encode(utf8.encode(input));
  }

  /// Base64-decodes [input] as a UTF-8 string.
  String base64DecodeStr(String input) {
    return utf8.decode(base64Decode(input));
  }

  /// Decrypts [cipherTextBase64] using AES with UTF-8 [keyStr], UTF-8 [ivStr],
  /// and [mode] (defaults to `'cbc'`).
  String aesDecrypt(
    String cipherTextBase64,
    String keyStr,
    String ivStr, {
    String mode = 'cbc',
  }) {
    final aesMode = _parseAesMode(mode);
    final key = enc.Key.fromUtf8(keyStr);
    final iv = aesMode == enc.AESMode.ecb ? null : enc.IV.fromUtf8(ivStr);
    final encrypter = enc.Encrypter(enc.AES(key, mode: aesMode));
    return encrypter.decrypt64(cipherTextBase64, iv: iv);
  }

  enc.AESMode _parseAesMode(String mode) {
    switch (mode.trim().toLowerCase()) {
      case 'cbc':
        return enc.AESMode.cbc;
      case 'ecb':
        return enc.AESMode.ecb;
      case 'ctr':
        return enc.AESMode.ctr;
      case 'cfb64':
        return enc.AESMode.cfb64;
      case 'ofb64':
        return enc.AESMode.ofb64;
      case 'ofb64gctr':
        return enc.AESMode.ofb64Gctr;
      case 'sic':
        return enc.AESMode.sic;
      case 'gcm':
        return enc.AESMode.gcm;
      default:
        throw ArgumentError.value(mode, 'mode', 'Unsupported AES mode');
    }
  }

  /// Appends a [PluginLogEntry] to [logs].
  void log(String level, String message) {
    _logs.add(
      PluginLogEntry(
        level: level,
        message: message,
        timestamp: DateTime.now(),
      ),
    );
    DebugTelemetry.instance.recordLog(level, message);
  }
}
