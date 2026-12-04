import 'dart:convert';
import 'dart:io';

import 'package:claw_media/app/providers.dart';
import 'package:claw_media/core/debug/debug_telemetry.dart';
import 'package:claw_media/core/repo_manager/source_repo_model.dart';
import 'package:claw_media/core/storage/app_database.dart';
import 'package:claw_media/core/storage/app_preferences.dart';
import 'package:claw_media/features/settings/settings_screen.dart';
import 'package:claw_media/shared/debug/debug_api_overlay.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _MemoryAppPreferences extends AppPreferences {
  final Map<String, bool> _bools = {};

  @override
  Future<bool> readBoolSetting(String key, {bool defaultValue = false}) async {
    return _bools[key] ?? defaultValue;
  }

  @override
  Future<void> writeBoolSetting(String key, bool value) async {
    _bools[key] = value;
  }
}

void main() {
  group('SettingsScreen, extended source visibility & debug mode', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('claw_settings_test_');
      DebugTelemetry.instance.setEnabled(false);
      DebugTelemetry.instance.clear();
    });

    tearDown(() async {
      DebugTelemetry.instance.setEnabled(false);
      DebugTelemetry.instance.clear();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    testWidgets(
      'defaults to extended sources hidden and debug off, and persists toggles',
      (tester) async {
        final prefs = _MemoryAppPreferences();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appPreferencesProvider.overrideWithValue(prefs),
              appVersionProvider.overrideWith((ref) async => '1.0.4'),
            ],
            child: const MaterialApp(home: SettingsScreen()),
          ),
        );
        await tester.pumpAndSettle();

        final extTile = tester.widget<SwitchListTile>(
          find.byKey(const Key('setting-extended-sources')),
        );
        final dbgTile = tester.widget<SwitchListTile>(
          find.byKey(const Key('setting-debug-mode')),
        );
        expect(extTile.value, isFalse);
        expect(dbgTile.value, isFalse);

        await tester.tap(find.byKey(const Key('setting-extended-sources')));
        await tester.tap(find.byKey(const Key('setting-debug-mode')));
        await tester.pumpAndSettle();

        expect(
          await prefs.readBoolSetting(AppPreferences.keyShowExtendedSources),
          isTrue,
        );
        expect(
          await prefs.readBoolSetting(AppPreferences.keyDebugMode),
          isTrue,
        );
      },
    );

    test('hides extended sources by default and reveals them when enabled', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final prefs = AppPreferences(directoryProvider: () async => tempDir);

      final standardRepo = {
        'schemaVersion': 1,
        'repoId': 'std',
        'repoName': 'Standard',
        'plugins': [
          {
            'id': 'kkphim',
            'name': 'KKPhim',
            'type': 'movie',
            'version': '1.0.0',
            'entryUrl': 'https://example.com/kk.js',
          },
        ],
      };
      final extRepo = {
        'schemaVersion': 1,
        'repoId': 'ext',
        'repoName': 'Extended',
        'isExtended': true,
        'plugins': [
          {
            'id': 'ext-source',
            'name': 'Community Ext',
            'type': 'comic',
            'version': '1.0.0',
            'entryUrl': 'https://example.com/ext.js',
          },
        ],
      };

      await db.into(db.repositories).insert(
            RepositoriesCompanion.insert(
              url: 'https://example.com/std.json',
              repoId: 'std',
              repoName: 'Standard',
              rawManifestJson: jsonEncode(standardRepo),
            ),
          );
      await db.into(db.repositories).insert(
            RepositoriesCompanion.insert(
              url: 'https://example.com/ext.json',
              repoId: 'ext',
              repoName: 'Extended',
              rawManifestJson: jsonEncode(extRepo),
            ),
          );
      await db.into(db.pluginsCache).insert(
            PluginsCacheCompanion.insert(
              repoUrl: 'https://example.com/std.json',
              pluginId: 'kkphim',
              name: 'KKPhim',
              type: 'movie',
              format: 'js',
              version: '1.0.0',
              entryUrl: 'https://example.com/kk.js',
              scriptPayload: '',
              defaultConfigJson: '{}',
            ),
          );
      await db.into(db.pluginsCache).insert(
            PluginsCacheCompanion.insert(
              repoUrl: 'https://example.com/ext.json',
              pluginId: 'ext-source',
              name: 'Community Ext',
              type: 'comic',
              format: 'js',
              version: '1.0.0',
              entryUrl: 'https://example.com/ext.js',
              scriptPayload: '',
              defaultConfigJson: '{}',
            ),
          );

      final parsedExt = SourceRepo.fromJson(extRepo);
      expect(parsedExt.isExtended, isTrue);

      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          appPreferencesProvider.overrideWithValue(prefs),
        ],
      );
      addTearDown(container.dispose);

      await container.read(repositoriesListProvider.future);
      final defaultList = await container.read(enabledPluginsProvider(null).future);
      expect(defaultList.map((p) => p.pluginId).toList(), ['kkphim']);

      await container
          .read(showExtendedSourcesProvider.notifier)
          .setEnabled(true);
      final expandedList = await container.read(enabledPluginsProvider(null).future);
      expect(
        expandedList.map((p) => p.pluginId).toList(),
        containsAll(['kkphim', 'ext-source']),
      );
    });

    testWidgets(
      'DebugApiOverlay stays hidden when debugMode is off, records & shows API panel when on',
      (tester) async {
        final prefs = _MemoryAppPreferences();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appPreferencesProvider.overrideWithValue(prefs),
            ],
            child: MaterialApp(
              builder: (context, child) => DebugApiOverlay(
                child: child ?? const SizedBox.shrink(),
              ),
              home: const Scaffold(body: Center(child: Text('Body'))),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Off by default: telemetry ignores records and pill is hidden.
        DebugTelemetry.instance.recordApi(
          method: 'GET',
          url: 'https://example.com/ignored',
          statusCode: 200,
          durationMs: 10,
        );
        expect(DebugTelemetry.instance.entries, isEmpty);
        expect(find.byKey(const Key('debug-api-pill')), findsNothing);

        // Enable debug mode via provider.
        final container = ProviderScope.containerOf(
          tester.element(find.text('Body')),
        );
        await container.read(debugModeProvider.notifier).setEnabled(true);
        DebugTelemetry.instance.recordApi(
          method: 'POST',
          url: 'https://api.example.com/v1/home',
          statusCode: 200,
          durationMs: 42,
          requestHeaders: {'Referer': 'https://example.com/'},
          requestBody: '{"page":1}',
          responseHeaders: {'content-type': 'application/json'},
          responseBody: '{"ok":true}',
          responseBytes: 11,
        );
        DebugTelemetry.instance.recordLog('info', 'Loaded home sections');
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('debug-api-pill')), findsOneWidget);
        expect(find.text('API (2)'), findsOneWidget);

        await tester.tap(find.byKey(const Key('debug-api-pill')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('debug-api-panel')), findsOneWidget);
        expect(find.textContaining('https://api.example.com/v1/home'), findsOneWidget);
        expect(find.textContaining('Loaded home sections'), findsOneWidget);

        // Tap API entry -> Alice-style detail inspector (Overview / Request / Response + cURL)
        await tester.tap(find.textContaining('https://api.example.com/v1/home'));
        await tester.pumpAndSettle();

        expect(find.text('Overview'), findsOneWidget);
        expect(find.text('Request'), findsOneWidget);
        expect(find.text('Response'), findsOneWidget);
        expect(find.byKey(const Key('debug-copy-curl')), findsOneWidget);

        await tester.tap(find.text('Response'));
        await tester.pumpAndSettle();
        expect(find.textContaining('"ok": true'), findsOneWidget);
      },
    );
  });
}
