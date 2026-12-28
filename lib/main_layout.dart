import 'dart:math';

import 'package:material_ui/material_ui.dart';

/// The [map] down to the [caution] at the end of the screen, with the [panel]
/// over it. The [caution] gets its height before the others, so it is always
/// whole.
class MainLayout extends StatelessWidget {
  const MainLayout({
    super.key,
    required this.keyboard,
    required this.map,
    required this.panel,
    required this.caution,
  });

  /// The height that the keyboard takes. The [caution] goes above it. The [map]
  /// keeps its size, as each step of the keyboard would paint it again.
  final double keyboard;
  final Widget map;
  final Widget panel;
  final Widget caution;

  @override
  Widget build(BuildContext context) => CustomMultiChildLayout(
    delegate: _Layout(keyboard),
    children: [
      LayoutId(id: _Part.map, child: map),
      LayoutId(id: _Part.panel, child: panel),
      LayoutId(
        id: _Part.caution,
        child: ColoredBox(
          color: Theme.of(context).scaffoldBackgroundColor,
          child: caution,
        ),
      ),
    ],
  );
}

enum _Part { map, panel, caution }

class _Layout extends MultiChildLayoutDelegate {
  _Layout(this.keyboard);

  final double keyboard;

  @override
  void performLayout(Size size) {
    final caution = layoutChild(
      _Part.caution,
      BoxConstraints(
        minWidth: size.width,
        maxWidth: size.width,
        maxHeight: size.height,
      ),
    ).height;
    final room = size.height - caution;
    final top = max(0.0, room - keyboard);
    layoutChild(_Part.map, BoxConstraints.tight(Size(size.width, room)));
    layoutChild(_Part.panel, BoxConstraints.tight(Size(size.width, top)));
    positionChild(_Part.map, Offset.zero);
    positionChild(_Part.panel, Offset.zero);
    positionChild(_Part.caution, Offset(0, top));
  }

  @override
  bool shouldRelayout(_Layout old) => old.keyboard != keyboard;
}
