import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:claw_media/app/providers.dart';
import 'package:claw_media/core/repo_manager/sync_bundle_service.dart';
import 'package:claw_media/core/storage/app_database.dart';
import 'package:claw_media/shared/adaptive_ui/device_layout.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';

/// Opens the cross-platform QR & LAN sync UI (full-screen page on mobile for
/// spacious interaction, centered [Dialog] on desktop and TV).
Future<void> showQrShareDialog({
  required BuildContext context,
  required WidgetRef ref,
  required VoidCallback onSynced,
}) {
  final isMobile = DeviceLayout.resolve(context) == DeviceLayoutMode.mobile;
  if (isMobile) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => _QrShareScaffold(onSynced: onSynced, isDialog: false),
      ),
    );
  }
  return showDialog<void>(
    context: context,
    builder: (_) => Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 580, maxHeight: 680),
        child: _QrShareScaffold(onSynced: onSynced, isDialog: true),
      ),
    ),
  );
}

class _QrShareScaffold extends ConsumerStatefulWidget {
  const _QrShareScaffold({
    required this.onSynced,
    required this.isDialog,
  });

  final VoidCallback onSynced;
  final bool isDialog;

  @override
  ConsumerState<_QrShareScaffold> createState() => _QrShareScaffoldState();
}

class _QrShareScaffoldState extends ConsumerState<_QrShareScaffold>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController = TabController(length: 3, vsync: this);
  final TextEditingController _pasteController = TextEditingController();
  final SyncLanServer _lanServer = SyncLanServer();

  bool _isLoadingCandidates = true;
  bool _isBusy = false;
  String? _statusMessage;
  String? _errorMessage;

  // Export / Share selection state
  List<Repository> _candidateRepos = const [];
  List<PluginsCacheData> _candidatePlugins = const [];
  final Set<String> _selectedExportRepos = {};
  final Set<String> _selectedExportPlugins = {};
  String? _qrPayload;

  // Import preview & selection state
  SyncBundle? _pendingImportBundle;
  final Set<String> _selectedImportRepos = {};
  final Set<String> _selectedImportPlugins = {};
  String? _pendingLanTargetUrl;

  // LAN receiver state
  String? _lanListenUrl;

  @override
  void initState() {
    super.initState();
    _tabController.addListener(_handleTabChange);
    unawaited(_loadCandidates());
  }

  @override
  void dispose() {
    _tabController.removeListener(_handleTabChange);
    _tabController.dispose();
    _pasteController.dispose();
    unawaited(_lanServer.stop());
    super.dispose();
  }

  void _handleTabChange() {
    if (_tabController.indexIsChanging) return;
    if (_tabController.index == 2) {
      if (!_lanServer.isRunning) {
        unawaited(_startLanReceiver());
      }
    } else if (_lanServer.isRunning) {
      unawaited(_lanServer.stop());
    }
  }

  Future<void> _loadCandidates() async {
    setState(() {
      _isLoadingCandidates = true;
      _errorMessage = null;
    });
    try {
      final service = ref.read(syncBundleServiceProvider);
      final candidates = await service.listExportCandidates();
      _candidateRepos = candidates.repos;
      _candidatePlugins = candidates.plugins;
      _selectedExportRepos
        ..clear()
        ..addAll(candidates.repos.map((r) => r.url));
      _selectedExportPlugins
        ..clear()
        ..addAll(
          candidates.plugins.map(
            (p) => SyncBundleService.pluginKey(p.repoUrl, p.pluginId),
          ),
        );
      await _rebuildQrPayload();
      if (!mounted) return;
      setState(() => _isLoadingCandidates = false);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Không thể tải danh sách nguồn: $e';
        _isLoadingCandidates = false;
      });
    }
  }

  Future<void> _rebuildQrPayload() async {
    final service = ref.read(syncBundleServiceProvider);
    final bundle = await service.exportBundle(
      selectedRepoUrls: _selectedExportRepos,
      selectedPluginKeys: _selectedExportPlugins,
    );
    final payload = SyncBundleService.encodeQrPayload(bundle);
    if (mounted) {
      setState(() => _qrPayload = payload);
    }
  }

  Future<void> _startLanReceiver() async {
    setState(() {
      _isBusy = true;
      _errorMessage = null;
      _statusMessage = null;
    });
    try {
      final url = await _lanServer.start(
        onBundleReceived: (bundle) async {
          if (!mounted) return;
          _loadBundleForPreview(bundle);
          _tabController.animateTo(1);
          setState(() {
            _statusMessage =
                'Đã nhận gói cấu hình qua LAN — chọn các mục bạn muốn nhập bên dưới.';
          });
        },
      );
      if (!mounted) return;
      setState(() {
        _lanListenUrl = url;
        _isBusy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Không thể mở cổng nhận LAN: $e';
        _isBusy = false;
      });
    }
  }

  void _loadBundleForPreview(SyncBundle bundle) {
    _pendingImportBundle = bundle;
    _pendingLanTargetUrl = null;
    _selectedImportRepos
      ..clear()
      ..addAll(bundle.repos.map((r) => r.url));
    _selectedImportPlugins
      ..clear()
      ..addAll(
        bundle.pluginConfigs.map(
          (p) => SyncBundleService.pluginKey(p.repoUrl, p.pluginId),
        ),
      );
  }

  void _previewInput(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      setState(() => _errorMessage = 'Vui lòng quét QR hoặc dán mã đồng bộ.');
      return;
    }
    setState(() {
      _errorMessage = null;
      _statusMessage = null;
    });

    if (SyncBundleService.isLanSyncUrl(trimmed)) {
      setState(() {
        _pendingLanTargetUrl = trimmed;
        _pendingImportBundle = null;
        _statusMessage =
            'Đã nhận diện thiết bị LAN. Chọn nguồn/config muốn gửi rồi bấm Gửi ngay.';
      });
      return;
    }

    try {
      final bundle = SyncBundleService.decodeQrPayload(trimmed);
      setState(() {
        _loadBundleForPreview(bundle);
        _statusMessage =
            'Tìm thấy ${bundle.repos.length} repo và ${bundle.pluginConfigs.length} config. Chọn mục muốn nhập:';
      });
    } catch (e) {
      setState(() => _errorMessage = 'Mã không hợp lệ: $e');
    }
  }

  Future<void> _confirmImportSelected() async {
    final bundle = _pendingImportBundle;
    if (bundle == null) return;
    if (_selectedImportRepos.isEmpty && _selectedImportPlugins.isEmpty) {
      setState(() => _errorMessage = 'Hãy chọn ít nhất 1 repo hoặc config.');
      return;
    }
    setState(() {
      _isBusy = true;
      _errorMessage = null;
      _statusMessage = null;
    });
    try {
      final service = ref.read(syncBundleServiceProvider);
      final result = await service.importBundle(
        bundle,
        selectedRepoUrls: _selectedImportRepos,
        selectedPluginKeys: _selectedImportPlugins,
      );
      widget.onSynced();
      await _loadCandidates();
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _pendingImportBundle = null;
        _pasteController.clear();
        _statusMessage =
            'Đã nhập ${result.addedRepos} repo mới và ${result.updatedPlugins} config đã chọn.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _errorMessage = 'Lỗi khi nhập: $e';
      });
    }
  }

  Future<void> _confirmPushToLan() async {
    final target = _pendingLanTargetUrl;
    if (target == null) return;
    if (_selectedExportRepos.isEmpty && _selectedExportPlugins.isEmpty) {
      setState(() => _errorMessage = 'Hãy chọn ít nhất 1 repo hoặc config để gửi.');
      return;
    }
    setState(() {
      _isBusy = true;
      _errorMessage = null;
      _statusMessage = null;
    });
    try {
      final service = ref.read(syncBundleServiceProvider);
      await service.pushBundleToLanUrl(
        target,
        selectedRepoUrls: _selectedExportRepos,
        selectedPluginKeys: _selectedExportPlugins,
      );
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _pendingLanTargetUrl = null;
        _pasteController.clear();
        _statusMessage = 'Đã gửi các repo & config đã chọn sang thiết bị kia!';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _errorMessage = 'Không gửi được qua LAN: $e';
      });
    }
  }

  Future<void> _openScanner() async {
    final scanned = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        builder: (_) => const _QrScannerScreen(),
      ),
    );
    if (scanned != null && mounted) {
      _pasteController.text = scanned;
      _previewInput(scanned);
    }
  }

  bool get _supportsCameraScanner {
    if (kIsWeb) return false;
    final isTv = DeviceLayout.resolve(context) == DeviceLayoutMode.tv;
    if (isTv) return false;
    return Platform.isAndroid || Platform.isIOS;
  }

  String _summarizeOverride(String? rawJson, bool enabled) {
    final parts = <String>[];
    if (!enabled) parts.add('Đã tắt');
    if (rawJson != null && rawJson.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(rawJson);
        if (decoded is Map && decoded.isNotEmpty) {
          for (final entry in decoded.entries.take(2)) {
            parts.add('${entry.key}: ${entry.value}');
          }
          if (decoded.length > 2) {
            parts.add('+${decoded.length - 2}');
          }
        }
      } catch (_) {}
    }
    return parts.join(' • ');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final body = Column(
      children: [
        if (widget.isDialog)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
            child: Row(
              children: [
                Icon(Icons.qr_code_2_rounded, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Chia sẻ Repo & Config',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
        TabBar(
          controller: _tabController,
          tabs: const [
            Tab(icon: Icon(Icons.qr_code, size: 18), text: 'Chia sẻ'),
            Tab(icon: Icon(Icons.qr_code_scanner, size: 18), text: 'Quét / Nhập'),
            Tab(icon: Icon(Icons.wifi_tethering, size: 18), text: 'Nhận LAN'),
          ],
        ),
        if (_errorMessage != null)
          _BannerBox(
            color: theme.colorScheme.errorContainer,
            textColor: theme.colorScheme.onErrorContainer,
            text: _errorMessage!,
          ),
        if (_statusMessage != null)
          _BannerBox(
            color: theme.colorScheme.primaryContainer,
            textColor: theme.colorScheme.onPrimaryContainer,
            text: _statusMessage!,
          ),
        Expanded(
          child: TabBarView(
            controller: _tabController,
            children: [
              _buildShareTab(theme),
              _buildImportTab(theme),
              _buildReceiveLanTab(theme),
            ],
          ),
        ),
      ],
    );

    if (widget.isDialog) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Material(
          color: theme.dialogTheme.backgroundColor ?? theme.colorScheme.surface,
          child: body,
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Chia sẻ Repo & Config')),
      body: SafeArea(child: body),
    );
  }

  Widget _buildShareTab(ThemeData theme) {
    if (_isLoadingCandidates) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_candidateRepos.isEmpty && _candidatePlugins.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('Chưa có repo hoặc config tùy chỉnh nào để chia sẻ.'),
        ),
      );
    }

    final payload = _qrPayload;
    final hasSelection =
        _selectedExportRepos.isNotEmpty || _selectedExportPlugins.isNotEmpty;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (payload != null && hasSelection)
          Center(
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
              ),
              child: QrImageView(
                data: payload,
                version: QrVersions.auto,
                size: 196,
                backgroundColor: Colors.white,
              ),
            ),
          )
        else
          Container(
            height: 180,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Text('Chọn ít nhất 1 mục bên dưới để tạo mã QR'),
          ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              'Đã chọn ${_selectedExportRepos.length} repo • ${_selectedExportPlugins.length} config',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: 12),
            FilledButton.tonalIcon(
              onPressed: !hasSelection || payload == null
                  ? null
                  : () async {
                      await Clipboard.setData(ClipboardData(text: payload));
                      if (!mounted) return;
                      setState(() {
                        _statusMessage = 'Đã sao chép mã đồng bộ vào clipboard.';
                      });
                    },
              icon: const Icon(Icons.copy_rounded, size: 16),
              label: const Text('Sao chép mã'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        _buildExportChecklist(theme),
      ],
    );
  }

  Widget _buildExportChecklist(ThemeData theme) {
    final allSelected =
        _selectedExportRepos.length == _candidateRepos.length &&
        _selectedExportPlugins.length == _candidatePlugins.length;

    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 8, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Chọn nguồn & config muốn chia sẻ',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () {
                    setState(() {
                      if (allSelected) {
                        _selectedExportRepos.clear();
                        _selectedExportPlugins.clear();
                      } else {
                        _selectedExportRepos
                          ..clear()
                          ..addAll(_candidateRepos.map((r) => r.url));
                        _selectedExportPlugins
                          ..clear()
                          ..addAll(
                            _candidatePlugins.map(
                              (p) => SyncBundleService.pluginKey(
                                p.repoUrl,
                                p.pluginId,
                              ),
                            ),
                          );
                      }
                    });
                    unawaited(_rebuildQrPayload());
                  },
                  child: Text(allSelected ? 'Bỏ chọn' : 'Chọn tất cả'),
                ),
              ],
            ),
          ),
          if (_candidateRepos.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              child: Text(
                'Repositories',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            for (final repo in _candidateRepos)
              CheckboxListTile(
                dense: true,
                value: _selectedExportRepos.contains(repo.url),
                title: Text(
                  repo.repoName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  repo.url,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                onChanged: (checked) {
                  setState(() {
                    if (checked == true) {
                      _selectedExportRepos.add(repo.url);
                    } else {
                      _selectedExportRepos.remove(repo.url);
                    }
                  });
                  unawaited(_rebuildQrPayload());
                },
              ),
          ],
          if (_candidatePlugins.isNotEmpty) ...[
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
              child: Text(
                'Config plugin đã sửa / tắt',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            for (final plugin in _candidatePlugins)
              Builder(
                builder: (context) {
                  final key = SyncBundleService.pluginKey(
                    plugin.repoUrl,
                    plugin.pluginId,
                  );
                  return CheckboxListTile(
                    dense: true,
                    value: _selectedExportPlugins.contains(key),
                    title: Text(
                      plugin.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      _summarizeOverride(
                        plugin.overrideConfigJson,
                        plugin.enabled,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onChanged: (checked) {
                      setState(() {
                        if (checked == true) {
                          _selectedExportPlugins.add(key);
                        } else {
                          _selectedExportPlugins.remove(key);
                        }
                      });
                      unawaited(_rebuildQrPayload());
                    },
                  );
                },
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildImportTab(ThemeData theme) {
    final pendingBundle = _pendingImportBundle;
    final pendingLan = _pendingLanTargetUrl;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (_supportsCameraScanner) ...[
          FilledButton.icon(
            onPressed: _isBusy ? null : _openScanner,
            icon: const Icon(Icons.qr_code_scanner, size: 20),
            label: const Text('Mở Camera quét QR'),
          ),
          const SizedBox(height: 12),
        ],
        TextField(
          controller: _pasteController,
          maxLines: 2,
          decoration: InputDecoration(
            labelText: 'Dán mã clawmedia://sync hoặc JSON',
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(
              tooltip: 'Dán từ clipboard',
              icon: const Icon(Icons.content_paste_rounded, size: 18),
              onPressed: () async {
                final data = await Clipboard.getData('text/plain');
                if (data?.text != null && mounted) {
                  _pasteController.text = data!.text!;
                  _previewInput(data.text!);
                }
              },
            ),
          ),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: _isBusy
              ? null
              : () => _previewInput(_pasteController.text),
          icon: const Icon(Icons.visibility_outlined, size: 18),
          label: const Text('Xem trước nội dung mã'),
        ),
        if (pendingBundle != null) ...[
          const SizedBox(height: 16),
          _buildImportPreviewCard(theme, pendingBundle),
        ],
        if (pendingLan != null) ...[
          const SizedBox(height: 16),
          _buildExportChecklist(theme),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _isBusy ? null : _confirmPushToLan,
            icon: const Icon(Icons.send_rounded, size: 18),
            label: Text(
              'Gửi ${_selectedExportRepos.length} repo • ${_selectedExportPlugins.length} config sang TV',
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildImportPreviewCard(ThemeData theme, SyncBundle bundle) {
    final allSelected =
        _selectedImportRepos.length == bundle.repos.length &&
        _selectedImportPlugins.length == bundle.pluginConfigs.length;

    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 8, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Chọn mục muốn nhập về máy',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () {
                    setState(() {
                      if (allSelected) {
                        _selectedImportRepos.clear();
                        _selectedImportPlugins.clear();
                      } else {
                        _selectedImportRepos
                          ..clear()
                          ..addAll(bundle.repos.map((r) => r.url));
                        _selectedImportPlugins
                          ..clear()
                          ..addAll(
                            bundle.pluginConfigs.map(
                              (p) => SyncBundleService.pluginKey(
                                p.repoUrl,
                                p.pluginId,
                              ),
                            ),
                          );
                      }
                    });
                  },
                  child: Text(allSelected ? 'Bỏ chọn' : 'Chọn tất cả'),
                ),
              ],
            ),
          ),
          for (final repo in bundle.repos)
            CheckboxListTile(
              dense: true,
              value: _selectedImportRepos.contains(repo.url),
              title: Text(
                repo.url.split('/').last,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                repo.url,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onChanged: (checked) {
                setState(() {
                  if (checked == true) {
                    _selectedImportRepos.add(repo.url);
                  } else {
                    _selectedImportRepos.remove(repo.url);
                  }
                });
              },
            ),
          if (bundle.pluginConfigs.isNotEmpty) ...[
            const Divider(height: 1),
            for (final cfg in bundle.pluginConfigs)
              Builder(
                builder: (context) {
                  final key = SyncBundleService.pluginKey(
                    cfg.repoUrl,
                    cfg.pluginId,
                  );
                  return CheckboxListTile(
                    dense: true,
                    value: _selectedImportPlugins.contains(key),
                    title: Text('Config: ${cfg.pluginId}'),
                    subtitle: Text(
                      _summarizeOverride(
                        cfg.overrideConfig != null
                            ? jsonEncode(cfg.overrideConfig)
                            : null,
                        cfg.isEnabled,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onChanged: (checked) {
                      setState(() {
                        if (checked == true) {
                          _selectedImportPlugins.add(key);
                        } else {
                          _selectedImportPlugins.remove(key);
                        }
                      });
                    },
                  );
                },
              ),
          ],
          Padding(
            padding: const EdgeInsets.all(12),
            child: FilledButton.icon(
              onPressed: _isBusy ? null : _confirmImportSelected,
              icon: _isBusy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.download_done_rounded, size: 18),
              label: Text(
                'Nhập ${_selectedImportRepos.length} repo • ${_selectedImportPlugins.length} config',
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReceiveLanTab(ThemeData theme) {
    if (_isBusy && _lanListenUrl == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final url = _lanListenUrl;
    if (url == null) return const SizedBox.shrink();

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          'Dùng điện thoại (cùng Wi-Fi) mở Claw Media → Quét QR để chọn lọc và gửi repo/config sang thiết bị này:',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 16),
        Center(
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
            ),
            child: QrImageView(
              data: url,
              version: QrVersions.auto,
              size: 196,
              backgroundColor: Colors.white,
            ),
          ),
        ),
        const SizedBox(height: 12),
        SelectableText(
          url,
          textAlign: TextAlign.center,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _BannerBox extends StatelessWidget {
  const _BannerBox({
    required this.color,
    required this.textColor,
    required this.text,
  });

  final Color color;
  final Color textColor;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(text, style: TextStyle(color: textColor, fontSize: 13)),
    );
  }
}

class _QrScannerScreen extends StatefulWidget {
  const _QrScannerScreen();

  @override
  State<_QrScannerScreen> createState() => _QrScannerScreenState();
}

class _QrScannerScreenState extends State<_QrScannerScreen> {
  bool _handled = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Quét mã QR Claw Media')),
      body: MobileScanner(
        onDetect: (capture) {
          if (_handled) return;
          for (final barcode in capture.barcodes) {
            final value = barcode.rawValue;
            if (value != null && value.trim().isNotEmpty) {
              _handled = true;
              Navigator.of(context).pop(value.trim());
              return;
            }
          }
        },
      ),
    );
  }
}
