import 'package:claw_media/app/providers.dart';
import 'package:claw_media/core/repo_manager/source_repo_model.dart';
import 'package:claw_media/core/storage/app_database.dart';
import 'package:claw_media/shared/adaptive_ui/device_layout.dart';
import 'package:claw_media/shared/adaptive_ui/media_poster_image.dart';
import 'package:claw_media/shared/adaptive_ui/tv_focus_card.dart';
import 'package:claw_media/shared/models/media_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Builds the router path for opening a media item detail screen.
String buildMediaDetailRoute(String pluginId, String itemId, String type) {
  final encodedId = Uri.encodeComponent(itemId);
  return switch (type) {
    'movie' || 'bilingual' || 'short' || 'audiobook' =>
      '/movie/$pluginId/$encodedId',
    'sports' => '/sports/$pluginId/$encodedId',
    'iptv' => '/iptv/$pluginId',
    'novel' => '/reader/$pluginId/$encodedId?mediaType=novel',
    _ => '/reader/$pluginId/$encodedId',
  };
}

/// Returns the fallback icon matching a [PluginType] or media type string.
IconData mediaFallbackIconForType(String type) {
  return switch (type) {
    'movie' => Icons.movie_outlined,
    'short' => Icons.smart_display_outlined,
    'bilingual' => Icons.translate,
    'sports' => Icons.sports_soccer,
    'novel' => Icons.auto_stories_outlined,
    'audiobook' => Icons.headphones_outlined,
    'iptv' => Icons.live_tv_outlined,
    _ => Icons.menu_book_outlined,
  };
}

/// Sectioned streaming homepage layout rendered under the `'Khám phá'` tab:
/// Hero Banner, Continue Watching (`Đang xem`), Favorites (`Yêu thích`), and
/// plugin-defined horizontal carousels.
class HomeSectionsView extends ConsumerWidget {
  const HomeSectionsView({
    super.key,
    required this.activePlugin,
    required this.selectedType,
    required this.sections,
    required this.onNavigate,
    required this.onSelectCategory,
  });

  final PluginsCacheData activePlugin;
  final PluginType selectedType;
  final List<MediaSection> sections;
  final void Function(String location) onNavigate;
  final ValueChanged<String> onSelectCategory;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final historyEntries =
        ref.watch(historyListProvider).valueOrNull ?? const <HistoryEntry>[];
    final favoriteEntries =
        ref.watch(favoritesListProvider).valueOrNull ?? const <FavoriteEntry>[];
    final catalog = ref.watch(sourceGroupCatalogProvider);
    final showExtended = ref.watch(showExtendedSourcesProvider);
    final isExtendedActive = catalog.isExtendedPlugin(activePlugin) ||
        catalog.isExtendedPluginId(activePlugin.pluginId);

    final continueWatching =
        (!catalog.showInContinueWatching(activePlugin) ||
                (isExtendedActive && !showExtended))
            ? const <HistoryEntry>[]
            : [
                for (final entry in historyEntries)
                  if (entry.pluginId == activePlugin.pluginId) entry,
              ];
    final favorites = [
      for (final entry in favoriteEntries)
        if (entry.pluginId == activePlugin.pluginId) entry,
    ];

    MediaSection? explicitHeroSection;
    for (final section in sections) {
      if ((section.layout == 'hero' || section.id == 'hero') &&
          section.items.isNotEmpty) {
        explicitHeroSection = section;
        break;
      }
    }

    MediaItem? heroItem = explicitHeroSection?.items.first;
    if (heroItem == null) {
      for (final section in sections) {
        if (section.items.isNotEmpty) {
          heroItem = section.items.first;
          break;
        }
      }
    }

    final horizontalSections = [
      for (final section in sections)
        if (section != explicitHeroSection && section.items.isNotEmpty) section,
    ];

    final fallbackIcon = mediaFallbackIconForType(selectedType.name);

    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (heroItem != null)
            _HeroBanner(
              key: const Key('home-hero-banner'),
              item: heroItem,
              fallbackIcon: fallbackIcon,
              onTap: () => onNavigate(
                buildMediaDetailRoute(
                  activePlugin.pluginId,
                  heroItem!.id,
                  heroItem.type ?? selectedType.name,
                ),
              ),
            ),
          if (continueWatching.isNotEmpty)
            _HorizontalCarouselSection(
              key: const Key('home-continue-watching-section'),
              title: 'Đang xem',
              itemCount: continueWatching.length,
              itemBuilder: (context, index) {
                final entry = continueWatching[index];
                return MediaPosterCard(
                  title: entry.title,
                  subtitle: _formatContinueSubtitle(entry),
                  posterUrl: entry.posterUrl,
                  fallbackIcon: mediaFallbackIconForType(entry.type),
                  showPlayOverlay: true,
                  progress: entry.positionSeconds > 0 ? 0.42 : null,
                  onTap: () => onNavigate(
                    buildMediaDetailRoute(
                      entry.pluginId,
                      entry.itemId,
                      entry.type,
                    ),
                  ),
                );
              },
            ),
          if (favorites.isNotEmpty)
            _HorizontalCarouselSection(
              key: const Key('home-favorites-section'),
              title: 'Yêu thích',
              itemCount: favorites.length,
              itemBuilder: (context, index) {
                final entry = favorites[index];
                return MediaPosterCard(
                  title: entry.title,
                  subtitle: entry.type.toUpperCase(),
                  posterUrl: entry.posterUrl,
                  fallbackIcon: mediaFallbackIconForType(entry.type),
                  onTap: () => onNavigate(
                    buildMediaDetailRoute(
                      entry.pluginId,
                      entry.itemId,
                      entry.type,
                    ),
                  ),
                );
              },
            ),
          for (final section in horizontalSections)
            _HorizontalCarouselSection(
              key: ValueKey('home-section-${section.id}'),
              title: section.title,
              onSeeAll: section.categoryId != null &&
                      section.categoryId!.trim().isNotEmpty
                  ? () => onSelectCategory(section.categoryId!)
                  : null,
              itemCount: section.items.length,
              itemBuilder: (context, index) {
                final item = section.items[index];
                return MediaPosterCard(
                  title: item.title,
                  subtitle: item.subtitle,
                  posterUrl: item.posterUrl,
                  posterHeaders: item.posterHeaders,
                  rating: item.rating,
                  badge: item.badge,
                  fallbackIcon: mediaFallbackIconForType(
                    item.type ?? selectedType.name,
                  ),
                  onTap: () => onNavigate(
                    buildMediaDetailRoute(
                      activePlugin.pluginId,
                      item.id,
                      item.type ?? selectedType.name,
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  static String? _formatContinueSubtitle(HistoryEntry entry) {
    final chapterOrEp = entry.lastEpisodeOrChapterName?.trim();
    final String posLabel;
    switch (entry.type) {
      case 'comic':
        posLabel =
            entry.positionSeconds > 0 ? 'Trang ${entry.positionSeconds + 1}' : '';
        break;
      case 'novel':
      case 'iptv':
        posLabel = '';
        break;
      default:
        posLabel = _formatPosition(entry.positionSeconds);
        break;
    }
    final parts = <String>[
      if (chapterOrEp != null && chapterOrEp.isNotEmpty) chapterOrEp,
      if (posLabel.isNotEmpty) posLabel,
    ];
    if (parts.isEmpty) {
      return null;
    }
    return parts.join(' • ');
  }

  static String _formatPosition(int seconds) {
    if (seconds <= 0) return '';
    final duration = Duration(seconds: seconds);
    final hours = duration.inHours;
    final minutes = (duration.inMinutes % 60).toString().padLeft(2, '0');
    final secs = (duration.inSeconds % 60).toString().padLeft(2, '0');
    if (hours > 0) {
      return '$hours:$minutes:$secs';
    }
    return '$minutes:$secs';
  }
}

class _HeroBanner extends StatelessWidget {
  const _HeroBanner({
    super.key,
    required this.item,
    required this.fallbackIcon,
    required this.onTap,
  });

  final MediaItem item;
  final IconData fallbackIcon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isTv = DeviceLayout.resolve(context) == DeviceLayoutMode.tv;
    final horizontalPadding = DeviceLayout.horizontalPadding(context);
    final trimmedBadge = item.badge?.trim();
    final hasBadge = trimmedBadge != null && trimmedBadge.isNotEmpty;
    final hasRating = item.rating != null && item.rating! > 0;
    final hasSubtitle =
        item.subtitle != null && item.subtitle!.trim().isNotEmpty;

    return TvFocusCard(
      borderRadius: BorderRadius.zero,
      onTap: onTap,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 520;
          final bannerHeight = isTv ? 300.0 : (isWide ? 276.0 : 284.0);

          return SizedBox(
            height: bannerHeight,
            width: double.infinity,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (item.posterUrl != null &&
                    item.posterUrl!.trim().isNotEmpty)
                  Image.network(
                    item.posterUrl!,
                    headers: item.posterHeaders.isEmpty
                        ? null
                        : item.posterHeaders,
                    fit: BoxFit.cover,
                    alignment: Alignment.topCenter,
                    errorBuilder: (_, _, _) =>
                        _HeroBackdropFallback(icon: fallbackIcon),
                  )
                else
                  _HeroBackdropFallback(icon: fallbackIcon),
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        theme.scaffoldBackgroundColor.withValues(alpha: 0.45),
                        Colors.black.withValues(alpha: 0.22),
                        theme.scaffoldBackgroundColor.withValues(alpha: 0.78),
                        theme.scaffoldBackgroundColor,
                      ],
                      stops: const [0.0, 0.35, 0.74, 1.0],
                    ),
                  ),
                ),
                if (isWide)
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                        colors: [
                          theme.scaffoldBackgroundColor.withValues(alpha: 0.88),
                          Colors.transparent,
                        ],
                        stops: const [0.0, 0.65],
                      ),
                    ),
                  ),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    horizontalPadding,
                    16,
                    horizontalPadding,
                    16,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      if (isWide &&
                          item.posterUrl != null &&
                          item.posterUrl!.trim().isNotEmpty) ...[
                        SizedBox(
                          height: 168,
                          child: AspectRatio(
                            aspectRatio: 2 / 3,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Image.network(
                                item.posterUrl!,
                                headers: item.posterHeaders.isEmpty
                                    ? null
                                    : item.posterHeaders,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) =>
                                    _HeroBackdropFallback(icon: fallbackIcon),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 16),
                      ],
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.end,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (hasBadge || hasRating) ...[
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 4,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      if (hasBadge)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: theme
                                                .colorScheme.primaryContainer,
                                            borderRadius: BorderRadius.circular(
                                              6,
                                            ),
                                          ),
                                          child: Text(
                                            trimmedBadge,
                                            style: TextStyle(
                                              color: theme.colorScheme
                                                  .onPrimaryContainer,
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      if (hasRating)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Colors.black.withValues(
                                              alpha: 0.72,
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              6,
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const Icon(
                                                Icons.star,
                                                size: 14,
                                                color: Colors.amber,
                                              ),
                                              const SizedBox(width: 4),
                                              Text(
                                                item.rating!.toStringAsFixed(1),
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                ],
                                Flexible(
                                  child: Text(
                                    item.title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.titleLarge?.copyWith(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                if (hasSubtitle) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    item.subtitle!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: Colors.white70,
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 12),
                                Wrap(
                                  spacing: 10,
                                  runSpacing: 8,
                                  children: [
                                    FilledButton.icon(
                                      style: FilledButton.styleFrom(
                                        backgroundColor: const Color(0xFFF8FAFC),
                                        foregroundColor: const Color(0xFF0B0F17),
                                      ),
                                      onPressed: onTap,
                                      icon: const Icon(Icons.play_arrow_rounded),
                                      label: const Text('Xem ngay'),
                                    ),
                                    OutlinedButton.icon(
                                      style: OutlinedButton.styleFrom(
                                        backgroundColor:
                                            Colors.white.withValues(alpha: 0.12),
                                        foregroundColor: Colors.white,
                                        side: BorderSide(
                                          color: Colors.white
                                              .withValues(alpha: 0.28),
                                        ),
                                      ),
                                      onPressed: onTap,
                                      icon: const Icon(
                                        Icons.info_outline_rounded,
                                        size: 17,
                                      ),
                                      label: const Text('Chi tiết'),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
          },
        ),
      );
  }
}

class _HeroBackdropFallback extends StatelessWidget {
  const _HeroBackdropFallback({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            theme.colorScheme.primaryContainer.withValues(alpha: 0.5),
            theme.colorScheme.surfaceContainerHighest,
          ],
        ),
      ),
      child: Align(
        alignment: Alignment.topRight,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Icon(
            icon,
            size: 72,
            color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.35),
          ),
        ),
      ),
    );
  }
}

class _HorizontalCarouselSection extends StatelessWidget {
  const _HorizontalCarouselSection({
    super.key,
    required this.title,
    this.onSeeAll,
    required this.itemCount,
    required this.itemBuilder,
  });

  final String title;
  final VoidCallback? onSeeAll;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isTv = DeviceLayout.resolve(context) == DeviceLayoutMode.tv;
    final horizontalPadding = DeviceLayout.horizontalPadding(context);
    final listHeight = isTv ? 226.0 : 196.0;
    final cardWidth = isTv ? 138.0 : 116.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            horizontalPadding,
            12,
            horizontalPadding - 6,
            6,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (onSeeAll != null)
                TextButton(
                  onPressed: onSeeAll,
                  child: const Text('Xem tất cả'),
                ),
            ],
          ),
        ),
        SizedBox(
          height: listHeight,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
            itemCount: itemCount,
            itemBuilder: (context, index) => Padding(
              padding: EdgeInsets.only(right: index < itemCount - 1 ? 10 : 0),
              child: SizedBox(
                width: cardWidth,
                child: itemBuilder(context, index),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Poster card widget shared across HomeScreen grids and horizontal carousels.
class MediaPosterCard extends StatelessWidget {
  const MediaPosterCard({
    super.key,
    required this.title,
    this.subtitle,
    this.posterUrl,
    this.posterHeaders = const {},
    this.rating,
    this.badge,
    required this.fallbackIcon,
    this.autofocus = false,
    this.showPlayOverlay = false,
    this.progress,
    required this.onTap,
  });

  final String title;
  final String? subtitle;
  final String? posterUrl;
  final Map<String, String> posterHeaders;
  final double? rating;
  final String? badge;
  final IconData fallbackIcon;
  final bool autofocus;
  final bool showPlayOverlay;
  final double? progress;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isTv = DeviceLayout.resolve(context) == DeviceLayoutMode.tv;
    return TvFocusCard(
      autofocus: autofocus,
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: MediaPosterImage(
              posterUrl: posterUrl,
              headers: posterHeaders,
              fallbackIcon: fallbackIcon,
              rating: rating,
              badge: badge,
              borderRadius: BorderRadius.circular(12),
              showPlayOverlay: showPlayOverlay,
              progress: progress,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 7, 4, 2),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: isTv ? 14 : 12.5,
                    height: 1.24,
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
                if (subtitle != null && subtitle!.trim().isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontSize: isTv ? 12 : 11,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
