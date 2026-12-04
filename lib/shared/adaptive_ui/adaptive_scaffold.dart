import 'package:claw_media/shared/adaptive_ui/device_layout.dart';
import 'package:material_ui/material_ui.dart';

/// Destination metadata used by [AdaptiveScaffold] for both bottom navigation
/// bars and side navigation rails.
class AdaptiveDestination {
  const AdaptiveDestination({
    required this.label,
    required this.icon,
    required this.selectedIcon,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

/// Exposes whether the current [AdaptiveScaffold] renders a source switcher
/// inside its left [NavigationRail].
class AdaptiveScaffoldScope extends InheritedWidget {
  const AdaptiveScaffoldScope({
    super.key,
    required this.hasRailSourceSwitcher,
    required super.child,
  });

  final bool hasRailSourceSwitcher;

  static bool hasRailSwitcher(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<AdaptiveScaffoldScope>()
            ?.hasRailSourceSwitcher ??
        false;
  }

  @override
  bool updateShouldNotify(AdaptiveScaffoldScope oldWidget) =>
      hasRailSourceSwitcher != oldWidget.hasRailSourceSwitcher;
}

/// Adaptive top-level scaffold switching between a Material 3 [NavigationBar]
/// on mobile and a keyboard/D-pad friendly [NavigationRail] on desktop and TV.
class AdaptiveScaffold extends StatelessWidget {
  const AdaptiveScaffold({
    super.key,
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.destinations,
    required this.body,
    this.floatingActionButton,
    this.appBar,
    this.isTvOverride,
    this.railTrailing,
    this.versionLabel,
  });

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final List<AdaptiveDestination> destinations;
  final Widget body;
  final Widget? floatingActionButton;
  final PreferredSizeWidget? appBar;
  final bool? isTvOverride;
  final Widget? railTrailing;
  final String? versionLabel;

  Widget _buildVersionBadge(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      versionLabel!,
      key: const Key('app-version-badge'),
      style: theme.textTheme.labelSmall?.copyWith(
        fontSize: 10,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.2,
        color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mode = DeviceLayout.resolve(
      context,
      isAndroidTvOverride: isTvOverride ?? false,
    );

    if (mode == DeviceLayoutMode.mobile) {
      return Scaffold(
        appBar: appBar,
        body: versionLabel == null
            ? body
            : Stack(
                children: [
                  body,
                  Positioned(
                    left: 10,
                    bottom: 4,
                    child: IgnorePointer(
                      child: _buildVersionBadge(context),
                    ),
                  ),
                ],
              ),
        floatingActionButton: floatingActionButton,
        bottomNavigationBar: NavigationBar(
          selectedIndex: selectedIndex,
          onDestinationSelected: onDestinationSelected,
          destinations: [
            for (final destination in destinations)
              NavigationDestination(
                icon: Icon(destination.icon),
                selectedIcon: Icon(destination.selectedIcon),
                label: destination.label,
              ),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: appBar,
      floatingActionButton: floatingActionButton,
      body: Row(
        children: [
          FocusTraversalGroup(
            child: NavigationRail(
              selectedIndex: selectedIndex,
              onDestinationSelected: onDestinationSelected,
              labelType: NavigationRailLabelType.all,
              leading: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.asset(
                    'assets/logo/claw-media-logo.png',
                    width: 38,
                    height: 38,
                    errorBuilder: (_, _, _) => const Icon(
                      Icons.play_circle_filled,
                      size: 32,
                    ),
                  ),
                ),
              ),
              trailing: (railTrailing != null || versionLabel != null)
                  ? Expanded(
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ?railTrailing,
                              if (railTrailing != null && versionLabel != null)
                                const SizedBox(height: 6),
                              if (versionLabel != null)
                                _buildVersionBadge(context),
                            ],
                          ),
                        ),
                      ),
                    )
                  : null,
              destinations: [
                for (final destination in destinations)
                  NavigationRailDestination(
                    icon: Icon(destination.icon),
                    selectedIcon: Icon(destination.selectedIcon),
                    label: Text(destination.label),
                  ),
              ],
            ),
          ),
          const VerticalDivider(width: 1, thickness: 1),
          Expanded(
            child: AdaptiveScaffoldScope(
              hasRailSourceSwitcher: railTrailing != null,
              child: FocusTraversalGroup(
                child: body,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
