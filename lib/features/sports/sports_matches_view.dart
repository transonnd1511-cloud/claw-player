import 'package:claw_media/shared/adaptive_ui/device_layout.dart';
import 'package:claw_media/shared/adaptive_ui/tv_focus_card.dart';
import 'package:claw_media/shared/models/media_models.dart';
import 'package:material_ui/material_ui.dart';

/// Parses a match title (`"Team A vs Team B"`) into `(home, away)`.
(String, String) parseMatchTeams(String title) {
  final parts = title.split(RegExp(r'\s+vs\s+', caseSensitive: false));
  if (parts.length >= 2) {
    return (parts[0].trim(), parts.sublist(1).join(' vs ').trim());
  }
  return (title.trim(), '');
}

/// Dedicated Sports scoreboard list/grid view used by `HomeScreen` when the
/// active plugin has `type == "sports"`.
class SportsMatchesView extends StatelessWidget {
  const SportsMatchesView({
    super.key,
    required this.pluginId,
    required this.items,
    required this.categories,
    required this.selectedCategoryId,
    required this.hasNext,
    required this.isLoadingMore,
    required this.onSelectCategory,
    required this.onLoadMore,
    required this.onOpenMatch,
  });

  final String pluginId;
  final List<MediaItem> items;
  final List<MediaCategory> categories;
  final String? selectedCategoryId;
  final bool hasNext;
  final bool isLoadingMore;
  final ValueChanged<String> onSelectCategory;
  final VoidCallback onLoadMore;
  final ValueChanged<MediaItem> onOpenMatch;

  @override
  Widget build(BuildContext context) {
    final mode = DeviceLayout.resolve(context);
    final isWide = mode != DeviceLayoutMode.mobile ||
        MediaQuery.sizeOf(context).width >= DeviceLayout.mobileBreakpoint;

    return CustomScrollView(
      slivers: [
        if (categories.isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (var i = 0; i < categories.length; i++) ...[
                      ChoiceChip(
                        key: Key('sports-category-${categories[i].id}'),
                        label: Text(categories[i].name),
                        selected: (selectedCategoryId ?? categories.first.id) ==
                            categories[i].id,
                        onSelected: (_) => onSelectCategory(categories[i].id),
                      ),
                      if (i < categories.length - 1) const SizedBox(width: 8),
                    ],
                  ],
                ),
              ),
            ),
          ),
        if (items.isEmpty)
          const SliverFillRemaining(
            hasScrollBody: false,
            child: Center(child: Text('Chưa có trận đấu nào.')),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            sliver: isWide
                ? SliverGrid(
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 520,
                      mainAxisExtent: 126,
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 12,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (context, index) => _SportsMatchCard(
                        item: items[index],
                        autofocus: index == 0,
                        onTap: () => onOpenMatch(items[index]),
                      ),
                      childCount: items.length,
                    ),
                  )
                : SliverList.separated(
                    itemCount: items.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, index) => _SportsMatchCard(
                      item: items[index],
                      autofocus: index == 0,
                      onTap: () => onOpenMatch(items[index]),
                    ),
                  ),
          ),
        if (hasNext)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              child: Center(
                child: isLoadingMore
                    ? const CircularProgressIndicator()
                    : OutlinedButton(
                        onPressed: onLoadMore,
                        child: const Text('Xem thêm trận'),
                      ),
              ),
            ),
          ),
      ],
    );
  }
}

class _SportsMatchCard extends StatelessWidget {
  const _SportsMatchCard({
    required this.item,
    required this.autofocus,
    required this.onTap,
  });

  final MediaItem item;
  final bool autofocus;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (homeTeam, awayTeam) = parseMatchTeams(item.title);
    final isLive = (item.badge ?? '').toUpperCase() == 'LIVE';
    final parts = (item.subtitle ?? '')
        .split('•')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    final statusText = parts.isNotEmpty ? parts[0] : (item.badge ?? '');
    final centerText = parts.length >= 2 ? parts[1] : 'vs';
    final leagueText = parts.length >= 3 ? parts.sublist(2).join(' • ') : '';

    return TvFocusCard(
      autofocus: autofocus,
      onTap: onTap,
      child: Container(
        key: Key('sports-match-${item.id}'),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(14),
          border: isLive
              ? Border.all(
                  color: Colors.redAccent.withValues(alpha: 0.55),
                  width: 1.2,
                )
              : null,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: isLive
                        ? Colors.redAccent
                        : theme.colorScheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    statusText.isEmpty ? 'MATCH' : statusText,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: isLive
                          ? Colors.white
                          : theme.colorScheme.onSecondaryContainer,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    leagueText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const Icon(Icons.play_circle_outline, size: 18),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _TeamColumn(
                    name: homeTeam,
                    logoUrl: item.posterUrl,
                    headers: item.posterHeaders,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Text(
                    centerText,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: isLive
                          ? Colors.redAccent
                          : theme.colorScheme.primary,
                    ),
                  ),
                ),
                Expanded(
                  child: _TeamColumn(
                    name: awayTeam.isEmpty ? 'TBD' : awayTeam,
                    logoUrl: item.secondaryPosterUrl,
                    headers: item.posterHeaders,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _TeamColumn extends StatelessWidget {
  const _TeamColumn({
    required this.name,
    this.logoUrl,
    this.headers = const {},
  });

  final String name;
  final String? logoUrl;
  final Map<String, String> headers;

  @override
  Widget build(BuildContext context) {
    final trimmed = logoUrl?.trim();
    return Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: SizedBox(
            width: 32,
            height: 32,
            child: trimmed != null && trimmed.isNotEmpty
                ? Image.network(
                    trimmed,
                    headers: headers.isEmpty ? null : headers,
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => const Icon(
                      Icons.sports_soccer,
                      size: 22,
                    ),
                  )
                : const Icon(Icons.sports_soccer, size: 22),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
          ),
        ),
      ],
    );
  }
}
