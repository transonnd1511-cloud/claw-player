import 'dart:io';

import 'package:claw_media/core/app_config/app_config_service.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

enum AppUpdateInstallStatus {
  started,
  permissionRequired,
  unsupportedPlatform,
}

/// Summary of cached installer APK files currently stored in temp storage.
class CachedApkSummary {
  const CachedApkSummary({
    required this.fileCount,
    required this.totalBytes,
  });

  final int fileCount;
  final int totalBytes;

  bool get isEmpty => fileCount == 0;
}

/// Downloads an APK release asset and triggers the Android package installer.
class AppUpdater {
  AppUpdater(
    this._dio, {
    Future<Directory> Function()? tempDirectoryProvider,
  }) : _tempDirectoryProvider =
           tempDirectoryProvider ?? getTemporaryDirectory;

  static const MethodChannel _channel = MethodChannel(
    'com.clawmedia.claw_media/app_updater',
  );

  /// Uninstalled APKs older than this duration are automatically removed on
  /// startup so cancelled updates do not leave large installers behind.
  static const Duration defaultStaleApkAge = Duration(hours: 24);

  final Dio _dio;
  final Future<Directory> Function() _tempDirectoryProvider;

  static final RegExp _apkFilePattern = RegExp(
    r'^claw-media-v([0-9A-Za-z._-]+)\.apk(\.part)?$',
  );

  /// Returns the device's supported Android ABIs in preference order
  /// (e.g. `['arm64-v8a', 'armeabi-v7a']`), or an empty list on non-Android
  /// platforms or when unavailable.
  Future<List<String>> getSupportedAbis() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return const <String>[];
    }
    try {
      final result = await _channel.invokeListMethod<String>('getSupportedAbis');
      if (result == null) return const <String>[];
      return result
          .map((abi) => abi.trim())
          .where((abi) => abi.isNotEmpty)
          .toList(growable: false);
    } catch (_) {
      return const <String>[];
    }
  }

  /// Returns the count and total size of cached `claw-media-v*.apk(.part)`
  /// files currently present in the temporary directory.
  Future<CachedApkSummary> getCachedApkSummary() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return const CachedApkSummary(fileCount: 0, totalBytes: 0);
    }
    try {
      final tempDir = await _tempDirectoryProvider();
      if (!await tempDir.exists()) {
        return const CachedApkSummary(fileCount: 0, totalBytes: 0);
      }
      var count = 0;
      var bytes = 0;
      await for (final entity in tempDir.list()) {
        if (entity is! File) continue;
        final name = p.basename(entity.path);
        if (_apkFilePattern.firstMatch(name) == null) continue;
        count++;
        bytes += await entity.length();
      }
      return CachedApkSummary(fileCount: count, totalBytes: bytes);
    } catch (_) {
      return const CachedApkSummary(fileCount: 0, totalBytes: 0);
    }
  }

  /// Deletes stale cached installer APKs and partial downloads from the temp
  /// directory and returns the number of deleted files.
  ///
  /// - When [deleteAll] is `true`, all matching APK and `.part` files are
  ///   removed regardless of version or age.
  /// - When [keepVersion] is provided, any APK other than that exact version is
  ///   removed.
  /// - When [currentVersion] is provided, any APK whose version is less than or
  ///   equal to [currentVersion] is removed.
  /// - When [maxAge] is provided, any APK last modified longer than [maxAge]
  ///   ago (relative to [now]) is removed even if its version is newer.
  Future<int> cleanupCachedApks({
    String? keepVersion,
    String? currentVersion,
    Duration? maxAge,
    bool deleteAll = false,
    DateTime? now,
  }) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return 0;
    }
    var deletedCount = 0;
    try {
      final tempDir = await _tempDirectoryProvider();
      if (!await tempDir.exists()) return 0;
      final normalizedKeep =
          keepVersion?.replaceAll(RegExp(r'[^0-9A-Za-z._-]'), '_');
      final checker = AppConfigService(_dio, configUrl: '');
      final referenceNow = now ?? DateTime.now();

      await for (final entity in tempDir.list()) {
        if (entity is! File) continue;
        final name = p.basename(entity.path);
        final match = _apkFilePattern.firstMatch(name);
        if (match == null) continue;

        final fileVersion = match.group(1)!;
        final isPart = match.group(2) != null;
        if (deleteAll || isPart) {
          await entity.delete();
          deletedCount++;
          continue;
        }
        if (normalizedKeep != null && fileVersion != normalizedKeep) {
          await entity.delete();
          deletedCount++;
          continue;
        }
        if (currentVersion != null &&
            !checker.isNewerVersion(fileVersion, currentVersion)) {
          await entity.delete();
          deletedCount++;
          continue;
        }
        if (maxAge != null) {
          final modified = await entity.lastModified();
          if (referenceNow.difference(modified) > maxAge) {
            await entity.delete();
            deletedCount++;
          }
        }
      }
    } catch (_) {
      // Best-effort cache cleanup; never block startup or update flow.
    }
    return deletedCount;
  }

  Future<AppUpdateInstallStatus> downloadAndInstall(
    String url, {
    required String version,
    void Function(double? progress)? onProgress,
  }) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return AppUpdateInstallStatus.unsupportedPlatform;
    }

    final tempDir = await _tempDirectoryProvider();
    final safeVersion = version.replaceAll(RegExp(r'[^0-9A-Za-z._-]'), '_');
    await cleanupCachedApks(keepVersion: safeVersion);
    final apkPath = p.join(tempDir.path, 'claw-media-v$safeVersion.apk');
    final targetFile = File(apkPath);

    // Reuse already-completed APK for this version (e.g. after returning from
    // the "Install unknown apps" permission screen).
    if (!await targetFile.exists() || await targetFile.length() == 0) {
      final tempPath = '$apkPath.part';
      final tempFile = File(tempPath);
      if (await tempFile.exists()) {
        await tempFile.delete();
      }

      await _dio.download(
        url,
        tempPath,
        onReceiveProgress: (received, total) {
          if (onProgress == null) return;
          if (total > 0) {
            onProgress((received / total).clamp(0.0, 1.0));
          } else {
            onProgress(null);
          }
        },
      );

      if (await targetFile.exists()) {
        await targetFile.delete();
      }
      await File(tempPath).rename(apkPath);
    } else {
      onProgress?.call(1.0);
    }

    final result = await _channel.invokeMethod<String>(
      'installApk',
      {'path': apkPath},
    );
    if (result == 'permission_required') {
      return AppUpdateInstallStatus.permissionRequired;
    }
    return AppUpdateInstallStatus.started;
  }
}
