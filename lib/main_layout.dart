import 'dart:math';

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// The [rows], the [caution], and the [map], from the top down to the end of
/// the screen, where all of it fits.
///
/// Else it scrolls, but for the [caution]. That stays at the end of the screen,
/// over the rest, and the end of the map can be scrolled clear of it.
class MainLayout extends StatelessWidget {
  const MainLayout({
    super.key,
    required this.keyboard,
    required this.minMapHeight,
    required this.rows,
    required this.caution,
    required this.map,
  });

  /// The height that the keyboard takes. It scrolls the map away, rather than
  /// make it smaller, as each step of it would paint the map again.
  final double keyboard;

  /// What the map gets when the rows leave less.
  final double minMapHeight;
  final Widget rows;
  final Widget caution;
  final Widget map;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => ScrollConfiguration(
      // Android's stretch at either end would take the caution with it.
      behavior: ScrollConfiguration.of(context).copyWith(overscroll: false),
      child: SingleChildScrollView(
        child: _Content(
          viewHeight: constraints.maxHeight,
          keyboard: keyboard,
          minMapHeight: minMapHeight,
          // The caution is last, so that it is over the others.
          children: [
            rows,
            map,
            ColoredBox(
              color: Theme.of(context).scaffoldBackgroundColor,
              child: caution,
            ),
          ],
        ),
      ),
    ),
  );
}

class _Content extends MultiChildRenderObjectWidget {
  const _Content({
    required this.viewHeight,
    required this.keyboard,
    required this.minMapHeight,
    required super.children,
  });

  final double viewHeight;
  final double keyboard;
  final double minMapHeight;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderContent(
    viewHeight,
    keyboard,
    minMapHeight,
    Scrollable.of(context).position,
  );

  @override
  void updateRenderObject(BuildContext context, _RenderContent renderObject) =>
      renderObject.update(
        viewHeight,
        keyboard,
        minMapHeight,
        Scrollable.of(context).position,
      );
}

class _ParentData extends ContainerBoxParentData<RenderBox> {}

/// Whether the caution is pinned is known only once the rows have their height,
/// and where it then goes only once the scrolling is done. So this is not left
/// to widgets, which would be a frame late.
class _RenderContent extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _ParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _ParentData> {
  _RenderContent(
    this._viewHeight,
    this._keyboard,
    this._minMapHeight,
    this._position,
  );

  double _viewHeight;
  double _keyboard;
  double _minMapHeight;
  ScrollPosition _position;
  bool _pinned = false;

  RenderBox get _rows => firstChild!;
  RenderBox get _map => childAfter(_rows)!;
  RenderBox get _caution => lastChild!;

  void update(
    double viewHeight,
    double keyboard,
    double minMapHeight,
    ScrollPosition position,
  ) {
    _position = position;
    if (viewHeight == _viewHeight &&
        keyboard == _keyboard &&
        minMapHeight == _minMapHeight) {
      return;
    }
    _viewHeight = viewHeight;
    _keyboard = keyboard;
    _minMapHeight = minMapHeight;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _ParentData) child.parentData = _ParentData();
  }

  static void _place(RenderBox child, double top) =>
      (child.parentData! as _ParentData).offset = Offset(0, top);

  @override
  void performLayout() {
    final width = BoxConstraints.tightFor(width: constraints.maxWidth);
    _rows.layout(width, parentUsesSize: true);
    _caution.layout(width, parentUsesSize: true);
    final above = _rows.size.height + _caution.size.height;
    final room = _viewHeight + _keyboard - above;
    final mapHeight = max(room, _minMapHeight);
    _map.layout(width.tighten(height: mapHeight));
    _pinned = _keyboard > 0 || mapHeight > room;
    _place(_rows, 0);
    _place(_map, _pinned ? _rows.size.height : above);
    size = Size(
      constraints.maxWidth,
      // Not the sum, which can be a hair more than all of the room.
      _pinned ? above + mapHeight : _viewHeight,
    );
    _placeCaution();
  }

  void _placeCaution() => _place(
    _caution,
    _pinned
        ? _position.pixels + _viewHeight - _caution.size.height
        : _rows.size.height,
  );

  @override
  void paint(PaintingContext context, Offset offset) {
    // It has scrolled since the layout.
    _placeCaution();
    // Over the others only when it has to be. Its background would else blend
    // into the first row of the map's pixels.
    for (final child
        in _pinned ? [_rows, _map, _caution] : [_caution, _rows, _map]) {
      context.paintChild(
        child,
        offset + (child.parentData! as _ParentData).offset,
      );
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  /// Brings up what is asked for, such as the field that has the focus, far
  /// enough that the caution is not over it.
  @override
  void showOnScreen({
    RenderObject? descendant,
    Rect? rect,
    Duration duration = Duration.zero,
    Curve curve = Curves.ease,
  }) {
    if (!_pinned || descendant == null) {
      super.showOnScreen(
        descendant: descendant,
        rect: rect,
        duration: duration,
        curve: curve,
      );
      return;
    }
    RenderObject? child = descendant;
    while (child != null && child.parent != this) {
      child = child.parent;
    }
    // Always in view.
    if (child == _caution) return;
    final shown = MatrixUtils.transformRect(
      descendant.getTransformTo(this),
      rect ?? descendant.paintBounds,
    );
    super.showOnScreen(
      rect: shown.expandToInclude(shown.shift(Offset(0, _caution.size.height))),
      duration: duration,
      curve: curve,
    );
  }
}
