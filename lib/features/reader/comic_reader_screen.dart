import 'dart:async';

import 'package:claw_media/app/providers.dart';
import 'package:claw_media/core/platform/device_control.dart';
import 'package:claw_media/core/plugin_engine/plugin_repository.dart';
import 'package:claw_media/core/storage/app_database.dart';
import 'package:claw_media/core/storage/app_preferences.dart';
import 'package:claw_media/shared/models/media_models.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Reading layout mode supported by [ComicReaderScreen].
enum ComicReadMode {
  webtoon,
  paged,
}

/// Navigation payload passed to `/reader/comic` via `GoRouter` `extra`.
class ComicReaderArgs {
  const ComicReaderArgs({
    required this.pluginId,
    required this.itemId,
    required this.itemTitle,
    this.posterUrl,
    required this.chapters,
    required this.initialChapterIndex,
    required this.initialContent,
    this.initialPageIndex = 0,
  });

  final String pluginId;
  final String itemId;
  final String itemTitle;
  final String? posterUrl;
  final List<Chapter> chapters;
  final int initialChapterIndex;
  final ChapterContent initialContent;
  final int initialPageIndex;
}

class _ComicNextStepIntent extends Intent {
  const _ComicNextStepIntent();
}

class _ComicPrevStepIntent extends Intent {
  const _ComicPrevStepIntent();
}

class _ComicScrollIntent extends Intent {
  const _ComicScrollIntent(this.delta);

  final double delta;
}

/// Comic reader supporting vertical Webtoon scrolling and horizontal Paged
/// swiping with pinch/double-tap zoom, background next-chapter preloading,
/// D-pad/keyboard arrow navigation, and history persistence.
class ComicReaderScreen extends ConsumerStatefulWidget {
  const ComicReaderScreen({
    super.key,
    required this.pluginId,
    required this.itemId,
    required this.itemTitle,
    this.posterUrl,
    required this.chapters,
    required this.initialChapterIndex,
    required this.initialContent,
    this.initialPageIndex = 0,
  });

  factory ComicReaderScreen.fromArgs(ComicReaderArgs args, {Key? key}) {
    return ComicReaderScreen(
      key: key,
      pluginId: args.pluginId,
      itemId: args.itemId,
      itemTitle: args.itemTitle,
      posterUrl: args.posterUrl,
      chapters: args.chapters,
      initialChapterIndex: args.initialChapterIndex,
      initialContent: args.initialContent,
      initialPageIndex: args.initialPageIndex,
    );
  }

  final String pluginId;
  final String itemId;
  final String itemTitle;
  final String? posterUrl;
  final List<Chapter> chapters;
  final int initialChapterIndex;
  final ChapterContent initialContent;
  final int initialPageIndex;

  @override
  ConsumerState<ComicReaderScreen> createState() => _ComicReaderScreenState();
}

class _ComicReaderScreenState extends ConsumerState<ComicReaderScreen> {
  static const double _keyboardScrollStep = 320;

  late final AppDatabase _db;
  late final PluginRepository _pluginRepo;

  final ScrollController _scrollController = ScrollController();
  final TransformationController _webtoonTransformController =
      TransformationController();
  PageController _pageController = PageController();

  final Map<String, ChapterContent> _chapterCache = {};
  final Set<String> _preloadingChapterIds = {};
  final Set<String> _preloadedImageUrls = {};

  late int _currentChapterIndex;
  late ChapterContent _currentContent;
  ComicReadMode _mode = ComicReadMode.webtoon;
  int _currentPageIndex = 0;
  bool _isZoomed = false;
  bool _isLoadingChapter = false;
  bool _showChrome = true;
  bool _keepScreenOn = true;
  bool _volumeKeysEnabled = true;
  String? _chapterError;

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
    _db = ref.read(appDatabaseProvider);
    _pluginRepo = ref.read(pluginRepositoryProvider);
    _currentChapterIndex = widget.chapters.isEmpty
        ? 0
        : widget.initialChapterIndex.clamp(0, widget.chapters.length - 1);
    _currentContent = widget.initialContent;
    final imageCount = _currentContent.images.length;
    _currentPageIndex = imageCount == 0
        ? 0
        : widget.initialPageIndex.clamp(0, imageCount - 1);
    _pageController = PageController(initialPage: _currentPageIndex);

    final current = _currentChapter;
    if (current != null) {
      _chapterCache[current.id] = widget.initialContent;
    }

    _scrollController.addListener(_onWebtoonScroll);
    _webtoonTransformController.addListener(_onWebtoonTransformChanged);
    unawaited(_initReaderPrefs());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _preloadUpcomingPages(_currentPageIndex);
      }
    });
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

  Future<void> _toggleKeepScreenOn() async {
    final next = !_keepScreenOn;
    setState(() => _keepScreenOn = next);
    unawaited(DeviceControl.setKeepScreenOn(next));
    await ref.read(appPreferencesProvider).writeBoolSetting(
          AppPreferences.keyReaderKeepScreenOn,
          next,
        );
  }

  Future<void> _toggleVolumeKeys() async {
    final next = !_volumeKeysEnabled;
    setState(() => _volumeKeysEnabled = next);
    await ref.read(appPreferencesProvider).writeBoolSetting(
          AppPreferences.keyReaderVolumeKeys,
          next,
        );
  }

  void _onWebtoonTransformChanged() {
    final zoomed =
        _webtoonTransformController.value.getMaxScaleOnAxis() > 1.01;
    if (_isZoomed != zoomed && mounted) {
      setState(() => _isZoomed = zoomed);
    }
  }

  void _onWebtoonScroll() {
    if (_mode != ComicReadMode.webtoon || !_scrollController.hasClients) return;
    final position = _scrollController.position;
    if (position.maxScrollExtent <= 0) return;
    if (position.pixels >= position.maxScrollExtent * 0.75) {
      unawaited(_preloadNextChapter());
    }
  }

  void _preloadUpcomingPages(int fromIndex, {int count = 4}) {
    if (!mounted) return;
    final images = _currentContent.images;
    if (images.isEmpty) return;

    final screenWidth = MediaQuery.sizeOf(context).width;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cacheWidth = (screenWidth * dpr).round().clamp(480, 1440);

    final start = (fromIndex + 1).clamp(0, images.length);
    final end = (fromIndex + count + 1).clamp(0, images.length);
    for (var i = start; i < end; i++) {
      final img = images[i];
      if (img.url.trim().isEmpty || !_preloadedImageUrls.add(img.url)) {
        continue;
      }
      final provider = ResizeImage.resizeIfNeeded(
        cacheWidth,
        null,
        NetworkImage(
          img.url,
          headers: img.headers.isEmpty ? null : img.headers,
        ),
      );
      unawaited(
        precacheImage(
          provider,
          context,
          onError: (_, _) {
            _preloadedImageUrls.remove(img.url);
          },
        ),
      );
    }
  }

  Future<void> _preloadNextChapter() async {
    if (!_hasNextChapter) return;
    final nextChapter = widget.chapters[_currentChapterIndex + 1];
    if (_chapterCache.containsKey(nextChapter.id) ||
        _preloadingChapterIds.contains(nextChapter.id)) {
      return;
    }

    _preloadingChapterIds.add(nextChapter.id);
    try {
      final content = await _pluginRepo.getChapter(
        widget.pluginId,
        nextChapter.id,
      );
      if (content.type == 'comic') {
        _chapterCache[nextChapter.id] = content;
      }
    } catch (_) {
      // Preload failures are non-fatal; explicit navigation handles errors.
    } finally {
      _preloadingChapterIds.remove(nextChapter.id);
    }
  }

  Future<void> _saveHistory({
    Chapter? chapter,
    bool invalidateProvider = false,
  }) async {
    final target = chapter ?? _currentChapter;
    if (target == null) return;
    try {
      await _db.upsertHistory(
        pluginId: widget.pluginId,
        itemId: widget.itemId,
        type: 'comic',
        title: widget.itemTitle,
        posterUrl: widget.posterUrl,
        lastEpisodeOrChapterId: target.id,
        lastEpisodeOrChapterName: target.name,
        positionSeconds: _currentPageIndex,
      );
      if (invalidateProvider && mounted) {
        ref.invalidate(historyListProvider);
      }
    } catch (_) {
      // Ignore transient DB errors while reading.
    }
  }

  Future<void> _goToChapter(int targetIndex) async {
    if (_isLoadingChapter) return;
    if (targetIndex < 0 || targetIndex >= widget.chapters.length) return;
    final target = widget.chapters[targetIndex];

    final cached = _chapterCache[target.id];
    if (cached != null) {
      _applyLoadedChapter(targetIndex, target, cached);
      await _saveHistory(chapter: target, invalidateProvider: true);
      return;
    }

    setState(() {
      _isLoadingChapter = true;
      _chapterError = null;
    });

    try {
      final content = await _pluginRepo.getChapter(widget.pluginId, target.id);
      if (!mounted) return;
      _chapterCache[target.id] = content;
      _applyLoadedChapter(targetIndex, target, content);
      await _saveHistory(chapter: target, invalidateProvider: true);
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

  void _applyLoadedChapter(
    int targetIndex,
    Chapter target,
    ChapterContent content,
  ) {
    _webtoonTransformController.value = Matrix4.identity();
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
    if (_pageController.hasClients) {
      _pageController.jumpToPage(0);
    }
    _preloadedImageUrls.clear();
    setState(() {
      _currentChapterIndex = targetIndex;
      _currentContent = content;
      _currentPageIndex = 0;
      _isZoomed = false;
      _isLoadingChapter = false;
      _chapterError = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _preloadUpcomingPages(0);
      }
    });
  }

  void _switchMode(ComicReadMode nextMode) {
    if (_mode == nextMode) return;
    _webtoonTransformController.value = Matrix4.identity();
    if (nextMode == ComicReadMode.paged) {
      final initialPage = _currentContent.images.isEmpty
          ? 0
          : _currentPageIndex.clamp(0, _currentContent.images.length - 1);
      _pageController.dispose();
      _pageController = PageController(initialPage: initialPage);
    }
    setState(() {
      _mode = nextMode;
      _isZoomed = false;
    });
  }

  void _handleNextStep() {
    if (_mode == ComicReadMode.paged) {
      final pageCount = _currentContent.images.length;
      if (_currentPageIndex + 1 < pageCount) {
        final nextPage = _currentPageIndex + 1;
        if (_pageController.hasClients) {
          _pageController.animateToPage(
            nextPage,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOut,
          );
        }
        return;
      }
    }
    if (_hasNextChapter) {
      unawaited(_goToChapter(_currentChapterIndex + 1));
    }
  }

  void _handlePrevStep() {
    if (_mode == ComicReadMode.paged) {
      if (_currentPageIndex > 0) {
        final prevPage = _currentPageIndex - 1;
        if (_pageController.hasClients) {
          _pageController.animateToPage(
            prevPage,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOut,
          );
        }
        return;
      }
    }
    if (_hasPreviousChapter) {
      unawaited(_goToChapter(_currentChapterIndex - 1));
    }
  }

  void _scrollVertical(double delta) {
    if (_mode != ComicReadMode.webtoon || !_scrollController.hasClients) return;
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

  @override
  void dispose() {
    _scrollController.removeListener(_onWebtoonScroll);
    _scrollController.dispose();
    _webtoonTransformController.removeListener(_onWebtoonTransformChanged);
    _webtoonTransformController.dispose();
    _pageController.dispose();
    unawaited(DeviceControl.setKeepScreenOn(false));
    unawaited(_saveHistory());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final currentChapter = _currentChapter;
    final images = _currentContent.images;
    final titleText = currentChapter != null
        ? '${widget.itemTitle} • ${currentChapter.name}'
        : widget.itemTitle;

    return Shortcuts(
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.arrowRight): _ComicNextStepIntent(),
        SingleActivator(LogicalKeyboardKey.arrowLeft): _ComicPrevStepIntent(),
        SingleActivator(LogicalKeyboardKey.arrowDown):
            _ComicScrollIntent(_keyboardScrollStep),
        SingleActivator(LogicalKeyboardKey.arrowUp):
            _ComicScrollIntent(-_keyboardScrollStep),
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          _ComicNextStepIntent: CallbackAction<_ComicNextStepIntent>(
            onInvoke: (_) {
              _handleNextStep();
              return null;
            },
          ),
          _ComicPrevStepIntent: CallbackAction<_ComicPrevStepIntent>(
            onInvoke: (_) {
              _handlePrevStep();
              return null;
            },
          ),
          _ComicScrollIntent: CallbackAction<_ComicScrollIntent>(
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
                if (_mode == ComicReadMode.webtoon) {
                  _scrollVertical(_keyboardScrollStep);
                } else {
                  _handleNextStep();
                }
                return KeyEventResult.handled;
              }
              if (event.logicalKey == LogicalKeyboardKey.audioVolumeUp) {
                if (_mode == ComicReadMode.webtoon) {
                  _scrollVertical(-_keyboardScrollStep);
                } else {
                  _handlePrevStep();
                }
                return KeyEventResult.handled;
              }
            }
            return KeyEventResult.ignored;
          },
          child: Scaffold(
            backgroundColor: Colors.black,
            appBar: _showChrome
                ? AppBar(
                    title: Text(
                      titleText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    actions: [
                      IconButton(
                        key: const Key('comic-keep-screen-on'),
                        tooltip: _keepScreenOn
                            ? 'Keep screen on: ON'
                            : 'Keep screen on: OFF',
                        onPressed: _toggleKeepScreenOn,
                        icon: Icon(
                          _keepScreenOn
                              ? Icons.brightness_high
                              : Icons.brightness_low,
                        ),
                      ),
                      IconButton(
                        key: const Key('comic-volume-keys-toggle'),
                        tooltip: _volumeKeysEnabled
                            ? 'Volume keys: ON'
                            : 'Volume keys: OFF',
                        onPressed: _toggleVolumeKeys,
                        icon: Icon(
                          _volumeKeysEnabled
                              ? Icons.volume_up
                              : Icons.volume_off,
                        ),
                      ),
                    ],
                    bottom: PreferredSize(
                      preferredSize: const Size.fromHeight(48),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        child: Row(
                          children: [
                            SegmentedButton<ComicReadMode>(
                              key: const Key('comic-mode-toggle'),
                              showSelectedIcon: false,
                              segments: const [
                                ButtonSegment<ComicReadMode>(
                                  value: ComicReadMode.webtoon,
                                  icon: Icon(Icons.view_day_outlined, size: 16),
                                  label: Text('Webtoon'),
                                ),
                                ButtonSegment<ComicReadMode>(
                                  value: ComicReadMode.paged,
                                  icon: Icon(Icons.auto_stories_outlined, size: 16),
                                  label: Text('Paged'),
                                ),
                              ],
                              selected: {_mode},
                              onSelectionChanged: (selection) {
                                if (selection.isNotEmpty) {
                                  _switchMode(selection.first);
                                }
                              },
                            ),
                            const Spacer(),
                            if (images.isNotEmpty)
                              Text(
                                _mode == ComicReadMode.paged
                                    ? 'Page ${_currentPageIndex + 1}/${images.length}'
                                    : '${images.length} pages',
                                style: Theme.of(context).textTheme.labelMedium,
                              ),
                          ],
                        ),
                      ),
                    ),
                  )
                : null,
            body: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTapUp: (details) {
                if (_isZoomed || _isLoadingChapter || _chapterError != null) {
                  return;
                }
                final width = MediaQuery.sizeOf(context).width;
                if (width <= 0) return;
                final dx = details.localPosition.dx;
                if (dx < width * 0.28) {
                  if (_mode == ComicReadMode.webtoon) {
                    _scrollVertical(-_keyboardScrollStep);
                  } else {
                    _handlePrevStep();
                  }
                } else if (dx > width * 0.72) {
                  if (_mode == ComicReadMode.webtoon) {
                    _scrollVertical(_keyboardScrollStep);
                  } else {
                    _handleNextStep();
                  }
                } else {
                  setState(() => _showChrome = !_showChrome);
                }
              },
              child: _buildReaderBody(context, images),
            ),
            bottomNavigationBar: _showChrome
                ? BottomAppBar(
              height: 60,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  TextButton.icon(
                    key: const Key('comic-prev-chapter'),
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
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                  ),
                  TextButton.icon(
                    key: const Key('comic-next-chapter'),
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
    );
  }

  Widget _buildReaderBody(BuildContext context, List<ComicImage> images) {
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
                style: const TextStyle(color: Colors.white70),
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

    if (images.isEmpty) {
      return const Center(
        child: Text(
          'No pages found in this chapter.',
          style: TextStyle(color: Colors.white70),
        ),
      );
    }

    if (_mode == ComicReadMode.webtoon) {
      return InteractiveViewer(
        transformationController: _webtoonTransformController,
        minScale: 1.0,
        maxScale: 4.0,
        panEnabled: _isZoomed,
        child: ListView.builder(
          controller: _scrollController,
          physics: _isZoomed
              ? const NeverScrollableScrollPhysics()
              : const AlwaysScrollableScrollPhysics(),
          itemCount: images.length,
          itemBuilder: (context, index) {
            _preloadUpcomingPages(index);
            return _ComicPageImage(
              image: images[index],
              pageNumber: index + 1,
              fit: BoxFit.fitWidth,
            );
          },
        ),
      );
    }

    return PageView.builder(
      controller: _pageController,
      physics: _isZoomed
          ? const NeverScrollableScrollPhysics()
          : const PageScrollPhysics(),
      itemCount: images.length,
      onPageChanged: (index) {
        setState(() => _currentPageIndex = index);
        _preloadUpcomingPages(index);
        if (index >= images.length - 2) {
          unawaited(_preloadNextChapter());
        }
      },
      itemBuilder: (context, index) {
        return _ZoomableComicPage(
          image: images[index],
          pageNumber: index + 1,
          onZoomChanged: (zoomed) {
            if (_isZoomed != zoomed && mounted) {
              setState(() => _isZoomed = zoomed);
            }
          },
        );
      },
    );
  }
}

class _ZoomableComicPage extends StatefulWidget {
  const _ZoomableComicPage({
    required this.image,
    required this.pageNumber,
    required this.onZoomChanged,
  });

  final ComicImage image;
  final int pageNumber;
  final ValueChanged<bool> onZoomChanged;

  @override
  State<_ZoomableComicPage> createState() => _ZoomableComicPageState();
}

class _ZoomableComicPageState extends State<_ZoomableComicPage> {
  final TransformationController _controller = TransformationController();
  bool _zoomed = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_handleChange);
  }

  void _handleChange() {
    final zoomed = _controller.value.getMaxScaleOnAxis() > 1.01;
    if (_zoomed != zoomed) {
      setState(() => _zoomed = zoomed);
      widget.onZoomChanged(zoomed);
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_handleChange);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return InteractiveViewer(
      transformationController: _controller,
      minScale: 1.0,
      maxScale: 4.0,
      panEnabled: _zoomed,
      child: Center(
        child: _ComicPageImage(
          image: widget.image,
          pageNumber: widget.pageNumber,
          fit: BoxFit.contain,
        ),
      ),
    );
  }
}

class _ComicPageImage extends StatelessWidget {
  const _ComicPageImage({
    required this.image,
    required this.pageNumber,
    required this.fit,
  });

  final ComicImage image;
  final int pageNumber;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cacheWidth = (screenWidth * dpr).round().clamp(480, 1440);

    return Image.network(
      image.url,
      headers: image.headers.isEmpty ? null : image.headers,
      fit: fit,
      cacheWidth: cacheWidth,
      filterQuality: FilterQuality.medium,
      loadingBuilder: (context, child, progress) {
        if (progress == null) return child;
        return SizedBox(
          height: 240,
          child: Center(
            child: CircularProgressIndicator(
              value: progress.expectedTotalBytes != null
                  ? progress.cumulativeBytesLoaded /
                      progress.expectedTotalBytes!
                  : null,
            ),
          ),
        );
      },
      errorBuilder: (context, error, stackTrace) {
        return Container(
          height: 220,
          color: Colors.grey.shade900,
          alignment: Alignment.center,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.broken_image_outlined,
                color: Colors.white54,
                size: 36,
              ),
              const SizedBox(height: 6),
              Text(
                'Page $pageNumber failed to load',
                style: const TextStyle(color: Colors.white54, fontSize: 12),
              ),
            ],
          ),
        );
      },
    );
  }
}
