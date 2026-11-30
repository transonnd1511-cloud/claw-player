import 'dart:convert';

import 'package:claw_media/shared/models/media_models.dart';
import 'package:crypto/crypto.dart';

/// Parses native IPTV playlists in M3U/M3U8 and JSON formats into
/// [IptvChannel] models.
class IptvParser {
  const IptvParser._();

  static final RegExp _attributePattern = RegExp(
    r'''([A-Za-z0-9_-]+)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s,]+))''',
  );

  /// Parses an `#EXTM3U` / M3U8 playlist string into a list of [IptvChannel]s.
  ///
  /// Handles both `\r\n` and `\n` line endings, extracts `#EXTINF` attributes
  /// (`tvg-id`, `tvg-logo`, `group-title`, and display name after the comma),
  /// accumulates `#EXTVLCOPT` and `#KODIPROP` directives as channel headers,
  /// skips comments and blank lines, generates a deterministic fallback `id`
  /// when `tvg-id` is missing or empty, and defaults `group` to `'General'`
  /// when `group-title` is missing or empty.
  static List<IptvChannel> parseM3u(String content) {
    final sanitized = content.startsWith('\uFEFF')
        ? content.substring(1)
        : content;
    final lines = const LineSplitter().convert(sanitized);

    final channels = <IptvChannel>[];
    String? playlistEpgUrl;
    _PendingExtInf? pendingExtInf;
    String? pendingGroup;
    final pendingHeaders = <String, String>{};

    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty) {
        continue;
      }

      if (line.startsWith('#EXTM3U')) {
        final headerAttrs = _parseAttributes(line.substring('#EXTM3U'.length));
        playlistEpgUrl =
            _nonEmptyOrNull(headerAttrs['url-tvg']) ??
            _nonEmptyOrNull(headerAttrs['x-tvg-url']) ??
            playlistEpgUrl;
        continue;
      }

      if (line.startsWith('#EXTINF:')) {
        pendingExtInf = _parseExtInf(line);
        pendingGroup = null;
        pendingHeaders.clear();
        continue;
      }

      if (line.startsWith('#EXTVLCOPT:')) {
        _applyDirective(
          line.substring('#EXTVLCOPT:'.length),
          pendingHeaders,
          mapVlcHeaders: true,
        );
        continue;
      }

      if (line.startsWith('#KODIPROP:')) {
        _applyDirective(
          line.substring('#KODIPROP:'.length),
          pendingHeaders,
          mapVlcHeaders: false,
        );
        continue;
      }

      if (line.startsWith('#EXTGRP:')) {
        final group = line.substring('#EXTGRP:'.length).trim();
        if (group.isNotEmpty) {
          pendingGroup = group;
        }
        continue;
      }

      if (line.startsWith('#')) {
        continue;
      }

      final streamUrl = line;
      final name =
          _nonEmptyOrNull(pendingExtInf?.name) ??
          _nonEmptyOrNull(pendingExtInf?.tvgName) ??
          streamUrl;
      final group =
          _nonEmptyOrNull(pendingExtInf?.groupTitle) ??
          _nonEmptyOrNull(pendingGroup) ??
          'General';
      final id =
          _nonEmptyOrNull(pendingExtInf?.tvgId) ?? _fallbackId(name, streamUrl);
      final logoUrl = _nonEmptyOrNull(pendingExtInf?.tvgLogo);

      channels.add(
        IptvChannel(
          id: id,
          name: name,
          group: group,
          logoUrl: logoUrl,
          streamUrl: streamUrl,
          headers: pendingHeaders.isEmpty
              ? const {}
              : Map<String, String>.unmodifiable(Map.of(pendingHeaders)),
          epgUrl: playlistEpgUrl,
        ),
      );

      pendingExtInf = null;
      pendingGroup = null;
      pendingHeaders.clear();
    }

    return List<IptvChannel>.unmodifiable(channels);
  }

  /// Parses an IPTV JSON playlist string into a list of [IptvChannel]s.
  ///
  /// Accepts either a top-level JSON array `[...]` or an object
  /// `{"channels": [...]}` whose elements conform to [IptvChannel.fromJson].
  /// Throws [SchemaValidationException] on malformed JSON or invalid schemas.
  static List<IptvChannel> parseJson(String content) {
    final Object? decoded;
    try {
      decoded = jsonDecode(content);
    } on FormatException catch (e) {
      throw SchemaValidationException('json', 'invalid JSON: ${e.message}');
    }

    final List<Object?> rawChannels;
    if (decoded is List<Object?>) {
      rawChannels = decoded;
    } else if (decoded is Map) {
      final root = _asJsonMap(decoded, 'root');
      final channelsValue = root['channels'];
      if (channelsValue == null) {
        throw const SchemaValidationException('channels', 'is required');
      }
      if (channelsValue is! List<Object?>) {
        throw const SchemaValidationException('channels', 'must be a List');
      }
      rawChannels = channelsValue;
    } else {
      throw const SchemaValidationException(
        'root',
        'must be a JSON array or an object containing a "channels" list',
      );
    }

    final channels = <IptvChannel>[];
    for (var i = 0; i < rawChannels.length; i++) {
      final itemMap = _asJsonMap(rawChannels[i], 'channels[$i]');
      channels.add(IptvChannel.fromJson(itemMap));
    }

    return List<IptvChannel>.unmodifiable(channels);
  }

  static _PendingExtInf _parseExtInf(String line) {
    final body = line.substring('#EXTINF:'.length);
    final commaIndex = _findUnquotedComma(body);
    final metadataSection = commaIndex >= 0
        ? body.substring(0, commaIndex)
        : body;
    final displayName = commaIndex >= 0
        ? body.substring(commaIndex + 1).trim()
        : '';

    final attrs = _parseAttributes(metadataSection);
    return _PendingExtInf(
      tvgId: attrs['tvg-id'],
      tvgName: attrs['tvg-name'],
      tvgLogo: attrs['tvg-logo'],
      groupTitle: attrs['group-title'],
      name: displayName,
    );
  }

  static int _findUnquotedComma(String input) {
    var inDoubleQuote = false;
    var inSingleQuote = false;

    for (var i = 0; i < input.length; i++) {
      final char = input[i];
      if (char == '"' && !inSingleQuote) {
        inDoubleQuote = !inDoubleQuote;
      } else if (char == "'" && !inDoubleQuote) {
        inSingleQuote = !inSingleQuote;
      } else if (char == ',' && !inDoubleQuote && !inSingleQuote) {
        return i;
      }
    }
    return -1;
  }

  static Map<String, String> _parseAttributes(String input) {
    final attrs = <String, String>{};
    for (final match in _attributePattern.allMatches(input)) {
      final key = match.group(1)!.toLowerCase();
      final value = (match.group(2) ?? match.group(3) ?? match.group(4) ?? '')
          .trim();
      attrs[key] = value;
    }
    return attrs;
  }

  static void _applyDirective(
    String directive,
    Map<String, String> headers, {
    required bool mapVlcHeaders,
  }) {
    final eqIndex = directive.indexOf('=');
    if (eqIndex <= 0) {
      return;
    }

    final rawKey = directive.substring(0, eqIndex).trim();
    final value = directive.substring(eqIndex + 1).trim();
    if (rawKey.isEmpty) {
      return;
    }

    if (mapVlcHeaders) {
      switch (rawKey.toLowerCase()) {
        case 'http-user-agent':
          headers['User-Agent'] = value;
          return;
        case 'http-referrer':
        case 'http-referer':
          headers['Referer'] = value;
          return;
      }
    }

    headers[rawKey] = value;
  }

  static String _fallbackId(String name, String streamUrl) {
    final digest = sha256.convert(utf8.encode('$name\x00$streamUrl'));
    return digest.toString().substring(0, 16);
  }

  static String? _nonEmptyOrNull(String? value) {
    if (value == null) {
      return null;
    }
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static Map<String, dynamic> _asJsonMap(Object? value, String path) {
    if (value is Map<String, dynamic>) {
      return value;
    }
    if (value is Map) {
      final result = <String, dynamic>{};
      for (final entry in value.entries) {
        if (entry.key is! String) {
          throw SchemaValidationException(path, 'must have String keys');
        }
        result[entry.key as String] = entry.value;
      }
      return result;
    }
    throw SchemaValidationException(path, 'must be a JSON object');
  }
}

class _PendingExtInf {
  const _PendingExtInf({
    this.tvgId,
    this.tvgName,
    this.tvgLogo,
    this.groupTitle,
    required this.name,
  });

  final String? tvgId;
  final String? tvgName;
  final String? tvgLogo;
  final String? groupTitle;
  final String name;
}
