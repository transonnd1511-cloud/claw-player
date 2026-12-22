import 'package:claw_media/features/short/short_feed_view.dart';
import 'package:claw_media/shared/models/media_models.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Arguments passed to `/short/:pluginId` via `GoRouter.extra` so the TikTok
/// feed can reuse already-loaded items and categories without re-fetching.
class ShortFeedArgs {
  const ShortFeedArgs({
    required this.pluginName,
    this.initialItems = const [],
    this.initialCategories = const [],
    this.initialCategoryId,
    this.initialPage = 1,
    this.initialHasNext = false,
    this.initialIndex = 0,
  });

  final String pluginName;
  final List<MediaItem> initialItems;
  final List<MediaCategory> initialCategories;
  final String? initialCategoryId;
  final int initialPage;
  final bool initialHasNext;
  final int initialIndex;
}

/// Full-screen TikTok-style vertical video feed route for extended video
/// sources.
class ShortFeedScreen extends StatelessWidget {
  const ShortFeedScreen({
    super.key,
    required this.pluginId,
    this.args,
  });

  final String pluginId;
  final ShortFeedArgs? args;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: ShortFeedView(
        pluginId: pluginId,
        pluginName: args?.pluginName ?? pluginId,
        initialItems: args?.initialItems ?? const [],
        initialCategories: args?.initialCategories ?? const [],
        initialCategoryId: args?.initialCategoryId,
        initialPage: args?.initialPage ?? 1,
        initialHasNext: args?.initialHasNext ?? false,
        initialIndex: args?.initialIndex ?? 0,
        onExit: () => GoRouter.maybeOf(context)?.pop(),
      ),
    );
  }
}
