import 'dart:convert';

import 'package:claw_media/core/repo_manager/source_group_catalog.dart';
import 'package:claw_media/core/repo_manager/source_repo_model.dart';
import 'package:claw_media/core/storage/app_database.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SourceRepo & SourceGroupCatalog', () {
    test('parses optional groups and plugin.group while keeping type intact', () {
      final repo = SourceRepo.fromJson({
        'schemaVersion': 1,
        'repoId': 'custom-repo',
        'repoName': 'Custom Repo',
        'groups': [
          {'id': 'ted-talk', 'name': 'TED Song ngữ'},
          {'id': 'anime', 'name': 'Hoạt hình'},
        ],
        'plugins': [
          {
            'id': 'ted',
            'name': 'TED Talks',
            'type': 'bilingual',
            'group': 'ted-talk',
            'version': '1.0.0',
            'entryUrl': 'https://example.com/ted.js',
          },
          {
            'id': 'ophim',
            'name': 'OPhim',
            'type': 'movie',
            'version': '1.0.0',
            'entryUrl': 'https://example.com/ophim.js',
          },
        ],
      });

      expect(repo.groups.length, 2);
      expect(repo.groups[0].id, 'ted-talk');
      expect(repo.groups[0].name, 'TED Song ngữ');
      expect(repo.plugins[0].type, PluginType.bilingual);
      expect(repo.plugins[0].group, 'ted-talk');
      expect(repo.plugins[1].type, PluginType.movie);
      expect(repo.plugins[1].group, isNull);

      final json = repo.toJson();
      expect(json['groups'], isA<List>());
      expect((json['plugins'] as List)[0]['group'], 'ted-talk');
      expect((json['plugins'] as List)[1].containsKey('group'), isFalse);
    });

    test('resolves declared groups first, then falls back to plugin.type', () {
      const repoUrl = 'https://example.com/source_repo.json';
      final manifest = {
        'schemaVersion': 1,
        'repoId': 'main',
        'repoName': 'Main',
        'groups': [
          {'id': 'anime', 'name': 'Anime HD'},
          {'id': 'bilingual', 'name': 'Học Song ngữ'},
        ],
        'plugins': [
          {
            'id': 'p-anime',
            'name': 'Anime Source',
            'type': 'movie',
            'group': 'anime',
            'version': '1.0.0',
            'entryUrl': 'https://example.com/a.js',
          },
          {
            'id': 'p-ted',
            'name': 'TED',
            'type': 'bilingual',
            'version': '1.0.0',
            'entryUrl': 'https://example.com/b.js',
          },
          {
            'id': 'p-comic',
            'name': 'Truyện',
            'type': 'comic',
            'version': '1.0.0',
            'entryUrl': 'https://example.com/c.js',
          },
        ],
      };

      final catalog = SourceGroupCatalog.fromRepositories([
        Repository(
          url: repoUrl,
          repoId: 'main',
          repoName: 'Main',
          enabled: true,
          rawManifestJson: jsonEncode(manifest),
        ),
      ]);

      final plugins = [
        PluginsCacheData(
          repoUrl: repoUrl,
          pluginId: 'p-anime',
          name: 'Anime Source',
          type: 'movie',
          format: 'js',
          version: '1.0.0',
          entryUrl: 'https://example.com/a.js',
          scriptPayload: '',
          defaultConfigJson: '{}',
          enabled: true,
        ),
        PluginsCacheData(
          repoUrl: repoUrl,
          pluginId: 'p-ted',
          name: 'TED',
          type: 'bilingual',
          format: 'js',
          version: '1.0.0',
          entryUrl: 'https://example.com/b.js',
          scriptPayload: '',
          defaultConfigJson: '{}',
          enabled: true,
        ),
        PluginsCacheData(
          repoUrl: repoUrl,
          pluginId: 'p-comic',
          name: 'Truyện',
          type: 'comic',
          format: 'js',
          version: '1.0.0',
          entryUrl: 'https://example.com/c.js',
          scriptPayload: '',
          defaultConfigJson: '{}',
          enabled: true,
        ),
      ];

      expect(catalog.groupIdFor(plugins[0]), 'anime');
      expect(catalog.groupIdFor(plugins[1]), 'bilingual');
      expect(catalog.groupIdFor(plugins[2]), 'comic');

      final groups = catalog.resolveGroupsForPlugins(plugins);
      expect(groups.map((g) => g.id).toList(), ['anime', 'bilingual', 'comic']);
      expect(groups.map((g) => g.name).toList(), [
        'Anime HD',
        'Học Song ngữ',
        'Comic',
      ]);

      final grouped = catalog.groupPlugins(plugins);
      expect(grouped['anime']!.single.pluginId, 'p-anime');
      expect(grouped['bilingual']!.single.pluginId, 'p-ted');
      expect(grouped['comic']!.single.pluginId, 'p-comic');
    });
  });
}
