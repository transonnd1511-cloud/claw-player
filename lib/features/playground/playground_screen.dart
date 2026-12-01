import 'dart:convert';
import 'dart:io';

import 'package:claw_media/app/providers.dart';
import 'package:claw_media/core/plugin_engine/host_bridge.dart';
import 'package:claw_media/core/plugin_engine/js_plugin_runtime.dart';
import 'package:claw_media/shared/models/json_validation.dart';
import 'package:claw_media/shared/models/media_models.dart';
import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

typedef LocalFilePickerCallback = Future<String?> Function();
typedef LocalFileReaderCallback = Future<String> Function(String path);

enum PlaygroundFunction {
  getHome('getHome'),
  search('search'),
  getDetail('getDetail'),
  getStream('getStream'),
  getChapter('getChapter'),
  getChannels('getChannels');

  const PlaygroundFunction(this.label);
  final String label;
}

enum _PlaygroundSourceMode {
  manual,
  localFile,
  remoteUrl,
  cachedPlugin,
}

/// In-app Developer Mode screen for loading local/remote JS plugins with hot
/// reload, running individual plugin entrypoints, validating output schemas
/// against `MediaModels`, and inspecting `Claw.log` and HTTP traces.
class PlaygroundScreen extends ConsumerStatefulWidget {
  const PlaygroundScreen({
    super.key,
    this.initialPluginId,
    this.pickLocalFile,
    this.readLocalFile,
  });

  final String? initialPluginId;
  final LocalFilePickerCallback? pickLocalFile;
  final LocalFileReaderCallback? readLocalFile;

  @override
  ConsumerState<PlaygroundScreen> createState() => _PlaygroundScreenState();
}

class _PlaygroundScreenState extends ConsumerState<PlaygroundScreen> {
  final TextEditingController _urlController = TextEditingController();
  final TextEditingController _scriptController = TextEditingController();
  final TextEditingController _configController = TextEditingController(
    text: '{}',
  );

  final TextEditingController _pageController = TextEditingController(
    text: '1',
  );
  final TextEditingController _queryController = TextEditingController();
  final TextEditingController _idController = TextEditingController();
  final TextEditingController _episodeIdController = TextEditingController();
  final TextEditingController _chapterIdController = TextEditingController();

  PlaygroundFunction _selectedFunction = PlaygroundFunction.getHome;
  _PlaygroundSourceMode _sourceMode = _PlaygroundSourceMode.manual;

  String? _localFilePath;
  String? _loadedUrl;
  String? _loadedPluginName;
  String? _sourceError;
  String? _configError;
  bool _isLoadingSource = false;
  bool _isRunning = false;

  PluginCallResult<dynamic>? _lastResult;
  bool? _isSchemaValid;
  String? _bannerTitle;
  String? _bannerDetail;

  @override
  void initState() {
    super.initState();
    final pluginId = widget.initialPluginId?.trim();
    if (pluginId != null && pluginId.isNotEmpty) {
      _loadCachedPlugin(pluginId);
    }
  }

  @override
  void dispose() {
    _urlController.dispose();
    _scriptController.dispose();
    _configController.dispose();
    _pageController.dispose();
    _queryController.dispose();
    _idController.dispose();
    _episodeIdController.dispose();
    _chapterIdController.dispose();
    super.dispose();
  }

  bool get _canHotReload {
    if (_sourceMode == _PlaygroundSourceMode.localFile &&
        _localFilePath != null) {
      return true;
    }
    if (_loadedUrl != null) {
      return true;
    }
    final pluginId = widget.initialPluginId?.trim();
    return pluginId != null && pluginId.isNotEmpty;
  }

  String get _sourceStatusLabel {
    switch (_sourceMode) {
      case _PlaygroundSourceMode.localFile:
        return 'Local file: ${_localFilePath ?? ''}';
      case _PlaygroundSourceMode.remoteUrl:
        return 'Remote URL: ${_loadedUrl ?? ''}';
      case _PlaygroundSourceMode.cachedPlugin:
        final name = _loadedPluginName ?? widget.initialPluginId ?? '';
        return 'Cached plugin: $name';
      case _PlaygroundSourceMode.manual:
        return 'Scratchpad (editable JS & JSON config)';
    }
  }

  Future<String> _readFile(String path) {
    final reader = widget.readLocalFile;
    if (reader != null) {
      return reader(path);
    }
    return File(path).readAsString();
  }

  Future<void> _loadCachedPlugin(String pluginId) async {
    setState(() {
      _isLoadingSource = true;
      _sourceError = null;
    });

    try {
      final repoManager = ref.read(repoManagerProvider);
      final plugin = await repoManager.getPlugin(pluginId);
      if (!mounted) return;
      if (plugin == null) {
        setState(() {
          _isLoadingSource = false;
          _sourceError = 'Plugin "$pluginId" was not found in local cache.';
        });
        return;
      }

      final effectiveConfig = repoManager.getEffectivePluginConfig(plugin);
      final prettyConfig = const JsonEncoder.withIndent('  ').convert(
        effectiveConfig,
      );
      final entryUri = Uri.tryParse(plugin.entryUrl);
      final hasHttpEntry = entryUri != null &&
          (entryUri.scheme == 'http' || entryUri.scheme == 'https') &&
          entryUri.hasAuthority;

      setState(() {
        _scriptController.text = plugin.scriptPayload;
        _configController.text = prettyConfig;
        _loadedPluginName = plugin.name;
        _sourceMode = _PlaygroundSourceMode.cachedPlugin;
        _localFilePath = null;
        if (hasHttpEntry) {
          _loadedUrl = plugin.entryUrl;
          _urlController.text = plugin.entryUrl;
        } else {
          _loadedUrl = null;
        }
        _isLoadingSource = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoadingSource = false;
        _sourceError = 'Failed to load plugin "$pluginId": $error';
      });
    }
  }

  Future<void> _loadLocalFile() async {
    setState(() {
      _isLoadingSource = true;
      _sourceError = null;
    });

    try {
      String? pickedPath;
      Uint8List? pickedBytes;

      if (widget.pickLocalFile != null) {
        pickedPath = await widget.pickLocalFile!();
      } else {
        final result = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: const ['js'],
          withData: true,
        );
        if (result != null && result.files.isNotEmpty) {
          pickedPath = result.files.single.path;
          pickedBytes = result.files.single.bytes;
        }
      }

      if (pickedPath == null && pickedBytes == null) {
        if (mounted) {
          setState(() => _isLoadingSource = false);
        }
        return;
      }

      if (pickedPath != null && pickedPath.trim().isNotEmpty) {
        final content = await _readFile(pickedPath);
        if (!mounted) return;
        setState(() {
          _localFilePath = pickedPath;
          _loadedUrl = null;
          _sourceMode = _PlaygroundSourceMode.localFile;
          _scriptController.text = content;
          _isLoadingSource = false;
        });
      } else if (pickedBytes != null) {
        final content = utf8.decode(pickedBytes);
        if (!mounted) return;
        setState(() {
          _localFilePath = null;
          _loadedUrl = null;
          _sourceMode = _PlaygroundSourceMode.manual;
          _scriptController.text = content;
          _isLoadingSource = false;
        });
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoadingSource = false;
        _sourceError = 'Failed to load local file: $error';
      });
    }
  }

  Future<void> _loadFromUrl(String rawUrl) async {
    final trimmed = rawUrl.trim();
    final uri = Uri.tryParse(trimmed);
    if (trimmed.isEmpty ||
        uri == null ||
        !(uri.scheme == 'http' || uri.scheme == 'https') ||
        !uri.hasAuthority) {
      setState(() {
        _sourceError = 'Please enter a valid HTTP/HTTPS raw .js URL.';
      });
      return;
    }

    setState(() {
      _isLoadingSource = true;
      _sourceError = null;
    });

    try {
      final response = await ref.read(dioProvider).get<String>(
            trimmed,
            options: Options(responseType: ResponseType.plain),
          );
      final body = response.data;
      if (body == null) {
        throw const FormatException('Empty response body received from URL.');
      }
      if (!mounted) return;
      setState(() {
        _loadedUrl = trimmed;
        _localFilePath = null;
        _sourceMode = _PlaygroundSourceMode.remoteUrl;
        _scriptController.text = body;
        _isLoadingSource = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoadingSource = false;
        _sourceError = 'Failed to fetch URL: $error';
      });
    }
  }

  Future<void> _hotReload() async {
    if (_sourceMode == _PlaygroundSourceMode.localFile &&
        _localFilePath != null) {
      setState(() {
        _isLoadingSource = true;
        _sourceError = null;
      });
      try {
        final content = await _readFile(_localFilePath!);
        if (!mounted) return;
        setState(() {
          _scriptController.text = content;
          _isLoadingSource = false;
        });
        _showSnack('Hot reloaded from disk');
      } catch (error) {
        if (!mounted) return;
        setState(() {
          _isLoadingSource = false;
          _sourceError = 'Hot reload failed: $error';
        });
      }
      return;
    }

    if (_loadedUrl != null) {
      await _loadFromUrl(_loadedUrl!);
      if (mounted && _sourceError == null) {
        _showSnack('Hot reloaded from URL');
      }
      return;
    }

    final pluginId = widget.initialPluginId?.trim();
    if (pluginId != null && pluginId.isNotEmpty) {
      await _loadCachedPlugin(pluginId);
      if (mounted && _sourceError == null) {
        _showSnack('Reloaded cached plugin');
      }
    }
  }

  void _showSnack(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  void _copyText(String text, String label) {
    Clipboard.setData(ClipboardData(text: text));
    _showSnack('Copied $label');
  }

  Map<String, dynamic>? _parseConfigJson() {
    final raw = _configController.text.trim();
    if (raw.isEmpty) {
      setState(() => _configError = null);
      return <String, dynamic>{};
    }

    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        setState(() {
          _configError = 'Config must be a JSON object.';
        });
        return null;
      }
      setState(() => _configError = null);
      return Map<String, dynamic>.from(decoded);
    } catch (error) {
      setState(() {
        _configError = 'Invalid JSON: $error';
      });
      return null;
    }
  }

  List<dynamic> _buildArgsForSelectedFunction() {
    switch (_selectedFunction) {
      case PlaygroundFunction.getHome:
        return [int.tryParse(_pageController.text.trim()) ?? 1];
      case PlaygroundFunction.search:
        return [
          _queryController.text,
          int.tryParse(_pageController.text.trim()) ?? 1,
        ];
      case PlaygroundFunction.getDetail:
        return [_idController.text];
      case PlaygroundFunction.getStream:
        return [_episodeIdController.text];
      case PlaygroundFunction.getChapter:
        return [_chapterIdController.text];
      case PlaygroundFunction.getChannels:
        return const [];
    }
  }

  Duration _resolveTimeout(Map<String, dynamic> config) {
    final timeoutMs = config['timeoutMs'];
    if (timeoutMs is int && timeoutMs > 0) {
      return Duration(milliseconds: timeoutMs);
    }
    final timeoutSeconds = config['timeoutSeconds'];
    if (timeoutSeconds is int && timeoutSeconds > 0) {
      return Duration(seconds: timeoutSeconds);
    }
    return const Duration(seconds: 15);
  }

  Future<void> _runSelectedFunction() async {
    final config = _parseConfigJson();
    if (config == null) {
      setState(() {
        _isSchemaValid = false;
        _bannerTitle = 'Invalid Config JSON';
        _bannerDetail = _configError;
      });
      return;
    }

    final script = _scriptController.text;
    if (script.trim().isEmpty) {
      setState(() {
        _isSchemaValid = false;
        _bannerTitle = 'Script source is empty';
        _bannerDetail = 'Load a local .js file, fetch a URL, or write JS code.';
      });
      return;
    }

    setState(() {
      _isRunning = true;
      _bannerTitle = null;
      _bannerDetail = null;
      _isSchemaValid = null;
    });

    final runtime = ref.read(jsPluginRuntimeProvider);
    final fn = _selectedFunction;
    final args = _buildArgsForSelectedFunction();
    final timeout = _resolveTimeout(config);

    try {
      final result = await runtime.execute(
        script: script,
        config: config,
        functionName: fn.label,
        args: args,
        timeout: timeout,
      );

      if (!mounted) return;

      final modelName = _expectedModelName(fn);
      try {
        _validateOutputSchema(fn, result.data);
        setState(() {
          _lastResult = result;
          _isRunning = false;
          _isSchemaValid = true;
          _bannerTitle = 'Schema Valid';
          _bannerDetail =
              'Validated against $modelName • ${result.durationMs} ms';
        });
      } on SchemaValidationException catch (error) {
        setState(() {
          _lastResult = result;
          _isRunning = false;
          _isSchemaValid = false;
          _bannerTitle =
              'Schema Validation Failed: ${error.field} — ${error.message}';
          _bannerDetail = 'Expected $modelName • ${result.durationMs} ms';
        });
      }
    } on PluginTimeoutException catch (error) {
      if (!mounted) return;
      setState(() {
        _isRunning = false;
        _isSchemaValid = false;
        _bannerTitle = 'Plugin Timeout';
        _bannerDetail = error.message ?? error.toString();
      });
    } on PluginRuntimeException catch (error) {
      if (!mounted) return;
      setState(() {
        _isRunning = false;
        _isSchemaValid = false;
        _bannerTitle = 'Plugin Runtime Error';
        _bannerDetail = error.message;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isRunning = false;
        _isSchemaValid = false;
        _bannerTitle = 'Execution Failed';
        _bannerDetail = error.toString();
      });
    }
  }

  String _expectedModelName(PlaygroundFunction fn) {
    switch (fn) {
      case PlaygroundFunction.getHome:
      case PlaygroundFunction.search:
        return 'PagedMediaResult';
      case PlaygroundFunction.getDetail:
        return 'MediaDetail';
      case PlaygroundFunction.getStream:
        return 'StreamResult';
      case PlaygroundFunction.getChapter:
        return 'ChapterContent';
      case PlaygroundFunction.getChannels:
        return 'IptvChannel';
    }
  }

  void _validateOutputSchema(PlaygroundFunction fn, dynamic data) {
    switch (fn) {
      case PlaygroundFunction.getHome:
      case PlaygroundFunction.search:
        PagedMediaResult.fromJson(asJsonMap(data, 'root'));
        return;
      case PlaygroundFunction.getDetail:
        MediaDetail.fromJson(asJsonMap(data, 'root'));
        return;
      case PlaygroundFunction.getStream:
        StreamResult.fromJson(asJsonMap(data, 'root'));
        return;
      case PlaygroundFunction.getChapter:
        ChapterContent.fromJson(asJsonMap(data, 'root'));
        return;
      case PlaygroundFunction.getChannels:
        if (data is List) {
          for (var i = 0; i < data.length; i++) {
            IptvChannel.fromJson(asJsonMap(data[i], 'channels[$i]'));
          }
          return;
        }
        final root = asJsonMap(data, 'root');
        parseModelList(
          root,
          'channels',
          (item, _) => IptvChannel.fromJson(item),
        );
        return;
    }
  }

  String _prettyJson(dynamic data) {
    try {
      return const JsonEncoder.withIndent('  ').convert(data);
    } catch (_) {
      return data.toString();
    }
  }

  String _formatTimestamp(DateTime timestamp) {
    final utc = timestamp.toUtc();
    String two(int n) => n.toString().padLeft(2, '0');
    String three(int n) => n.toString().padLeft(3, '0');
    return '${two(utc.hour)}:${two(utc.minute)}:${two(utc.second)}.${three(utc.millisecond)}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final logs = _lastResult?.logs ?? const <PluginLogEntry>[];
    final traces = _lastResult?.httpTraces ?? const <HttpTraceEntry>[];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Plugin Playground'),
        actions: [
          if (_canHotReload)
            TextButton.icon(
              onPressed: _isLoadingSource ? null : _hotReload,
              icon: const Icon(Icons.refresh),
              label: const Text('Reload'),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildSourceLoaderCard(theme),
            const SizedBox(height: 12),
            _buildEditorsCard(theme),
            const SizedBox(height: 12),
            _buildRunnerCard(theme),
            if (_bannerTitle != null) ...[
              const SizedBox(height: 12),
              _buildValidationBanner(theme),
            ],
            const SizedBox(height: 12),
            _buildInspectorCard(theme, logs, traces),
          ],
        ),
      ),
    );
  }

  Widget _buildSourceLoaderCard(ThemeData theme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Source Loader',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                if (_isLoadingSource)
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              _sourceStatusLabel,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: _isLoadingSource ? null : _loadLocalFile,
                  icon: const Icon(Icons.folder_open),
                  label: const Text('Load Local .js'),
                ),
                OutlinedButton.icon(
                  key: const Key('playground-hot-reload-button'),
                  onPressed:
                      _canHotReload && !_isLoadingSource ? _hotReload : null,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Hot Reload'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, constraints) {
                final urlField = TextField(
                  key: const Key('playground-url-field'),
                  controller: _urlController,
                  enabled: !_isLoadingSource,
                  decoration: const InputDecoration(
                    labelText: 'Raw .js URL',
                    hintText: 'https://raw.githubusercontent.com/.../plugin.js',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.link),
                  ),
                  keyboardType: TextInputType.url,
                  textInputAction: TextInputAction.go,
                  onSubmitted: _loadFromUrl,
                );
                final loadUrlBtn = FilledButton.tonalIcon(
                  onPressed: _isLoadingSource
                      ? null
                      : () => _loadFromUrl(_urlController.text),
                  icon: const Icon(Icons.cloud_download_outlined),
                  label: const Text('Load URL'),
                );
                if (constraints.maxWidth < 500) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      urlField,
                      const SizedBox(height: 8),
                      loadUrlBtn,
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: urlField),
                    const SizedBox(width: 12),
                    SizedBox(height: 52, child: loadUrlBtn),
                  ],
                );
              },
            ),
            if (_sourceError != null) ...[
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: SelectableText(
                      _sourceError!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ),
                  IconButton(
                    key: const Key('playground-copy-source-error-button'),
                    tooltip: 'Copy source error',
                    onPressed: () => _copyText(_sourceError!, 'source error'),
                    icon: Icon(
                      Icons.copy_all_outlined,
                      size: 18,
                      color: theme.colorScheme.error,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildEditorsCard(ThemeData theme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Plugin Script & Config',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('playground-script-field'),
              controller: _scriptController,
              minLines: 6,
              maxLines: 12,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 13,
              ),
              decoration: const InputDecoration(
                labelText: 'JavaScript Plugin Source (module.exports)',
                hintText:
                    'module.exports = { getHome: async (page) => ({ items: [], hasNext: false }) };',
                border: OutlineInputBorder(),
                alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('playground-config-field'),
              controller: _configController,
              minLines: 3,
              maxLines: 6,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 13,
              ),
              decoration: InputDecoration(
                labelText: 'Effective Config (JSON)',
                hintText: '{"baseUrl": "https://example.com"}',
                border: const OutlineInputBorder(),
                alignLabelWithHint: true,
                errorText: _configError,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRunnerCard(ThemeData theme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Function Test Runner',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final fn in PlaygroundFunction.values)
                  ChoiceChip(
                    label: Text(fn.label),
                    selected: _selectedFunction == fn,
                    onSelected: (selected) {
                      if (selected) {
                        setState(() => _selectedFunction = fn);
                      }
                    },
                  ),
              ],
            ),
            const SizedBox(height: 12),
            ..._buildArgumentInputs(theme),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                key: const Key('playground-run-button'),
                onPressed: _isRunning ? null : _runSelectedFunction,
                icon: _isRunning
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.play_arrow),
                label: Text(_isRunning ? 'Running...' : 'Run'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildArgumentInputs(ThemeData theme) {
    switch (_selectedFunction) {
      case PlaygroundFunction.getHome:
        return [
          TextField(
            key: const Key('playground-arg-page'),
            controller: _pageController,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'page',
              hintText: '1',
              border: OutlineInputBorder(),
            ),
          ),
        ];
      case PlaygroundFunction.search:
        return [
          TextField(
            key: const Key('playground-arg-query'),
            controller: _queryController,
            decoration: const InputDecoration(
              labelText: 'query',
              hintText: 'Search keyword',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const Key('playground-arg-page'),
            controller: _pageController,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'page',
              hintText: '1',
              border: OutlineInputBorder(),
            ),
          ),
        ];
      case PlaygroundFunction.getDetail:
        return [
          TextField(
            key: const Key('playground-arg-id'),
            controller: _idController,
            decoration: const InputDecoration(
              labelText: 'id',
              hintText: 'Media item id',
              border: OutlineInputBorder(),
            ),
          ),
        ];
      case PlaygroundFunction.getStream:
        return [
          TextField(
            key: const Key('playground-arg-episodeId'),
            controller: _episodeIdController,
            decoration: const InputDecoration(
              labelText: 'episodeId',
              hintText: 'Episode id',
              border: OutlineInputBorder(),
            ),
          ),
        ];
      case PlaygroundFunction.getChapter:
        return [
          TextField(
            key: const Key('playground-arg-chapterId'),
            controller: _chapterIdController,
            decoration: const InputDecoration(
              labelText: 'chapterId',
              hintText: 'Chapter id',
              border: OutlineInputBorder(),
            ),
          ),
        ];
      case PlaygroundFunction.getChannels:
        return [
          Text(
            'getChannels() takes no arguments.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ];
    }
  }

  Widget _buildValidationBanner(ThemeData theme) {
    final isValid = _isSchemaValid == true;
    final backgroundColor = isValid
        ? Colors.green.withValues(alpha: 0.14)
        : theme.colorScheme.errorContainer;
    final borderColor =
        isValid ? Colors.green.shade700 : theme.colorScheme.error;
    final foregroundColor =
        isValid ? Colors.green.shade800 : theme.colorScheme.onErrorContainer;

    return Container(
      key: Key(
        isValid
            ? 'playground-schema-valid-banner'
            : 'playground-schema-error-banner',
      ),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: backgroundColor,
        border: Border.all(color: borderColor),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isValid ? Icons.check_circle_outline : Icons.error_outline,
            color: borderColor,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SelectableText(
                  _bannerTitle!,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: foregroundColor,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (_bannerDetail != null && _bannerDetail!.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  SelectableText(
                    _bannerDetail!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: foregroundColor,
                    ),
                  ),
                ],
              ],
            ),
          ),
          IconButton(
            key: const Key('playground-copy-banner-button'),
            tooltip: isValid ? 'Copy status' : 'Copy error',
            onPressed: () {
              final text = (_bannerDetail != null && _bannerDetail!.isNotEmpty)
                  ? '$_bannerTitle\n$_bannerDetail'
                  : _bannerTitle!;
              _copyText(text, isValid ? 'status' : 'error');
            },
            icon: Icon(
              Icons.copy_all_outlined,
              size: 18,
              color: foregroundColor,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInspectorCard(
    ThemeData theme,
    List<PluginLogEntry> logs,
    List<HttpTraceEntry> traces,
  ) {
    return DefaultTabController(
      length: 3,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TabBar(
              tabs: [
                const Tab(text: 'JSON Output'),
                Tab(text: 'Claw.log (${logs.length})'),
                Tab(text: 'HTTP (${traces.length})'),
              ],
            ),
            const Divider(height: 1),
            SizedBox(
              height: 320,
              child: TabBarView(
                children: [
                  _buildJsonOutputTab(theme),
                  _buildConsoleTab(theme, logs),
                  _buildHttpTracesTab(theme, traces),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildJsonOutputTab(ThemeData theme) {
    if (_lastResult == null) {
      return Center(
        child: Text(
          'Run a plugin function to inspect its JSON output.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }

    final pretty = _prettyJson(_lastResult!.data);
    return Stack(
      children: [
        SingleChildScrollView(
          padding: const EdgeInsets.all(14),
          child: SizedBox(
            width: double.infinity,
            child: SelectableText(
              pretty,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 12.5,
              ),
            ),
          ),
        ),
        Positioned(
          top: 8,
          right: 8,
          child: IconButton(
            tooltip: 'Copy JSON',
            onPressed: () => _copyText(pretty, 'JSON output'),
            icon: const Icon(Icons.copy_all_outlined, size: 18),
          ),
        ),
      ],
    );
  }

  Widget _buildConsoleTab(ThemeData theme, List<PluginLogEntry> logs) {
    if (logs.isEmpty) {
      return Center(
        child: Text(
          'No Claw.log entries recorded.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }

    final formattedLogs = logs
        .map(
          (entry) =>
              '[${entry.level.toUpperCase()}] ${_formatTimestamp(entry.timestamp)} ${entry.message}',
        )
        .join('\n');

    return Stack(
      children: [
        ListView.separated(
          padding: const EdgeInsets.fromLTRB(12, 12, 48, 12),
          itemCount: logs.length,
          separatorBuilder: (_, _) => const Divider(height: 12),
          itemBuilder: (context, index) {
            final entry = logs[index];
            final upperLevel = entry.level.toUpperCase();
            final levelColor = switch (upperLevel) {
              'ERROR' => theme.colorScheme.error,
              'WARN' || 'WARNING' => Colors.orange.shade700,
              _ => theme.colorScheme.primary,
            };

            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: levelColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    upperLevel,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: levelColor,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  _formatTimestamp(entry.timestamp),
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontFamily: 'monospace',
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: SelectableText(
                    entry.message,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12.5,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
        Positioned(
          top: 8,
          right: 8,
          child: IconButton(
            key: const Key('playground-copy-logs-button'),
            tooltip: 'Copy all logs',
            onPressed: () => _copyText(formattedLogs, 'logs'),
            icon: const Icon(Icons.copy_all_outlined, size: 18),
          ),
        ),
      ],
    );
  }

  Widget _buildHttpTracesTab(ThemeData theme, List<HttpTraceEntry> traces) {
    if (traces.isEmpty) {
      return Center(
        child: Text(
          'No HTTP traces recorded.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }

    final formattedTraces = traces
        .map((trace) {
          final statusLabel =
              trace.statusCode != null ? '${trace.statusCode}' : 'ERR';
          final base =
              '${trace.method} $statusLabel (${trace.durationMs} ms) ${trace.url}';
          return (trace.error != null && trace.error!.isNotEmpty)
              ? '$base\nError: ${trace.error}'
              : base;
        })
        .join('\n\n');

    return Stack(
      children: [
        ListView.separated(
          padding: const EdgeInsets.fromLTRB(12, 12, 48, 12),
          itemCount: traces.length,
          separatorBuilder: (_, _) => const Divider(height: 12),
          itemBuilder: (context, index) {
            final trace = traces[index];
            final status = trace.statusCode;
            final isOk =
                trace.error == null && status != null && status >= 200 && status < 400;
            final statusColor =
                isOk ? Colors.green.shade700 : theme.colorScheme.error;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        trace.method,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      status != null ? '$status' : 'ERR',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: statusColor,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${trace.durationMs} ms',
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontFamily: 'monospace',
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                SelectableText(
                  trace.url,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12,
                  ),
                ),
                if (trace.error != null && trace.error!.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  SelectableText(
                    trace.error!,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                      color: theme.colorScheme.error,
                    ),
                  ),
                ],
              ],
            );
          },
        ),
        Positioned(
          top: 8,
          right: 8,
          child: IconButton(
            key: const Key('playground-copy-http-button'),
            tooltip: 'Copy HTTP traces',
            onPressed: () => _copyText(formattedTraces, 'HTTP traces'),
            icon: const Icon(Icons.copy_all_outlined, size: 18),
          ),
        ),
      ],
    );
  }
}
