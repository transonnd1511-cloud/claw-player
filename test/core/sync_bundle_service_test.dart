import 'package:claw_media/core/repo_manager/repo_manager_service.dart';
import 'package:claw_media/core/repo_manager/sync_bundle_service.dart';
import 'package:claw_media/core/storage/app_database.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('encodeQrPayload and decodeQrPayload round-trip SyncBundle cleanly', () {
    const bundle = SyncBundle(
      repos: [
        SyncRepoEntry(
          url: 'https://example.com/source_repo.json',
          isEnabled: true,
        ),
      ],
      pluginConfigs: [
        SyncPluginEntry(
          repoUrl: 'https://example.com/source_repo.json',
          pluginId: 'gavangtv-sports',
          isEnabled: false,
          overrideConfig: {'baseUrl': 'https://gavangz.pro'},
        ),
      ],
    );

    final qr = SyncBundleService.encodeQrPayload(bundle);
    expect(qr.startsWith(SyncBundleService.qrUriPrefix), isTrue);

    final decoded = SyncBundleService.decodeQrPayload(qr);
    expect(decoded.repos, hasLength(1));
    expect(decoded.repos.first.url, 'https://example.com/source_repo.json');
    expect(decoded.pluginConfigs, hasLength(1));
    expect(decoded.pluginConfigs.first.pluginId, 'gavangtv-sports');
    expect(decoded.pluginConfigs.first.isEnabled, isFalse);
    expect(
      decoded.pluginConfigs.first.overrideConfig,
      {'baseUrl': 'https://gavangz.pro'},
    );
  });

  test('isLanSyncUrl recognizes LAN receiver URLs', () {
    expect(
      SyncBundleService.isLanSyncUrl('http://192.168.1.25:45678/sync?token=abc123'),
      isTrue,
    );
    expect(
      SyncBundleService.isLanSyncUrl('clawmedia://sync?d=abc'),
      isFalse,
    );
  });

  test('exportBundle exports repos and customized plugin overrides from DB', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final dio = Dio();
    final repoManager = RepoManagerService(db, dio);
    final syncService = SyncBundleService(db, repoManager, dio);

    await db.into(db.repositories).insert(
          RepositoriesCompanion.insert(
            url: 'https://example.com/repo.json',
            repoId: 'r1',
            repoName: 'Repo 1',
            rawManifestJson:
                '{"schemaVersion":1,"repoId":"r1","repoName":"Repo 1","plugins":[]}',
          ),
        );
    await db.into(db.pluginsCache).insert(
          PluginsCacheCompanion.insert(
            repoUrl: 'https://example.com/repo.json',
            pluginId: 'p1',
            name: 'Plugin 1',
            type: 'movie',
            format: 'js',
            version: '1.0.0',
            entryUrl: 'https://example.com/p1.js',
            scriptPayload: 'module.exports = {};',
            defaultConfigJson: '{"baseUrl":"https://old.com"}',
          ),
        );
    await repoManager.saveConfigOverride(
      'https://example.com/repo.json',
      'p1',
      {'baseUrl': 'https://new.com'},
    );

    final exported = await syncService.exportBundle();
    expect(exported.repos, hasLength(1));
    expect(exported.pluginConfigs, hasLength(1));
    expect(
      exported.pluginConfigs.first.overrideConfig,
      {'baseUrl': 'https://new.com'},
    );
  });

  test('selective exportBundle and importBundle filter repos and plugin configs',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final dio = Dio();
    final repoManager = RepoManagerService(db, dio);
    final syncService = SyncBundleService(db, repoManager, dio);

    await db.into(db.repositories).insert(
          RepositoriesCompanion.insert(
            url: 'https://example.com/repo1.json',
            repoId: 'r1',
            repoName: 'Repo 1',
            rawManifestJson:
                '{"schemaVersion":1,"repoId":"r1","repoName":"Repo 1","plugins":[]}',
          ),
        );
    await db.into(db.repositories).insert(
          RepositoriesCompanion.insert(
            url: 'https://example.com/repo2.json',
            repoId: 'r2',
            repoName: 'Repo 2',
            rawManifestJson:
                '{"schemaVersion":1,"repoId":"r2","repoName":"Repo 2","plugins":[]}',
          ),
        );
    await db.into(db.pluginsCache).insert(
          PluginsCacheCompanion.insert(
            repoUrl: 'https://example.com/repo1.json',
            pluginId: 'p1',
            name: 'Plugin 1',
            type: 'movie',
            format: 'js',
            version: '1.0.0',
            entryUrl: 'https://example.com/p1.js',
            scriptPayload: 'module.exports = {};',
            defaultConfigJson: '{"baseUrl":"https://old1.com"}',
          ),
        );
    await db.into(db.pluginsCache).insert(
          PluginsCacheCompanion.insert(
            repoUrl: 'https://example.com/repo2.json',
            pluginId: 'p2',
            name: 'Plugin 2',
            type: 'movie',
            format: 'js',
            version: '1.0.0',
            entryUrl: 'https://example.com/p2.js',
            scriptPayload: 'module.exports = {};',
            defaultConfigJson: '{"baseUrl":"https://old2.com"}',
          ),
        );
    await repoManager.saveConfigOverride(
      'https://example.com/repo1.json',
      'p1',
      {'baseUrl': 'https://one.com'},
    );
    await repoManager.saveConfigOverride(
      'https://example.com/repo2.json',
      'p2',
      {'baseUrl': 'https://two.com'},
    );

    final candidates = await syncService.listExportCandidates();
    expect(candidates.repos, hasLength(2));
    expect(candidates.plugins, hasLength(2));

    final filtered = await syncService.exportBundle(
      selectedRepoUrls: {'https://example.com/repo1.json'},
      selectedPluginKeys: {
        SyncBundleService.pluginKey('https://example.com/repo2.json', 'p2'),
      },
    );
    expect(filtered.repos.map((r) => r.url), ['https://example.com/repo1.json']);
    expect(filtered.pluginConfigs.map((p) => p.pluginId), ['p2']);

    // Verify selective importBundle only applies the selected plugin override.
    const incoming = SyncBundle(
      repos: [
        SyncRepoEntry(url: 'https://example.com/repo1.json', isEnabled: true),
      ],
      pluginConfigs: [
        SyncPluginEntry(
          repoUrl: 'https://example.com/repo1.json',
          pluginId: 'p1',
          isEnabled: true,
          overrideConfig: {'baseUrl': 'https://updated1.com'},
        ),
        SyncPluginEntry(
          repoUrl: 'https://example.com/repo2.json',
          pluginId: 'p2',
          isEnabled: true,
          overrideConfig: {'baseUrl': 'https://updated2.com'},
        ),
      ],
    );

    final importResult = await syncService.importBundle(
      incoming,
      selectedRepoUrls: const {},
      selectedPluginKeys: {
        SyncBundleService.pluginKey('https://example.com/repo1.json', 'p1'),
      },
    );
    expect(importResult.addedRepos, 0);
    expect(importResult.updatedPlugins, 1);

    final p1 = await (db.select(db.pluginsCache)
          ..where((t) => t.pluginId.equals('p1')))
        .getSingle();
    final p2 = await (db.select(db.pluginsCache)
          ..where((t) => t.pluginId.equals('p2')))
        .getSingle();
    expect(p1.overrideConfigJson, contains('https://updated1.com'));
    expect(p2.overrideConfigJson, contains('https://two.com'));
  });
}
