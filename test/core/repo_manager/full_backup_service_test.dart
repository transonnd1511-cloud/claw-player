import 'dart:io';

import 'package:claw_media/core/repo_manager/full_backup_service.dart';
import 'package:claw_media/core/repo_manager/repo_manager_service.dart';
import 'package:claw_media/core/repo_manager/sync_bundle_service.dart';
import 'package:claw_media/core/storage/app_database.dart';
import 'package:claw_media/core/storage/app_preferences.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late Directory tempDir;
  late AppPreferences prefs;
  late FullBackupService backupService;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    tempDir = await Directory.systemTemp.createTemp('claw_backup_test_');
    prefs = AppPreferences(directoryProvider: () async => tempDir);
    final dio = Dio();
    final repoManager = RepoManagerService(db, dio);
    final syncService = SyncBundleService(db, repoManager, dio);
    backupService = FullBackupService(db, syncService, prefs);
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('exports and restores history, favorites, and preferences', () async {
    await db.upsertHistory(
      pluginId: 'p1',
      itemId: 'm1',
      type: 'movie',
      title: 'Movie One',
      lastEpisodeOrChapterId: 'ep1',
      lastEpisodeOrChapterName: 'Ep 1',
      positionSeconds: 120,
      updatedAt: DateTime.utc(2026, 12, 18, 9, 0),
    );
    await db.toggleFavorite(
      pluginId: 'p1',
      itemId: 'm1',
      type: 'movie',
      title: 'Movie One',
    );
    await prefs.writeBoolSetting(
      AppPreferences.keyPlayerBackgroundAudio,
      false,
    );

    final bundle = await backupService.exportBundle();
    final encoded = backupService.encodeBundle(bundle);
    final decoded = backupService.decodeBundle(encoded);

    expect(decoded.history, hasLength(1));
    expect(decoded.favorites, hasLength(1));
    expect(
      decoded.preferences[AppPreferences.keyPlayerBackgroundAudio],
      isFalse,
    );

    // Clear DB and restore into fresh state.
    await db.delete(db.historyEntries).go();
    await db.delete(db.favoriteEntries).go();
    await prefs.writeBoolSetting(AppPreferences.keyPlayerBackgroundAudio, true);

    final result = await backupService.importBundle(decoded, merge: true);
    expect(result.restoredHistory, 1);
    expect(result.restoredFavorites, 1);

    final restoredHistory = await db.getHistory();
    expect(restoredHistory, hasLength(1));
    expect(restoredHistory.first.positionSeconds, 120);

    final restoredFavs = await db.getFavorites();
    expect(restoredFavs, hasLength(1));
    expect(restoredFavs.first.title, 'Movie One');

    expect(
      await prefs.readBoolSetting(AppPreferences.keyPlayerBackgroundAudio),
      isFalse,
    );
  });

  test('merge keeps newer local history entry', () async {
    await db.upsertHistory(
      pluginId: 'p1',
      itemId: 'm1',
      type: 'movie',
      title: 'Movie One',
      positionSeconds: 500,
      updatedAt: DateTime.utc(2026, 12, 18, 12, 0),
    );

    final olderBundle = FullBackupBundle(
      exportedAt: DateTime.utc(2026, 12, 18, 8, 0),
      syncBundle: const SyncBundle(repos: [], pluginConfigs: []),
      history: [
        FullBackupHistoryEntry(
          pluginId: 'p1',
          itemId: 'm1',
          type: 'movie',
          title: 'Movie One',
          positionSeconds: 100,
          updatedAt: DateTime.utc(2026, 12, 18, 8, 0),
        ),
      ],
      favorites: const [],
      preferences: const {},
    );

    final result = await backupService.importBundle(olderBundle, merge: true);
    expect(result.restoredHistory, 0);

    final history = await db.getHistory();
    expect(history.first.positionSeconds, 500);
  });
}
