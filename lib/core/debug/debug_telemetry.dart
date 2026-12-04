import 'dart:convert';

import 'package:flutter/foundation.dart';

enum DebugEntryKind { api, log }

/// A single API trace (Alice-style request/response) or plugin log recorded
/// while debug mode is enabled.
class DebugTelemetryEntry {
  const DebugTelemetryEntry({
    required this.kind,
    required this.timestamp,
    this.method,
    this.url,
    this.statusCode,
    this.durationMs,
    this.error,
    this.requestHeaders = const {},
    this.requestBody,
    this.responseHeaders = const {},
    this.responseBody,
    this.responseBytes,
    this.level,
    this.message,
  });

  final DebugEntryKind kind;
  final DateTime timestamp;
  final String? method;
  final String? url;
  final int? statusCode;
  final int? durationMs;
  final String? error;
  final Map<String, String> requestHeaders;
  final String? requestBody;
  final Map<String, String> responseHeaders;
  final String? responseBody;
  final int? responseBytes;
  final String? level;
  final String? message;

  bool get isError =>
      error != null ||
      (statusCode != null && statusCode! >= 400) ||
      (level != null && level!.toLowerCase() == 'error');

  String toCurlCommand() {
    final buf = StringBuffer('curl -X ${method ?? 'GET'}');
    for (final entry in requestHeaders.entries) {
      final escaped = entry.value.replaceAll("'", "'\\''");
      buf.write(" -H '${entry.key}: $escaped'");
    }
    if (requestBody != null && requestBody!.isNotEmpty) {
      final escaped = requestBody!.replaceAll("'", "'\\''");
      buf.write(" -d '$escaped'");
    }
    buf.write(" '${url ?? ''}'");
    return buf.toString();
  }

  static String formatPayload(dynamic raw, {int maxChars = 24576}) {
    if (raw == null) return '';
    String text;
    if (raw is String) {
      text = raw;
    } else if (raw is Map || raw is List) {
      try {
        text = const JsonEncoder.withIndent('  ').convert(raw);
      } catch (_) {
        text = raw.toString();
      }
    } else {
      text = raw.toString();
    }
    if (text.length > maxChars) {
      return '${text.substring(0, maxChars)}\n... [truncated ${text.length - maxChars} chars]';
    }
    return text;
  }

  static String prettyJsonIfPossible(String? raw) {
    if (raw == null || raw.trim().isEmpty) return '';
    final trimmed = raw.trim();
    if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
      try {
        final decoded = jsonDecode(trimmed);
        return const JsonEncoder.withIndent('  ').convert(decoded);
      } catch (_) {
        return raw;
      }
    }
    return raw;
  }
}

/// Global in-memory debug telemetry store. Only records entries when [enabled]
/// is `true`.
class DebugTelemetry extends ChangeNotifier {
  DebugTelemetry();

  static final DebugTelemetry instance = DebugTelemetry();

  static const int _maxEntries = 150;

  bool _enabled = false;
  final List<DebugTelemetryEntry> _entries = [];

  bool get enabled => _enabled;

  List<DebugTelemetryEntry> get entries => List.unmodifiable(_entries);

  void setEnabled(bool value) {
    if (_enabled == value) return;
    _enabled = value;
    notifyListeners();
  }

  void recordApi({
    required String method,
    required String url,
    int? statusCode,
    int? durationMs,
    String? error,
    Map<String, String> requestHeaders = const {},
    String? requestBody,
    Map<String, String> responseHeaders = const {},
    String? responseBody,
    int? responseBytes,
  }) {
    if (!_enabled) return;
    _append(
      DebugTelemetryEntry(
        kind: DebugEntryKind.api,
        timestamp: DateTime.now(),
        method: method,
        url: url,
        statusCode: statusCode,
        durationMs: durationMs,
        error: error,
        requestHeaders: Map<String, String>.unmodifiable(requestHeaders),
        requestBody: requestBody,
        responseHeaders: Map<String, String>.unmodifiable(responseHeaders),
        responseBody: responseBody,
        responseBytes: responseBytes,
      ),
    );
  }

  void recordLog(String level, String message) {
    if (!_enabled) return;
    _append(
      DebugTelemetryEntry(
        kind: DebugEntryKind.log,
        timestamp: DateTime.now(),
        level: level,
        message: message,
      ),
    );
  }

  void _append(DebugTelemetryEntry entry) {
    _entries.insert(0, entry);
    if (_entries.length > _maxEntries) {
      _entries.removeRange(_maxEntries, _entries.length);
    }
    notifyListeners();
  }

  void clear() {
    if (_entries.isEmpty) return;
    _entries.clear();
    notifyListeners();
  }
}
