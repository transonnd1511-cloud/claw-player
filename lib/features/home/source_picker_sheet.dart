import 'package:claw_media/app/providers.dart';
import 'package:claw_media/core/repo_manager/source_repo_model.dart';
import 'package:claw_media/core/storage/app_database.dart';
import 'package:claw_media/shared/adaptive_ui/plugin_logo_avatar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

const Map<PluginType, String> _pluginTypeLabels = {
  PluginType.movie: 'Movie',
  PluginType.comic: 'Comic',
  PluginType.novel: 'Novel',
  PluginType.iptv: 'IPTV',
};

PluginType _parsePluginType(String raw) {
  return PluginType.values.firstWhere(
    (value) => value.name == raw,
    orElse: () => PluginType.movie,
  );
}

/// Opens a grouped quick-picker bottom sheet allowing the user to switch the
/// active source or jump to the Sources management screen.
Future<void> showSourcePickerSheet({
  required BuildContext context,
  required WidgetRef ref,
  required List<PluginsCacheData> plugins,
  required PluginsCacheData activePlugin,
  VoidCallback? onManageSources,
}) async {
  final grouped = <PluginType, List<PluginsCacheData>>{
    for (final type in PluginType.values) type: [],
  };
  for (final plugin in plugins) {
    grouped[_parsePluginType(plugin.type)]!.add(plugin);
  }

  final result = await showModalBottomSheet<String>(
    context: context,
    builder: (sheetContext) {
      final theme = Theme.of(sheetContext);
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Chọn nguồn phát',
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () {
                      Navigator.of(sheetContext).pop('__manage_sources__');
                    },
                    icon: const Icon(Icons.tune, size: 18),
                    label: const Text('Manage Sources'),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final type in PluginType.values)
                    if (grouped[type]!.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                        child: Text(
                          _pluginTypeLabels[type]!,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: theme.colorScheme.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      for (final plugin in grouped[type]!)
                        ListTile(
                          leading: PluginLogoAvatar(
                            iconUrl: plugin.iconUrl,
                            type: plugin.type,
                            size: 36,
                            borderRadius: 8,
                            highlighted:
                                plugin.pluginId == activePlugin.pluginId,
                          ),
                          title: Text(plugin.name),
                          subtitle: Text(
                            '${plugin.format.toUpperCase()} • v${plugin.version}',
                          ),
                          trailing: plugin.pluginId == activePlugin.pluginId
                              ? Icon(
                                  Icons.check_circle,
                                  color: theme.colorScheme.primary,
                                )
                              : null,
                          onTap: () => Navigator.of(sheetContext)
                              .pop(plugin.pluginId),
                        ),
                    ],
                ],
              ),
            ),
          ],
        ),
      );
    },
  );

  if (result == '__manage_sources__') {
    if (onManageSources != null) {
      onManageSources();
    } else if (context.mounted) {
      GoRouter.maybeOf(context)?.go('/sources');
    }
    return;
  }

  if (result != null && result != activePlugin.pluginId) {
    ref.read(activePluginIdProvider.notifier).state = result;
  }
}
