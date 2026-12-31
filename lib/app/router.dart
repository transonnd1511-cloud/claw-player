import 'package:claw_media/app/providers.dart';
import 'package:claw_media/features/home/home_screen.dart';
import 'package:claw_media/features/home/source_picker_sheet.dart';
import 'package:claw_media/features/iptv/iptv_screen.dart';
import 'package:claw_media/features/library/library_screen.dart';
import 'package:claw_media/features/movie/movie_detail_screen.dart';
import 'package:claw_media/features/player/video_player_screen.dart';
import 'package:claw_media/features/playground/playground_screen.dart';
import 'package:claw_media/features/reader/comic_reader_screen.dart';
import 'package:claw_media/features/reader/media_reader_detail_screen.dart';
import 'package:claw_media/features/reader/novel_reader_screen.dart';
import 'package:claw_media/features/repositories/repositories_screen.dart';
import 'package:claw_media/features/search/search_screen.dart';
import 'package:claw_media/features/settings/settings_screen.dart';
import 'package:claw_media/features/short/short_feed_screen.dart';
import 'package:claw_media/features/sports/sports_detail_screen.dart';
import 'package:claw_media/shared/adaptive_ui/adaptive_scaffold.dart';
import 'package:claw_media/shared/adaptive_ui/device_layout.dart';
import 'package:claw_media/shared/adaptive_ui/plugin_logo_avatar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

const List<AdaptiveDestination> appDestinations = [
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
  AdaptiveDestination(
    label: 'Sources',
    icon: Icons.extension_outlined,
    selectedIcon: Icons.extension,
  ),
];

/// Provides the application's [GoRouter] graph connecting top-level adaptive
/// shell tabs with media detail, IPTV, player, reader, and Playground routes.
final appRouterProvider = Provider<GoRouter>((ref) {
  return createAppRouter();
});

GoRouter createAppRouter({String initialLocation = '/home'}) {
  return GoRouter(
    initialLocation: initialLocation,
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return _AppShell(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/home',
                builder: (context, state) => const HomeScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/search',
                builder: (context, state) => const SearchScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/library',
                builder: (context, state) => const LibraryScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/sources',
                builder: (context, state) => RepositoriesScreen(
                  initialTabIndex:
                      state.uri.queryParameters['tab'] == 'repositories' ? 1 : 0,
                ),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/settings',
        pageBuilder: (context, state) => _buildFadeSlidePage(
          state: state,
          child: const SettingsScreen(),
        ),
      ),
      GoRoute(
        path: '/playground',
        pageBuilder: (context, state) {
          final rawPluginId = state.uri.queryParameters['pluginId'];
          final pluginId =
              rawPluginId != null && rawPluginId.isNotEmpty ? rawPluginId : null;
          return _buildFadeSlidePage(
            state: state,
            child: PlaygroundScreen(initialPluginId: pluginId),
          );
        },
      ),
      GoRoute(
        path: '/short/:pluginId',
        pageBuilder: (context, state) {
          final pluginId = Uri.decodeComponent(
            state.pathParameters['pluginId'] ?? '',
          );
          final extra = state.extra;
          return _buildFadeSlidePage(
            state: state,
            child: ShortFeedScreen(
              pluginId: pluginId,
              args: extra is ShortFeedArgs ? extra : null,
            ),
          );
        },
      ),
      GoRoute(
        path: '/sports/:pluginId/:itemId',
        pageBuilder: (context, state) {
          final pluginId = state.pathParameters['pluginId'] ?? '';
          final itemId = Uri.decodeComponent(
            state.pathParameters['itemId'] ?? '',
          );
          final title = state.uri.queryParameters['title'];
          final posterUrl = state.uri.queryParameters['posterUrl'];
          return _buildFadeSlidePage(
            state: state,
            child: SportsDetailScreen(
              pluginId: pluginId,
              itemId: itemId,
              title: title,
              posterUrl: posterUrl,
            ),
          );
        },
      ),
      GoRoute(
        path: '/movie/:pluginId/:itemId',
        pageBuilder: (context, state) {
          final pluginId = state.pathParameters['pluginId'] ?? '';
          final itemId = Uri.decodeComponent(
            state.pathParameters['itemId'] ?? '',
          );
          final title = state.uri.queryParameters['title'];
          final posterUrl = state.uri.queryParameters['posterUrl'];
          return _buildFadeSlidePage(
            state: state,
            child: MovieDetailScreen(
              pluginId: pluginId,
              itemId: itemId,
              title: title,
              posterUrl: posterUrl,
            ),
          );
        },
      ),
      GoRoute(
        path: '/reader/comic',
        pageBuilder: (context, state) {
          final extra = state.extra;
          return _buildFadeSlidePage(
            state: state,
            child: extra is ComicReaderArgs
                ? ComicReaderScreen.fromArgs(extra)
                : const _RoutePlaceholderScreen(
                    title: 'Comic Reader',
                    subtitle: 'No chapter arguments provided',
                  ),
          );
        },
      ),
      GoRoute(
        path: '/reader/novel',
        pageBuilder: (context, state) {
          final extra = state.extra;
          return _buildFadeSlidePage(
            state: state,
            child: extra is NovelReaderArgs
                ? NovelReaderScreen.fromArgs(extra)
                : const _RoutePlaceholderScreen(
                    title: 'Novel Reader',
                    subtitle: 'No chapter arguments provided',
                  ),
          );
        },
      ),
      GoRoute(
        path: '/reader/:pluginId/:itemId',
        pageBuilder: (context, state) {
          final pluginId = state.pathParameters['pluginId'] ?? '';
          final itemId = Uri.decodeComponent(
            state.pathParameters['itemId'] ?? '',
          );
          final title = state.uri.queryParameters['title'];
          final posterUrl = state.uri.queryParameters['posterUrl'];
          final mediaType = state.uri.queryParameters['mediaType'];
          return _buildFadeSlidePage(
            state: state,
            child: MediaReaderDetailScreen(
              pluginId: pluginId,
              itemId: itemId,
              title: title,
              posterUrl: posterUrl,
              mediaType: mediaType,
            ),
          );
        },
      ),
      GoRoute(
        path: '/iptv/:pluginId',
        pageBuilder: (context, state) {
          final pluginId = state.pathParameters['pluginId'] ?? '';
          return _buildFadeSlidePage(
            state: state,
            child: IptvScreen(pluginId: pluginId),
          );
        },
      ),
      GoRoute(
        path: '/player',
        pageBuilder: (context, state) {
          final extra = state.extra;
          return _buildFadeSlidePage(
            state: state,
            child: extra is VideoPlayerArgs
                ? VideoPlayerScreen.fromArgs(extra)
                : const _RoutePlaceholderScreen(
                    title: 'Video Player',
                    subtitle: 'No stream arguments provided',
                  ),
          );
        },
      ),
    ],
  );
}

CustomTransitionPage<void> _buildFadeSlidePage({
  required GoRouterState state,
  required Widget child,
}) {
  return CustomTransitionPage<void>(
    key: state.pageKey,
    transitionDuration: const Duration(milliseconds: 220),
    reverseTransitionDuration: const Duration(milliseconds: 180),
    child: child,
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.03),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
  );
}

class _AppShell extends ConsumerWidget {
  const _AppShell({required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tvOverride = ref.watch(tvModeProvider);
    final enabledPlugins =
        ref.watch(enabledPluginsProvider(null)).valueOrNull ?? const [];
    final activePlugin = ref.watch(activePluginProvider).valueOrNull;

    Widget? railSourceSwitcher;
    if (activePlugin != null && enabledPlugins.isNotEmpty) {
      railSourceSwitcher = Tooltip(
        message: 'Đổi nguồn (${activePlugin.name})',
        child: InkWell(
          key: const Key('shell-source-switcher'),
          borderRadius: BorderRadius.circular(12),
          onTap: () => showSourcePickerSheet(
            context: context,
            ref: ref,
            plugins: enabledPlugins,
            activePlugin: activePlugin,
            onManageSources: () => navigationShell.goBranch(3),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                PluginLogoAvatar(
                  iconUrl: activePlugin.iconUrl,
                  type: activePlugin.type,
                  size: 34,
                  borderRadius: 9,
                  highlighted: true,
                ),
                const SizedBox(height: 4),
                SizedBox(
                  width: 64,
                  child: Text(
                    activePlugin.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          fontSize: 10,
                        ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final appVersion =
        ref.watch(appVersionProvider).valueOrNull ?? fallbackAppVersion;

    return AdaptiveScaffold(
      selectedIndex: navigationShell.currentIndex,
      onDestinationSelected: (index) {
        navigationShell.goBranch(
          index,
          initialLocation: index == navigationShell.currentIndex,
        );
      },
      destinations: appDestinations,
      isTvOverride: tvOverride ? true : null,
      railTrailing: railSourceSwitcher,
      versionLabel: 'v$appVersion',
      body: navigationShell,
    );
  }
}

class _RoutePlaceholderScreen extends StatelessWidget {
  const _RoutePlaceholderScreen({
    required this.title,
    required this.subtitle,
  });

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 8),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
