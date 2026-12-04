import 'package:claw_media/app/providers.dart';
import 'package:claw_media/core/debug/debug_telemetry.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

enum _DebugFilter { all, api, log, error }

/// Global Alice-style HTTP & Log inspector overlay automatically shown when
/// [debugModeProvider] is enabled.
class DebugApiOverlay extends ConsumerStatefulWidget {
  const DebugApiOverlay({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<DebugApiOverlay> createState() => _DebugApiOverlayState();
}

class _DebugApiOverlayState extends ConsumerState<DebugApiOverlay> {
  bool _expanded = false;
  _DebugFilter _filter = _DebugFilter.all;
  final TextEditingController _searchController = TextEditingController();
  DebugTelemetryEntry? _selectedEntry;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<DebugTelemetryEntry> _applyFilter(List<DebugTelemetryEntry> entries) {
    final query = _searchController.text.trim().toLowerCase();
    return entries.where((entry) {
      final matchesFilter = switch (_filter) {
        _DebugFilter.all => true,
        _DebugFilter.api => entry.kind == DebugEntryKind.api,
        _DebugFilter.log => entry.kind == DebugEntryKind.log,
        _DebugFilter.error => entry.isError,
      };
      if (!matchesFilter) return false;
      if (query.isEmpty) return true;
      final haystack = entry.kind == DebugEntryKind.api
          ? '${entry.method ?? ''} ${entry.url ?? ''} ${entry.statusCode ?? ''}'
          : '${entry.level ?? ''} ${entry.message ?? ''}';
      return haystack.toLowerCase().contains(query);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final debugEnabled = ref.watch(debugModeProvider);
    if (!debugEnabled) {
      return widget.child;
    }

    final telemetry = ref.watch(debugTelemetryProvider);

    return ListenableBuilder(
      listenable: telemetry,
      builder: (context, _) {
        final entries = telemetry.entries;
        final filtered = _applyFilter(entries);

        return Stack(
          children: [
            widget.child,
            if (_expanded)
              Positioned(
                left: 12,
                right: 12,
                bottom: 84,
                height: (MediaQuery.sizeOf(context).height * 0.62)
                    .clamp(240.0, 560.0),
                child: Material(
                  key: const Key('debug-api-panel'),
                  elevation: 10,
                  borderRadius: BorderRadius.circular(14),
                  color: const Color(0xF5141922),
                  clipBehavior: Clip.antiAlias,
                  child: Overlay(
                    initialEntries: [
                      OverlayEntry(
                        builder: (overlayContext) => _selectedEntry != null
                            ? _AliceEntryDetailView(
                                entry: _selectedEntry!,
                                onBack: () =>
                                    setState(() => _selectedEntry = null),
                                onClose: () => setState(() {
                                  _selectedEntry = null;
                                  _expanded = false;
                                }),
                              )
                            : Column(
                                children: [
                              Padding(
                                padding: const EdgeInsets.fromLTRB(12, 8, 6, 4),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.bug_report,
                                      size: 18,
                                      color: Colors.amberAccent,
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        'HTTP Inspector (${entries.length})',
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleSmall
                                            ?.copyWith(
                                              fontWeight: FontWeight.w700,
                                            ),
                                      ),
                                    ),
                                    TextButton(
                                      key: const Key('debug-api-clear'),
                                      onPressed: telemetry.clear,
                                      child: const Text('Xóa'),
                                    ),
                                    IconButton(
                                      key: const Key('debug-api-close'),
                                      tooltip: 'Thu gọn',
                                      onPressed: () =>
                                          setState(() => _expanded = false),
                                      icon: const Icon(
                                        Icons.keyboard_arrow_down,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(12, 0, 12, 6),
                                child: TextField(
                                  key: const Key('debug-api-search'),
                                  controller: _searchController,
                                  style: const TextStyle(fontSize: 12),
                                  decoration: InputDecoration(
                                    isDense: true,
                                    hintText: 'Lọc theo URL, method, status...',
                                    prefixIcon:
                                        const Icon(Icons.search, size: 16),
                                    suffixIcon: _searchController.text.isNotEmpty
                                        ? IconButton(
                                            icon: const Icon(
                                              Icons.clear,
                                              size: 16,
                                            ),
                                            onPressed: () => setState(
                                              () => _searchController.clear(),
                                            ),
                                          )
                                        : null,
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                  ),
                                  onChanged: (_) => setState(() {}),
                                ),
                              ),
                              Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(12, 0, 12, 6),
                                child: SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: Row(
                                    children: [
                                      for (final item in const [
                                        (_DebugFilter.all, 'Tất cả'),
                                        (_DebugFilter.api, 'API'),
                                        (_DebugFilter.log, 'Logs'),
                                        (_DebugFilter.error, 'Lỗi'),
                                      ]) ...[
                                        ChoiceChip(
                                          label: Text(item.$2),
                                          selected: _filter == item.$1,
                                          onSelected: (_) =>
                                              setState(() => _filter = item.$1),
                                        ),
                                        const SizedBox(width: 6),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                              const Divider(height: 1),
                              Flexible(
                                child: filtered.isEmpty
                                    ? const Padding(
                                        padding: EdgeInsets.all(20),
                                        child: Text(
                                          'Chưa có request API hoặc log nào.',
                                        ),
                                      )
                                    : ListView.separated(
                                        shrinkWrap: true,
                                        padding: const EdgeInsets.all(8),
                                        itemCount: filtered.length,
                                        separatorBuilder: (_, _) =>
                                            const Divider(height: 8),
                                        itemBuilder: (context, index) {
                                          final entry = filtered[index];
                                          return _DebugEntryTile(
                                            entry: entry,
                                            onTap: entry.kind ==
                                                    DebugEntryKind.api
                                                ? () => setState(
                                                    () =>
                                                        _selectedEntry = entry,
                                                  )
                                                : null,
                                          );
                                        },
                                      ),
                              ),
                            ],
                          ),
                      ),
                    ],
                  ),
                ),
              ),
            Positioned(
              right: 12,
              bottom: 84,
              child: Visibility(
                visible: !_expanded,
                child: Material(
                  key: const Key('debug-api-pill'),
                  elevation: 6,
                  borderRadius: BorderRadius.circular(20),
                  color: const Color(0xE61B2432),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: () => setState(() => _expanded = true),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.bug_report,
                            size: 16,
                            color: Colors.amberAccent,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'API (${entries.length})',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _DebugEntryTile extends StatelessWidget {
  const _DebugEntryTile({required this.entry, this.onTap});

  final DebugTelemetryEntry entry;
  final VoidCallback? onTap;

  String _formatBytes(int? bytes) {
    if (bytes == null) return '';
    if (bytes < 1024) return '${bytes}B';
    return '${(bytes / 1024).toStringAsFixed(1)}KB';
  }

  String _formatTime(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    final s = dt.second.toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final isApi = entry.kind == DebugEntryKind.api;
    final statusColor = entry.isError
        ? Colors.redAccent
        : (isApi ? Colors.greenAccent : Colors.lightBlueAccent);

    final badge = isApi
        ? '${entry.method ?? 'HTTP'} ${entry.statusCode ?? 'ERR'}'
        : (entry.level ?? 'INFO').toUpperCase();

    final metaParts = <String>[
      _formatTime(entry.timestamp),
      if (entry.durationMs != null) '${entry.durationMs}ms',
      if (entry.responseBytes != null) _formatBytes(entry.responseBytes),
    ];

    final mainText = isApi ? (entry.url ?? '') : (entry.message ?? '');

    return InkWell(
      onTap: onTap,
      onLongPress: () {
        Clipboard.setData(ClipboardData(text: mainText));
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Đã sao chép nội dung debug'),
            duration: Duration(seconds: 1),
          ),
        );
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: statusColor.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                badge,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: statusColor,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    mainText,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      fontFamily: 'monospace',
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    metaParts.join(' • '),
                    style: TextStyle(
                      fontSize: 10,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (isApi)
              const Icon(Icons.chevron_right, size: 16, color: Colors.white54),
          ],
        ),
      ),
    );
  }
}

class _AliceEntryDetailView extends StatelessWidget {
  const _AliceEntryDetailView({
    required this.entry,
    required this.onBack,
    required this.onClose,
  });

  final DebugTelemetryEntry entry;
  final VoidCallback onBack;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final uri = Uri.tryParse(entry.url ?? '');
    final title = uri != null
        ? '${entry.method ?? 'GET'} ${uri.path.isEmpty ? '/' : uri.path}'
        : (entry.method ?? 'HTTP');

    return DefaultTabController(
      length: 3,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
            child: Row(
              children: [
                IconButton(
                  key: const Key('debug-detail-back'),
                  tooltip: 'Quay lại',
                  onPressed: onBack,
                  icon: const Icon(Icons.arrow_back, size: 20),
                ),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context)
                        .textTheme
                        .titleSmall
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                TextButton.icon(
                  key: const Key('debug-copy-curl'),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: entry.toCurlCommand()));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Đã sao chép cURL'),
                        duration: Duration(seconds: 1),
                      ),
                    );
                  },
                  icon: const Icon(Icons.copy, size: 15),
                  label: const Text('cURL', style: TextStyle(fontSize: 12)),
                ),
                IconButton(
                  tooltip: 'Thu gọn',
                  onPressed: onClose,
                  icon: const Icon(Icons.keyboard_arrow_down),
                ),
              ],
            ),
          ),
          const TabBar(
            tabs: [
              Tab(text: 'Overview'),
              Tab(text: 'Request'),
              Tab(text: 'Response'),
            ],
          ),
          Flexible(
            child: TabBarView(
              children: [
                _buildOverviewTab(),
                _buildRequestTab(),
                _buildResponseTab(context),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOverviewTab() {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        _kv('URL', entry.url ?? ''),
        _kv('Method', entry.method ?? ''),
        _kv('Status', '${entry.statusCode ?? 'ERROR'}'),
        if (entry.durationMs != null) _kv('Duration', '${entry.durationMs} ms'),
        if (entry.responseBytes != null)
          _kv('Response Size', '${entry.responseBytes} bytes'),
        _kv('Time', entry.timestamp.toIso8601String()),
        if (entry.error != null) _kv('Error', entry.error!),
      ],
    );
  }

  Widget _buildRequestTab() {
    final prettyBody = DebugTelemetryEntry.prettyJsonIfPossible(entry.requestBody);
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        const Text(
          'Headers',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
        ),
        const SizedBox(height: 4),
        if (entry.requestHeaders.isEmpty)
          const Text('(empty)', style: TextStyle(fontSize: 11))
        else
          for (final h in entry.requestHeaders.entries) _kv(h.key, h.value),
        const SizedBox(height: 12),
        const Text(
          'Body',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
        ),
        const SizedBox(height: 4),
        SelectableText(
          prettyBody.isEmpty ? '(empty)' : prettyBody,
          style: const TextStyle(fontSize: 11, fontFamily: 'monospace'),
        ),
      ],
    );
  }

  Widget _buildResponseTab(BuildContext context) {
    final prettyBody =
        DebugTelemetryEntry.prettyJsonIfPossible(entry.responseBody);
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Headers',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
              ),
            ),
            if (prettyBody.isNotEmpty)
              TextButton.icon(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: prettyBody));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Đã sao chép Response Body'),
                      duration: Duration(seconds: 1),
                    ),
                  );
                },
                icon: const Icon(Icons.copy, size: 14),
                label: const Text('Copy Body', style: TextStyle(fontSize: 11)),
              ),
          ],
        ),
        const SizedBox(height: 4),
        if (entry.responseHeaders.isEmpty)
          const Text('(empty)', style: TextStyle(fontSize: 11))
        else
          for (final h in entry.responseHeaders.entries) _kv(h.key, h.value),
        const SizedBox(height: 12),
        const Text(
          'Body',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
        ),
        const SizedBox(height: 4),
        SelectableText(
          prettyBody.isEmpty ? '(empty)' : prettyBody,
          style: const TextStyle(fontSize: 11, fontFamily: 'monospace'),
        ),
      ],
    );
  }

  Widget _kv(String key, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            key,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: Colors.amberAccent,
            ),
          ),
          SelectableText(
            value,
            style: const TextStyle(fontSize: 11, fontFamily: 'monospace'),
          ),
        ],
      ),
    );
  }
}
