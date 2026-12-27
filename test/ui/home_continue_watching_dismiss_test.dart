import 'package:claw_media/app/providers.dart';
import 'package:claw_media/core/plugin_engine/plugin_repository.dart';
import 'package:claw_media/core/storage/app_database.dart';
import 'package:claw_media/features/home/home_screen.dart';
import 'package:claw_media/shared/models/media_models.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _FakeIptvRepo implements PluginRepository {
  @override
  Future<List<IptvChannel>> getChannels(String pluginId) async => const [
        IptvChannel(
          id: 'ch-1',
          name: 'Channel 1',
          group: 'General',
          streamUrl: 'https://example.com/1.m3u8',
        ),
      ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets(
      'HomeScreen Continue Watching strip can be dismissed with X button',
      (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    const plugin = PluginsCacheData(
      repoUrl: 'https://example.com/repo.json',
      pluginId: 'kkphim',
      name: 'KKPhim',
      type: 'iptv',
      format: 'm3u',
      version: '1.0.0',
      entryUrl: 'https://example.com/kkphim.m3u',
      scriptPayload: '#EXTM3U',
      defaultConfigJson: '{}',
      enabled: true,
    );

    final historyEntry = HistoryEntry(
      pluginId: 'kkphim',
      itemId: 'channel-1',
      type: 'iptv',
      title: 'Kênh 1',
      positionSeconds: 0,
      updatedAt: DateTime(2026, 12, 27),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          dioProvider.overrideWithValue(Dio()),
          pluginRepositoryProvider.overrideWithValue(_FakeIptvRepo()),
          enabledPluginsProvider.overrideWith((ref, _) async => [plugin]),
          activePluginIdProvider.overrideWith((ref) => 'kkphim'),
          historyListProvider.overrideWith((ref) async => [historyEntry]),
          appUpdateCheckProvider.overrideWith((ref) async => null),
        ],
        child: const MaterialApp(home: HomeScreen()),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.byKey(const Key('home-continue-watching')), findsOneWidget);
    final dismissButton =
        find.byKey(const Key('home-continue-watching-dismiss'));
    expect(dismissButton, findsOneWidget);

    await tester.tap(dismissButton);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('home-continue-watching')), findsNothing);
  });
}
