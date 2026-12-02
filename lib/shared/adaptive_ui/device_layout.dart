import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Layout categories supported by the adaptive UI shell.
enum DeviceLayoutMode { mobile, desktop, tv }

/// Riverpod state provider allowing TV mode to be toggled or overridden cleanly.
final tvModeProvider = StateProvider<bool>((ref) => false);

/// Inherited scope that propagates whether TV mode is active down the tree.
class TvModeScope extends InheritedWidget {
  const TvModeScope({
    super.key,
    required this.isTv,
    required super.child,
  });

  final bool isTv;

  /// Returns the nearest [TvModeScope.isTv] value, or `null` when absent.
  static bool? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<TvModeScope>()?.isTv;
  }

  /// Returns the nearest [TvModeScope.isTv] value, defaulting to `false`.
  static bool of(BuildContext context) => maybeOf(context) ?? false;

  @override
  bool updateShouldNotify(TvModeScope oldWidget) => isTv != oldWidget.isTv;
}

/// Resolves and provides [TvModeScope] for its subtree, with optional async
/// platform detection or synchronous override for testing and toggling.
class TvModeDetector extends StatefulWidget {
  const TvModeDetector({
    super.key,
    required this.child,
    this.overrideIsTv,
    this.detectTv,
  });

  final Widget child;
  final bool? overrideIsTv;
  final Future<bool> Function()? detectTv;

  @override
  State<TvModeDetector> createState() => _TvModeDetectorState();
}

class _TvModeDetectorState extends State<TvModeDetector> {
  late bool _detectedIsTv;

  @override
  void initState() {
    super.initState();
    _detectedIsTv = widget.overrideIsTv ?? false;
    if (widget.overrideIsTv == null && widget.detectTv != null) {
      _runDetection();
    }
  }

  Future<void> _runDetection() async {
    try {
      final result = await widget.detectTv!.call();
      if (mounted && result != _detectedIsTv) {
        setState(() => _detectedIsTv = result);
      }
    } catch (_) {
      // Fall back to non-TV layout silently if platform detection fails.
    }
  }

  @override
  void didUpdateWidget(TvModeDetector oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.overrideIsTv != oldWidget.overrideIsTv) {
      _detectedIsTv = widget.overrideIsTv ?? false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.overrideIsTv ?? _detectedIsTv;
    return TvModeScope(
      isTv: active,
      child: widget.child,
    );
  }
}

/// Resolves the active [DeviceLayoutMode] for a given [BuildContext].
abstract final class DeviceLayout {
  static const double mobileBreakpoint = 600;

  /// Returns [DeviceLayoutMode.tv] when [isAndroidTvOverride] or an enclosing
  /// [TvModeScope] indicates TV mode, [DeviceLayoutMode.mobile] when viewport
  /// width is below [mobileBreakpoint], and [DeviceLayoutMode.desktop] otherwise.
  static DeviceLayoutMode resolve(
    BuildContext context, {
    bool isAndroidTvOverride = false,
  }) {
    if (isAndroidTvOverride || TvModeScope.of(context)) {
      return DeviceLayoutMode.tv;
    }
    final width = MediaQuery.sizeOf(context).width;
    if (width < mobileBreakpoint) {
      return DeviceLayoutMode.mobile;
    }
    return DeviceLayoutMode.desktop;
  }

  /// Returns recommended horizontal page padding for the active layout mode,
  /// accounting for TV overscan safe margins.
  static double horizontalPadding(BuildContext context) {
    return switch (resolve(context)) {
      DeviceLayoutMode.tv => 28.0,
      DeviceLayoutMode.desktop => 20.0,
      DeviceLayoutMode.mobile => 16.0,
    };
  }
}
