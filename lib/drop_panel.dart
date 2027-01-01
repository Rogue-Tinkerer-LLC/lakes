import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

/// Whether the phone is set to leave out motion. Android and iPhones each have
/// their own word for it.
bool isStill(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context) ||
    MediaQuery.reduceMotionOf(context);

/// Slides its [child] down from the top of its place, as tall as it needs, with
/// [more] under it. Scrolls them when there is less room. A tap beside it or a swipe up asks to
/// close it.
class DropPanel extends StatefulWidget {
  const DropPanel({
    super.key,
    required this.open,
    required this.onClose,
    required this.onHeight,
    required this.child,
    required this.more,
  });

  final bool open;
  final VoidCallback onClose;

  /// Gets the height it takes once out, or 0 once it is told to close.
  final ValueChanged<double> onHeight;
  final Widget child;

  /// Makes the panel no taller than [_share] of its place, which leaves the map
  /// room for the boat. The rest of it is there to scroll to.
  final Widget more;

  static const _share = 0.6;

  @override
  State<DropPanel> createState() => _DropPanelState();
}

class _DropPanelState extends State<DropPanel>
    with SingleTickerProviderStateMixin {
  late final AnimationController _slide = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 250),
    value: widget.open ? 1 : 0,
  );
  final _panel = GlobalKey();
  final _child = GlobalKey();

  /// Zero until it is laid out.
  double _childHeight = 0;

  @override
  void didUpdateWidget(DropPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.open != widget.open) _settle();
  }

  @override
  void dispose() {
    _slide.dispose();
    super.dispose();
  }

  void _settle() {
    final end = widget.open ? 1.0 : 0.0;
    if (isStill(context)) {
      _slide.value = end;
    } else {
      _slide.animateTo(end, curve: Curves.easeOut);
    }
  }

  void _onDrag(DragUpdateDetails details) => _slide.value +=
      details.primaryDelta! / _panel.currentContext!.size!.height;

  void _onDragEnd(DragEndDetails details) {
    final speed = details.primaryVelocity!;
    if (speed < -kMinFlingVelocity ||
        (speed < kMinFlingVelocity && _slide.value < 0.6)) {
      widget.onClose();
    }
    // Also when nothing changes: it may be closing already, and the drag has
    // stopped that.
    _settle();
  }

  void _reportHeight(Duration _) {
    if (!mounted) return;
    widget.onHeight(widget.open ? _panel.currentContext!.size!.height : 0);
    if (_child.currentContext?.size?.height case final height?
        when height != _childHeight) {
      setState(() => _childHeight = height);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Known only once it is laid out.
    WidgetsBinding.instance.addPostFrameCallback(_reportHeight);
    return AnimatedBuilder(
      animation: _slide,
      builder: (context, panel) => _slide.value == 0 && !widget.open
          ? const SizedBox.shrink()
          : ClipRect(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    excludeFromSemantics: true,
                    onTap: widget.onClose,
                  ),
                  Align(
                    alignment: Alignment.topCenter,
                    child: FractionalTranslation(
                      translation: Offset(0, _slide.value - 1),
                      child: panel,
                    ),
                  ),
                ],
              ),
            ),
      child: GestureDetector(
        key: _panel,
        // What fits does not scroll, which leaves the swipe to this.
        onVerticalDragUpdate: _onDrag,
        onVerticalDragEnd: _onDragEnd,
        excludeFromSemantics: true,
        child: Material(
          color: Theme.of(context).colorScheme.surface,
          shape: Border(
            bottom: BorderSide(color: Theme.of(context).colorScheme.onSurface),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Flexible(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: max(
                        _childHeight,
                        constraints.maxHeight * DropPanel._share,
                      ),
                    ),
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          KeyedSubtree(key: _child, child: widget.child),
                          widget.more,
                        ],
                      ),
                    ),
                  ),
                ),
                const _Handle(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Shows that the panel can be swiped away, and takes the swipe when the rest
/// of it scrolls.
class _Handle extends StatelessWidget {
  const _Handle();

  @override
  Widget build(BuildContext context) => Container(
    // For touches beside the bar.
    color: Colors.transparent,
    height: 24,
    alignment: Alignment.center,
    child: Container(
      width: 40,
      height: 4,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.onSurface,
        borderRadius: BorderRadius.circular(2),
      ),
    ),
  );
}
