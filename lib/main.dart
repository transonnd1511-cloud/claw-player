import 'package:claw_media/app/router.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  try {
    await dotenv.load(fileName: '.env');
  } catch (_) {
    // `.env` is optional; offline or unconfigured builds continue cleanly.
  }

  runApp(const ProviderScope(child: ClawMediaApp()));
}

/// Root widget configuring the dark Material 3 theme and `GoRouter`.
class ClawMediaApp extends ConsumerWidget {
  const ClawMediaApp({super.key});

  static ThemeData buildTheme() {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFFE82A73),
      brightness: Brightness.dark,
    ).copyWith(
      primary: const Color(0xFFE82A73),
      secondary: const Color(0xFF7B3FE4),
      tertiary: const Color(0xFFFF6B2B),
    );
    final navIndicatorColor = const Color(0xFFE82A73).withValues(alpha: 0.22);

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: const Color(0xFF0E1219),
      cardTheme: CardThemeData(
        color: const Color(0xFF171D28),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFF0E1219),
        surfaceTintColor: Colors.transparent,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: const Color(0xFF121722),
        indicatorColor: navIndicatorColor,
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: const Color(0xFF121722),
        indicatorColor: navIndicatorColor,
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);
    final theme = buildTheme();

    return MaterialApp.router(
      title: 'Claw Media',
      debugShowCheckedModeBanner: false,
      theme: theme,
      darkTheme: theme,
      themeMode: ThemeMode.dark,
      routerConfig: router,
    );
  }
}
