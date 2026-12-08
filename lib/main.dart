import 'package:claw_media/app/router.dart';
import 'package:claw_media/shared/debug/debug_api_overlay.dart';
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
    const primaryAccent = Color(0xFF38BDF8);
    const selectedFill = Color(0xFF155E75);
    const secondaryAccent = Color(0xFF2B6CB0);
    const tertiaryAccent = Color(0xFF2DD4BF);

    final colorScheme = ColorScheme.fromSeed(
      seedColor: primaryAccent,
      brightness: Brightness.dark,
    ).copyWith(
      primary: primaryAccent,
      onPrimary: const Color(0xFF06131F),
      primaryContainer: const Color(0xFF0C4A6E),
      onPrimaryContainer: const Color(0xFFE0F2FE),
      secondary: secondaryAccent,
      onSecondary: const Color(0xFFF1F5F9),
      secondaryContainer: const Color(0xFF1A293D),
      onSecondaryContainer: const Color(0xFFBAE6FD),
      tertiary: tertiaryAccent,
    );
    final navIndicatorColor = primaryAccent.withValues(alpha: 0.16);

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      visualDensity: VisualDensity.compact,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: const Color(0xFF0B0F17),
      cardTheme: CardThemeData(
        color: const Color(0xFF161E2E),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
        ),
      ),
      appBarTheme: const AppBarTheme(
        toolbarHeight: 50,
        backgroundColor: Color(0xFF0B0F17),
        surfaceTintColor: Colors.transparent,
        titleTextStyle: TextStyle(
          color: Color(0xFFF1F5F9),
          fontSize: 17,
          fontWeight: FontWeight.w600,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 62,
        backgroundColor: const Color(0xFF111722),
        indicatorColor: navIndicatorColor,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected
                ? const Color(0xFFF1F5F9)
                : const Color(0xFF94A3B8),
          );
        }),
      ),
      navigationRailTheme: NavigationRailThemeData(
        minWidth: 64,
        backgroundColor: const Color(0xFF111722),
        indicatorColor: navIndicatorColor,
        selectedLabelTextStyle: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: Color(0xFFF1F5F9),
        ),
        unselectedLabelTextStyle: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w500,
          color: Color(0xFF94A3B8),
        ),
      ),
      chipTheme: ChipThemeData(
        showCheckmark: false,
        backgroundColor: const Color(0xFF172030),
        selectedColor: selectedFill,
        secondarySelectedColor: selectedFill,
        disabledColor: const Color(0xFF121824),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        labelPadding: const EdgeInsets.symmetric(horizontal: 4),
        labelStyle: const TextStyle(
          color: Color(0xFFCBD5E1),
          fontSize: 12,
          fontWeight: FontWeight.w500,
        ),
        secondaryLabelStyle: const TextStyle(
          color: Color(0xFFF8FAFC),
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
        ),
        side: WidgetStateBorderSide.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const BorderSide(color: Color(0xFF38BDF8), width: 1.0);
          }
          return const BorderSide(color: Color(0xFF28354D));
        }),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: selectedFill,
          foregroundColor: const Color(0xFFF8FAFC),
          minimumSize: const Size(0, 36),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
          ),
          textStyle: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: const Color(0xFFD6DEE9),
          side: const BorderSide(color: Color(0xFF2B384F)),
          minimumSize: const Size(0, 36),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
          ),
          textStyle: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(0, 34),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
          ),
          textStyle: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF1A2334),
        contentTextStyle: const TextStyle(
          color: Color(0xFFF8FAFC),
          fontSize: 13,
          fontWeight: FontWeight.w500,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: const BorderSide(color: Color(0xFF28354D)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: const Color(0xFF121824),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: Color(0xFF243044)),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Color(0xFF121824),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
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
      builder: (context, child) {
        return DebugApiOverlay(
          child: child ?? const SizedBox.shrink(),
        );
      },
    );
  }
}
