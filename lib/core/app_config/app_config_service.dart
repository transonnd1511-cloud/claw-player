import 'dart:convert';

import 'package:claw_media/core/app_config/app_config_model.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

/// Represents an Android APK build variant available for download.
class AndroidBuildOption {
  const AndroidBuildOption({
    required this.id,
    required this.label,
    required this.description,
    required this.url,
    this.isRecommended = false,
  });

  /// Canonical identifier: `'arm64-v8a'`, `'armeabi-v7a'`, or `'universal'`.
  final String id;
  final String label;
  final String description;
  final String url;
  final bool isRecommended;
}

/// Fetches optional remote app configuration (branding & self-update metadata)
/// and provides version/platform helpers without ever throwing on offline or
/// unconfigured environments.
class AppConfigService {
  AppConfigService(this._dio, {this.configUrl});

  final Dio _dio;
  final String? configUrl;

  /// Fetches and validates [AppConfig] when a config URL is configured via
  /// constructor, `--dart-define=APP_CONFIG_URL`, or `.env`.
  ///
  /// Returns `null` silently when unconfigured, empty, offline, timed out, or
  /// when the payload fails JSON/schema validation.
  Future<AppConfig?> fetchIfConfigured() async {
    final url = _resolveConfigUrl();
    if (url == null) {
      return null;
    }

    try {
      final response = await _dio.get<dynamic>(
        url,
        options: Options(
          headers: const <String, dynamic>{'Cache-Control': 'no-cache'},
        ),
      );
      final statusCode = response.statusCode;
      if (statusCode != null && (statusCode < 200 || statusCode >= 300)) {
        return null;
      }

      dynamic data = response.data;
      if (data is String) {
        data = jsonDecode(data);
      }
      if (data is! Map) {
        return null;
      }

      final jsonMap = data is Map<String, dynamic>
          ? data
          : Map<String, dynamic>.from(data);
      return AppConfig.fromJson(jsonMap);
    } catch (_) {
      return null;
    }
  }

  /// Returns `true` when [latest] has a strictly higher major.minor.patch
  /// semantic version than [current].
  ///
  /// Strips optional `v`/`V` prefix and `+build` (or `-prerelease`) suffixes.
  bool isNewerVersion(String latest, String current) {
    final latestParts = _parseSemver(latest);
    final currentParts = _parseSemver(current);
    if (latestParts == null || currentParts == null) {
      return false;
    }

    for (var i = 0; i < 3; i++) {
      if (latestParts[i] != currentParts[i]) {
        return latestParts[i] > currentParts[i];
      }
    }
    return false;
  }

  /// Returns the list of Android APK build variants available in [info.downloads]
  /// (subset of `'arm64-v8a'`, `'armeabi-v7a'`, and `'universal'`), marking the
  /// best match for [supportedAbis] as `isRecommended`.
  List<AndroidBuildOption> resolveAndroidBuildOptions(
    AppUpdateInfo info, {
    bool isAndroidTv = false,
    List<String> supportedAbis = const <String>[],
  }) {
    String? nonEmpty(String? value) =>
        value != null && value.trim().isNotEmpty ? value : null;

    String? urlForAbi(String abi) {
      if (isAndroidTv) {
        return nonEmpty(info.downloads['androidTv_$abi']) ??
            nonEmpty(info.downloads['android_$abi']);
      }
      return nonEmpty(info.downloads['android_$abi']);
    }

    final arm64Url = urlForAbi('arm64-v8a');
    final arm32Url = urlForAbi('armeabi-v7a');
    final universalUrl = isAndroidTv
        ? (nonEmpty(info.downloads['androidTv']) ??
            nonEmpty(info.downloads['android']))
        : nonEmpty(info.downloads['android']);

    String? recommendedId;
    for (final rawAbi in supportedAbis) {
      final abi = rawAbi.trim();
      if (abi == 'arm64-v8a' && arm64Url != null) {
        recommendedId = 'arm64-v8a';
        break;
      }
      if (abi == 'armeabi-v7a' && arm32Url != null) {
        recommendedId = 'armeabi-v7a';
        break;
      }
    }
    recommendedId ??= universalUrl != null ? 'universal' : null;

    final options = <AndroidBuildOption>[];
    if (arm64Url != null) {
      options.add(
        AndroidBuildOption(
          id: 'arm64-v8a',
          label: '64-bit (arm64-v8a)',
          description: 'Nhẹ hơn, dành cho hầu hết điện thoại & TV Box đời mới',
          url: arm64Url,
          isRecommended: recommendedId == 'arm64-v8a',
        ),
      );
    }
    if (arm32Url != null) {
      options.add(
        AndroidBuildOption(
          id: 'armeabi-v7a',
          label: '32-bit (armeabi-v7a)',
          description: 'Nhẹ hơn, dành cho máy đời cũ hoặc Android TV 32-bit',
          url: arm32Url,
          isRecommended: recommendedId == 'armeabi-v7a',
        ),
      );
    }
    if (universalUrl != null) {
      options.add(
        AndroidBuildOption(
          id: 'universal',
          label: 'Bản đầy đủ (Universal)',
          description: 'Gộp cả 64-bit & 32-bit, tương thích mọi thiết bị',
          url: universalUrl,
          isRecommended: recommendedId == 'universal',
        ),
      );
    }
    return options;
  }

  /// Resolves the download URL for [platform] from [info.downloads].
  ///
  /// On Android (`TargetPlatform.android`), checks [preferredVariant]
  /// (`'arm64-v8a'`, `'armeabi-v7a'`, `'universal'`) when provided, then
  /// ABI-specific keys in [supportedAbis] preference order before falling back
  /// to `'androidTv'` / `'android'` universal APK keys.
  String? resolvePlatformDownloadUrl(
    AppUpdateInfo info,
    TargetPlatform platform, {
    bool isAndroidTv = false,
    List<String> supportedAbis = const <String>[],
    String? preferredVariant,
  }) {
    String? nonEmpty(String? value) =>
        value != null && value.trim().isNotEmpty ? value : null;

    String? firstAbiMatch(String prefix) {
      for (final rawAbi in supportedAbis) {
        final abi = rawAbi.trim();
        if (abi.isEmpty) continue;
        final match = nonEmpty(info.downloads['${prefix}_$abi']);
        if (match != null) {
          return match;
        }
      }
      return null;
    }

    switch (platform) {
      case TargetPlatform.android:
        final variant = preferredVariant?.trim();
        if (variant != null && variant.isNotEmpty) {
          if (variant == 'universal') {
            final universal = isAndroidTv
                ? (nonEmpty(info.downloads['androidTv']) ??
                    nonEmpty(info.downloads['android']))
                : nonEmpty(info.downloads['android']);
            if (universal != null) return universal;
          } else {
            final explicit = isAndroidTv
                ? (nonEmpty(info.downloads['androidTv_$variant']) ??
                    nonEmpty(info.downloads['android_$variant']))
                : nonEmpty(info.downloads['android_$variant']);
            if (explicit != null) return explicit;
          }
        }
        if (isAndroidTv) {
          return firstAbiMatch('androidTv') ??
              nonEmpty(info.downloads['androidTv']) ??
              firstAbiMatch('android') ??
              nonEmpty(info.downloads['android']);
        }
        return firstAbiMatch('android') ?? nonEmpty(info.downloads['android']);
      case TargetPlatform.macOS:
        return nonEmpty(info.downloads['macos']);
      case TargetPlatform.iOS:
        return nonEmpty(info.downloads['ios']);
      case TargetPlatform.fuchsia:
      case TargetPlatform.linux:
      case TargetPlatform.windows:
        return null;
    }
  }

  String? _resolveConfigUrl() {
    if (configUrl != null) {
      final trimmed = configUrl!.trim();
      return trimmed.isEmpty ? null : trimmed;
    }

    const envUrl = String.fromEnvironment('APP_CONFIG_URL');
    if (envUrl.trim().isNotEmpty) {
      return envUrl.trim();
    }

    try {
      if (dotenv.isInitialized) {
        final dotenvUrl = dotenv.env['APP_CONFIG_URL']?.trim();
        if (dotenvUrl != null && dotenvUrl.isNotEmpty) {
          return dotenvUrl;
        }
      }
    } catch (_) {
      return null;
    }

    return null;
  }

  List<int>? _parseSemver(String version) {
    var cleaned = version.trim();
    if (cleaned.startsWith('v') || cleaned.startsWith('V')) {
      cleaned = cleaned.substring(1);
    }

    final plusIndex = cleaned.indexOf('+');
    if (plusIndex != -1) {
      cleaned = cleaned.substring(0, plusIndex);
    }

    final dashIndex = cleaned.indexOf('-');
    if (dashIndex != -1) {
      cleaned = cleaned.substring(0, dashIndex);
    }

    if (cleaned.isEmpty) {
      return null;
    }

    final parts = cleaned.split('.');
    if (parts.length > 3) {
      return null;
    }

    final major = int.tryParse(parts[0]);
    final minor = parts.length > 1 ? int.tryParse(parts[1]) : 0;
    final patch = parts.length > 2 ? int.tryParse(parts[2]) : 0;
    if (major == null || minor == null || patch == null) {
      return null;
    }

    return [major, minor, patch];
  }
}
