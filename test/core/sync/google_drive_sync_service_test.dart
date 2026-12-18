import 'dart:convert';
import 'dart:io';

import 'package:claw_media/core/storage/app_preferences.dart';
import 'package:claw_media/core/sync/google_drive_sync_service.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeOAuthAdapter implements HttpClientAdapter {
  int tokenCalls = 0;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final uri = options.uri.toString();
    if (uri.contains('/device/code')) {
      return ResponseBody.fromString(
        jsonEncode({
          'device_code': 'dev-code-123',
          'user_code': 'ABCD-EFGH',
          'verification_url': 'https://www.google.com/device',
          'expires_in': 1800,
          'interval': 2,
        }),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    if (uri.contains('/token')) {
      tokenCalls++;
      if (tokenCalls == 1) {
        return ResponseBody.fromString(
          jsonEncode({'error': 'authorization_pending'}),
          428,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      }
      return ResponseBody.fromString(
        jsonEncode({
          'access_token': 'access-xyz',
          'refresh_token': 'refresh-xyz',
          'expires_in': 3600,
          'token_type': 'Bearer',
        }),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    if (uri.contains('/oauth2/v2/userinfo')) {
      return ResponseBody.fromString(
        jsonEncode({'email': 'tv.user@example.com'}),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    return ResponseBody.fromString('{}', 404);
  }
}

void main() {
  late Directory tempDir;
  late AppPreferences prefs;
  late Dio dio;
  late GoogleDriveSyncService service;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('claw_drive_test_');
    prefs = AppPreferences(directoryProvider: () async => tempDir);
    dio = Dio()..httpClientAdapter = _FakeOAuthAdapter();
    service = GoogleDriveSyncService(
      dio,
      prefs,
      defaultDeviceClientId: 'test-client-id',
      defaultDeviceClientSecret: 'test-client-secret',
    );
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('OAuth Device Flow polls pending then persists refresh token and email',
      () async {
    final prompt = await service.startDeviceAuth();
    expect(prompt.userCode, 'ABCD-EFGH');
    expect(prompt.verificationUrl, 'https://www.google.com/device');

    final session = await service.pollDeviceAuthToken(prompt: prompt);
    expect(session.isDeviceFlow, isTrue);
    expect(session.email, 'tv.user@example.com');

    // Fresh service instance should restore session from persisted refresh token.
    final restoredService = GoogleDriveSyncService(
      dio,
      prefs,
      defaultDeviceClientId: 'test-client-id',
    );
    final restored = await restoredService.restoreSession();
    expect(restored, isNotNull);
    expect(restored!.isDeviceFlow, isTrue);
    expect(restored.email, 'tv.user@example.com');
  });
}
