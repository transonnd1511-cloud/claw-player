import 'package:claw_media/app/providers.dart';
import 'package:claw_media/core/storage/app_database.dart';
import 'package:claw_media/features/home/home_screen.dart';
import 'package:claw_media/features/settings/settings_screen.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
      'SettingsScreen toggles appMuteProvider and HomeScreen shows compact warning',
      (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        dioProvider.overrideWithValue(Dio()),
        enabledPluginsProvider.overrideWith((ref, _) async => const []),
        activePluginIdProvider.overrideWith((ref) => null),
        appUpdateCheckProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: SettingsScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(container.read(appMuteProvider), isFalse);
    final muteSwitch = find.byKey(const Key('setting-app-mute'));
    expect(muteSwitch, findsOneWidget);

    await tester.tap(muteSwitch);
    await tester.pumpAndSettle();
    expect(container.read(appMuteProvider), isTrue);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: HomeScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('home-muted-warning')), findsOneWidget);
    expect(find.text('Âm thanh ứng dụng đang tắt'), findsOneWidget);

    await tester.tap(find.byKey(const Key('home-unmute-button')));
    await tester.pumpAndSettle();

    expect(container.read(appMuteProvider), isFalse);
    expect(find.byKey(const Key('home-muted-warning')), findsNothing);
  });
}
