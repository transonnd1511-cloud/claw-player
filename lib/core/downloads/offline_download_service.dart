import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:claw_media/core/plugin_engine/plugin_repository.dart';
import 'package:claw_media/shared/models/media_models.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Persisted metadata for an offline-downloaded audio/video episode.
class OfflineDownloadItem {
  const OfflineDownloadItem({
    required this.pluginId,
    required this.itemId,
    required this.episodeId,
    required this.title,
    required this.episodeName,
    this.posterUrl,
    required this.mediaType,
    required this.localPath,
    required this.remoteUrl,
    required this.sizeBytes,
    required this.downloadedAt,
  });

  factory OfflineDownloadItem.fromJson(Map<String, dynamic> json) {
    return OfflineDownloadItem(
      pluginId: (json['pluginId'] ?? '').toString(),
      itemId: (json['itemId'] ?? '').toString(),
      episodeId: (json['episodeId'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      episodeName: (json['episodeName'] ?? '').toString(),
      posterUrl: json['posterUrl']?.toString(),
      mediaType: (json['mediaType'] ?? 'audiobook').toString(),
      localPath: (json['localPath'] ?? '').toString(),
      remoteUrl: (json['remoteUrl'] ?? '').toString(),
      sizeBytes: json['sizeBytes'] is int
          ? json['sizeBytes'] as int
          : int.tryParse('${json['sizeBytes']}') ?? 0,
      downloadedAt:
          DateTime.tryParse((json['downloadedAt'] ?? '').toString()) ??
              DateTime.now(),
    );
  }

  final String pluginId;
  final String itemId;
  final String episodeId;
  final String title;
  final String episodeName;
  final String? posterUrl;
  final String mediaType;
  final String localPath;
  final String remoteUrl;
  final int sizeBytes;
  final DateTime downloadedAt;

  String get key => OfflineDownloadService.entryKey(pluginId, itemId, episodeId);

  Map<String, dynamic> toJson() => {
        'pluginId': pluginId,
        'itemId': itemId,
        'episodeId': episodeId,
        'title': title,
        'episodeName': episodeName,
        if (posterUrl != null) 'posterUrl': posterUrl,
        'mediaType': mediaType,
        'localPath': localPath,
        'remoteUrl': remoteUrl,
        'sizeBytes': sizeBytes,
        'downloadedAt': downloadedAt.toIso8601String(),
      };
}

/// Active download progress for an episode/chapter.
class DownloadProgressState {
  const DownloadProgressState({
    required this.receivedBytes,
    required this.totalBytes,
  });

  final int receivedBytes;
  final int totalBytes;

  double? get fraction =>
      totalBytes > 0 ? (receivedBytes / totalBytes).clamp(0.0, 1.0) : null;
}

/// Manages offline downloads for audiobooks and media episodes, persisting
/// files in `<appDocuments>/offline_downloads/` and an index JSON manifest.
class OfflineDownloadService extends ChangeNotifier {
  OfflineDownloadService(
    this._dio,
    this._pluginRepo, {
    Future<Directory> Function()? directoryProvider,
  }) : _customDirectoryProvider = directoryProvider {
    unawaited(_loadIndex());
  }

  static const String _indexFileName = 'claw_offline_downloads.json';

  final Dio _dio;
  final PluginRepository _pluginRepo;
  final Future<Directory> Function()? _customDirectoryProvider;

  final Map<String, OfflineDownloadItem> _items = {};
  final Map<String, DownloadProgressState> _activeProgress = {};
  final Map<String, CancelToken> _cancelTokens = {};
  bool _loaded = false;

  static String entryKey(String pluginId, String itemId, String episodeId) =>
      '$pluginId\n$itemId\n$episodeId';

  Future<Directory?> _resolveRootDir() async {
    try {
      if (_customDirectoryProvider == null &&
          Platform.environment['FLUTTER_TEST'] == 'true') {
        return null;
      }
      final base = await (_customDirectoryProvider?.call() ??
          getApplicationDocumentsDirectory());
      final dir = Directory(p.join(base.path, 'offline_downloads'));
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      return dir;
    } catch (_) {
      return null;
    }
  }

  Future<void> _loadIndex() async {
    if (_loaded) return;
    _loaded = true;
    final dir = await _resolveRootDir();
    if (dir == null) return;
    final file = File(p.join(dir.path, _indexFileName));
    if (!await file.exists()) return;
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! List) return;
      for (final raw in decoded) {
        if (raw is! Map) continue;
        final item = OfflineDownloadItem.fromJson(
          raw.map((k, v) => MapEntry(k.toString(), v)),
        );
        if (item.localPath.isNotEmpty && File(item.localPath).existsSync()) {
          _items[item.key] = item;
        }
      }
      notifyListeners();
    } catch (_) {
      // Ignore corrupt index file.
    }
  }

  Future<void> _saveIndex() async {
    final dir = await _resolveRootDir();
    if (dir == null) return;
    final file = File(p.join(dir.path, _indexFileName));
    final list = [for (final item in _items.values) item.toJson()];
    await file.writeAsString(jsonEncode(list), flush: true);
  }

  List<OfflineDownloadItem> get downloads {
    final list = _items.values.toList()
      ..sort((a, b) => b.downloadedAt.compareTo(a.downloadedAt));
    return list;
  }

  OfflineDownloadItem? getDownloadedEpisode(
    String pluginId,
    String itemId,
    String episodeId,
  ) {
    final item = _items[entryKey(pluginId, itemId, episodeId)];
    if (item == null) return null;
    if (!File(item.localPath).existsSync()) {
      _items.remove(item.key);
      unawaited(_saveIndex());
      return null;
    }
    return item;
  }

  DownloadProgressState? getProgress(
    String pluginId,
    String itemId,
    String episodeId,
  ) {
    return _activeProgress[entryKey(pluginId, itemId, episodeId)];
  }

  bool isDownloading(String pluginId, String itemId, String episodeId) {
    return _activeProgress.containsKey(entryKey(pluginId, itemId, episodeId));
  }

  Future<OfflineDownloadItem> downloadEpisode({
    required String pluginId,
    required String itemId,
    required String title,
    required String episodeId,
    required String episodeName,
    String? posterUrl,
    String mediaType = 'audiobook',
    StreamSource? directStream,
  }) async {
    await _loadIndex();
    final key = entryKey(pluginId, itemId, episodeId);
    final existing = getDownloadedEpisode(pluginId, itemId, episodeId);
    if (existing != null) return existing;

    final dir = await _resolveRootDir();
    if (dir == null) {
      throw StateError('Không truy cập được thư mục lưu trữ ngoại tuyến.');
    }

    StreamSource? source = directStream;
    if (source == null) {
      final result = await _pluginRepo.getStream(pluginId, episodeId);
      if (result.streams.isEmpty) {
        throw StateError('Nguồn không trả về link tải.');
      }
      source = result.streams.firstWhere(
        (s) => !s.isEmbed,
        orElse: () => result.streams.first,
      );
    }

    if (source.isEmbed) {
      throw StateError('Không thể tải link dạng embed web.');
    }

    final ext = _inferExtension(source.url, mediaType);
    final hash = sha1.convert(utf8.encode(key)).toString().substring(0, 16);
    final filePath = p.join(dir.path, '$hash$ext');
    final tempPath = '$filePath.part';

    final cancelToken = CancelToken();
    _cancelTokens[key] = cancelToken;
    _activeProgress[key] =
        const DownloadProgressState(receivedBytes: 0, totalBytes: 0);
    notifyListeners();

    try {
      await _dio.download(
        source.url,
        tempPath,
        cancelToken: cancelToken,
        options: Options(
          headers: source.headers.isEmpty ? null : source.headers,
        ),
        onReceiveProgress: (received, total) {
          _activeProgress[key] = DownloadProgressState(
            receivedBytes: received,
            totalBytes: total,
          );
          notifyListeners();
        },
      );

      final tempFile = File(tempPath);
      final targetFile = File(filePath);
      if (await targetFile.exists()) {
        await targetFile.delete();
      }
      await tempFile.rename(filePath);

      final size = await targetFile.length();
      final item = OfflineDownloadItem(
        pluginId: pluginId,
        itemId: itemId,
        episodeId: episodeId,
        title: title,
        episodeName: episodeName,
        posterUrl: posterUrl,
        mediaType: mediaType,
        localPath: filePath,
        remoteUrl: source.url,
        sizeBytes: size,
        downloadedAt: DateTime.now(),
      );
      _items[key] = item;
      await _saveIndex();
      return item;
    } catch (e) {
      final part = File(tempPath);
      if (await part.exists()) {
        await part.delete();
      }
      rethrow;
    } finally {
      _cancelTokens.remove(key);
      _activeProgress.remove(key);
      notifyListeners();
    }
  }

  void cancelDownload(String pluginId, String itemId, String episodeId) {
    final key = entryKey(pluginId, itemId, episodeId);
    _cancelTokens[key]?.cancel('Cancelled by user');
  }

  /// Downloads all pages of a comic chapter for offline reading.
  Future<OfflineDownloadItem> downloadComicChapter({
    required String pluginId,
    required String itemId,
    required String title,
    required String chapterId,
    required String chapterName,
    String? posterUrl,
    ChapterContent? directContent,
  }) async {
    await _loadIndex();
    final key = entryKey(pluginId, itemId, chapterId);
    final existing = getDownloadedEpisode(pluginId, itemId, chapterId);
    if (existing != null) return existing;

    final dir = await _resolveRootDir();
    if (dir == null) {
      throw StateError('Không truy cập được thư mục lưu trữ ngoại tuyến.');
    }

    final content =
        directContent ?? await _pluginRepo.getChapter(pluginId, chapterId);
    if (content.type != 'comic' || content.images.isEmpty) {
      throw StateError('Chương truyện không có trang ảnh để tải.');
    }

    final hash = sha1.convert(utf8.encode(key)).toString().substring(0, 16);
    final chapterDir = Directory(p.join(dir.path, 'comics', hash));
    await chapterDir.create(recursive: true);

    final cancelToken = CancelToken();
    _cancelTokens[key] = cancelToken;
    final totalPages = content.images.length;
    _activeProgress[key] =
        DownloadProgressState(receivedBytes: 0, totalBytes: totalPages);
    notifyListeners();

    try {
      final localPaths = <String>[];
      var totalBytes = 0;

      for (var i = 0; i < totalPages; i++) {
        if (cancelToken.isCancelled) {
          throw DioException(
            requestOptions: RequestOptions(path: content.images[i].url),
            type: DioExceptionType.cancel,
          );
        }
        final img = content.images[i];
        final ext = _inferImageExtension(img.url);
        final pagePath = p.join(
          chapterDir.path,
          '${i.toString().padLeft(4, '0')}$ext',
        );
        final tempPath = '$pagePath.part';
        await _dio.download(
          img.url,
          tempPath,
          cancelToken: cancelToken,
          options: Options(
            headers: img.headers.isEmpty ? null : img.headers,
          ),
        );
        final tempFile = File(tempPath);
        final targetFile = File(pagePath);
        if (await targetFile.exists()) {
          await targetFile.delete();
        }
        await tempFile.rename(pagePath);
        totalBytes += await targetFile.length();
        localPaths.add(pagePath);

        _activeProgress[key] = DownloadProgressState(
          receivedBytes: i + 1,
          totalBytes: totalPages,
        );
        notifyListeners();
      }

      final manifestPath = p.join(chapterDir.path, 'manifest.json');
      await File(manifestPath).writeAsString(
        jsonEncode({'images': localPaths}),
        flush: true,
      );

      final item = OfflineDownloadItem(
        pluginId: pluginId,
        itemId: itemId,
        episodeId: chapterId,
        title: title,
        episodeName: chapterName,
        posterUrl: posterUrl,
        mediaType: 'comic',
        localPath: manifestPath,
        remoteUrl: chapterId,
        sizeBytes: totalBytes,
        downloadedAt: DateTime.now(),
      );
      _items[key] = item;
      await _saveIndex();
      return item;
    } catch (e) {
      if (await chapterDir.exists()) {
        await chapterDir.delete(recursive: true);
      }
      rethrow;
    } finally {
      _cancelTokens.remove(key);
      _activeProgress.remove(key);
      notifyListeners();
    }
  }

  /// Returns offline [ChapterContent] if [chapterId] was previously downloaded
  /// and all local image files still exist.
  Future<ChapterContent?> readOfflineComicChapter(
    String pluginId,
    String itemId,
    String chapterId,
  ) async {
    await _loadIndex();
    final item = getDownloadedEpisode(pluginId, itemId, chapterId);
    if (item == null || item.mediaType != 'comic') return null;
    try {
      final raw = await File(item.localPath).readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final list = decoded['images'];
      if (list is! List || list.isEmpty) return null;
      final images = <ComicImage>[];
      for (final entry in list) {
        final path = entry?.toString() ?? '';
        if (path.isEmpty || !await File(path).exists()) {
          return null;
        }
        images.add(ComicImage(url: path));
      }
      return ChapterContent(type: 'comic', images: images);
    } catch (_) {
      return null;
    }
  }

  Future<void> deleteDownload(
    String pluginId,
    String itemId,
    String episodeId,
  ) async {
    final key = entryKey(pluginId, itemId, episodeId);
    final existing = _items.remove(key);
    if (existing != null) {
      await _deleteLocalAsset(existing);
      await _saveIndex();
      notifyListeners();
    }
  }

  Future<void> clearAll() async {
    for (final token in _cancelTokens.values) {
      token.cancel('Cleared all downloads');
    }
    for (final item in _items.values) {
      await _deleteLocalAsset(item);
    }
    _items.clear();
    await _saveIndex();
    notifyListeners();
  }

  Future<void> _deleteLocalAsset(OfflineDownloadItem item) async {
    final file = File(item.localPath);
    if (item.mediaType == 'comic') {
      final dir = file.parent;
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
      return;
    }
    if (await file.exists()) {
      await file.delete();
    }
  }

  String _inferImageExtension(String url) {
    final clean = url.split('?').first.split('#').first.toLowerCase();
    for (final ext in const ['.webp', '.png', '.jpeg', '.jpg', '.gif']) {
      if (clean.endsWith(ext)) return ext;
    }
    return '.jpg';
  }

  String _inferExtension(String url, String mediaType) {
    final clean = url.split('?').first.split('#').first.toLowerCase();
    for (final ext in const ['.mp3', '.m4a', '.aac', '.ogg', '.wav', '.mp4']) {
      if (clean.endsWith(ext)) return ext;
    }
    return mediaType == 'audiobook' ? '.mp3' : '.mp4';
  }
}
