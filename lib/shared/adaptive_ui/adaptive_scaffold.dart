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
  });

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final List<AdaptiveDestination> destinations;
  final Widget body;
  final Widget? floatingActionButton;
  final PreferredSizeWidget? appBar;
  final bool? isTvOverride;

  @override
  Widget build(BuildContext context) {
    final mode = DeviceLayout.resolve(
      context,
      isAndroidTvOverride: isTvOverride ?? false,
    );

    if (mode == DeviceLayoutMode.mobile) {
      return Scaffold(
        appBar: appBar,
        body: body,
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
            child: FocusTraversalGroup(
              child: body,
            ),
          ),
        ],
      ),
    );
  }
}
