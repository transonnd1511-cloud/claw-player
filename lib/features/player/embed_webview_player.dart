import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Embedded WebView player for sources that only expose HTML embed URLs
/// (e.g. `type: "embed"`).
class EmbedWebViewPlayer extends StatefulWidget {
  const EmbedWebViewPlayer({
    super.key,
    required this.url,
    this.headers = const {},
  });

  final String url;
  final Map<String, String> headers;

  @override
  State<EmbedWebViewPlayer> createState() => _EmbedWebViewPlayerState();
}

class _EmbedWebViewPlayerState extends State<EmbedWebViewPlayer> {
  WebViewController? _controller;
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _initController();
  }

  @override
  void didUpdateWidget(covariant EmbedWebViewPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url ||
        !_mapEquals(oldWidget.headers, widget.headers)) {
      _loadUrl();
    }
  }

  bool _mapEquals(Map<String, String> a, Map<String, String> b) {
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      if (b[entry.key] != entry.value) return false;
    }
    return true;
  }

  void _initController() {
    if (WebViewPlatform.instance == null) {
      return;
    }
    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) {
            if (!mounted) return;
            setState(() {
              _isLoading = true;
              _errorMessage = null;
            });
          },
          onPageFinished: (_) {
            if (!mounted) return;
            setState(() => _isLoading = false);
          },
          onWebResourceError: (error) {
            if (!mounted || error.isForMainFrame != true) return;
            setState(() {
              _isLoading = false;
              _errorMessage = error.description;
            });
          },
        ),
      );
    _controller = controller;
    _loadUrl();
  }

  void _loadUrl() {
    final controller = _controller;
    if (controller == null) return;
    final uri = Uri.tryParse(widget.url);
    if (uri == null) {
      setState(() {
        _isLoading = false;
        _errorMessage = 'Invalid embed URL: ${widget.url}';
      });
      return;
    }
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    controller.loadRequest(uri, headers: widget.headers);
  }

  @override
  Widget build(BuildContext context) {
    if (WebViewPlatform.instance == null || _controller == null) {
      return Container(
        key: const Key('embed-webview-unsupported'),
        color: Colors.black,
        alignment: Alignment.center,
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.web_asset, size: 48, color: Colors.white54),
            const SizedBox(height: 12),
            Text(
              'Trình phát Embed WebView không khả dụng trên nền tảng này.',
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: Colors.white70),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              widget.url,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: Colors.white38),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      );
    }

    return Container(
      key: const Key('embed-webview-container'),
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          WebViewWidget(controller: _controller!),
          if (_isLoading)
            const Center(
              child: CircularProgressIndicator(),
            ),
          if (_errorMessage != null)
            Center(
              child: Container(
                margin: const EdgeInsets.all(24),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xCC111111),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.error_outline,
                      color: Colors.redAccent,
                      size: 36,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _errorMessage!,
                      style: const TextStyle(color: Colors.white),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: _loadUrl,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Thử lại'),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
