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
      chipTheme: ChipThemeData(
        showCheckmark: false,
        backgroundColor: const Color(0xFF1A2230),
        selectedColor: const Color(0xFFE82A73),
        secondarySelectedColor: const Color(0xFF7B3FE4),
        disabledColor: const Color(0xFF141923),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        labelStyle: const TextStyle(
          color: Color(0xFFD0D7E5),
          fontSize: 13,
          fontWeight: FontWeight.w500,
        ),
        secondaryLabelStyle: const TextStyle(
          color: Colors.white,
          fontSize: 13,
          fontWeight: FontWeight.w700,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
        ),
        side: WidgetStateBorderSide.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const BorderSide(color: Color(0xFFFF6B2B), width: 1.2);
          }
          return const BorderSide(color: Color(0xFF2B3548));
        }),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: const Color(0xFFE82A73),
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: const Color(0xFFE2E8F0),
          side: const BorderSide(color: Color(0xFF33405A)),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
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
