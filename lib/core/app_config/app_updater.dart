import 'dart:io';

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
