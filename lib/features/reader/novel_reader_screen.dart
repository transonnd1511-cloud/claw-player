import 'dart:async';

import 'package:claw_media/app/providers.dart';
import 'package:claw_media/core/platform/device_control.dart';
import 'package:claw_media/core/plugin_engine/plugin_repository.dart';
import 'package:claw_media/core/storage/app_database.dart';
import 'package:claw_media/core/storage/app_preferences.dart';
import 'package:claw_media/shared/models/media_models.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:material_ui/material_ui.dart';

/// Color theme presets available in [NovelReaderScreen].
enum NovelTheme {
  light,
  dark,
  sepia,
}

/// Font family presets available in [NovelReaderScreen].
enum NovelFontFamily {
  sans,
  serif,
  mono,
}

/// Navigation payload passed to `/reader/novel` via `GoRouter` `extra`.
class NovelReaderArgs {
  const NovelReaderArgs({
    required this.pluginId,
    required this.itemId,
    required this.itemTitle,
    this.posterUrl,
    required this.chapters,
    required this.initialChapterIndex,
    required this.initialContent,
    this.initialScrollOffset = 0,
  });

  final String pluginId;
  final String itemId;
  final String itemTitle;
  final String? posterUrl;
  final List<Chapter> chapters;
  final int initialChapterIndex;
  final ChapterContent initialContent;
  final double initialScrollOffset;
}

class _NovelPrevChapterIntent extends Intent {
  const _NovelPrevChapterIntent();
}

class _NovelNextChapterIntent extends Intent {
  const _NovelNextChapterIntent();
}

class _NovelScrollIntent extends Intent {
  const _NovelScrollIntent(this.delta);

  final double delta;
}

/// Strips HTML tags cleanly into readable paragraphs when [isHtml] is true,
/// or normalizes plain-text paragraphs otherwise.
List<String> parseNovelParagraphs(String? raw, {required bool isHtml}) {
  if (raw == null || raw.trim().isEmpty) {
    return const [];
  }

  if (!isHtml) {
    return raw
        .split(RegExp(r'\r?\n'))
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
  }

  final fragment = html_parser.parseFragment(raw);
  final buffer = StringBuffer();
  _collectHtmlText(fragment, buffer);

  return buffer
      .toString()
      .split('\n')
      .map((line) => line.replaceAll(RegExp(r'\s+'), ' ').trim())
      .where((line) => line.isNotEmpty)
      .toList();
}

const Set<String> _blockHtmlTags = {
  'p',
  'div',
  'h1',
  'h2',
  'h3',
  'h4',
  'h5',
  'h6',
  'li',
  'blockquote',
  'tr',
  'section',
  'article',
  'header',
  'footer',
};

void _collectHtmlText(dom.Node node, StringBuffer buffer) {
  if (node is dom.Text) {
    buffer.write(node.text);
    return;
  }

  if (node is dom.Element) {
    final tag = node.localName?.toLowerCase() ?? '';
    if (tag == 'script' || tag == 'style') {
      return;
    }
    if (tag == 'br') {
      buffer.write('\n');
      return;
    }
    final isBlock = _blockHtmlTags.contains(tag);
    if (isBlock) {
      buffer.write('\n');
    }
    for (final child in node.nodes) {
      _collectHtmlText(child, buffer);
    }
    if (isBlock) {
      buffer.write('\n');
    }
    return;
  }

  for (final child in node.nodes) {
    _collectHtmlText(child, buffer);
  }
}

class _NovelPalette {
  const _NovelPalette({
    required this.background,
    required this.foreground,
    required this.barBackground,
  });

  final Color background;
  final Color foreground;
  final Color barBackground;

  static _NovelPalette of(NovelTheme theme) {
    switch (theme) {
      case NovelTheme.light:
        return const _NovelPalette(
          background: Color(0xFFFFFFFF),
          foreground: Color(0xFF1A1A1A),
          barBackground: Color(0xFFF3F4F6),
        );
      case NovelTheme.dark:
        return const _NovelPalette(
          background: Color(0xFF121212),
          foreground: Color(0xFFE5E5E5),
          barBackground: Color(0xFF1E1E1E),
        );
      case NovelTheme.sepia:
        return const _NovelPalette(
          background: Color(0xFFF4ECD8),
          foreground: Color(0xFF433422),
          barBackground: Color(0xFFE8DEC4),
        );
    }
  }
}

/// Text/HTML novel reader with configurable font size, line height, font family
/// (Sans/Serif/Mono), Light/Dark/Sepia themes, chapter navigation, and scroll
/// position persistence.
class NovelReaderScreen extends ConsumerStatefulWidget {
  const NovelReaderScreen({
    super.key,
    required this.pluginId,
    required this.itemId,
    required this.itemTitle,
    this.posterUrl,
    required this.chapters,
    required this.initialChapterIndex,
    required this.initialContent,
    this.initialScrollOffset = 0,
  });

  factory NovelReaderScreen.fromArgs(NovelReaderArgs args, {Key? key}) {
    return NovelReaderScreen(
      key: key,
      pluginId: args.pluginId,
      itemId: args.itemId,
      itemTitle: args.itemTitle,
      posterUrl: args.posterUrl,
      chapters: args.chapters,
      initialChapterIndex: args.initialChapterIndex,
      initialContent: args.initialContent,
      initialScrollOffset: args.initialScrollOffset,
    );
  }

  final String pluginId;
  final String itemId;
  final String itemTitle;
  final String? posterUrl;
  final List<Chapter> chapters;
  final int initialChapterIndex;
  final ChapterContent initialContent;
  final double initialScrollOffset;

  @override
  ConsumerState<NovelReaderScreen> createState() => _NovelReaderScreenState();
}

class _NovelReaderScreenState extends ConsumerState<NovelReaderScreen>
    with WidgetsBindingObserver {
  static const double _minFontSize = 12;
  static const double _maxFontSize = 32;
  static const double _minLineHeight = 1.2;
  static const double _maxLineHeight = 2.4;
  static const double _keyboardScrollStep = 280;

  late final AppDatabase _db;
  late final PluginRepository _pluginRepo;
  final ScrollController _scrollController = ScrollController();

  late int _currentChapterIndex;
  late List<String> _paragraphs;

  bool _showSettings = false;
  double _fontSize = 18;
  double _lineHeight = 1.6;
  NovelFontFamily _fontFamily = NovelFontFamily.sans;
  NovelTheme _theme = NovelTheme.light;

  bool _isLoadingChapter = false;
  bool _showChrome = true;
  bool _keepScreenOn = true;
  bool _volumeKeysEnabled = true;
  String? _chapterError;
  Timer? _scrollSaveTimer;
  int _lastKnownScrollPixels = 0;
  bool _hasSavedOnExit = false;

  Chapter? get _currentChapter {
    if (widget.chapters.isEmpty) return null;
    final idx = _currentChapterIndex.clamp(0, widget.chapters.length - 1);
    return widget.chapters[idx];
  }

  bool get _hasPreviousChapter => _currentChapterIndex > 0;

  bool get _hasNextChapter =>
      _currentChapterIndex + 1 < widget.chapters.length;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _db = ref.read(appDatabaseProvider);
    _pluginRepo = ref.read(pluginRepositoryProvider);
    _currentChapterIndex = widget.chapters.isEmpty
        ? 0
        : widget.initialChapterIndex.clamp(0, widget.chapters.length - 1);
    _paragraphs = parseNovelParagraphs(
      widget.initialContent.content,
      isHtml: widget.initialContent.isHtml,
    );
    _lastKnownScrollPixels = widget.initialScrollOffset.round();
    _scrollController.addListener(_onScroll);
    unawaited(_initReaderPrefs());

    if (widget.initialScrollOffset > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scrollController.hasClients) return;
        final max = _scrollController.position.maxScrollExtent;
        _scrollController.jumpTo(
          widget.initialScrollOffset.clamp(0.0, max),
        );
      });
    }
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    _lastKnownScrollPixels = _scrollController.offset.round();
    _scrollSaveTimer?.cancel();
    _scrollSaveTimer = Timer(const Duration(milliseconds: 500), () {
      unawaited(_saveHistory());
    });
  }

  Future<void> _saveHistory({
    Chapter? chapter,
    int? scrollOffsetPixels,
    bool invalidateProvider = false,
  }) async {
    final target = chapter ?? _currentChapter;
    if (target == null) return;
    final offset = scrollOffsetPixels ??
        (_scrollController.hasClients
            ? _scrollController.offset.round()
            : _lastKnownScrollPixels);
    try {
      await _db.upsertHistory(
        pluginId: widget.pluginId,
        itemId: widget.itemId,
        type: 'novel',
        title: widget.itemTitle,
        posterUrl: widget.posterUrl,
        lastEpisodeOrChapterId: target.id,
        lastEpisodeOrChapterName: target.name,
        positionSeconds: offset,
      );
      if (invalidateProvider && mounted) {
        ref.invalidate(historyListProvider);
      }
    } catch (_) {
      // Ignore transient persistence errors while reading.
    }
  }

  Future<void> _goToChapter(int targetIndex) async {
    if (_isLoadingChapter) return;
    if (targetIndex < 0 || targetIndex >= widget.chapters.length) return;
    final target = widget.chapters[targetIndex];

    setState(() {
      _isLoadingChapter = true;
      _chapterError = null;
    });

    try {
      final content = await _pluginRepo.getChapter(widget.pluginId, target.id);
      if (!mounted) return;
      final nextParagraphs = parseNovelParagraphs(
        content.content,
        isHtml: content.isHtml,
      );
      _lastKnownScrollPixels = 0;
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(0);
      }
      setState(() {
        _currentChapterIndex = targetIndex;
        _paragraphs = nextParagraphs;
        _isLoadingChapter = false;
      });
      await _saveHistory(
        chapter: target,
        scrollOffsetPixels: 0,
        invalidateProvider: true,
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoadingChapter = false;
        _chapterError = error is PluginExecutionException
            ? error.message
            : error.toString();
      });
    }
  }

  void _scrollVertical(double delta) {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    final target = (position.pixels + delta).clamp(
      0.0,
      position.maxScrollExtent,
    );
    _scrollController.animateTo(
      target,
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
    );
  }

  String? get _resolvedFontFamily {
    switch (_fontFamily) {
      case NovelFontFamily.sans:
        return null;
      case NovelFontFamily.serif:
        return 'serif';
      case NovelFontFamily.mono:
        return 'monospace';
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _scrollSaveTimer?.cancel();
      unawaited(_saveHistory());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scrollSaveTimer?.cancel();
    _scrollController.removeListener(_onScroll);
    unawaited(DeviceControl.setKeepScreenOn(false));
    if (!_hasSavedOnExit) {
      _hasSavedOnExit = true;
      unawaited(_saveHistory());
    }
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _initReaderPrefs() async {
    final prefs = ref.read(appPreferencesProvider);
    final keepOn = await prefs.readBoolSetting(
      AppPreferences.keyReaderKeepScreenOn,
      defaultValue: true,
    );
    final volumeKeys = await prefs.readBoolSetting(
      AppPreferences.keyReaderVolumeKeys,
      defaultValue: true,
    );
    if (!mounted) return;
    setState(() {
      _keepScreenOn = keepOn;
      _volumeKeysEnabled = volumeKeys;
    });
    unawaited(DeviceControl.setKeepScreenOn(keepOn));
  }

  Future<void> _toggleKeepScreenOn(bool value) async {
    setState(() => _keepScreenOn = value);
    unawaited(DeviceControl.setKeepScreenOn(value));
    await ref.read(appPreferencesProvider).writeBoolSetting(
          AppPreferences.keyReaderKeepScreenOn,
          value,
        );
  }

  Future<void> _toggleVolumeKeys(bool value) async {
    setState(() => _volumeKeysEnabled = value);
    await ref.read(appPreferencesProvider).writeBoolSetting(
          AppPreferences.keyReaderVolumeKeys,
          value,
        );
  }

  @override
  Widget build(BuildContext context) {
    final palette = _NovelPalette.of(_theme);
    final currentChapter = _currentChapter;
    final titleText = currentChapter != null
        ? '${widget.itemTitle} • ${currentChapter.name}'
        : widget.itemTitle;

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && !_hasSavedOnExit) {
          _hasSavedOnExit = true;
          _scrollSaveTimer?.cancel();
          unawaited(_saveHistory(invalidateProvider: true));
        }
      },
      child: Shortcuts(
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.arrowLeft):
            _NovelPrevChapterIntent(),
        SingleActivator(LogicalKeyboardKey.arrowRight):
            _NovelNextChapterIntent(),
        SingleActivator(LogicalKeyboardKey.arrowDown):
            _NovelScrollIntent(_keyboardScrollStep),
        SingleActivator(LogicalKeyboardKey.arrowUp):
            _NovelScrollIntent(-_keyboardScrollStep),
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          _NovelPrevChapterIntent: CallbackAction<_NovelPrevChapterIntent>(
            onInvoke: (_) {
              if (_hasPreviousChapter) {
                unawaited(_goToChapter(_currentChapterIndex - 1));
              }
              return null;
            },
          ),
          _NovelNextChapterIntent: CallbackAction<_NovelNextChapterIntent>(
            onInvoke: (_) {
              if (_hasNextChapter) {
                unawaited(_goToChapter(_currentChapterIndex + 1));
              }
              return null;
            },
          ),
          _NovelScrollIntent: CallbackAction<_NovelScrollIntent>(
            onInvoke: (intent) {
              _scrollVertical(intent.delta);
              return null;
            },
          ),
        },
        child: Focus(
          autofocus: true,
          onKeyEvent: (node, event) {
            if (_volumeKeysEnabled && event is KeyDownEvent) {
              if (event.logicalKey == LogicalKeyboardKey.audioVolumeDown) {
                _scrollVertical(_keyboardScrollStep);
                return KeyEventResult.handled;
              }
              if (event.logicalKey == LogicalKeyboardKey.audioVolumeUp) {
                _scrollVertical(-_keyboardScrollStep);
                return KeyEventResult.handled;
              }
            }
            return KeyEventResult.ignored;
          },
          child: Scaffold(
            backgroundColor: palette.background,
            appBar: _showChrome
                ? AppBar(
                    backgroundColor: palette.barBackground,
                    foregroundColor: palette.foreground,
                    title: Text(
                      titleText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    actions: [
                      IconButton(
                        key: const Key('novel-settings-toggle'),
                        tooltip: 'Reader settings',
                        onPressed: () {
                          setState(() => _showSettings = !_showSettings);
                        },
                        icon: Icon(_showSettings ? Icons.close : Icons.tune),
                      ),
                    ],
                  )
                : null,
            body: Column(
              children: [
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTapUp: (details) {
                      if (_isLoadingChapter || _chapterError != null) return;
                      final height = MediaQuery.sizeOf(context).height;
                      if (height <= 0) return;
                      final dy = details.localPosition.dy;
                      if (dy < height * 0.25) {
                        _scrollVertical(-_keyboardScrollStep);
                      } else if (dy > height * 0.75) {
                        _scrollVertical(_keyboardScrollStep);
                      } else {
                        setState(() {
                          _showChrome = !_showChrome;
                          if (!_showChrome) {
                            _showSettings = false;
                          }
                        });
                      }
                    },
                    child: _buildReaderBody(context, palette),
                  ),
                ),
                if (_showChrome && _showSettings)
                  _buildSettingsPanel(context, palette),
              ],
            ),
            bottomNavigationBar: _showChrome
                ? BottomAppBar(
              color: palette.barBackground,
              height: 60,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  TextButton.icon(
                    key: const Key('novel-prev-chapter'),
                    onPressed: _hasPreviousChapter && !_isLoadingChapter
                        ? () => _goToChapter(_currentChapterIndex - 1)
                        : null,
                    icon: const Icon(Icons.chevron_left),
                    label: const Text('Prev'),
                  ),
                  Expanded(
                    child: Text(
                      widget.chapters.isEmpty
                          ? ''
                          : 'Ch ${_currentChapterIndex + 1}/${widget.chapters.length}',
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                            color: palette.foreground,
                          ),
                    ),
                  ),
                  TextButton.icon(
                    key: const Key('novel-next-chapter'),
                    onPressed: _hasNextChapter && !_isLoadingChapter
                        ? () => _goToChapter(_currentChapterIndex + 1)
                        : null,
                    icon: const Icon(Icons.chevron_right),
                    label: const Text('Next'),
                  ),
                ],
              ),
            )
                : null,
          ),
        ),
      ),
      ),
    );
  }

  Widget _buildReaderBody(BuildContext context, _NovelPalette palette) {
    if (_isLoadingChapter) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_chapterError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _chapterError!,
                textAlign: TextAlign.center,
                style: TextStyle(color: palette.foreground),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () => _goToChapter(_currentChapterIndex),
                icon: const Icon(Icons.refresh),
                label: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    if (_paragraphs.isEmpty) {
      return Center(
        child: Text(
          'No text content available for this chapter.',
          style: TextStyle(color: palette.foreground.withValues(alpha: 0.7)),
        ),
      );
    }

    final textStyle = TextStyle(
      fontSize: _fontSize,
      height: _lineHeight,
      fontFamily: _resolvedFontFamily,
      color: palette.foreground,
    );

    return SingleChildScrollView(
      controller: _scrollController,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < _paragraphs.length; i++) ...[
                Text(_paragraphs[i], style: textStyle),
                if (i + 1 < _paragraphs.length) const SizedBox(height: 14),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSettingsPanel(BuildContext context, _NovelPalette palette) {
    return Material(
      color: palette.barBackground,
      elevation: 4,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 16,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Size',
                      style: TextStyle(color: palette.foreground),
                    ),
                    IconButton(
                      key: const Key('novel-font-decrease'),
                      tooltip: 'Decrease font size',
                      onPressed: _fontSize > _minFontSize
                          ? () => setState(() => _fontSize -= 2)
                          : null,
                      icon: Icon(Icons.remove, color: palette.foreground),
                    ),
                    Text(
                      '${_fontSize.round()}',
                      style: TextStyle(
                        color: palette.foreground,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    IconButton(
                      key: const Key('novel-font-increase'),
                      tooltip: 'Increase font size',
                      onPressed: _fontSize < _maxFontSize
                          ? () => setState(() => _fontSize += 2)
                          : null,
                      icon: Icon(Icons.add, color: palette.foreground),
                    ),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Line',
                      style: TextStyle(color: palette.foreground),
                    ),
                    IconButton(
                      key: const Key('novel-line-height-decrease'),
                      tooltip: 'Decrease line height',
                      onPressed: _lineHeight > _minLineHeight + 0.05
                          ? () => setState(
                              () => _lineHeight =
                                  double.parse((_lineHeight - 0.2).toStringAsFixed(1)),
                            )
                          : null,
                      icon: Icon(Icons.remove, color: palette.foreground),
                    ),
                    Text(
                      _lineHeight.toStringAsFixed(1),
                      style: TextStyle(
                        color: palette.foreground,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    IconButton(
                      key: const Key('novel-line-height-increase'),
                      tooltip: 'Increase line height',
                      onPressed: _lineHeight < _maxLineHeight - 0.05
                          ? () => setState(
                              () => _lineHeight =
                                  double.parse((_lineHeight + 0.2).toStringAsFixed(1)),
                            )
                          : null,
                      icon: Icon(Icons.add, color: palette.foreground),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Font:', style: TextStyle(color: palette.foreground)),
                ChoiceChip(
                  label: const Text('Sans'),
                  selected: _fontFamily == NovelFontFamily.sans,
                  onSelected: (_) =>
                      setState(() => _fontFamily = NovelFontFamily.sans),
                ),
                ChoiceChip(
                  label: const Text('Serif'),
                  selected: _fontFamily == NovelFontFamily.serif,
                  onSelected: (_) =>
                      setState(() => _fontFamily = NovelFontFamily.serif),
                ),
                ChoiceChip(
                  label: const Text('Mono'),
                  selected: _fontFamily == NovelFontFamily.mono,
                  onSelected: (_) =>
                      setState(() => _fontFamily = NovelFontFamily.mono),
                ),
                const SizedBox(width: 8),
                Text('Theme:', style: TextStyle(color: palette.foreground)),
                ChoiceChip(
                  label: const Text('Light'),
                  selected: _theme == NovelTheme.light,
                  onSelected: (_) => setState(() => _theme = NovelTheme.light),
                ),
                ChoiceChip(
                  label: const Text('Dark'),
                  selected: _theme == NovelTheme.dark,
                  onSelected: (_) => setState(() => _theme = NovelTheme.dark),
                ),
                ChoiceChip(
                  label: const Text('Sepia'),
                  selected: _theme == NovelTheme.sepia,
                  onSelected: (_) => setState(() => _theme = NovelTheme.sepia),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilterChip(
                  key: const Key('novel-keep-screen-on'),
                  label: const Text('Keep screen on'),
                  selected: _keepScreenOn,
                  onSelected: _toggleKeepScreenOn,
                ),
                FilterChip(
                  key: const Key('novel-volume-keys'),
                  label: const Text('Volume keys scroll'),
                  selected: _volumeKeysEnabled,
                  onSelected: _toggleVolumeKeys,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
