import 'dart:convert';

import 'package:claw_media/core/repo_manager/sync_bundle_service.dart';
import 'package:claw_media/core/storage/app_database.dart';
import 'package:claw_media/core/storage/app_preferences.dart';
import 'package:drift/drift.dart';

/// Serializable playback/reading history entry inside a [FullBackupBundle].
class FullBackupHistoryEntry {
  const FullBackupHistoryEntry({
    required this.pluginId,
    required this.itemId,
    required this.type,
    required this.title,
    this.posterUrl,
    this.lastEpisodeOrChapterId,
    this.lastEpisodeOrChapterName,
    this.positionSeconds = 0,
    required this.updatedAt,
  });

  factory FullBackupHistoryEntry.fromRow(HistoryEntry row) {
    return FullBackupHistoryEntry(
      pluginId: row.pluginId,
      itemId: row.itemId,
      type: row.type,
      title: row.title,
      posterUrl: row.posterUrl,
      lastEpisodeOrChapterId: row.lastEpisodeOrChapterId,
      lastEpisodeOrChapterName: row.lastEpisodeOrChapterName,
      positionSeconds: row.positionSeconds,
      updatedAt: row.updatedAt.toUtc(),
    );
  }

  factory FullBackupHistoryEntry.fromJson(Map<String, dynamic> json) {
    return FullBackupHistoryEntry(
      pluginId: (json['pluginId'] ?? '').toString(),
      itemId: (json['itemId'] ?? '').toString(),
      type: (json['type'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      posterUrl: json['posterUrl']?.toString(),
      lastEpisodeOrChapterId: json['lastEpisodeOrChapterId']?.toString(),
      lastEpisodeOrChapterName: json['lastEpisodeOrChapterName']?.toString(),
      positionSeconds: json['positionSeconds'] is int
          ? json['positionSeconds'] as int
          : int.tryParse('${json['positionSeconds']}') ?? 0,
      updatedAt: DateTime.tryParse((json['updatedAt'] ?? '').toString())
              ?.toUtc() ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  }

  final String pluginId;
  final String itemId;
  final String type;
  final String title;
  final String? posterUrl;
  final String? lastEpisodeOrChapterId;
  final String? lastEpisodeOrChapterName;
  final int positionSeconds;
  final DateTime updatedAt;

  Map<String, dynamic> toJson() => {
        'pluginId': pluginId,
        'itemId': itemId,
        'type': type,
        'title': title,
        if (posterUrl != null) 'posterUrl': posterUrl,
        if (lastEpisodeOrChapterId != null)
          'lastEpisodeOrChapterId': lastEpisodeOrChapterId,
        if (lastEpisodeOrChapterName != null)
          'lastEpisodeOrChapterName': lastEpisodeOrChapterName,
        'positionSeconds': positionSeconds,
        'updatedAt': updatedAt.toIso8601String(),
      };
}

/// Serializable favorite entry inside a [FullBackupBundle].
class FullBackupFavoriteEntry {
  const FullBackupFavoriteEntry({
    required this.pluginId,
    required this.itemId,
    required this.type,
    required this.title,
    this.posterUrl,
    required this.addedAt,
  });

  factory FullBackupFavoriteEntry.fromRow(FavoriteEntry row) {
    return FullBackupFavoriteEntry(
      pluginId: row.pluginId,
      itemId: row.itemId,
      type: row.type,
      title: row.title,
      posterUrl: row.posterUrl,
      addedAt: row.addedAt.toUtc(),
    );
  }

  factory FullBackupFavoriteEntry.fromJson(Map<String, dynamic> json) {
    return FullBackupFavoriteEntry(
      pluginId: (json['pluginId'] ?? '').toString(),
      itemId: (json['itemId'] ?? '').toString(),
      type: (json['type'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      posterUrl: json['posterUrl']?.toString(),
      addedAt:
          DateTime.tryParse((json['addedAt'] ?? '').toString())?.toUtc() ??
              DateTime.now().toUtc(),
    );
  }

  final String pluginId;
  final String itemId;
  final String type;
  final String title;
  final String? posterUrl;
  final DateTime addedAt;

  Map<String, dynamic> toJson() => {
        'pluginId': pluginId,
        'itemId': itemId,
        'type': type,
        'title': title,
        if (posterUrl != null) 'posterUrl': posterUrl,
        'addedAt': addedAt.toIso8601String(),
      };
}

/// Complete portable snapshot of repositories, plugin overrides, playback/reading
/// history, favorites, and app preferences.
class FullBackupBundle {
  const FullBackupBundle({
    this.schemaVersion = 1,
    required this.exportedAt,
    required this.syncBundle,
    required this.history,
    required this.favorites,
    required this.preferences,
  });

  factory FullBackupBundle.fromJson(Map<String, dynamic> json) {
    final rawSync = json['syncBundle'] is Map
        ? (json['syncBundle'] as Map)
            .map((k, v) => MapEntry(k.toString(), v))
        : json;
    final rawHistory = json['history'];
    final rawFavorites = json['favorites'];
    final rawPrefs = json['preferences'];

    return FullBackupBundle(
      schemaVersion:
          json['schemaVersion'] is int ? json['schemaVersion'] as int : 1,
      exportedAt:
          DateTime.tryParse((json['exportedAt'] ?? '').toString())?.toUtc() ??
              DateTime.now().toUtc(),
      syncBundle: SyncBundle.fromJson(rawSync),
      history: rawHistory is List
          ? [
              for (final item in rawHistory)
                if (item is Map)
                  FullBackupHistoryEntry.fromJson(
                    item.map((k, v) => MapEntry(k.toString(), v)),
                  ),
            ].where((e) => e.pluginId.isNotEmpty && e.itemId.isNotEmpty).toList()
          : const [],
      favorites: rawFavorites is List
          ? [
              for (final item in rawFavorites)
                if (item is Map)
                  FullBackupFavoriteEntry.fromJson(
                    item.map((k, v) => MapEntry(k.toString(), v)),
                  ),
            ].where((e) => e.pluginId.isNotEmpty && e.itemId.isNotEmpty).toList()
          : const [],
      preferences: rawPrefs is Map
          ? rawPrefs.map((k, v) => MapEntry(k.toString(), v))
          : const {},
    );
  }

  final int schemaVersion;
  final DateTime exportedAt;
  final SyncBundle syncBundle;
  final List<FullBackupHistoryEntry> history;
  final List<FullBackupFavoriteEntry> favorites;
  final Map<String, dynamic> preferences;

  Map<String, dynamic> toJson() => {
        'schemaVersion': schemaVersion,
        'exportedAt': exportedAt.toUtc().toIso8601String(),
        'syncBundle': syncBundle.toJson(),
        'history': [for (final h in history) h.toJson()],
        'favorites': [for (final f in favorites) f.toJson()],
        'preferences': preferences,
      };
}

/// Summary returned after restoring a [FullBackupBundle].
class FullBackupImportResult {
  const FullBackupImportResult({
    required this.syncResult,
    required this.restoredHistory,
    required this.restoredFavorites,
  });

  final SyncImportResult syncResult;
  final int restoredHistory;
  final int restoredFavorites;
}

/// Exports and restores complete app data backups as JSON.
class FullBackupService {
  FullBackupService(this._db, this._syncBundleService, this._preferences);

  final AppDatabase _db;
  final SyncBundleService _syncBundleService;
  final AppPreferences _preferences;

  Future<FullBackupBundle> exportBundle() async {
    final syncBundle = await _syncBundleService.exportBundle();
    final historyRows = await _db.getHistory();
    final favoriteRows = await _db.getFavorites();
    final prefs = await _preferences.exportSettingsMap();

    return FullBackupBundle(
      exportedAt: DateTime.now().toUtc(),
      syncBundle: syncBundle,
      history: [for (final r in historyRows) FullBackupHistoryEntry.fromRow(r)],
      favorites: [
        for (final f in favoriteRows) FullBackupFavoriteEntry.fromRow(f),
      ],
      preferences: prefs,
    );
  }

  String encodeBundle(FullBackupBundle bundle) =>
      const JsonEncoder.withIndent('  ').convert(bundle.toJson());

  FullBackupBundle decodeBundle(String rawJson) {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map) {
      throw const FormatException('File sao lưu không hợp lệ.');
    }
    return FullBackupBundle.fromJson(
      decoded.map((k, v) => MapEntry(k.toString(), v)),
    );
  }

  Future<FullBackupImportResult> importBundle(
    FullBackupBundle bundle, {
    bool merge = true,
  }) async {
    final syncResult = await _syncBundleService.importBundle(bundle.syncBundle);

    var restoredHistory = 0;
    var restoredFavorites = 0;

    await _db.transaction(() async {
      if (!merge) {
        await _db.delete(_db.historyEntries).go();
        await _db.delete(_db.favoriteEntries).go();
      }

      for (final entry in bundle.history) {
        if (merge) {
          final existing = await (_db.select(_db.historyEntries)
                ..where(
                  (t) =>
                      t.pluginId.equals(entry.pluginId) &
                      t.itemId.equals(entry.itemId),
                ))
              .getSingleOrNull();
          if (existing != null &&
              existing.updatedAt.toUtc().isAfter(entry.updatedAt)) {
            continue;
          }
        }
        await _db.upsertHistory(
          pluginId: entry.pluginId,
          itemId: entry.itemId,
          type: entry.type,
          title: entry.title,
          posterUrl: entry.posterUrl,
          lastEpisodeOrChapterId: entry.lastEpisodeOrChapterId,
          lastEpisodeOrChapterName: entry.lastEpisodeOrChapterName,
          positionSeconds: entry.positionSeconds,
          updatedAt: entry.updatedAt.toLocal(),
        );
        restoredHistory++;
      }

      for (final fav in bundle.favorites) {
        await _db.into(_db.favoriteEntries).insertOnConflictUpdate(
              FavoriteEntriesCompanion(
                pluginId: Value(fav.pluginId),
                itemId: Value(fav.itemId),
                type: Value(fav.type),
                title: Value(fav.title),
                posterUrl: Value(fav.posterUrl),
                addedAt: Value(fav.addedAt.toLocal()),
              ),
            );
        restoredFavorites++;
      }
    });

    if (bundle.preferences.isNotEmpty) {
      await _preferences.importSettingsMap(bundle.preferences, merge: merge);
    }

    return FullBackupImportResult(
      syncResult: syncResult,
      restoredHistory: restoredHistory,
      restoredFavorites: restoredFavorites,
    );
  }
}
