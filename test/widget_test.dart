import 'package:claw_media/app/providers.dart';
import 'package:claw_media/core/storage/app_database.dart';
import 'package:claw_media/main.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('ClawMediaApp renders adaptive shell destinations and navigates', (
    WidgetTester tester,
  ) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
        ],
        child: const ClawMediaApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Claw Media'), findsOneWidget);
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Search'), findsOneWidget);
    expect(find.text('Library'), findsOneWidget);
    expect(find.text('Sources'), findsOneWidget);

    await tester.tap(find.text('Sources'));
    await tester.pumpAndSettle();
    expect(find.text('Sources & Repositories'), findsOneWidget);

    await tester.tap(find.text('Library'));
    await tester.pumpAndSettle();
    expect(find.text('History'), findsOneWidget);
    expect(find.text('Favorites'), findsOneWidget);
  });
}
