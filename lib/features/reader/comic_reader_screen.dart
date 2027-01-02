import 'dart:async';
import 'dart:io';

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
  rtl,
}

bool _isRemoteImageUrl(String url) {
  final lower = url.trim().toLowerCase();
  return lower.startsWith('http://') || lower.startsWith('https://');
}

ImageProvider<Object> _resolveComicImageProvider(
  ComicImage image,
  int cacheWidth,
) {
  final baseProvider = _isRemoteImageUrl(image.url)
      ? NetworkImage(
          image.url,
          headers: image.headers.isEmpty ? null : image.headers,
        ) as ImageProvider<Object>
      : FileImage(File(image.url)) as ImageProvider<Object>;
  return ResizeImage.resizeIfNeeded(cacheWidth, null, baseProvider);
}

void _toggleDoubleTapZoom(
  TransformationController controller,
  Offset localPosition,
) {
  if (controller.value.getMaxScaleOnAxis() > 1.05) {
    controller.value = Matrix4.identity();
    return;
  }
  const zoomScale = 2.2;
  final dx = -localPosition.dx * (zoomScale - 1);
  final dy = -localPosition.dy * (zoomScale - 1);
  controller.value = Matrix4.identity()
    ..translateByDouble(dx, dy, 0, 1)
    ..scaleByDouble(zoomScale, zoomScale, 1, 1);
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

class _ComicReaderScreenState extends ConsumerState<ComicReaderScreen>
    with WidgetsBindingObserver {
  static const double _keyboardScrollStep = 320;
  static const double _defaultPageAspectRatio = 0.72;

  late final AppDatabase _db;
  late final PluginRepository _pluginRepo;

  final GlobalKey _webtoonListKey = GlobalKey(debugLabel: 'comic-webtoon-list');
  final ScrollController _scrollController = ScrollController();
  final TransformationController _webtoonTransformController =
      TransformationController();
  PageController _pageController = PageController();

  final Map<String, ChapterContent> _chapterCache = {};
  final Set<String> _preloadingChapterIds = {};
  final Set<String> _preloadedImageUrls = {};
  final Map<String, double> _imageAspectRatios = {};
  final Map<int, BuildContext> _mountedPageContexts = {};

  late int _currentChapterIndex;
  late ChapterContent _currentContent;
  ComicReadMode _mode = ComicReadMode.webtoon;
  int _currentPageIndex = 0;
  bool _isZoomed = false;
  bool _isJumpingToPage = false;
  bool _didInitialWebtoonJump = false;
  bool _isLoadingChapter = false;
  bool _showChrome = true;
  bool _keepScreenOn = true;
  bool _volumeKeysEnabled = true;
  String? _chapterError;
  Offset? _webtoonTapDownPosition;
  Timer? _historySaveDebounce;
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
      if (!mounted) return;
      _preloadUpcomingPages(_currentPageIndex, count: 5);
      if (_mode == ComicReadMode.webtoon &&
          _currentPageIndex > 0 &&
          !_didInitialWebtoonJump) {
        _didInitialWebtoonJump = true;
        _scrollWebtoonToPage(_currentPageIndex);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _historySaveDebounce?.cancel();
      unawaited(_saveHistory());
    }
  }

  void _scheduleHistorySave() {
    _historySaveDebounce?.cancel();
    _historySaveDebounce = Timer(const Duration(milliseconds: 600), () {
      if (!mounted) return;
      unawaited(_saveHistory());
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
    final savedModeName = await prefs.readStringSetting(
      AppPreferences.keyComicReadMode,
    );
    final savedMode = ComicReadMode.values.where(
      (m) => m.name == savedModeName,
    );
    if (!mounted) return;
    setState(() {
      _keepScreenOn = keepOn;
      _volumeKeysEnabled = volumeKeys;
      if (savedMode.isNotEmpty) {
        _mode = savedMode.first;
        if (_mode != ComicReadMode.webtoon) {
          final initialPage = _currentContent.images.isEmpty
              ? 0
              : _currentPageIndex.clamp(0, _currentContent.images.length - 1);
          _pageController.dispose();
          _pageController = PageController(initialPage: initialPage);
        } else if (_currentPageIndex > 0 && !_didInitialWebtoonJump) {
          _didInitialWebtoonJump = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _mode == ComicReadMode.webtoon) {
              _scrollWebtoonToPage(_currentPageIndex);
            }
          });
        }
      }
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
        _webtoonTransformController.value.getMaxScaleOnAxis() > 1.04;
    if (_isZoomed != zoomed && mounted) {
      setState(() => _isZoomed = zoomed);
    }
  }

  void _handleWebtoonInteractionEnd(ScaleEndDetails _) {
    if (_webtoonTransformController.value.getMaxScaleOnAxis() < 1.08 &&
        !_webtoonTransformController.value.isIdentity()) {
      _webtoonTransformController.value = Matrix4.identity();
    }
  }

  void _registerMountedPage(int index, BuildContext pageContext) {
    _mountedPageContexts[index] = pageContext;
  }

  void _unregisterMountedPage(int index, BuildContext pageContext) {
    if (_mountedPageContexts[index] == pageContext) {
      _mountedPageContexts.remove(index);
    }
  }

  double? _computeExactOffsetForMountedPage(int pageIndex) {
    if (!_scrollController.hasClients) return null;
    final pageCtx = _mountedPageContexts[pageIndex];
    final viewportCtx = _webtoonListKey.currentContext;
    if (pageCtx == null || viewportCtx == null) return null;
    final pageObj = pageCtx.findRenderObject();
    final viewportObj = viewportCtx.findRenderObject();
    if (pageObj is! RenderBox ||
        viewportObj is! RenderBox ||
        !pageObj.attached ||
        !viewportObj.attached ||
        !pageObj.hasSize ||
        !viewportObj.hasSize) {
      return null;
    }
    final dyInViewport =
        pageObj.localToGlobal(Offset.zero, ancestor: viewportObj).dy;
    return _scrollController.offset + dyInViewport;
  }

  int? _resolveVisibleWebtoonPage(ScrollPosition position, int count) {
    if (position.pixels <= 4.0) return 0;
    if (position.maxScrollExtent > 0 &&
        position.pixels >= position.maxScrollExtent - 16.0) {
      return count - 1;
    }

    final viewportCtx = _webtoonListKey.currentContext;
    final viewportObj = viewportCtx?.findRenderObject();
    if (viewportObj is! RenderBox ||
        !viewportObj.attached ||
        !viewportObj.hasSize) {
      return null;
    }

    final viewportHeight = viewportObj.size.height;
    if (viewportHeight <= 0) return null;
    final anchorY = viewportHeight * 0.35;

    int? exactHit;
    int? closestVisible;
    var closestDistance = double.infinity;

    for (final entry in _mountedPageContexts.entries) {
      final idx = entry.key;
      if (idx < 0 || idx >= count) continue;
      final ro = entry.value.findRenderObject();
      if (ro is! RenderBox || !ro.attached || !ro.hasSize) continue;
      final top = ro.localToGlobal(Offset.zero, ancestor: viewportObj).dy;
      final bottom = top + ro.size.height;
      if (bottom <= 0 || top >= viewportHeight) continue;

      if (top <= anchorY && bottom >= anchorY) {
        exactHit = idx;
        break;
      }
      final dist = top > anchorY ? (top - anchorY) : (anchorY - bottom);
      if (dist < closestDistance) {
        closestDistance = dist;
        closestVisible = idx;
      }
    }

    return exactHit ?? closestVisible;
  }

  void _onWebtoonScroll() {
    if (_mode != ComicReadMode.webtoon ||
        !_scrollController.hasClients ||
        _isJumpingToPage) {
      return;
    }
    final position = _scrollController.position;
    final count = _currentContent.images.length;
    if (count > 1) {
      final resolvedPage = _resolveVisibleWebtoonPage(position, count);
      if (resolvedPage != null && resolvedPage != _currentPageIndex && mounted) {
        setState(() => _currentPageIndex = resolvedPage);
        _preloadUpcomingPages(resolvedPage, count: 5);
        _scheduleHistorySave();
      }
    }
    if (_currentPageIndex >= count - 3 ||
        (position.maxScrollExtent > 0 &&
            position.pixels >= position.maxScrollExtent * 0.78)) {
      unawaited(_preloadNextChapter());
    }
  }

  void _recordImageAspectRatio(String url, double ratio) {
    if (url.isEmpty || ratio <= 0 || !ratio.isFinite) return;
    final clamped = ratio.clamp(0.12, 5.0);
    final prev = _imageAspectRatios[url];
    if (prev != null && (prev - clamped).abs() < 0.005) return;
    _imageAspectRatios[url] = clamped;
  }

  void _preloadUpcomingPages(int fromIndex, {int count = 5}) {
    if (!mounted) return;
    final images = _currentContent.images;
    if (images.isEmpty) return;

    final screenWidth = MediaQuery.sizeOf(context).width;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cacheWidth = (screenWidth * dpr).round().clamp(480, 1440);

    final start = fromIndex.clamp(0, images.length);
    final end = (fromIndex + count + 1).clamp(0, images.length);
    for (var i = start; i < end; i++) {
      final img = images[i];
      if (img.url.trim().isEmpty || !_preloadedImageUrls.add(img.url)) {
        continue;
      }
      final provider = _resolveComicImageProvider(img, cacheWidth);
      final stream = provider.resolve(createLocalImageConfiguration(context));
      late final ImageStreamListener ratioListener;
      ratioListener = ImageStreamListener(
        (info, _) {
          final w = info.image.width;
          final h = info.image.height;
          if (w > 0 && h > 0) {
            _recordImageAspectRatio(img.url, w / h);
          }
          stream.removeListener(ratioListener);
        },
        onError: (_, _) {
          _preloadedImageUrls.remove(img.url);
          stream.removeListener(ratioListener);
        },
      );
      stream.addListener(ratioListener);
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
      final offlineContent = await ref
          .read(offlineDownloadServiceProvider)
          .readOfflineComicChapter(widget.pluginId, widget.itemId, target.id);
      final content = offlineContent ??
          await _pluginRepo.getChapter(widget.pluginId, target.id);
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
    _historySaveDebounce?.cancel();
    _webtoonTransformController.value = Matrix4.identity();
    _isJumpingToPage = true;
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
    if (_pageController.hasClients) {
      _pageController.jumpToPage(0);
    }
    _mountedPageContexts.clear();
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
      _isJumpingToPage = false;
      if (mounted) {
        _preloadUpcomingPages(0, count: 5);
      }
    });
  }

  void _switchMode(ComicReadMode nextMode) {
    if (_mode == nextMode) return;
    final preservedPage = _currentContent.images.isEmpty
        ? 0
        : _currentPageIndex.clamp(0, _currentContent.images.length - 1);
    _webtoonTransformController.value = Matrix4.identity();
    if (nextMode != ComicReadMode.webtoon) {
      _pageController.dispose();
      _pageController = PageController(initialPage: preservedPage);
    }
    setState(() {
      _mode = nextMode;
      _currentPageIndex = preservedPage;
      _isZoomed = false;
    });
    if (nextMode == ComicReadMode.webtoon && preservedPage > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _mode == ComicReadMode.webtoon) {
          _scrollWebtoonToPage(preservedPage);
        }
      });
    }
    unawaited(
      ref
          .read(appPreferencesProvider)
          .writeStringSetting(AppPreferences.keyComicReadMode, nextMode.name),
    );
  }

  void _scrollWebtoonToPage(int targetIndex) {
    final images = _currentContent.images;
    if (images.isEmpty || !_scrollController.hasClients) return;
    final clamped = targetIndex.clamp(0, images.length - 1);
    _isJumpingToPage = true;

    if (clamped == 0) {
      _scrollController.jumpTo(0);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _isJumpingToPage = false;
      });
      return;
    }

    final exactMounted = _computeExactOffsetForMountedPage(clamped);
    if (exactMounted != null) {
      final maxExt = _scrollController.position.maxScrollExtent;
      _scrollController.jumpTo(exactMounted.clamp(0.0, maxExt));
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _isJumpingToPage = false;
      });
      return;
    }

    final viewportWidth = MediaQuery.maybeSizeOf(context)?.width ?? 400.0;
    var cumulativeOffset = 0.0;
    for (var i = 0; i < clamped; i++) {
      final ratio =
          (_imageAspectRatios[images[i].url] ?? _defaultPageAspectRatio)
              .clamp(0.12, 5.0);
      cumulativeOffset += viewportWidth / ratio;
    }

    final maxExt = _scrollController.position.maxScrollExtent;
    final initialTarget =
        maxExt > 0 ? cumulativeOffset.clamp(0.0, maxExt) : cumulativeOffset;
    _scrollController.jumpTo(initialTarget);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          _mode != ComicReadMode.webtoon ||
          !_scrollController.hasClients) {
        _isJumpingToPage = false;
        return;
      }
      final refined = _computeExactOffsetForMountedPage(clamped);
      if (refined != null) {
        final updatedMax = _scrollController.position.maxScrollExtent;
        final targetOffset = refined.clamp(0.0, updatedMax);
        if ((_scrollController.offset - targetOffset).abs() > 2.0) {
          _scrollController.jumpTo(targetOffset);
        }
      }
      _isJumpingToPage = false;
    });
  }

  void _jumpToPage(int targetIndex) {
    final images = _currentContent.images;
    if (images.isEmpty) return;
    final clamped = targetIndex.clamp(0, images.length - 1);
    setState(() => _currentPageIndex = clamped);
    _preloadUpcomingPages(clamped, count: 5);
    _scheduleHistorySave();
    if (_mode == ComicReadMode.webtoon) {
      _scrollWebtoonToPage(clamped);
    } else if (_pageController.hasClients) {
      _pageController.jumpToPage(clamped);
    }
  }

  Future<void> _downloadCurrentChapter() async {
    final chapter = _currentChapter;
    if (chapter == null) return;
    final downloader = ref.read(offlineDownloadServiceProvider);
    if (downloader.isDownloading(widget.pluginId, widget.itemId, chapter.id)) {
      downloader.cancelDownload(widget.pluginId, widget.itemId, chapter.id);
      return;
    }
    final existing =
        downloader.getDownloadedEpisode(widget.pluginId, widget.itemId, chapter.id);
    if (existing != null) {
      await downloader.deleteDownload(widget.pluginId, widget.itemId, chapter.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Đã xóa bản tải ngoại tuyến ${chapter.name}')),
      );
      return;
    }
    try {
      await downloader.downloadComicChapter(
        pluginId: widget.pluginId,
        itemId: widget.itemId,
        title: widget.itemTitle,
        chapterId: chapter.id,
        chapterName: chapter.name,
        posterUrl: widget.posterUrl,
        directContent: _currentContent,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Đã tải xong ${chapter.name} để đọc ngoại tuyến')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Tải thất bại: $e')),
      );
    }
  }

  void _handleReaderTapUp(TapUpDetails details) {
    if (_isZoomed || _isLoadingChapter || _chapterError != null) {
      return;
    }
    final width = MediaQuery.sizeOf(context).width;
    if (width <= 0) return;
    final dx = details.localPosition.dx;
    if (dx < width * 0.28) {
      if (_mode == ComicReadMode.webtoon) {
        _scrollVertical(-_keyboardScrollStep);
      } else if (_mode == ComicReadMode.rtl) {
        _handleNextStep();
      } else {
        _handlePrevStep();
      }
    } else if (dx > width * 0.72) {
      if (_mode == ComicReadMode.webtoon) {
        _scrollVertical(_keyboardScrollStep);
      } else if (_mode == ComicReadMode.rtl) {
        _handlePrevStep();
      } else {
        _handleNextStep();
      }
    } else {
      setState(() => _showChrome = !_showChrome);
    }
  }

  void _handleNextStep() {
    if (_mode != ComicReadMode.webtoon) {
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
    if (_mode != ComicReadMode.webtoon) {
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
    WidgetsBinding.instance.removeObserver(this);
    _historySaveDebounce?.cancel();
    _scrollController.removeListener(_onWebtoonScroll);
    _scrollController.dispose();
    _webtoonTransformController.removeListener(_onWebtoonTransformChanged);
    _webtoonTransformController.dispose();
    _pageController.dispose();
    unawaited(DeviceControl.setKeepScreenOn(false));
    if (!_hasSavedOnExit) {
      _hasSavedOnExit = true;
      unawaited(_saveHistory());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final currentChapter = _currentChapter;
    final images = _currentContent.images;
    final titleText = currentChapter != null
        ? '${widget.itemTitle} • ${currentChapter.name}'
        : widget.itemTitle;

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && !_hasSavedOnExit) {
          _hasSavedOnExit = true;
          _historySaveDebounce?.cancel();
          unawaited(_saveHistory(invalidateProvider: true));
        }
      },
      child: Shortcuts(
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
                      if (currentChapter != null)
                        Consumer(
                          builder: (context, ref, _) {
                            final downloader =
                                ref.watch(offlineDownloadServiceProvider);
                            final isDownloading = downloader.isDownloading(
                              widget.pluginId,
                              widget.itemId,
                              currentChapter.id,
                            );
                            final isDownloaded = downloader.getDownloadedEpisode(
                                  widget.pluginId,
                                  widget.itemId,
                                  currentChapter.id,
                                ) !=
                                null;
                            return IconButton(
                              key: const Key('comic-download-chapter-button'),
                              tooltip: isDownloading
                                  ? 'Hủy tải chương'
                                  : isDownloaded
                                      ? 'Đã tải ngoại tuyến (chạm để xóa)'
                                      : 'Tải chương đọc ngoại tuyến',
                              onPressed: _downloadCurrentChapter,
                              icon: isDownloading
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : Icon(
                                      isDownloaded
                                          ? Icons.download_done_rounded
                                          : Icons.download_outlined,
                                    ),
                            );
                          },
                        ),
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
                                ButtonSegment<ComicReadMode>(
                                  value: ComicReadMode.rtl,
                                  icon: Icon(Icons.menu_book_outlined, size: 16),
                                  label: Text('RTL'),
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
                                'Page ${_currentPageIndex + 1}/${images.length}',
                                style: Theme.of(context).textTheme.labelMedium,
                              ),
                          ],
                        ),
                      ),
                    ),
                  )
                : null,
            body: Stack(
              fit: StackFit.expand,
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onDoubleTapDown: _mode == ComicReadMode.webtoon
                      ? (details) {
                          _webtoonTapDownPosition = details.localPosition;
                        }
                      : null,
                  onDoubleTap: _mode == ComicReadMode.webtoon
                      ? () {
                          final pos = _webtoonTapDownPosition ?? Offset.zero;
                          _toggleDoubleTapZoom(_webtoonTransformController, pos);
                        }
                      : null,
                  onTapUp:
                      _mode == ComicReadMode.webtoon ? _handleReaderTapUp : null,
                  child: _buildReaderBody(context, images, currentChapter),
                ),
                if (!_showChrome && images.isNotEmpty && currentChapter != null)
                  Positioned(
                    right: 12,
                    bottom: 12,
                    child: IgnorePointer(
                      child: Container(
                        key: const Key('comic-mini-status'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.65),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.white24),
                        ),
                        child: Text(
                          '${currentChapter.name} • ${_currentPageIndex + 1}/${images.length}',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            bottomNavigationBar: _showChrome
                ? BottomAppBar(
                    height: images.length > 1 ? 92 : 60,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (images.length > 1)
                          SizedBox(
                            height: 28,
                            child: Row(
                              children: [
                                Expanded(
                                  child: SliderTheme(
                                    data: SliderTheme.of(context).copyWith(
                                      trackHeight: 3,
                                      thumbShape: const RoundSliderThumbShape(
                                        enabledThumbRadius: 6,
                                      ),
                                      overlayShape:
                                          const RoundSliderOverlayShape(
                                        overlayRadius: 12,
                                      ),
                                    ),
                                    child: Slider(
                                      key: const Key('comic-page-scrubber'),
                                      value: (_currentPageIndex + 1)
                                          .clamp(1, images.length)
                                          .toDouble(),
                                      min: 1,
                                      max: images.length.toDouble(),
                                      divisions: images.length - 1,
                                      onChanged: (value) =>
                                          _jumpToPage(value.round() - 1),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  '${_currentPageIndex + 1}/${images.length}',
                                  style: Theme.of(context).textTheme.labelSmall,
                                ),
                              ],
                            ),
                          ),
                        Row(
                          children: [
                            TextButton.icon(
                              key: const Key('comic-prev-chapter'),
                              onPressed:
                                  _hasPreviousChapter && !_isLoadingChapter
                                      ? () => _goToChapter(
                                            _currentChapterIndex - 1,
                                          )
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

  Widget _buildReaderBody(
    BuildContext context,
    List<ComicImage> images,
    Chapter? currentChapter,
  ) {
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
      return SizedBox.expand(
        key: _webtoonListKey,
        child: InteractiveViewer(
          transformationController: _webtoonTransformController,
          minScale: 1.0,
          maxScale: 4.0,
          panEnabled: _isZoomed,
          onInteractionEnd: _handleWebtoonInteractionEnd,
          child: ListView.builder(
            controller: _scrollController,
            scrollCacheExtent: const ScrollCacheExtent.pixels(1800),
            physics: _isZoomed
                ? const NeverScrollableScrollPhysics()
                : const AlwaysScrollableScrollPhysics(),
            itemCount: images.length + 1,
            itemBuilder: (context, index) {
              if (index == images.length) {
                return _buildWebtoonChapterFooter(context, currentChapter);
              }
              final img = images[index];
              return _WebtoonPageMountTracker(
                pageIndex: index,
                onMounted: _registerMountedPage,
                onUnmounted: _unregisterMountedPage,
                child: _ComicPageImage(
                  image: img,
                  pageNumber: index + 1,
                  fit: BoxFit.fitWidth,
                  knownAspectRatio: _imageAspectRatios[img.url],
                  onAspectRatioResolved: (ratio) =>
                      _recordImageAspectRatio(img.url, ratio),
                ),
              );
            },
          ),
        ),
      );
    }

    return PageView.builder(
      controller: _pageController,
      reverse: _mode == ComicReadMode.rtl,
      physics: _isZoomed
          ? const NeverScrollableScrollPhysics()
          : const PageScrollPhysics(),
      itemCount: images.length,
      onPageChanged: (index) {
        setState(() => _currentPageIndex = index);
        _preloadUpcomingPages(index, count: 5);
        _scheduleHistorySave();
        if (index >= images.length - 2) {
          unawaited(_preloadNextChapter());
        }
      },
      itemBuilder: (context, index) {
        final img = images[index];
        return _ZoomableComicPage(
          image: img,
          pageNumber: index + 1,
          knownAspectRatio: _imageAspectRatios[img.url],
          onAspectRatioResolved: (ratio) =>
              _recordImageAspectRatio(img.url, ratio),
          onTapUp: _handleReaderTapUp,
          onZoomChanged: (zoomed) {
            if (_isZoomed != zoomed && mounted) {
              setState(() => _isZoomed = zoomed);
            }
          },
        );
      },
    );
  }

  Widget _buildWebtoonChapterFooter(
    BuildContext context,
    Chapter? currentChapter,
  ) {
    final nextChapter = _hasNextChapter
        ? widget.chapters[_currentChapterIndex + 1]
        : null;
    return Container(
      key: const Key('comic-webtoon-chapter-footer'),
      margin: const EdgeInsets.fromLTRB(16, 20, 16, 36),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.grey.shade900,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            currentChapter != null
                ? 'Đã hết ${currentChapter.name}'
                : 'Đã hết chương',
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              if (_hasPreviousChapter)
                OutlinedButton.icon(
                  onPressed: _isLoadingChapter
                      ? null
                      : () => _goToChapter(_currentChapterIndex - 1),
                  icon: const Icon(Icons.chevron_left, size: 18),
                  label: const Text('Chương trước'),
                ),
              if (nextChapter != null)
                FilledButton.icon(
                  key: const Key('comic-footer-next-chapter-button'),
                  onPressed: _isLoadingChapter
                      ? null
                      : () => _goToChapter(_currentChapterIndex + 1),
                  icon: const Icon(Icons.chevron_right, size: 18),
                  label: Text('Đọc tiếp: ${nextChapter.name}'),
                )
              else
                const Text(
                  'Đã đến chương mới nhất',
                  style: TextStyle(color: Colors.white54, fontSize: 12),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _WebtoonPageMountTracker extends StatefulWidget {
  const _WebtoonPageMountTracker({
    required this.pageIndex,
    required this.onMounted,
    required this.onUnmounted,
    required this.child,
  });

  final int pageIndex;
  final void Function(int index, BuildContext context) onMounted;
  final void Function(int index, BuildContext context) onUnmounted;
  final Widget child;

  @override
  State<_WebtoonPageMountTracker> createState() =>
      _WebtoonPageMountTrackerState();
}

class _WebtoonPageMountTrackerState extends State<_WebtoonPageMountTracker> {
  @override
  void initState() {
    super.initState();
    widget.onMounted(widget.pageIndex, context);
  }

  @override
  void activate() {
    super.activate();
    widget.onMounted(widget.pageIndex, context);
  }

  @override
  void didUpdateWidget(covariant _WebtoonPageMountTracker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pageIndex != widget.pageIndex) {
      oldWidget.onUnmounted(oldWidget.pageIndex, context);
      widget.onMounted(widget.pageIndex, context);
    }
  }

  @override
  void deactivate() {
    widget.onUnmounted(widget.pageIndex, context);
    super.deactivate();
  }

  @override
  void dispose() {
    widget.onUnmounted(widget.pageIndex, context);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _ZoomableComicPage extends StatefulWidget {
  const _ZoomableComicPage({
    required this.image,
    required this.pageNumber,
    required this.onTapUp,
    required this.onZoomChanged,
    this.knownAspectRatio,
    this.onAspectRatioResolved,
  });

  final ComicImage image;
  final int pageNumber;
  final GestureTapUpCallback onTapUp;
  final ValueChanged<bool> onZoomChanged;
  final double? knownAspectRatio;
  final ValueChanged<double>? onAspectRatioResolved;

  @override
  State<_ZoomableComicPage> createState() => _ZoomableComicPageState();
}

class _ZoomableComicPageState extends State<_ZoomableComicPage> {
  final TransformationController _controller = TransformationController();
  bool _zoomed = false;
  Offset? _doubleTapPosition;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_handleChange);
  }

  void _handleChange() {
    final zoomed = _controller.value.getMaxScaleOnAxis() > 1.04;
    if (_zoomed != zoomed) {
      setState(() => _zoomed = zoomed);
      widget.onZoomChanged(zoomed);
    }
  }

  void _handleInteractionEnd(ScaleEndDetails _) {
    if (_controller.value.getMaxScaleOnAxis() < 1.08 &&
        !_controller.value.isIdentity()) {
      _controller.value = Matrix4.identity();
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
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTapUp: _zoomed ? null : widget.onTapUp,
      onDoubleTapDown: (details) => _doubleTapPosition = details.localPosition,
      onDoubleTap: () => _toggleDoubleTapZoom(
        _controller,
        _doubleTapPosition ?? Offset.zero,
      ),
      child: InteractiveViewer(
        transformationController: _controller,
        minScale: 1.0,
        maxScale: 4.0,
        panEnabled: _zoomed,
        onInteractionEnd: _handleInteractionEnd,
        child: Center(
          child: _ComicPageImage(
            image: widget.image,
            pageNumber: widget.pageNumber,
            fit: BoxFit.contain,
            knownAspectRatio: widget.knownAspectRatio,
            onAspectRatioResolved: widget.onAspectRatioResolved,
          ),
        ),
      ),
    );
  }
}

class _ComicPageImage extends StatefulWidget {
  const _ComicPageImage({
    required this.image,
    required this.pageNumber,
    required this.fit,
    this.knownAspectRatio,
    this.onAspectRatioResolved,
  });

  final ComicImage image;
  final int pageNumber;
  final BoxFit fit;
  final double? knownAspectRatio;
  final ValueChanged<double>? onAspectRatioResolved;

  @override
  State<_ComicPageImage> createState() => _ComicPageImageState();
}

class _ComicPageImageState extends State<_ComicPageImage> {
  int _retryToken = 0;
  double? _localAspectRatio;
  ImageStream? _imageStream;
  ImageStreamListener? _streamListener;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _listenForDimensions();
  }

  @override
  void didUpdateWidget(covariant _ComicPageImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.image.url != widget.image.url) {
      _localAspectRatio = null;
      _listenForDimensions();
    }
  }

  void _detachStreamListener() {
    if (_imageStream != null && _streamListener != null) {
      _imageStream!.removeListener(_streamListener!);
    }
    _imageStream = null;
    _streamListener = null;
  }

  void _listenForDimensions() {
    _detachStreamListener();
    if (widget.image.url.trim().isEmpty) return;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cacheWidth = (screenWidth * dpr).round().clamp(480, 1440);
    final provider = _resolveComicImageProvider(widget.image, cacheWidth);
    final stream = provider.resolve(createLocalImageConfiguration(context));
    final listener = ImageStreamListener(
      (info, _) {
        final w = info.image.width;
        final h = info.image.height;
        if (w > 0 && h > 0) {
          final ratio = (w / h).clamp(0.12, 5.0);
          widget.onAspectRatioResolved?.call(ratio);
          if (mounted && _localAspectRatio == null) {
            setState(() => _localAspectRatio = ratio);
          }
        }
      },
      onError: (_, _) {
        // Handled by Image.errorBuilder.
      },
    );
    _imageStream = stream;
    _streamListener = listener;
    stream.addListener(listener);
  }

  @override
  void dispose() {
    _detachStreamListener();
    super.dispose();
  }

  void _retryLoad(int cacheWidth) {
    final provider = _resolveComicImageProvider(widget.image, cacheWidth);
    PaintingBinding.instance.imageCache.evict(provider);
    setState(() => _retryToken++);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _listenForDimensions();
    });
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cacheWidth = (screenWidth * dpr).round().clamp(480, 1440);
    final provider = _resolveComicImageProvider(widget.image, cacheWidth);
    final knownRatio = widget.knownAspectRatio ?? _localAspectRatio;

    return Image(
      key: ValueKey('${widget.image.url}::$_retryToken'),
      image: provider,
      fit: widget.fit,
      gaplessPlayback: true,
      filterQuality: FilterQuality.medium,
      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
        if (wasSynchronouslyLoaded || frame != null) {
          return child;
        }
        if (widget.fit == BoxFit.fitWidth && knownRatio != null) {
          return AspectRatio(
            aspectRatio: knownRatio.clamp(0.12, 5.0),
            child: Container(
              color: const Color(0xFF12141A),
              alignment: Alignment.center,
              child: Text(
                'Trang ${widget.pageNumber}',
                style: const TextStyle(
                  color: Colors.white24,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          );
        }
        return Container(
          height: 240,
          color: const Color(0xFF12141A),
          alignment: Alignment.center,
          child: Text(
            'Trang ${widget.pageNumber}',
            style: const TextStyle(
              color: Colors.white30,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        );
      },
      loadingBuilder: (context, child, progress) {
        if (progress == null || progress.expectedTotalBytes == null) {
          return child;
        }
        final fraction =
            (progress.cumulativeBytesLoaded / progress.expectedTotalBytes!)
                .clamp(0.0, 1.0);
        return Stack(
          alignment: Alignment.bottomCenter,
          children: [
            child,
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: LinearProgressIndicator(
                value: fraction,
                minHeight: 2,
                backgroundColor: Colors.transparent,
              ),
            ),
          ],
        );
      },
      errorBuilder: (context, error, stackTrace) {
        return InkWell(
          key: Key('comic-page-retry-${widget.pageNumber}'),
          onTap: () => _retryLoad(cacheWidth),
          child: Container(
            height: 220,
            color: Colors.grey.shade900,
            alignment: Alignment.center,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.refresh_rounded,
                  color: Colors.white70,
                  size: 36,
                ),
                const SizedBox(height: 6),
                Text(
                  'Trang ${widget.pageNumber} tải lỗi • Chạm để tải lại',
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
