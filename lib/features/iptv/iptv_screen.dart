import 'package:claw_media/app/providers.dart';
import 'package:claw_media/core/plugin_engine/plugin_repository.dart';
import 'package:claw_media/features/player/video_player_screen.dart';
import 'package:claw_media/shared/adaptive_ui/device_layout.dart';
import 'package:claw_media/shared/adaptive_ui/tv_focus_card.dart';
import 'package:claw_media/shared/models/media_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Displays IPTV channels from a plugin with group filter chips, live search
/// filtering, and D-pad focusable channel cards that launch [VideoPlayerScreen].
class IptvScreen extends ConsumerStatefulWidget {
  const IptvScreen({
    super.key,
    required this.pluginId,
  });

  final String pluginId;

  @override
  ConsumerState<IptvScreen> createState() => _IptvScreenState();
}

class _IptvScreenState extends ConsumerState<IptvScreen> {
  final TextEditingController _searchController = TextEditingController();

  bool _isLoading = true;
  Object? _error;
  List<IptvChannel> _channels = const [];
  String _selectedGroup = 'All';
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _loadChannels();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadChannels() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final channels = await ref
          .read(pluginRepositoryProvider)
          .getChannels(widget.pluginId);
      if (!mounted) return;
      setState(() {
        _channels = channels;
        _selectedGroup = 'All';
        _isLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _isLoading = false;
      });
    }
  }

  List<String> get _groups {
    final seen = <String>{};
    final groups = <String>['All'];
    for (final channel in _channels) {
      final group = channel.group.trim();
      if (group.isNotEmpty && seen.add(group)) {
        groups.add(group);
      }
    }
    return groups;
  }

  List<IptvChannel> get _filteredChannels {
    final query = _searchQuery.trim().toLowerCase();
    return _channels.where((channel) {
      final matchesGroup =
          _selectedGroup == 'All' || channel.group.trim() == _selectedGroup;
      if (!matchesGroup) return false;
      if (query.isEmpty) return true;
      return channel.name.toLowerCase().contains(query) ||
          channel.group.toLowerCase().contains(query);
    }).toList();
  }

  Future<void> _openChannel(List<IptvChannel> channels, int index) async {
    if (index < 0 || index >= channels.length) return;
    final channel = channels[index];
    final args = VideoPlayerArgs(
      title: channel.name,
      channels: channels,
      initialIndex: index,
      pluginId: widget.pluginId,
      itemId: channel.id,
      mediaType: 'iptv',
    );

    final router = GoRouter.maybeOf(context);
    if (router != null) {
      await router.push('/player', extra: args);
    } else {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => VideoPlayerScreen.fromArgs(args),
        ),
      );
    }
  }

  void _openPlayground() {
    final router = GoRouter.maybeOf(context);
    router?.push('/playground?pluginId=${Uri.encodeComponent(widget.pluginId)}');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('IPTV Channels'),
        actions: [
          IconButton(
            tooltip: 'Reload channels',
            onPressed: _isLoading ? null : _loadChannels,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_error != null) {
      return _IptvErrorState(
        error: _error!,
        onRetry: _loadChannels,
        onOpenPlayground: _openPlayground,
      );
    }

    if (_channels.isEmpty) {
      return const Center(
        child: Text('No IPTV channels available from this source.'),
      );
    }

    final groups = _groups;
    final filtered = _filteredChannels;
    final mode = DeviceLayout.resolve(context);
    final maxExtent = mode == DeviceLayoutMode.tv ? 260.0 : 220.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: TextField(
            controller: _searchController,
            decoration: InputDecoration(
              hintText: 'Search channels...',
              prefixIcon: const Icon(Icons.search),
              border: const OutlineInputBorder(),
              suffixIcon: _searchQuery.isNotEmpty
                  ? IconButton(
                      tooltip: 'Clear search',
                      onPressed: () {
                        _searchController.clear();
                        setState(() => _searchQuery = '');
                      },
                      icon: const Icon(Icons.clear),
                    )
                  : null,
            ),
            onChanged: (value) => setState(() => _searchQuery = value),
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Row(
            children: [
              for (final group in groups) ...[
                ChoiceChip(
                  label: Text(group),
                  selected: _selectedGroup == group,
                  onSelected: (_) => setState(() => _selectedGroup = group),
                ),
                const SizedBox(width: 8),
              ],
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('No channels match the current filter.'),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        onPressed: () {
                          _searchController.clear();
                          setState(() {
                            _selectedGroup = 'All';
                            _searchQuery = '';
                          });
                        },
                        child: const Text('Clear Filters'),
                      ),
                    ],
                  ),
                )
              : GridView.builder(
                  padding: const EdgeInsets.all(16),
                  gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: maxExtent,
                    childAspectRatio: 1.45,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                  ),
                  itemCount: filtered.length,
                  itemBuilder: (context, index) {
                    final channel = filtered[index];
                    return _IptvChannelCard(
                      channel: channel,
                      autofocus: index == 0,
                      onTap: () => _openChannel(filtered, index),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _IptvChannelCard extends StatelessWidget {
  const _IptvChannelCard({
    required this.channel,
    required this.autofocus,
    required this.onTap,
  });

  final IptvChannel channel;
  final bool autofocus;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasLogo =
        channel.logoUrl != null && channel.logoUrl!.trim().isNotEmpty;

    return TvFocusCard(
      autofocus: autofocus,
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
        ),
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: SizedBox(
                    width: 36,
                    height: 36,
                    child: hasLogo
                        ? Image.network(
                            channel.logoUrl!,
                            fit: BoxFit.contain,
                            errorBuilder: (_, _, _) => const _ChannelLogoFallback(),
                          )
                        : const _ChannelLogoFallback(),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    channel.group,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
            const Spacer(),
            Text(
              channel.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChannelLogoFallback extends StatelessWidget {
  const _ChannelLogoFallback();

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      child: const Center(
        child: Icon(Icons.live_tv_outlined, size: 20),
      ),
    );
  }
}

class _IptvErrorState extends StatelessWidget {
  const _IptvErrorState({
    required this.error,
    required this.onRetry,
    required this.onOpenPlayground,
  });

  final Object error;
  final VoidCallback onRetry;
  final VoidCallback onOpenPlayground;

  @override
  Widget build(BuildContext context) {
    final message = error is PluginExecutionException
        ? (error as PluginExecutionException).message
        : error.toString();

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.error_outline,
                size: 48,
                color: Theme.of(context).colorScheme.error,
              ),
              const SizedBox(height: 12),
              Text(
                'Failed to load IPTV channels',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                maxLines: 5,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  FilledButton.icon(
                    onPressed: onRetry,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Retry'),
                  ),
                  OutlinedButton.icon(
                    onPressed: onOpenPlayground,
                    icon: const Icon(Icons.terminal),
                    label: const Text('Open in Playground'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
