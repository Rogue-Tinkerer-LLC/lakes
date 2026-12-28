import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import 'format.dart';
import 'lake.dart';
import 'level.dart';
import 'map_bands.dart';
import 'map_colors.dart';
import 'map_floor.dart';
import 'map_image.dart';
import 'map_legend.dart';
import 'map_view.dart';
import 'strings.dart' as strings;

/// The lake floor under the water level in use, with the boat on it and a
/// legend below. It follows the boat until it is dragged.
class DepthMap extends StatefulWidget {
  const DepthMap({
    super.key,
    required this.lake,
    required this.fix,
    required this.levelFt,
    required this.heading,
    this.onOpen,
  });

  final Lake lake;
  final Fix? fix;

  /// Without a level there are no depths, and no map.
  final double? levelFt;

  /// Degrees from magnetic north.
  final ValueListenable<double?> heading;

  /// Opens a larger map. With this the map only follows the boat, and a tap
  /// anywhere on it is for this.
  final VoidCallback? onOpen;

  @override
  State<DepthMap> createState() => _DepthMapState();
}

class _DepthMapState extends State<DepthMap> {
  /// Null for the whole lake, until there is a boat or the user moves the map.
  MapView? _view;
  bool _following = true;

  /// The place whose depth was asked for.
  GridPoint? _tapped;

  ui.Image? _image;
  MapFrame? _imageFrame;
  DepthBands? _bands;

  /// Whether a picture is on its way. One at a time: until it comes, the last
  /// one is moved along with the view.
  bool _painting = false;
  LakeOverview? _overview;

  // The gesture under way.
  late MapView _startView;
  late Offset _startFocal;
  bool _pinched = false;
  bool _dragged = false;

  /// How far a picture goes past the edges of the map, for the next move.
  static const _margin = 32;

  FloorGrid get _floor => widget.lake.floor;

  @override
  void initState() {
    super.initState();
    _follow();
  }

  @override
  void didUpdateWidget(DepthMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    _follow();
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  GridPoint? get _boat => switch (widget.fix) {
    null => null,
    final fix => pointOnGrid(_floor, fix.lat, fix.lon),
  };

  void _follow() {
    final boat = _boat;
    if (!_following || boat == null) return;
    _view = MapView(center: boat, zoom: _view?.zoom ?? MapView.defaultZoom);
  }

  MapView _viewIn(Size size) =>
      (_view ?? MapView.whole(_floor)).within(_floor, size);

  void _onScaleStart(ScaleStartDetails details, Size size) {
    _startView = _viewIn(size);
    _startFocal = details.localFocalPoint;
  }

  void _onScaleUpdate(ScaleUpdateDetails details, Size size) {
    final focal = details.localFocalPoint;
    if (details.pointerCount > 1) _pinched = true;
    if (!_pinched && !_dragged) {
      // A finger is not still, least of all on a boat.
      if ((focal - _startFocal).distance < kTouchSlop) return;
      _dragged = true;
      _startFocal = focal;
    }
    setState(() {
      if (_view == null || _dragged) _following = false;
      final zoom = _pinched
          ? _startView.zoom + (log(details.scale) / ln2).round()
          : _startView.zoom;
      _view = _following
          ? MapView(
              center: _view!.center,
              zoom: _startView.zoom,
            ).zoomedTo(zoom, size.center(Offset.zero), size)
          : _startView
                .zoomedTo(zoom, _startFocal, size)
                .panned(focal - _startFocal)
                .within(_floor, size);
    });
  }

  void _onScaleEnd(ScaleEndDetails details, Size size) {
    // Lifting one finger of two starts a new gesture with the other.
    if (details.pointerCount > 0) return;
    setState(() {
      if (!_pinched && !_dragged) {
        _tapped = _startView.toGrid(_startFocal, size);
      }
      _pinched = _dragged = false;
    });
  }

  void _recenter() => setState(() {
    _following = true;
    _tapped = null;
    _follow();
  });

  /// The app's own depth for what the map shows at a point: its cell or, zoomed
  /// out, the shallowest one under the same pixel.
  Depth _depthAt(GridPoint point, MapView view, double levelFt) {
    final block = view.block;
    final top = (point.row / block).floor();
    final left = (point.col / block).floor();
    final overview = _overview;
    final int value;
    if (block < LakeOverview.firstBlock) {
      value = shallowestBlocks(
        _floor,
        block: block,
        top: top,
        left: left,
        rows: 1,
        cols: 1,
      ).single;
    } else if (overview != null) {
      value = overview
          .window(block: block, top: top, left: left, rows: 1, cols: 1)
          .single;
    } else {
      return const NoReading();
    }
    return depthOver(
      value == noReadingValue ? null : _floor.elevationFt(value),
      levelFt,
    )!;
  }

  /// Whether the last picture will do while a finger moves the map. Painting
  /// one for every step of a drag would make it stutter.
  bool _coversDrag(MapFrame frame) {
    final last = _imageFrame;
    return _dragged &&
        last != null &&
        (frame.left - last.left).abs() <= _margin &&
        (frame.top - last.top).abs() <= _margin &&
        frame ==
            (
              zoom: last.zoom,
              left: frame.left,
              top: frame.top,
              width: last.width,
              height: last.height,
              levelFt: last.levelFt,
              colors: last.colors,
            );
  }

  Future<void> _loadOverview() async {
    final overview = await overviewOf(_floor);
    if (mounted) setState(() => _overview = overview);
  }

  /// Paints the cells in view, unless that is done or under way.
  Future<void> _paint(MapFrame frame) async {
    if (_painting || frame == _imageFrame || _coversDrag(frame)) return;
    if (_overview == null &&
        1 << max(-frame.zoom, 0) >= LakeOverview.firstBlock) {
      // Not waited for, since by then the view can be another one.
      unawaited(_loadOverview());
      return;
    }
    _painting = true;
    try {
      final painted = paintCells(_floor, _overview, frame, were: _bands);
      final done = Completer<ui.Image>();
      ui.decodeImageFromPixels(
        painted.pixels.buffer.asUint8List(),
        frame.width,
        frame.height,
        ui.PixelFormat.rgba8888,
        done.complete,
      );
      final image = await done.future;
      if (!mounted) {
        image.dispose();
        return;
      }
      setState(() {
        _image?.dispose();
        _image = image;
        _imageFrame = frame;
        _bands = painted.bands;
      });
    } finally {
      _painting = false;
    }
  }

  MapFrame _frame(MapView view, Size size, double levelFt, MapColors colors) {
    final corner =
        Offset(view.center.col, view.center.row) * view.pxPerCell -
        size.center(Offset.zero);
    return (
      zoom: view.zoom,
      left: corner.dx.floor() - _margin,
      top: corner.dy.floor() - _margin,
      width: size.width.ceil() + 1 + 2 * _margin,
      height: size.height.ceil() + 1 + 2 * _margin,
      levelFt: levelFt,
      colors: colors,
    );
  }

  @override
  Widget build(BuildContext context) {
    final levelFt = widget.levelFt;
    if (levelFt == null) {
      return const Center(
        child: Text(
          strings.enterLevel,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 18),
        ),
      );
    }
    final map = Column(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) =>
                _map(context, constraints.biggest, levelFt),
          ),
        ),
        MapLegend(bands: _bands),
      ],
    );
    final onOpen = widget.onOpen;
    if (onOpen == null) return map;
    return Semantics(
      container: true,
      excludeSemantics: true,
      button: true,
      label: strings.openMap,
      onTap: onOpen,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onOpen,
        child: map,
      ),
    );
  }

  Widget _map(BuildContext context, Size size, double levelFt) {
    if (size.isEmpty) return const SizedBox();
    final view = _viewIn(size);
    unawaited(_paint(_frame(view, size, levelFt, MapColors.of(context))));

    final boat = _boat;
    final fix = widget.fix;
    final tapped = _tapped;
    final tappedAt = tapped == null ? null : view.toScreen(tapped, size);
    final tappedDepth = tapped == null || !size.contains(tappedAt!)
        ? null
        : switch (_depthAt(tapped, view, levelFt)) {
            NoReading() => null,
            final depth => describeDepth(depth, dry: strings.dry),
          };
    final bar = scaleBar(_floor, view, min(120, size.width / 3));
    final colors = Theme.of(context).colorScheme;
    final cells = RepaintBoundary(
      child: CustomPaint(
        painter: CellsPainter(image: _image, frame: _imageFrame, view: view),
      ),
    );
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (widget.onOpen != null)
            cells
          else
            Semantics(
              label: strings.mapTitle,
              child: RawGestureDetector(
                behavior: HitTestBehavior.opaque,
                gestures: {
                  _MapGestures:
                      GestureRecognizerFactoryWithHandlers<_MapGestures>(
                        _MapGestures.new,
                        (gestures) => gestures
                          ..onStart = ((details) =>
                              _onScaleStart(details, size))
                          ..onUpdate = ((details) =>
                              _onScaleUpdate(details, size))
                          ..onEnd = ((details) => _onScaleEnd(details, size)),
                      ),
                },
                child: cells,
              ),
            ),
          IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: MarksPainter(
                  boat: boat == null ? null : view.toScreen(boat, size),
                  accuracyPx: switch (fix?.accuracyM) {
                    null => null,
                    final metres => metresToPx(metres, _floor, view),
                  },
                  heading: widget.heading,
                  headingOffsetDeg: fix == null
                      ? 0
                      : headingOnGrid(widget.lake, fix.lat, fix.lon, 0),
                  tapped: tappedDepth == null ? null : tappedAt,
                ),
              ),
            ),
          ),
          if (tappedDepth != null)
            IgnorePointer(
              child: CustomSingleChildLayout(
                delegate: _AbovePoint(tappedAt!),
                child: MapPlate(
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      tappedDepth,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          Positioned(
            left: 8,
            bottom: 8,
            child: IgnorePointer(
              child: MapPlate(
                child: Column(
                  children: [
                    Text(
                      strings.feet(bar.feet),
                      style: const TextStyle(fontSize: 13),
                    ),
                    Container(
                      key: const ValueKey('scale bar'),
                      width: bar.px,
                      height: 6,
                      decoration: BoxDecoration(
                        border: Border(
                          left: BorderSide(color: colors.onSurface, width: 2),
                          right: BorderSide(color: colors.onSurface, width: 2),
                          bottom: BorderSide(color: colors.onSurface, width: 2),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (widget.onOpen != null)
            const Positioned(
              right: 8,
              bottom: 8,
              child: MapPlate(child: Icon(Icons.open_in_full, size: 20)),
            ),
          if (!_following && boat != null)
            Positioned(
              right: 8,
              bottom: 8,
              child: IconButton(
                icon: const Icon(Icons.my_location),
                tooltip: strings.recenter,
                style: IconButton.styleFrom(
                  backgroundColor: colors.surface,
                  foregroundColor: colors.onSurface,
                  side: BorderSide(color: colors.onSurface),
                  minimumSize: const Size.square(kMinInteractiveDimension),
                ),
                onPressed: _recenter,
              ),
            ),
        ],
      ),
    );
  }
}

/// Takes every touch that starts on the map, since the page around it may
/// scroll. That leaves no room for a tap recognizer, so a touch that does not
/// move is the tap.
class _MapGestures extends ScaleGestureRecognizer {
  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}

/// A solid backing, so that what is on it reads over any shade.
class MapPlate extends StatelessWidget {
  const MapPlate({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border.all(color: colors.onSurface),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        child: child,
      ),
    );
  }
}

/// Centers its child above a point, or below it at the top of the map.
class _AbovePoint extends SingleChildLayoutDelegate {
  const _AbovePoint(this.point);

  static const _gap = 12.0;

  final Offset point;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size child) {
    final above = point.dy - _gap - child.height;
    return Offset(
      (point.dx - child.width / 2).clamp(0, size.width - child.width),
      above >= 0 ? above : point.dy + _gap,
    );
  }

  @override
  bool shouldRelayout(_AbovePoint old) => old.point != point;
}

/// The last picture of the cells, moved to where the view has them now.
class CellsPainter extends CustomPainter {
  const CellsPainter({
    required this.image,
    required this.frame,
    required this.view,
  });

  final ui.Image? image;
  final MapFrame? frame;
  final MapView view;

  @override
  void paint(Canvas canvas, Size size) {
    final image = this.image;
    final frame = this.frame;
    if (image == null || frame == null) return;
    final pxPerCell = pow(2, frame.zoom);
    final corner = view.toScreen((
      row: frame.top / pxPerCell,
      col: frame.left / pxPerCell,
    ), size);
    canvas.drawImageRect(
      image,
      Offset.zero & Size(frame.width + 0.0, frame.height + 0.0),
      corner &
          Size(frame.width + 0.0, frame.height + 0.0) *
              (view.pxPerCell / pxPerCell),
      Paint()..filterQuality = FilterQuality.none,
    );
  }

  @override
  bool shouldRepaint(CellsPainter old) =>
      old.image != image ||
      old.view.center != view.center ||
      old.view.zoom != view.zoom;
}

/// The boat with its accuracy and heading, and the place that was tapped.
class MarksPainter extends CustomPainter {
  MarksPainter({
    required this.boat,
    required this.accuracyPx,
    required this.heading,
    required this.headingOffsetDeg,
    required this.tapped,
  }) : super(repaint: heading);

  static const boatRadius = 6.0;
  static const headingLength = 52.0;

  final Offset? boat;
  final double? accuracyPx;
  final ValueListenable<double?> heading;

  /// What turns a heading into a direction on the map.
  final double headingOffsetDeg;
  final Offset? tapped;

  /// Where the heading line ends.
  Offset? get headingEnd => switch ((boat, heading.value)) {
    (final boat?, final heading?) =>
      boat +
          Offset.fromDirection(
            (heading + headingOffsetDeg - 90) * pi / 180,
            headingLength,
          ),
    _ => null,
  };

  @override
  void paint(Canvas canvas, Size size) {
    Paint stroke(Color color, double width) => Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width;
    // The dark line over a wider light one shows on any shade.
    void both(void Function(Paint) draw, double width) {
      draw(stroke(MapColors.markEdge, width + 3));
      draw(stroke(MapColors.mark, width));
    }

    if (tapped case final tapped?) {
      both((paint) => canvas.drawCircle(tapped, 5, paint), 2);
    }
    final boat = this.boat;
    if (boat == null) return;
    if (accuracyPx case final radius?) {
      both((paint) => canvas.drawCircle(boat, radius, paint), 1.5);
    }
    if (headingEnd case final end?) {
      both((paint) => canvas.drawLine(boat, end, paint), 3);
    }
    canvas
      ..drawCircle(boat, boatRadius + 2.5, Paint()..color = MapColors.markEdge)
      ..drawCircle(boat, boatRadius, Paint()..color = MapColors.mark);
  }

  @override
  bool shouldRepaint(MarksPainter old) =>
      old.boat != boat ||
      old.accuracyPx != accuracyPx ||
      old.heading != heading ||
      old.headingOffsetDeg != headingOffsetDeg ||
      old.tapped != tapped;
}
