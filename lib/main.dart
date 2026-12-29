import 'package:claw_media/app/router.dart';
import 'package:claw_media/shared/adaptive_ui/device_layout.dart';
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

  static ThemeData buildTheme({bool isTv = false}) {
    const primaryAccent = Color(0xFF38BDF8);
    const selectedFill = Color(0xFF155E75);
    const secondaryAccent = Color(0xFF2B6CB0);
    const tertiaryAccent = Color(0xFF2DD4BF);
    final scaffoldBg =
        isTv ? const Color(0xFF0C1018) : const Color(0xFF090C12);
    const cardSurface = Color(0xFF131924);
    const elevatedSurface = Color(0xFF182030);
    const subtleBorder = Color(0x14FFFFFF);
    const elevatedBorder = Color(0x1FFFFFFF);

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
      surface: cardSurface,
      surfaceContainerHigh: const Color(0xFF172030),
      surfaceContainerHighest: elevatedSurface,
      onSurface: const Color(0xFFF8FAFC),
      onSurfaceVariant: const Color(0xFF94A3B8),
    );
    final navIndicatorColor = primaryAccent.withValues(alpha: 0.18);
    final scale = isTv ? 1.22 : 1.0;

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      visualDensity: isTv ? VisualDensity.standard : VisualDensity.comfortable,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: scaffoldBg,
      textTheme: TextTheme(
        titleLarge: TextStyle(
          fontSize: (20 * scale).roundToDouble(),
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
          color: const Color(0xFFF8FAFC),
        ),
        titleMedium: TextStyle(
          fontSize: (16 * scale).roundToDouble(),
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
          color: const Color(0xFFF8FAFC),
        ),
        titleSmall: TextStyle(
          fontSize: (14 * scale).roundToDouble(),
          fontWeight: FontWeight.w600,
          color: const Color(0xFFF1F5F9),
        ),
        bodyMedium: TextStyle(
          fontSize: (14 * scale).roundToDouble(),
          height: 1.4,
          color: const Color(0xFFE2E8F0),
        ),
        bodySmall: TextStyle(
          fontSize: (12 * scale).roundToDouble(),
          height: 1.35,
          color: const Color(0xFF94A3B8),
        ),
        labelLarge: TextStyle(
          fontSize: (13 * scale).roundToDouble(),
          fontWeight: FontWeight.w600,
        ),
        labelSmall: TextStyle(
          fontSize: (11 * scale).roundToDouble(),
          fontWeight: FontWeight.w500,
          color: const Color(0xFF94A3B8),
        ),
      ),
      cardTheme: CardThemeData(
        color: cardSurface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(isTv ? 14 : 12),
          side: const BorderSide(color: subtleBorder, width: 1),
        ),
      ),
      appBarTheme: AppBarTheme(
        toolbarHeight: isTv ? 60 : 52,
        backgroundColor: scaffoldBg,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: TextStyle(
          color: const Color(0xFFF8FAFC),
          fontSize: isTv ? 20 : 17,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 64,
        backgroundColor: const Color(0xFF101520),
        indicatorColor: navIndicatorColor,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected
                ? const Color(0xFFF8FAFC)
                : const Color(0xFF94A3B8),
          );
        }),
      ),
      navigationRailTheme: NavigationRailThemeData(
        minWidth: isTv ? 76 : 64,
        backgroundColor: const Color(0xFF101520),
        indicatorColor: navIndicatorColor,
        selectedLabelTextStyle: TextStyle(
          fontSize: isTv ? 13 : 11.5,
          fontWeight: FontWeight.w600,
          color: const Color(0xFFF8FAFC),
        ),
        unselectedLabelTextStyle: TextStyle(
          fontSize: isTv ? 12.5 : 11,
          fontWeight: FontWeight.w500,
          color: const Color(0xFF94A3B8),
        ),
      ),
      chipTheme: ChipThemeData(
        showCheckmark: false,
        backgroundColor: const Color(0xFF161E2E),
        selectedColor: selectedFill,
        secondarySelectedColor: selectedFill,
        disabledColor: const Color(0xFF121824),
        padding: EdgeInsets.symmetric(
          horizontal: isTv ? 12 : 10,
          vertical: isTv ? 6 : 4,
        ),
        labelPadding: const EdgeInsets.symmetric(horizontal: 4),
        labelStyle: TextStyle(
          color: const Color(0xFFCBD5E1),
          fontSize: isTv ? 14 : 12.5,
          fontWeight: FontWeight.w500,
        ),
        secondaryLabelStyle: TextStyle(
          color: const Color(0xFFF8FAFC),
          fontSize: isTv ? 14 : 12.5,
          fontWeight: FontWeight.w600,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
        ),
        side: WidgetStateBorderSide.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const BorderSide(color: Color(0xFF38BDF8), width: 1.2);
          }
          return const BorderSide(color: subtleBorder);
        }),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: selectedFill,
          foregroundColor: const Color(0xFFF8FAFC),
          minimumSize: Size(0, isTv ? 48 : 44),
          padding: EdgeInsets.symmetric(
            horizontal: isTv ? 18 : 14,
            vertical: isTv ? 10 : 8,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          textStyle: TextStyle(
            fontSize: isTv ? 15 : 13.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: const Color(0xFFE2E8F0),
          side: const BorderSide(color: Color(0xFF2B384F)),
          minimumSize: Size(0, isTv ? 48 : 42),
          padding: EdgeInsets.symmetric(
            horizontal: isTv ? 16 : 14,
            vertical: isTv ? 10 : 8,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          textStyle: TextStyle(
            fontSize: isTv ? 15 : 13.5,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: Size(0, isTv ? 44 : 38),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          textStyle: TextStyle(
            fontSize: isTv ? 15 : 13.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: elevatedSurface,
        contentTextStyle: TextStyle(
          color: const Color(0xFFF8FAFC),
          fontSize: isTv ? 15 : 13.5,
          fontWeight: FontWeight.w500,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: elevatedBorder),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: elevatedSurface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: elevatedBorder),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: elevatedSurface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);
    final isTv = ref.watch(tvModeProvider);
    final theme = buildTheme(isTv: isTv);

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
