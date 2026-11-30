import 'package:claw_media/shared/adaptive_ui/adaptive_scaffold.dart';
import 'package:claw_media/shared/adaptive_ui/device_layout.dart';
import 'package:claw_media/shared/adaptive_ui/tv_focus_card.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const destinations = [
    AdaptiveDestination(
      label: 'Home',
      icon: Icons.home_outlined,
      selectedIcon: Icons.home,
    ),
    AdaptiveDestination(
      label: 'Search',
      icon: Icons.search_outlined,
      selectedIcon: Icons.search,
    ),
    AdaptiveDestination(
      label: 'Library',
      icon: Icons.bookmarks_outlined,
      selectedIcon: Icons.bookmarks,
    ),
  ];

  group('DeviceLayout & AdaptiveScaffold', () {
    testWidgets('renders NavigationBar at width 400 (mobile)', (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      int? tappedIndex;
      late DeviceLayoutMode resolvedMode;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              resolvedMode = DeviceLayout.resolve(context);
              return AdaptiveScaffold(
                selectedIndex: 0,
                onDestinationSelected: (index) => tappedIndex = index,
                destinations: destinations,
                body: const Center(child: Text('Body Content')),
              );
            },
          ),
        ),
      );

      expect(resolvedMode, DeviceLayoutMode.mobile);
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.byType(NavigationRail), findsNothing);
      expect(find.text('Body Content'), findsOneWidget);

      await tester.tap(find.text('Search'));
      await tester.pump();
      expect(tappedIndex, 1);
    });

    testWidgets('renders NavigationRail at width 1200 (desktop)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      int? tappedIndex;
      late DeviceLayoutMode resolvedMode;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              resolvedMode = DeviceLayout.resolve(context);
              return AdaptiveScaffold(
                selectedIndex: 0,
                onDestinationSelected: (index) => tappedIndex = index,
                destinations: destinations,
                body: const Center(child: Text('Desktop Body')),
              );
            },
          ),
        ),
      );

      expect(resolvedMode, DeviceLayoutMode.desktop);
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
      expect(find.text('Desktop Body'), findsOneWidget);

      await tester.tap(find.text('Library'));
      await tester.pump();
      expect(tappedIndex, 2);
    });

    testWidgets('renders NavigationRail when isTvOverride is true at width 400', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      late DeviceLayoutMode resolvedMode;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              resolvedMode = DeviceLayout.resolve(
                context,
                isAndroidTvOverride: true,
              );
              return AdaptiveScaffold(
                selectedIndex: 0,
                onDestinationSelected: (_) {},
                destinations: destinations,
                isTvOverride: true,
                body: const Center(child: Text('TV Body')),
              );
            },
          ),
        ),
      );

      expect(resolvedMode, DeviceLayoutMode.tv);
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
    });

    testWidgets('TvModeScope forces tv layout mode', (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      late DeviceLayoutMode resolvedMode;

      await tester.pumpWidget(
        MaterialApp(
          home: TvModeScope(
            isTv: true,
            child: Builder(
              builder: (context) {
                resolvedMode = DeviceLayout.resolve(context);
                return AdaptiveScaffold(
                  selectedIndex: 0,
                  onDestinationSelected: (_) {},
                  destinations: destinations,
                  body: const SizedBox.shrink(),
                );
              },
            ),
          ),
        ),
      );

      expect(resolvedMode, DeviceLayoutMode.tv);
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
    });
  });

  group('TvFocusCard D-pad navigation', () {
    testWidgets(
      'arrowRight and arrowDown move focus and select/enter invoke onTap',
      (tester) async {
        final node1 = FocusNode(debugLabel: 'card1');
        final node2 = FocusNode(debugLabel: 'card2');
        final node3 = FocusNode(debugLabel: 'card3');
        final node4 = FocusNode(debugLabel: 'card4');
        addTearDown(() {
          node1.dispose();
          node2.dispose();
          node3.dispose();
          node4.dispose();
        });

        final tapped = <String>[];
        const primaryColor = Color(0xFFE50914);

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(
              colorScheme: ColorScheme.fromSeed(seedColor: primaryColor).copyWith(
                primary: primaryColor,
              ),
            ),
            home: Scaffold(
              body: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 160,
                        height: 100,
                        child: TvFocusCard(
                          focusNode: node1,
                          autofocus: true,
                          onTap: () => tapped.add('card1'),
                          child: const Center(child: Text('Card 1')),
                        ),
                      ),
                      const SizedBox(width: 16),
                      SizedBox(
                        width: 160,
                        height: 100,
                        child: TvFocusCard(
                          focusNode: node2,
                          onTap: () => tapped.add('card2'),
                          child: const Center(child: Text('Card 2')),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 160,
                        height: 100,
                        child: TvFocusCard(
                          focusNode: node3,
                          onTap: () => tapped.add('card3'),
                          child: const Center(child: Text('Card 3')),
                        ),
                      ),
                      const SizedBox(width: 16),
                      SizedBox(
                        width: 160,
                        height: 100,
                        child: TvFocusCard(
                          focusNode: node4,
                          onTap: () => tapped.add('card4'),
                          child: const Center(child: Text('Card 4')),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );

        await tester.pumpAndSettle();
        expect(node1.hasFocus, isTrue);

        // Verify focus ring and scale on card1
        final scales = tester.widgetList<AnimatedScale>(
          find.byType(AnimatedScale),
        ).toList();
        expect(scales[0].scale, 1.04);
        expect(scales[1].scale, 1.0);

        final containers = tester.widgetList<AnimatedContainer>(
          find.byType(AnimatedContainer),
        ).toList();
        final focusedDecoration = containers[0].decoration! as BoxDecoration;
        expect(
          focusedDecoration.border,
          Border.all(color: primaryColor, width: 2.5),
        );

        // Move right: card1 -> card2
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pumpAndSettle();
        expect(node2.hasFocus, isTrue);
        expect(node1.hasFocus, isFalse);

        // Activate card2 with LogicalKeyboardKey.select
        await tester.sendKeyEvent(LogicalKeyboardKey.select);
        await tester.pumpAndSettle();
        expect(tapped, ['card2']);

        // Move down: card2 -> card4
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
        expect(node4.hasFocus, isTrue);

        // Activate card4 with LogicalKeyboardKey.enter
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(tapped, ['card2', 'card4']);

        // Activate card4 with numpadEnter and space as well
        await tester.sendKeyEvent(LogicalKeyboardKey.numpadEnter);
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pumpAndSettle();
        expect(tapped, ['card2', 'card4', 'card4', 'card4']);
      },
    );

    testWidgets('TvModeDetector resolves async detection and TvFocusCard handles tap/longPress', (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var tapCount = 0;
      var longPressCount = 0;
      late DeviceLayoutMode resolvedMode;

      await tester.pumpWidget(
        MaterialApp(
          home: TvModeDetector(
            detectTv: () async => true,
            child: Builder(
              builder: (context) {
                resolvedMode = DeviceLayout.resolve(context);
                return AdaptiveScaffold(
                  selectedIndex: 0,
                  onDestinationSelected: (_) {},
                  destinations: destinations,
                  body: Center(
                    child: TvFocusCard(
                      padding: const EdgeInsets.all(12),
                      onTap: () => tapCount++,
                      onLongPress: () => longPressCount++,
                      child: const Text('Interactive Card'),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(resolvedMode, DeviceLayoutMode.tv);
      expect(find.byType(NavigationRail), findsOneWidget);

      await tester.tap(find.text('Interactive Card'));
      await tester.pumpAndSettle();
      expect(tapCount, 1);

      await tester.longPress(find.text('Interactive Card'));
      await tester.pumpAndSettle();
      expect(longPressCount, 1);
    });
  });
}
