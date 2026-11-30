import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

part 'app_database.g.dart';

class Repositories extends Table {
  TextColumn get url => text()();
  TextColumn get repoId => text()();
  TextColumn get repoName => text()();
  TextColumn get author => text().nullable()();
  TextColumn get etag => text().nullable()();
  BoolColumn get enabled => boolean().withDefault(const Constant(true))();
  DateTimeColumn get lastSyncedAt => dateTime().nullable()();
  TextColumn get rawManifestJson => text()();

  @override
  Set<Column<Object>> get primaryKey => {url};
}

class PluginsCache extends Table {
  TextColumn get repoUrl => text()();
  TextColumn get pluginId => text()();
  TextColumn get name => text()();
  TextColumn get type => text()();
  TextColumn get format => text()();
  TextColumn get version => text()();
  TextColumn get iconUrl => text().nullable()();
  TextColumn get entryUrl => text()();
  TextColumn get scriptPayload => text()();
  TextColumn get defaultConfigJson => text()();
  TextColumn get overrideConfigJson => text().nullable()();
  BoolColumn get enabled => boolean().withDefault(const Constant(true))();

  @override
  Set<Column<Object>> get primaryKey => {repoUrl, pluginId};
}

class HistoryEntries extends Table {
  TextColumn get pluginId => text()();
  TextColumn get itemId => text()();
  TextColumn get type => text()();
  TextColumn get title => text()();
  TextColumn get posterUrl => text().nullable()();
  TextColumn get lastEpisodeOrChapterId => text().nullable()();
  TextColumn get lastEpisodeOrChapterName => text().nullable()();
  IntColumn get positionSeconds => integer().withDefault(const Constant(0))();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {pluginId, itemId};
}

class FavoriteEntries extends Table {
  TextColumn get pluginId => text()();
  TextColumn get itemId => text()();
  TextColumn get type => text()();
  TextColumn get title => text()();
  TextColumn get posterUrl => text().nullable()();
  DateTimeColumn get addedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {pluginId, itemId};
}

@DriftDatabase(
  tables: [
    Repositories,
    PluginsCache,
    HistoryEntries,
    FavoriteEntries,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  factory AppDatabase.open() {
    return AppDatabase(
      LazyDatabase(() async {
        final dir = await getApplicationDocumentsDirectory();
        final file = File(p.join(dir.path, 'claw_media.sqlite'));
        return NativeDatabase.createInBackground(file);
      }),
    );
  }

  @override
  int get schemaVersion => 1;

  /// Inserts or updates a playback/reading history entry keyed by
  /// `(pluginId, itemId)`.
  Future<void> upsertHistory({
    required String pluginId,
    required String itemId,
    required String type,
    required String title,
    String? posterUrl,
    String? lastEpisodeOrChapterId,
    String? lastEpisodeOrChapterName,
    int positionSeconds = 0,
    DateTime? updatedAt,
  }) {
    return into(historyEntries).insertOnConflictUpdate(
      HistoryEntriesCompanion(
        pluginId: Value(pluginId),
        itemId: Value(itemId),
        type: Value(type),
        title: Value(title),
        posterUrl: Value(posterUrl),
        lastEpisodeOrChapterId: Value(lastEpisodeOrChapterId),
        lastEpisodeOrChapterName: Value(lastEpisodeOrChapterName),
        positionSeconds: Value(positionSeconds),
        updatedAt: Value(updatedAt ?? DateTime.now()),
      ),
    );
  }

  /// Returns history entries ordered from most recently updated to oldest.
  Future<List<HistoryEntry>> getHistory({String? type, int? limit}) {
    final query = select(historyEntries)
      ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]);
    if (type != null) {
      query.where((t) => t.type.equals(type));
    }
    if (limit != null) {
      query.limit(limit);
    }
    return query.get();
  }

  /// Toggles a favorite item keyed by `(pluginId, itemId)` and returns the new
  /// favorite state (`true` if added, `false` if removed).
  Future<bool> toggleFavorite({
    required String pluginId,
    required String itemId,
    required String type,
    required String title,
    String? posterUrl,
    DateTime? addedAt,
  }) {
    return transaction(() async {
      final existing = await (select(favoriteEntries)
            ..where(
              (t) => t.pluginId.equals(pluginId) & t.itemId.equals(itemId),
            ))
          .getSingleOrNull();

      if (existing != null) {
        await (delete(favoriteEntries)
              ..where(
                (t) => t.pluginId.equals(pluginId) & t.itemId.equals(itemId),
              ))
            .go();
        return false;
      }

      await into(favoriteEntries).insert(
        FavoriteEntriesCompanion(
          pluginId: Value(pluginId),
          itemId: Value(itemId),
          type: Value(type),
          title: Value(title),
          posterUrl: Value(posterUrl),
          addedAt: Value(addedAt ?? DateTime.now()),
        ),
      );
      return true;
    });
  }

  /// Returns `true` if `(pluginId, itemId)` is saved in favorites.
  Future<bool> isFavorite(String pluginId, String itemId) async {
    final row = await (select(favoriteEntries)
          ..where(
            (t) => t.pluginId.equals(pluginId) & t.itemId.equals(itemId),
          ))
        .getSingleOrNull();
    return row != null;
  }

  /// Returns favorite entries ordered from most recently added to oldest.
  Future<List<FavoriteEntry>> getFavorites({String? type}) {
    final query = select(favoriteEntries)
      ..orderBy([(t) => OrderingTerm.desc(t.addedAt)]);
    if (type != null) {
      query.where((t) => t.type.equals(type));
    }
    return query.get();
  }
}
