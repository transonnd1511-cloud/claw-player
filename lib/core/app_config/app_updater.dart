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

  final Dio _dio;
  final Future<Directory> Function() _tempDirectoryProvider;

  static final RegExp _apkFilePattern = RegExp(
    r'^claw-media-v([0-9A-Za-z._-]+)\.apk(\.part)?$',
  );

  /// Deletes stale cached installer APKs and partial downloads from the temp
  /// directory. When [keepVersion] is provided, any APK other than that exact
  /// version is removed. When [currentVersion] is provided, any APK whose
  /// version is less than or equal to [currentVersion] is removed.
  Future<void> cleanupCachedApks({
    String? keepVersion,
    String? currentVersion,
  }) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return;
    }
    try {
      final tempDir = await _tempDirectoryProvider();
      if (!await tempDir.exists()) return;
      final normalizedKeep =
          keepVersion?.replaceAll(RegExp(r'[^0-9A-Za-z._-]'), '_');
      final checker = AppConfigService(_dio, configUrl: '');

      await for (final entity in tempDir.list()) {
        if (entity is! File) continue;
        final name = p.basename(entity.path);
        final match = _apkFilePattern.firstMatch(name);
        if (match == null) continue;

        final fileVersion = match.group(1)!;
        final isPart = match.group(2) != null;
        if (isPart) {
          await entity.delete();
          continue;
        }
        if (normalizedKeep != null && fileVersion != normalizedKeep) {
          await entity.delete();
          continue;
        }
        if (currentVersion != null &&
            !checker.isNewerVersion(fileVersion, currentVersion)) {
          await entity.delete();
        }
      }
    } catch (_) {
      // Best-effort cache cleanup; never block startup or update flow.
    }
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
