import 'dart:async';
import 'dart:io';

import 'package:claw_media/app/providers.dart';
import 'package:claw_media/core/repo_manager/sync_bundle_service.dart';
import 'package:claw_media/shared/adaptive_ui/device_layout.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';

enum _QrShareMode { share, import, receiveLan }

/// Opens the cross-platform QR & LAN sync dialog for sharing repositories and
/// plugin config overrides between Android, Android TV, and Desktop.
Future<void> showQrShareDialog({
  required BuildContext context,
  required WidgetRef ref,
  required VoidCallback onSynced,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _QrShareDialog(onSynced: onSynced),
  );
}

class _QrShareDialog extends ConsumerStatefulWidget {
  const _QrShareDialog({required this.onSynced});

  final VoidCallback onSynced;

  @override
  ConsumerState<_QrShareDialog> createState() => _QrShareDialogState();
}

class _QrShareDialogState extends ConsumerState<_QrShareDialog> {
  _QrShareMode _mode = _QrShareMode.share;
  final TextEditingController _pasteController = TextEditingController();
  final SyncLanServer _lanServer = SyncLanServer();

  bool _isBusy = false;
  String? _statusMessage;
  String? _errorMessage;

  String? _qrPayload;
  int _repoCount = 0;
  int _overrideCount = 0;

  String? _lanUrl;

  @override
  void initState() {
    super.initState();
    _loadSharePayload();
  }

  @override
  void dispose() {
    _pasteController.dispose();
    unawaited(_lanServer.stop());
    super.dispose();
  }

  Future<void> _loadSharePayload() async {
    setState(() {
      _isBusy = true;
      _errorMessage = null;
    });
    try {
      final service = ref.read(syncBundleServiceProvider);
      final bundle = await service.exportBundle();
      final payload = SyncBundleService.encodeQrPayload(bundle);
      if (!mounted) return;
      setState(() {
        _qrPayload = payload;
        _repoCount = bundle.repos.length;
        _overrideCount = bundle.pluginConfigs.length;
        _isBusy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Không thể tạo mã QR: $e';
        _isBusy = false;
      });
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
          final service = ref.read(syncBundleServiceProvider);
          final result = await service.importBundle(bundle);
          widget.onSynced();
          if (!mounted) return;
          setState(() {
            _statusMessage =
                'Đã nhận ${bundle.repos.length} repo (+${result.addedRepos} mới) và ${result.updatedPlugins} config plugin!';
          });
        },
      );
      if (!mounted) return;
      setState(() {
        _lanUrl = url;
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

  Future<void> _switchMode(_QrShareMode mode) async {
    if (_mode == mode) return;
    setState(() {
      _mode = mode;
      _errorMessage = null;
      _statusMessage = null;
    });
    if (mode == _QrShareMode.receiveLan) {
      await _startLanReceiver();
    } else {
      await _lanServer.stop();
    }
  }

  Future<void> _handleScannedOrPasted(String raw) async {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      setState(() => _errorMessage = 'Vui lòng nhập hoặc quét mã đồng bộ.');
      return;
    }
    setState(() {
      _isBusy = true;
      _errorMessage = null;
      _statusMessage = null;
    });
    try {
      final service = ref.read(syncBundleServiceProvider);
      if (SyncBundleService.isLanSyncUrl(trimmed)) {
        await service.pushBundleToLanUrl(trimmed);
        if (!mounted) return;
        setState(() {
          _isBusy = false;
          _statusMessage = 'Đã gửi toàn bộ repo & config sang thiết bị kia!';
        });
        return;
      }

      final bundle = SyncBundleService.decodeQrPayload(trimmed);
      final result = await service.importBundle(bundle);
      widget.onSynced();
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _statusMessage =
            'Đã nhập ${bundle.repos.length} repo (+${result.addedRepos} mới) và ${result.updatedPlugins} config.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _errorMessage = 'Lỗi đồng bộ: $e';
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
      await _handleScannedOrPasted(scanned);
    }
  }

  bool get _supportsCameraScanner {
    if (kIsWeb) return false;
    final isTv = DeviceLayout.resolve(context) == DeviceLayoutMode.tv;
    if (isTv) return false;
    return Platform.isAndroid || Platform.isIOS;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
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
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SegmentedButton<_QrShareMode>(
                segments: const [
                  ButtonSegment(
                    value: _QrShareMode.share,
                    label: Text('Chia sẻ'),
                    icon: Icon(Icons.qr_code, size: 16),
                  ),
                  ButtonSegment(
                    value: _QrShareMode.import,
                    label: Text('Quét / Nhập'),
                    icon: Icon(Icons.qr_code_scanner, size: 16),
                  ),
                  ButtonSegment(
                    value: _QrShareMode.receiveLan,
                    label: Text('Nhận LAN'),
                    icon: Icon(Icons.wifi_tethering, size: 16),
                  ),
                ],
                selected: {_mode},
                onSelectionChanged: (sel) {
                  if (sel.isNotEmpty) {
                    unawaited(_switchMode(sel.first));
                  }
                },
              ),
              const SizedBox(height: 16),
              if (_errorMessage != null) ...[
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    _errorMessage!,
                    style: TextStyle(color: theme.colorScheme.onErrorContainer),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (_statusMessage != null) ...[
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    _statusMessage!,
                    style: TextStyle(color: theme.colorScheme.onPrimaryContainer),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (_mode == _QrShareMode.share) _buildShareTab(theme),
              if (_mode == _QrShareMode.import) _buildImportTab(theme),
              if (_mode == _QrShareMode.receiveLan) _buildReceiveLanTab(theme),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildShareTab(ThemeData theme) {
    if (_isBusy && _qrPayload == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 32),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    final payload = _qrPayload;
    if (payload == null) return const SizedBox.shrink();

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
          ),
          child: QrImageView(
            data: payload,
            version: QrVersions.auto,
            size: 200,
            backgroundColor: Colors.white,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          '$_repoCount repo • $_overrideCount config đã tùy chỉnh',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: payload));
            if (!mounted) return;
            setState(() {
              _statusMessage = 'Đã sao chép mã đồng bộ vào clipboard.';
            });
          },
          icon: const Icon(Icons.copy_rounded, size: 17),
          label: const Text('Sao chép mã'),
        ),
      ],
    );
  }

  Widget _buildImportTab(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_supportsCameraScanner) ...[
          FilledButton.icon(
            onPressed: _isBusy ? null : _openScanner,
            icon: const Icon(Icons.qr_code_scanner, size: 18),
            label: const Text('Mở Camera quét QR'),
          ),
          const SizedBox(height: 12),
        ],
        TextField(
          controller: _pasteController,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'Hoặc dán mã clawmedia://sync / JSON',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: _isBusy
              ? null
              : () => _handleScannedOrPasted(_pasteController.text),
          icon: _isBusy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.download_done_rounded, size: 18),
          label: const Text('Áp dụng cấu hình'),
        ),
      ],
    );
  }

  Widget _buildReceiveLanTab(ThemeData theme) {
    if (_isBusy && _lanUrl == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 32),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    final url = _lanUrl;
    if (url == null) return const SizedBox.shrink();

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Dùng điện thoại (cùng Wi-Fi) mở Claw Media → Quét QR để bắn repo & config sang thiết bị này:',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
          ),
          child: QrImageView(
            data: url,
            version: QrVersions.auto,
            size: 190,
            backgroundColor: Colors.white,
          ),
        ),
        const SizedBox(height: 10),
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
