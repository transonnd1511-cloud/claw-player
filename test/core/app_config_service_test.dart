import 'dart:convert';
import 'dart:io';

import 'package:claw_media/core/app_config/app_config_model.dart';
import 'package:claw_media/core/app_config/app_config_service.dart';
import 'package:claw_media/core/app_config/app_updater.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _MockHandler = Future<ResponseBody> Function(RequestOptions options);

class _MockHttpClientAdapter implements HttpClientAdapter {
  _MockHttpClientAdapter(this._handler);

  final _MockHandler _handler;
  int requestCount = 0;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    requestCount++;
    return _handler(options);
  }
}

ResponseBody _jsonResponse(Object body, {int statusCode = 200}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

void main() {
  group('AppConfigService.isNewerVersion', () {
    late AppConfigService service;

    setUp(() {
      service = AppConfigService(Dio());
    });

    test('compares standard semver strings', () {
      expect(service.isNewerVersion('1.2.0', '1.0.0'), isTrue);
      expect(service.isNewerVersion('1.2.1', '1.2.0'), isTrue);
      expect(service.isNewerVersion('2.0.0', '1.9.9'), isTrue);
      expect(service.isNewerVersion('1.2.0', '1.2.0'), isFalse);
      expect(service.isNewerVersion('1.0.0', '1.2.0'), isFalse);
      expect(service.isNewerVersion('1.1.9', '1.2.0'), isFalse);
    });

    test('strips v prefix and +build suffix before comparing', () {
      expect(service.isNewerVersion('v1.2.0', '1.1.9'), isTrue);
      expect(service.isNewerVersion('v1.2.0+10', '1.2.0+5'), isFalse);
      expect(service.isNewerVersion('1.2.0+5', 'v1.2.0'), isFalse);
      expect(service.isNewerVersion('v1.3.0+1', '1.2.9+99'), isTrue);
    });

    test('returns false safely on malformed versions', () {
      expect(service.isNewerVersion('', '1.0.0'), isFalse);
      expect(service.isNewerVersion('invalid', '1.0.0'), isFalse);
      expect(service.isNewerVersion('1.2.0', 'invalid'), isFalse);
    });
  });

  group('AppConfigService.resolvePlatformDownloadUrl', () {
    late AppConfigService service;

    setUp(() {
      service = AppConfigService(Dio());
    });

    const fullInfo = AppUpdateInfo(
      latestVersion: '1.2.0',
      minSupportedVersion: '1.0.0',
      downloads: {
        'android': 'https://example.com/app.apk',
        'androidTv': 'https://example.com/app-tv.apk',
        'macos': 'https://example.com/app.dmg',
        'ios': 'https://apps.apple.com/app/id1',
      },
    );

    test('maps android, androidTv, macOS, and iOS keys', () {
      expect(
        service.resolvePlatformDownloadUrl(fullInfo, TargetPlatform.android),
        'https://example.com/app.apk',
      );
      expect(
        service.resolvePlatformDownloadUrl(
          fullInfo,
          TargetPlatform.android,
          isAndroidTv: true,
        ),
        'https://example.com/app-tv.apk',
      );
      expect(
        service.resolvePlatformDownloadUrl(fullInfo, TargetPlatform.macOS),
        'https://example.com/app.dmg',
      );
      expect(
        service.resolvePlatformDownloadUrl(fullInfo, TargetPlatform.iOS),
        'https://apps.apple.com/app/id1',
      );
    });

    test('falls back from androidTv to android when androidTv is absent', () {
      const mobileOnlyInfo = AppUpdateInfo(
        latestVersion: '1.2.0',
        minSupportedVersion: '1.0.0',
        downloads: {
          'android': 'https://example.com/app.apk',
        },
      );

      expect(
        service.resolvePlatformDownloadUrl(
          mobileOnlyInfo,
          TargetPlatform.android,
          isAndroidTv: true,
        ),
        'https://example.com/app.apk',
      );
    });

    test('returns null when platform URL is missing or unsupported', () {
      const emptyInfo = AppUpdateInfo(
        latestVersion: '1.2.0',
        minSupportedVersion: '1.0.0',
      );

      expect(
        service.resolvePlatformDownloadUrl(emptyInfo, TargetPlatform.android),
        isNull,
      );
      expect(
        service.resolvePlatformDownloadUrl(fullInfo, TargetPlatform.linux),
        isNull,
      );
    });

    test('prefers ABI-specific android/androidTv URLs and falls back to universal', () {
      const abiInfo = AppUpdateInfo(
        latestVersion: '1.2.0',
        minSupportedVersion: '1.0.0',
        downloads: {
          'android': 'https://example.com/app-universal.apk',
          'android_arm64-v8a': 'https://example.com/app-arm64.apk',
          'android_armeabi-v7a': 'https://example.com/app-v7a.apk',
          'androidTv': 'https://example.com/app-tv-universal.apk',
          'androidTv_armeabi-v7a': 'https://example.com/app-tv-v7a.apk',
        },
      );

      expect(
        service.resolvePlatformDownloadUrl(
          abiInfo,
          TargetPlatform.android,
          supportedAbis: const ['arm64-v8a', 'armeabi-v7a'],
        ),
        'https://example.com/app-arm64.apk',
      );
      expect(
        service.resolvePlatformDownloadUrl(
          abiInfo,
          TargetPlatform.android,
          supportedAbis: const ['armeabi-v7a'],
        ),
        'https://example.com/app-v7a.apk',
      );
      expect(
        service.resolvePlatformDownloadUrl(
          abiInfo,
          TargetPlatform.android,
          supportedAbis: const ['x86_64'],
        ),
        'https://example.com/app-universal.apk',
      );
      expect(
        service.resolvePlatformDownloadUrl(
          abiInfo,
          TargetPlatform.android,
          isAndroidTv: true,
          supportedAbis: const ['armeabi-v7a'],
        ),
        'https://example.com/app-tv-v7a.apk',
      );
      expect(
        service.resolvePlatformDownloadUrl(
          abiInfo,
          TargetPlatform.android,
          isAndroidTv: true,
          supportedAbis: const ['arm64-v8a'],
        ),
        'https://example.com/app-tv-universal.apk',
      );
    });
  });

  group('AppConfigService.fetchIfConfigured', () {
    test('fetches and parses AppConfig when configUrl is valid', () async {
      final dio = Dio();
      final adapter = _MockHttpClientAdapter((options) async {
        expect(options.uri.toString(), 'https://example.com/config.json');
        return _jsonResponse({
          'schemaVersion': 1,
          'branding': {
            'appName': 'Claw Media',
            'logoUrl': 'https://example.com/logo.png',
            'accentColor': '#E50914',
          },
          'appUpdate': {
            'latestVersion': '1.2.0',
            'minSupportedVersion': '1.0.0',
            'changelog': 'Bug fixes',
            'downloads': {
              'android': 'https://example.com/app.apk',
              'androidTv': 'https://example.com/app-tv.apk',
            },
          },
        });
      });
      dio.httpClientAdapter = adapter;

      final service = AppConfigService(
        dio,
        configUrl: 'https://example.com/config.json',
      );

      final config = await service.fetchIfConfigured();
      expect(adapter.requestCount, 1);
      expect(config, isNotNull);
      expect(config!.schemaVersion, 1);
      expect(config.branding?.appName, 'Claw Media');
      expect(config.appUpdate?.latestVersion, '1.2.0');
      expect(
        config.appUpdate?.downloads['androidTv'],
        'https://example.com/app-tv.apk',
      );
    });

    test('parses plain-text JSON body when server omits JSON content-type', () async {
      final dio = Dio();
      dio.httpClientAdapter = _MockHttpClientAdapter((_) async {
        return ResponseBody.fromString(
          jsonEncode({'schemaVersion': 1}),
          200,
        );
      });

      final service = AppConfigService(
        dio,
        configUrl: 'https://example.com/config.json',
      );

      final config = await service.fetchIfConfigured();
      expect(config, isNotNull);
      expect(config!.schemaVersion, 1);
    });

    test('returns null silently on empty URL without making HTTP calls', () async {
      final dio = Dio();
      final adapter = _MockHttpClientAdapter((_) async {
        throw StateError('Should not perform HTTP request');
      });
      dio.httpClientAdapter = adapter;

      final emptyService = AppConfigService(dio, configUrl: '');
      final blankService = AppConfigService(dio, configUrl: '   ');

      expect(await emptyService.fetchIfConfigured(), isNull);
      expect(await blankService.fetchIfConfigured(), isNull);
      expect(adapter.requestCount, 0);
    });

    test('returns null safely when configUrl is omitted and dotenv is uninitialized', () async {
      final dio = Dio();
      final adapter = _MockHttpClientAdapter((_) async {
        throw StateError('Should not perform HTTP request');
      });
      dio.httpClientAdapter = adapter;

      final service = AppConfigService(dio);
      expect(await service.fetchIfConfigured(), isNull);
      expect(adapter.requestCount, 0);
    });

    test('reads APP_CONFIG_URL from dotenv when initialized and configUrl omitted', () async {
      dotenv.testLoad(
        fileInput: 'APP_CONFIG_URL=https://example.com/dotenv-config.json',
      );
      addTearDown(dotenv.clean);

      final dio = Dio();
      final adapter = _MockHttpClientAdapter((options) async {
        expect(
          options.uri.toString(),
          'https://example.com/dotenv-config.json',
        );
        return _jsonResponse({'schemaVersion': 1});
      });
      dio.httpClientAdapter = adapter;

      final service = AppConfigService(dio);
      final config = await service.fetchIfConfigured();

      expect(adapter.requestCount, 1);
      expect(config, isNotNull);
      expect(config!.schemaVersion, 1);
    });

    test('returns null silently on 404 HTTP response', () async {
      final dio = Dio();
      dio.httpClientAdapter = _MockHttpClientAdapter((_) async {
        return _jsonResponse({'error': 'not found'}, statusCode: 404);
      });

      final service = AppConfigService(
        dio,
        configUrl: 'https://example.com/missing.json',
      );

      expect(await service.fetchIfConfigured(), isNull);
    });

    test('returns null silently on network error or timeout', () async {
      final dio = Dio();
      dio.httpClientAdapter = _MockHttpClientAdapter((options) async {
        throw DioException.connectionTimeout(
          timeout: const Duration(seconds: 5),
          requestOptions: options,
        );
      });

      final service = AppConfigService(
        dio,
        configUrl: 'https://example.com/timeout.json',
      );

      expect(await service.fetchIfConfigured(), isNull);
    });

    test('returns null silently on malformed JSON or invalid AppConfig schema', () async {
      final dio = Dio();
      dio.httpClientAdapter = _MockHttpClientAdapter((_) async {
        return ResponseBody.fromString('{not valid json', 200);
      });
      final badJsonService = AppConfigService(
        dio,
        configUrl: 'https://example.com/bad-json.json',
      );
      expect(await badJsonService.fetchIfConfigured(), isNull);

      dio.httpClientAdapter = _MockHttpClientAdapter((_) async {
        return _jsonResponse({'schemaVersion': 99});
      });
      final badSchemaService = AppConfigService(
        dio,
        configUrl: 'https://example.com/bad-schema.json',
      );
      expect(await badSchemaService.fetchIfConfigured(), isNull);
    });
  });

  group('AppUpdater.downloadAndInstall', () {
    test('reuses cached APK without re-downloading after permission_required', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      final tempDir = await Directory.systemTemp.createTemp('claw_updater_test_');
      addTearDown(() => tempDir.delete(recursive: true));

      var downloadCount = 0;
      final dio = Dio();
      dio.httpClientAdapter = _MockHttpClientAdapter((_) async {
        downloadCount++;
        return ResponseBody.fromString('fake-apk-bytes', 200);
      });

      var installCount = 0;
      const channel = MethodChannel('com.clawmedia.claw_media/app_updater');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'installApk') {
          installCount++;
          return installCount == 1 ? 'permission_required' : 'started';
        }
        return null;
      });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );

      final updater = AppUpdater(
        dio,
        tempDirectoryProvider: () async => tempDir,
      );

      final first = await updater.downloadAndInstall(
        'https://example.com/claw-media-v1.0.3.apk',
        version: '1.0.3',
      );
      expect(first, AppUpdateInstallStatus.permissionRequired);
      expect(downloadCount, 1);
      expect(installCount, 1);

      final second = await updater.downloadAndInstall(
        'https://example.com/claw-media-v1.0.3.apk',
        version: '1.0.3',
      );
      expect(second, AppUpdateInstallStatus.started);
      expect(downloadCount, 1);
      expect(installCount, 2);
    });

    test('cleanupCachedApks removes installed/older APKs and .part files while keeping newer ones', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      final tempDir = await Directory.systemTemp.createTemp('claw_cleanup_test_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final oldApk = File('${tempDir.path}/claw-media-v1.0.7.apk')
        ..writeAsStringSync('old');
      final currentApk = File('${tempDir.path}/claw-media-v1.0.8.apk')
        ..writeAsStringSync('current');
      final partFile = File('${tempDir.path}/claw-media-v1.0.9.apk.part')
        ..writeAsStringSync('partial');
      final newerApk = File('${tempDir.path}/claw-media-v1.0.9.apk')
        ..writeAsStringSync('newer');
      final unrelatedFile = File('${tempDir.path}/other.txt')
        ..writeAsStringSync('keep');

      final updater = AppUpdater(
        Dio(),
        tempDirectoryProvider: () async => tempDir,
      );

      await updater.cleanupCachedApks(currentVersion: '1.0.8');

      expect(await oldApk.exists(), isFalse);
      expect(await currentApk.exists(), isFalse);
      expect(await partFile.exists(), isFalse);
      expect(await newerApk.exists(), isTrue);
      expect(await unrelatedFile.exists(), isTrue);
    });

    test('cleanupCachedApks removes stale uninstalled APKs past maxAge and deleteAll clears everything', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      final tempDir = await Directory.systemTemp.createTemp('claw_stale_apk_test_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final now = DateTime(2026, 12, 17, 16, 0);
      final staleNewerApk = File('${tempDir.path}/claw-media-v1.0.9.apk')
        ..writeAsStringSync('stale-bytes');
      await staleNewerApk.setLastModified(now.subtract(const Duration(hours: 25)));

      final freshNewerApk = File('${tempDir.path}/claw-media-v1.0.10.apk')
        ..writeAsStringSync('fresh-bytes');
      await freshNewerApk.setLastModified(now.subtract(const Duration(hours: 2)));

      final updater = AppUpdater(
        Dio(),
        tempDirectoryProvider: () async => tempDir,
      );

      final summaryBefore = await updater.getCachedApkSummary();
      expect(summaryBefore.fileCount, 2);
      expect(summaryBefore.totalBytes, 'stale-bytes'.length + 'fresh-bytes'.length);

      final deletedStale = await updater.cleanupCachedApks(
        currentVersion: '1.0.8',
        maxAge: const Duration(hours: 24),
        now: now,
      );
      expect(deletedStale, 1);
      expect(await staleNewerApk.exists(), isFalse);
      expect(await freshNewerApk.exists(), isTrue);

      final deletedAll = await updater.cleanupCachedApks(deleteAll: true);
      expect(deletedAll, 1);
      expect(await freshNewerApk.exists(), isFalse);

      final summaryAfter = await updater.getCachedApkSummary();
      expect(summaryAfter.isEmpty, isTrue);
    });
  });
}
