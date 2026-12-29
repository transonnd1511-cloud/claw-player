import 'package:claw_media/shared/adaptive_ui/device_layout.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Focusable card container optimized for Android TV D-pad and keyboard
/// navigation, rendering a high-contrast primary focus ring and subtle scale
/// animation while supporting standard tap/long-press gestures.
class TvFocusCard extends StatefulWidget {
  const TvFocusCard({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.focusNode,
    this.autofocus = false,
    this.borderRadius = const BorderRadius.all(Radius.circular(10)),
    this.padding,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final FocusNode? focusNode;
  final bool autofocus;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry? padding;

  @override
  State<TvFocusCard> createState() => _TvFocusCardState();
}

class _TvFocusCardState extends State<TvFocusCard> {
  static const double _focusedScale = 1.04;
  static const double _defaultBorderWidth = 2.5;
  static const double _tvBorderWidth = 3.0;
  static const Duration _animationDuration = Duration(milliseconds: 140);

  static const Map<ShortcutActivator, Intent> _shortcuts = {
    SingleActivator(LogicalKeyboardKey.select): ActivateIntent(),
    SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
    SingleActivator(LogicalKeyboardKey.numpadEnter): ActivateIntent(),
    SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
  };

  late bool _isFocused;

  @override
  void initState() {
    super.initState();
    _isFocused = widget.focusNode?.hasFocus ?? false;
  }

  @override
  void didUpdateWidget(TvFocusCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.focusNode != oldWidget.focusNode) {
      _isFocused = widget.focusNode?.hasFocus ?? false;
    }
  }

  void _handleFocusChange(bool focused) {
    if (_isFocused != focused) {
      setState(() => _isFocused = focused);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final primaryColor = colorScheme.primary;
    final isTv = DeviceLayout.resolve(context) == DeviceLayoutMode.tv;
    final borderWidth = isTv ? _tvBorderWidth : _defaultBorderWidth;
    final cardPadding = widget.padding;

    return FocusableActionDetector(
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      onFocusChange: _handleFocusChange,
      shortcuts: _shortcuts,
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onTap?.call();
            return null;
          },
        ),
      },
      mouseCursor: widget.onTap != null
          ? SystemMouseCursors.click
          : MouseCursor.defer,
      child: AnimatedScale(
        scale: _isFocused ? _focusedScale : 1.0,
        duration: _animationDuration,
        curve: Curves.easeOutCubic,
        child: AnimatedContainer(
          duration: _animationDuration,
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            borderRadius: widget.borderRadius,
            color: _isFocused && isTv
                ? const Color(0xFF1E293B).withValues(alpha: 0.6)
                : null,
            border: Border.all(
              color: _isFocused ? primaryColor : Colors.transparent,
              width: borderWidth,
            ),
            boxShadow: _isFocused
                ? [
                    BoxShadow(
                      color: colorScheme.primary
                          .withValues(alpha: isTv ? 0.55 : 0.42),
                      blurRadius: 12,
                      spreadRadius: 1,
                    ),
                  ]
                : null,
          ),
          child: Material(
            type: MaterialType.transparency,
            borderRadius: widget.borderRadius,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              canRequestFocus: false,
              borderRadius: widget.borderRadius,
              onTap: widget.onTap,
              onLongPress: widget.onLongPress,
              child: cardPadding != null
                  ? Padding(padding: cardPadding, child: widget.child)
                  : widget.child,
            ),
          ),
        ),
      ),
    );
  }
}
