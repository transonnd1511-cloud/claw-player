import 'dart:io';

import 'package:claw_media/app/providers.dart';
import 'package:claw_media/core/storage/app_database.dart';
import 'package:claw_media/core/storage/app_preferences.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AppPreferences & activePluginProvider persistence', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('claw_prefs_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    const plugins = [
      PluginsCacheData(
        repoUrl: 'https://example.com/repo.json',
        pluginId: 'first-plugin',
        name: 'First',
        type: 'movie',
        format: 'js',
        version: '1.0.0',
        entryUrl: 'https://example.com/1.js',
        scriptPayload: '',
        defaultConfigJson: '{}',
        enabled: true,
      ),
      PluginsCacheData(
        repoUrl: 'https://example.com/repo.json',
        pluginId: 'second-plugin',
        name: 'Second',
        type: 'comic',
        format: 'js',
        version: '1.0.0',
        entryUrl: 'https://example.com/2.js',
        scriptPayload: '',
        defaultConfigJson: '{}',
        enabled: true,
      ),
    ];

    test('restores previously selected plugin across fresh containers', () async {
      final prefs = AppPreferences(directoryProvider: () async => tempDir);

      // Session 1: user selects 'second-plugin'.
      final container1 = ProviderContainer(
        overrides: [
          appPreferencesProvider.overrideWithValue(prefs),
          enabledPluginsProvider.overrideWith((ref, _) async => plugins),
        ],
      );
      addTearDown(container1.dispose);

      container1.read(activePluginProvider);
      container1.read(activePluginIdProvider.notifier).state = 'second-plugin';
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(await prefs.readActivePluginId(), 'second-plugin');

      // Session 2: app restarts with a fresh ProviderContainer.
      final container2 = ProviderContainer(
        overrides: [
          appPreferencesProvider.overrideWithValue(prefs),
          enabledPluginsProvider.overrideWith((ref, _) async => plugins),
        ],
      );
      addTearDown(container2.dispose);

      await container2.read(enabledPluginsProvider(null).future);
      await container2.read(savedActivePluginIdProvider.future);

      final restored = container2.read(activePluginProvider);
      expect(restored.valueOrNull?.pluginId, 'second-plugin');
    });

    test('falls back to first enabled plugin when saved ID is missing', () async {
      final prefs = AppPreferences(directoryProvider: () async => tempDir);
      await prefs.writeActivePluginId('removed-plugin');

      final container = ProviderContainer(
        overrides: [
          appPreferencesProvider.overrideWithValue(prefs),
          enabledPluginsProvider.overrideWith((ref, _) async => plugins),
        ],
      );
      addTearDown(container.dispose);

      await container.read(enabledPluginsProvider(null).future);
      await container.read(savedActivePluginIdProvider.future);

      final resolved = container.read(activePluginProvider);
      expect(resolved.valueOrNull?.pluginId, 'first-plugin');
    });
  });
}
