import 'package:material_ui/material_ui.dart';

/// Displays a plugin's remote logo (`iconUrl`) inside a rounded container,
/// falling back cleanly to a type-specific icon when missing or unavailable.
class PluginLogoAvatar extends StatelessWidget {
  const PluginLogoAvatar({
    super.key,
    required this.iconUrl,
    required this.type,
    this.size = 40,
    this.borderRadius = 10,
    this.highlighted = false,
  });

  final String? iconUrl;
  final String type;
  final double size;
  final double borderRadius;
  final bool highlighted;

  static IconData fallbackIconForType(String type) {
    switch (type) {
      case 'movie':
        return Icons.movie_outlined;
      case 'comic':
        return Icons.menu_book_outlined;
      case 'novel':
        return Icons.auto_stories_outlined;
      case 'iptv':
        return Icons.live_tv_outlined;
      case 'bilingual':
        return Icons.translate;
      case 'sports':
        return Icons.sports_soccer;
      default:
        return Icons.extension_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final trimmedUrl = iconUrl?.trim();
    final hasUrl = trimmedUrl != null && trimmedUrl.isNotEmpty;

    final fallback = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: highlighted
            ? theme.colorScheme.primaryContainer
            : theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(borderRadius),
      ),
      child: Icon(
        fallbackIconForType(type),
        size: size * 0.55,
        color: highlighted
            ? theme.colorScheme.onPrimaryContainer
            : theme.colorScheme.onSurfaceVariant,
      ),
    );

    if (!hasUrl) {
      return fallback;
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: SizedBox(
        width: size,
        height: size,
        child: Image.network(
          trimmedUrl,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => fallback,
        ),
      ),
    );
  }
}
