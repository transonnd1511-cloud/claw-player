import 'dart:convert';
import 'dart:io';

import 'package:claw_media/core/downloads/offline_download_service.dart';
import 'package:claw_media/core/plugin_engine/plugin_repository.dart';
import 'package:claw_media/core/repo_manager/repo_manager_service.dart';
import 'package:claw_media/core/plugin_engine/js_plugin_runtime.dart';
import 'package:claw_media/core/storage/app_database.dart';
import 'package:claw_media/shared/models/media_models.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeAudioDownloadAdapter implements HttpClientAdapter {
  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody.fromBytes(
      utf8.encode('fake-mp3-audio-bytes'),
      200,
      headers: {
        Headers.contentLengthHeader: ['20'],
      },
    );
  }
}

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late OfflineDownloadService service;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('claw_offline_test_');
    db = AppDatabase(NativeDatabase.memory());
    final dio = Dio()..httpClientAdapter = _FakeAudioDownloadAdapter();
    final repoManager = RepoManagerService(db, dio);
    final pluginRepo = PluginRepository(repoManager, JsPluginRuntime(dio: dio));
    service = OfflineDownloadService(
      dio,
      pluginRepo,
      directoryProvider: () async => tempDir,
    );
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('downloads, persists, and deletes offline audiobook episode', () async {
    final item = await service.downloadEpisode(
      pluginId: 'radiosach',
      itemId: '/sach/test.html',
      title: 'Sách Test',
      episodeId: 'ep-1',
      episodeName: 'Phần 1',
      mediaType: 'audiobook',
      directStream: const StreamSource(
        url: 'https://cdn.example.com/audio/part1.mp3',
        quality: 'MP3',
      ),
    );

    expect(File(item.localPath).existsSync(), isTrue);
    expect(item.localPath.endsWith('.mp3'), isTrue);
    expect(item.sizeBytes, 20);

    final fetched = service.getDownloadedEpisode(
      'radiosach',
      '/sach/test.html',
      'ep-1',
    );
    expect(fetched, isNotNull);
    expect(fetched!.episodeName, 'Phần 1');

    await service.deleteDownload('radiosach', '/sach/test.html', 'ep-1');
    expect(File(item.localPath).existsSync(), isFalse);
    expect(
      service.getDownloadedEpisode('radiosach', '/sach/test.html', 'ep-1'),
      isNull,
    );
  });
}
