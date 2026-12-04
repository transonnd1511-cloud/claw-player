import 'dart:io';

import 'package:dio/dio.dart';

/// A single timed subtitle cue for dual-subtitle (bilingual) overlay rendering.
class SubtitleCue {
  const SubtitleCue({
    required this.start,
    required this.end,
    required this.text,
  });

  final Duration start;
  final Duration end;
  final String text;
}

/// Parses `.vtt` / `.srt` text and loads subtitle cues from local files,
/// direct URLs, or HLS subtitle `.m3u8` playlists.
class SubtitleParser {
  const SubtitleParser._();

  static final RegExp _timeRangePattern = RegExp(
    r'((?:\d{1,2}:)?\d{2}:\d{2}[.,]\d{3})\s*-->\s*((?:\d{1,2}:)?\d{2}:\d{2}[.,]\d{3})',
  );
  static final RegExp _tagPattern = RegExp(r'<[^>]+>|\{\\[^}]+\}');

  static List<SubtitleCue> parse(String content) {
    final normalized = content
        .replaceFirst('\uFEFF', '')
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n');
    final blocks = normalized.split(RegExp(r'\n{2,}'));
    final cues = <SubtitleCue>[];

    for (final rawBlock in blocks) {
      final lines = rawBlock
          .split('\n')
          .map((l) => l.trimRight())
          .where((l) => l.isNotEmpty)
          .toList();
      if (lines.isEmpty) continue;

      final timeLineIndex = lines.indexWhere(_timeRangePattern.hasMatch);
      if (timeLineIndex < 0) continue;

      final match = _timeRangePattern.firstMatch(lines[timeLineIndex]);
      if (match == null) continue;

      final start = _parseTimestamp(match.group(1)!);
      final end = _parseTimestamp(match.group(2)!);
      if (start == null || end == null || end <= start) continue;

      final textLines = lines
          .sublist(timeLineIndex + 1)
          .map((l) => l.replaceAll(_tagPattern, '').trim())
          .where((l) => l.isNotEmpty)
          .toList();
      if (textLines.isEmpty) continue;

      cues.add(
        SubtitleCue(
          start: start,
          end: end,
          text: textLines.join('\n'),
        ),
      );
    }

    cues.sort((a, b) => a.start.compareTo(b.start));
    return cues;
  }

  static String? findTextAt(List<SubtitleCue> cues, Duration position) {
    if (cues.isEmpty) return null;
    var low = 0;
    var high = cues.length - 1;
    var candidate = -1;

    while (low <= high) {
      final mid = (low + high) >> 1;
      if (cues[mid].start <= position) {
        candidate = mid;
        low = mid + 1;
      } else {
        high = mid - 1;
      }
    }

    if (candidate < 0) return null;
    for (var i = candidate; i >= 0 && i >= candidate - 4; i--) {
      final cue = cues[i];
      if (position >= cue.start && position <= cue.end) {
        return cue.text;
      }
    }
    return null;
  }

  static Future<List<SubtitleCue>> loadFromSource(
    String uriOrPath, {
    required Dio dio,
    Map<String, String> headers = const {},
  }) async {
    final trimmed = uriOrPath.trim();
    if (trimmed.isEmpty) return const [];

    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      final filePath = trimmed.startsWith('file://')
          ? Uri.parse(trimmed).toFilePath()
          : trimmed;
      final content = await File(filePath).readAsString();
      return parse(content);
    }

    final response = await dio.get<String>(
      trimmed,
      options: Options(
        responseType: ResponseType.plain,
        headers: headers.isEmpty ? null : headers,
      ),
    );
    final body = response.data ?? '';
    if (body.trimLeft().startsWith('#EXTM3U')) {
      return _loadHlsSubtitlePlaylist(
        trimmed,
        body,
        dio: dio,
        headers: headers,
      );
    }
    return parse(body);
  }

  static Future<List<SubtitleCue>> _loadHlsSubtitlePlaylist(
    String playlistUrl,
    String playlistBody, {
    required Dio dio,
    Map<String, String> headers = const {},
  }) async {
    final baseUri = Uri.parse(playlistUrl);
    final segmentUrls = <String>[];
    for (final rawLine in playlistBody.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      segmentUrls.add(baseUri.resolve(line).toString());
    }

    final allCues = <SubtitleCue>[];
    const batchSize = 8;
    for (var i = 0; i < segmentUrls.length; i += batchSize) {
      final end = (i + batchSize < segmentUrls.length)
          ? i + batchSize
          : segmentUrls.length;
      final batch = segmentUrls.sublist(i, end);
      final results = await Future.wait(
        batch.map((segUrl) async {
          try {
            final segRes = await dio.get<String>(
              segUrl,
              options: Options(
                responseType: ResponseType.plain,
                headers: headers.isEmpty ? null : headers,
              ),
            );
            final data = segRes.data;
            if (data != null && data.isNotEmpty) {
              return parse(data);
            }
          } catch (_) {
            // Skip failed subtitle segment without breaking the whole track.
          }
          return const <SubtitleCue>[];
        }),
      );
      for (final cues in results) {
        allCues.addAll(cues);
      }
    }
    allCues.sort((a, b) => a.start.compareTo(b.start));
    return allCues;
  }

  static Duration? _parseTimestamp(String raw) {
    final parts = raw.replaceAll(',', '.').split(':');
    if (parts.length < 2 || parts.length > 3) return null;
    final hours = parts.length == 3 ? int.tryParse(parts[0]) : 0;
    final minutes = int.tryParse(parts[parts.length - 2]);
    final secParts = parts.last.split('.');
    if (hours == null || minutes == null || secParts.length != 2) return null;
    final seconds = int.tryParse(secParts[0]);
    final millis = int.tryParse(secParts[1].padRight(3, '0').substring(0, 3));
    if (seconds == null || millis == null) return null;
    return Duration(
      hours: hours,
      minutes: minutes,
      seconds: seconds,
      milliseconds: millis,
    );
  }
}
