import 'dart:async';
import 'dart:isolate';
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
import 'map_painter.dart';
import 'map_readout.dart';
import 'map_view.dart';
import 'strings.dart' as strings;

/// The least time between two pictures under a finger.
const paintRest = Duration(milliseconds: 150);

/// How long after a drag the next one still counts as the same move.
const dragRest = Duration(milliseconds: 300);

/// How far in from the left edge a swipe opens the menu and does not move the map.
const menuEdge = 20.0;

/// What a picture is for.
enum _Part { view, edge, backdrop }

/// The lake floor under the water level in use, with the boat on it and a
/// legend at the bottom. It follows the boat until it is dragged.
///
/// It takes the most height it can have. What that is over the least height is
/// covered at the bottom: the map goes on there, but nothing else does.
class DepthMap extends StatefulWidget {
  const DepthMap({
    super.key,
    required this.lake,
    required this.fix,
    required this.levelFt,
    this.noLevel = strings.enterLevel,
    required this.heading,
    this.moving = false,
    this.awaitsBoat = false,
    this.reading,
    this.covered = 0,
  });

  final Lake lake;

  /// Where the boat is, or null when that is not known well enough.
  final Fix? fix;

  /// Without a usable level there are no depths, and no map.
  final double? levelFt;

  /// Why there is no level. It takes the place of the map.
  final String noLevel;

  /// Degrees from magnetic north.
  final ValueListenable<double?> heading;

  /// Whether the boat goes fast enough for its speed to be shown.
  final bool moving;

  /// Whether the first position may come any moment. The map is empty until
  /// then.
  final bool awaitsBoat;

  /// Goes over the top left corner. The boat and the depth of a tapped place
  /// stay clear of it.
  final Reading? reading;

  /// How much of the top is under the panel. The boat and the [reading] go
  /// below that.
  final double covered;

  @override
  State<DepthMap> createState() => _DepthMapState();
}

class _DepthMapState extends State<DepthMap>
    with SingleTickerProviderStateMixin {
  /// Null for the whole lake, until there is a boat or the user moves the map.
  MapView? _view;
  bool _following = true;

  /// The place whose depth was asked for.
  GridPoint? _tapped;

  /// The cells in view, and a wider and coarser picture under it, for where a
  /// moving view goes before the next one comes.
  CellsPicture? _picture;
  CellsPicture? _backdrop;

  /// Square pieces for what a drag uncovers past the picture. Only the new part
  /// has to be copied to the screen's memory, where a whole picture for every
  /// few steps would hold up the drag. A new picture takes their place.
  List<CellsPicture> _edges = const [];
  DepthBands? _bands;

  /// Kept, so that it is not laid out again for every step of a gesture.
  late MapLegend _legend = _legendOf(null);

  /// Whether a picture is on its way. One at a time: until it comes, the last
  /// ones are moved along with the view.
  bool _painting = false;

  /// The frame that the view would have now.
  late MapFrame _wanted;

  /// How far below the middle the boat is kept, out from under the readout.
  double _shift = 0;

  /// Runs after a picture is asked for under a finger, and after a drag. Until
  /// it ends there are no more, other than for the edges.
  Timer? _rest;

  // The gesture under way.
  late MapView _startView;
  late Offset _startFocal;
  Offset _lastFocal = Offset.zero;
  bool _pinched = false;
  bool _dragged = false;

  /// Goes to the nearest level after a pinch.
  late final AnimationController _snap = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 150),
  );

  /// How far a picture goes past the edges of the map, for the next move.
  static const _margin = 128;

  /// The length of a side of the pieces for the edges.
  static const _edgeSide = 256;

  FloorGrid get _floor => widget.lake.floor;

  MapLegend _legendOf(DepthBands? bands, {bool stippled = true}) => MapLegend(
    bands: bands,
    mostFt: widget.lake.maxLevelFt - widget.lake.minLevelFt,
    stippled: stippled,
  );

  @override
  void initState() {
    super.initState();
    _follow();
  }

  @override
  void didUpdateWidget(DepthMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Whatever a finger was doing ended with the map.
    if (widget.levelFt == null) {
      _pinched = _dragged = false;
      // No finger will lift from it to bring a pinch to a whole level.
      if (_view case final view?) {
        _view = MapView(center: view.center, zoom: view.zoom);
      }
    }
    _follow();
  }

  @override
  void dispose() {
    _rest?.cancel();
    _snap.dispose();
    _clearPictures();
    super.dispose();
  }

  GridPoint? get _boat => switch (widget.fix) {
    null => null,
    final fix => pointOnGrid(_floor, fix.lat, fix.lon),
  };

  void _follow() {
    final boat = _boat;
    if (!_following || boat == null) return;
    if (_view == null) _clearPictures();
    _view = MapView(
      center: boat,
      zoom: _view?.exactZoom ?? MapView.defaultZoom,
    );
  }

  /// Those of the whole lake would be blown up under the boat until the
  /// next one comes.
  void _clearPictures() {
    _picture?.image.dispose();
    _backdrop?.image.dispose();
    _picture = _backdrop = null;
    _setEdges(const []);
  }

  /// The view before [_shift], which is not for a map that the user moved.
  MapView _placeIn(Size size) =>
      (_view ?? MapView.whole(_floor, size)).within(_floor, size);

  bool get _followsBoat => _following && _view != null;

  MapView _viewIn(Size size) =>
      _followsBoat ? _placeIn(size).panned(Offset(0, _shift)) : _placeIn(size);

  void _onScaleStart(ScaleStartDetails details, Size size) {
    _snap.stop();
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
          ? (_startView.exactZoom + log(details.scale) / ln2).clamp(
              MapView.wholeZoom(_floor, size),
              MapView.maxZoom,
            )
          : _startView.exactZoom;
      _view = _following
          ? MapView(center: _view!.center, zoom: zoom)
          : _startView
                .zoomedTo(zoom, _startFocal, size)
                .panned(focal - _startFocal)
                .within(_floor, size);
      _lastFocal = _following ? size.center(Offset.zero) : focal;
    });
  }

  void _onAllLifted(Size size, {required bool canceled}) {
    setState(() {
      if (_dragged && !_pinched) _startRest(dragRest);
      if (!_pinched && !_dragged && !canceled) {
        _tapped = _startView.toGrid(_startFocal, size);
      }
      _pinched = _dragged = false;
    });
    final from = _view;
    if (from == null || from.exactZoom == from.zoom) return;
    final zoom = Tween<double>(
      begin: from.exactZoom.toDouble(),
      end: from.zoom.toDouble(),
    ).animate(_snap);
    void step() => setState(() {
      _view = _following
          ? MapView(center: _view!.center, zoom: zoom.value)
          : from.zoomedTo(zoom.value, _lastFocal, size).within(_floor, size);
    });
    zoom.addListener(step);
    _snap.forward(from: 0).whenCompleteOrCancel(() {
      zoom.removeListener(step);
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
    final value = shallowestBlocks(
      _floor,
      block: block,
      top: (point.row / block).floor(),
      left: (point.col / block).floor(),
      rows: 1,
      cols: 1,
    ).single;
    return depthOver(
      value == noReadingValue ? null : _floor.elevationFt(value),
      levelFt,
    )!;
  }

  /// How fast the boat goes, for as long as it does so on water.
  int? _mph(Fix? fix, double levelFt) => switch (fix?.speedMps) {
    final speedMps?
        when widget.moving &&
            depthOver(_floor.floorFt(fix!.lat, fix.lon), levelFt)
                is DepthFeet =>
      wholeMph(speedMps),
    _ => null,
  };

  bool get _resting => _rest?.isActive ?? false;

  bool get _moving => _pinched || _dragged || _snap.isAnimating || _resting;

  void _startRest(Duration length) {
    _rest?.cancel();
    _rest = Timer(length, () => setState(() {}));
  }

  /// Asks for the picture that the view needs most, if it needs one.
  ///
  /// None of the work is done here, so that a finger never waits for it: see
  /// [MapPainter].
  void _keepPainted(MapView view, Size size, double levelFt, MapColors colors) {
    final frame = _frame(view.center, view.zoom, size, levelFt, colors);
    _wanted = frame;
    if (_painting) return;
    final last = _picture?.frame;
    if (last == null || !_isAlike(last, frame)) {
      if (last == null || !_resting) unawaited(_paint(frame));
      return;
    }
    if (_moving) {
      final edge = _missingEdge(frame, last);
      if (edge != null) {
        unawaited(_paint(edge, part: _Part.edge));
        return;
      }
    } else if (!_isNear(last, frame, 0) || _picture!.keptBands) {
      unawaited(_paint(frame));
      return;
    }
    final zoom = max(view.zoom - 2, MapView.minZoom);
    if (zoom == view.zoom || _resting) return;
    final wide = _frame(view.center, zoom, size, levelFt, colors);
    final backdrop = _backdrop;
    // It goes far past the view, so a drag can use up more of it.
    final slack = size.shortestSide ~/ (_moving ? 2 : 4);
    if (backdrop == null ||
        backdrop.bands != _bands ||
        !_isAlike(backdrop.frame, wide) ||
        !_isNear(backdrop.frame, wide, slack)) {
      unawaited(_paint(wide, part: _Part.backdrop));
    }
  }

  /// The piece closest to the middle of [frame] of those that neither the
  /// [picture] nor the edges have, or null when they have all of the frame.
  MapFrame? _missingEdge(MapFrame frame, MapFrame picture) {
    MapFrame? closest;
    var least = double.infinity;
    final has = {for (final edge in _edges) (edge.frame.left, edge.frame.top)};
    final right = frame.left + frame.width;
    final bottom = frame.top + frame.height;
    int start(int at) => (at / _edgeSide).floor() * _edgeSide;
    for (var top = start(frame.top); top < bottom; top += _edgeSide) {
      for (var left = start(frame.left); left < right; left += _edgeSide) {
        if (has.contains((left, top))) continue;
        // What is needed of it.
        final needed = _rectOf(frame).intersect(
          Rect.fromLTWH(
            left.toDouble(),
            top.toDouble(),
            _edgeSide.toDouble(),
            _edgeSide.toDouble(),
          ),
        );
        if (_rectOf(picture).expandToInclude(needed) == _rectOf(picture)) {
          continue;
        }
        final distance = (needed.center - _rectOf(frame).center).distance;
        if (distance >= least) continue;
        least = distance;
        closest = (
          zoom: frame.zoom,
          left: left,
          top: top,
          width: _edgeSide,
          height: _edgeSide,
          levelFt: frame.levelFt,
          colors: frame.colors,
        );
      }
    }
    return closest;
  }

  static Rect _rectOf(MapFrame frame) => Rect.fromLTWH(
    frame.left.toDouble(),
    frame.top.toDouble(),
    frame.width.toDouble(),
    frame.height.toDouble(),
  );

  Future<void> _paint(MapFrame frame, {_Part part = _Part.view}) async {
    _painting = true;
    final bands = _bands;
    // The shades hold still under a finger.
    final keepBands = part != _Part.view || _moving;
    if (part != _Part.edge && _moving) _startRest(paintRest);
    try {
      final painted = await MapPainter.of(_floor)
          .paint(frame, bands: bands, keepBands: keepBands);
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
        // Asked for before the pictures were cleared, for another view.
        if (_picture == null && frame.zoom != _wanted.zoom) {
          image.dispose();
          return;
        }
        final picture = (
          image: image,
          frame: frame,
          bands: painted.bands,
          keptBands: keepBands,
        );
        switch (part) {
          case _Part.backdrop:
            _backdrop?.image.dispose();
            _backdrop = picture;
          case _Part.edge:
            _setEdges([
              // Without those that the view has left behind.
              for (final edge in _edges)
                if (_rectOf(edge.frame).overlaps(_rectOf(_wanted))) edge,
              picture,
            ]);
          case _Part.view:
            _picture?.image.dispose();
            _picture = picture;
            _setEdges(const []);
        }
        // Those of the backdrop, when only that has water. They stay the same
        // otherwise, as all but the view's own picture keep them.
        final stippled = isStippled(_picture?.frame.zoom ?? frame.zoom);
        if (painted.bands != _bands || stippled != _legend.stippled) {
          _bands = painted.bands;
          _legend = _legendOf(_bands, stippled: stippled);
        }
      });
    } on RemoteError catch (e) {
      debugPrint('Could not paint the map: $e');
    } finally {
      _painting = false;
    }
  }

  void _setEdges(List<CellsPicture> edges) {
    for (final edge in _edges) {
      if (!edges.contains(edge)) edge.image.dispose();
    }
    _edges = edges;
  }

  static bool _isNear(MapFrame a, MapFrame b, int slack) =>
      (a.left - b.left).abs() <= slack && (a.top - b.top).abs() <= slack;

  /// Whether two frames differ by no more than where they are.
  static bool _isAlike(MapFrame a, MapFrame b) =>
      a.zoom == b.zoom &&
      a.width == b.width &&
      a.height == b.height &&
      a.levelFt == b.levelFt &&
      a.colors == b.colors;

  MapFrame _frame(
    GridPoint center,
    int zoom,
    Size size,
    double levelFt,
    MapColors colors,
  ) {
    final corner =
        Offset(center.col, center.row) * pow(2, zoom).toDouble() -
        size.center(Offset.zero);
    return (
      zoom: zoom,
      left: corner.dx.floor() - _margin,
      top: corner.dy.floor() - _margin,
      width: size.width.ceil() + 1 + 2 * _margin,
      height: size.height.ceil() + 1 + 2 * _margin,
      levelFt: levelFt,
      colors: colors,
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final height = constraints.maxHeight;
      final below = height - constraints.minHeight;
      final levelFt = widget.levelFt;
      if (levelFt == null) {
        return Padding(
          padding: EdgeInsets.only(bottom: below),
          child: LayoutBuilder(
            builder: (context, constraints) =>
                _message(context, constraints.biggest),
          ),
        );
      }
      return ClipRect(
        child: Column(
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) => _map(
                  context,
                  constraints.biggest,
                  height - constraints.maxHeight,
                  levelFt,
                ),
              ),
            ),
            ColoredBox(color: MapColors.of(context).plate, child: _legend),
            SizedBox(height: below),
          ],
        ),
      );
    },
  );

  Widget _message(BuildContext context, Size size) => Stack(
    fit: StackFit.expand,
    children: [
      Padding(
        padding: EdgeInsets.only(top: min(widget.covered, size.height)),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            // Larger, it would not fit in the map's place.
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 2,
              child: Text(
                widget.noLevel,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 18),
              ),
            ),
          ),
        ),
      ),
      _labels(_placeReadout(context, size, null)),
    ],
  );

  /// Puts the readout below what is covered, with text as large as leaves room
  /// for the [boat] and its speed. Without that room it stays behind the panel,
  /// since the boat matters more. Moves a followed boat down when it would be
  /// under either one.
  _ReadoutPlace _placeReadout(
    BuildContext context,
    Size size,
    GridPoint? boat,
  ) {
    final (reading, covered) = (widget.reading, widget.covered);
    if (reading == null) return _defaultPlace;
    for (final top in {covered, 0.0}) {
      for (final scale in MapReadout.scales) {
        final readout =
            _LabelsLayout.readoutAt(top) &
            MapReadout.sizeIn(
              context,
              reading,
              _LabelsLayout.readoutWidth(size.width),
              scale,
            );
        final taken = covered == 0
            ? readout
            : readout.expandToInclude(Offset.zero & Size(size.width, covered));
        final needed = boat == null ? 0 : 2 * MarksPainter.reach + 32;
        if (taken.bottom + needed > size.height) continue;
        // Without a boat, the map stays where it is.
        if (boat != null) {
          final at = _placeIn(size).toScreen(boat, size);
          final near = taken.inflate(MarksPainter.reach);
          _shift = near.contains(at) ? near.bottom - at.dy : 0;
        }
        return (top: top, scale: scale);
      }
    }
    // A map this short, as beside another app, has no such room.
    if (boat != null) _shift = 0;
    return _defaultPlace;
  }

  /// The map in [size], where its middle and all of its marks are. The cells go
  /// on for [below] past the bottom of that.
  Widget _map(BuildContext context, Size size, double below, double levelFt) {
    if (size.isEmpty || (widget.awaitsBoat && _view == null)) {
      return _labels(_placeReadout(context, size, null));
    }
    final place = _placeReadout(context, size, _boat);
    final view = _viewIn(size);
    _keepPainted(
      view,
      // On both sides, as the shades go by the middle of a picture.
      Size(size.width, size.height + 2 * below),
      levelFt,
      MapColors.of(context),
    );

    final boat = _boat;
    final fix = widget.fix;
    final tapped = _tapped;
    final tappedAt = tapped == null ? null : view.toScreen(tapped, size);
    final tappedDepth = tapped == null || !size.contains(tappedAt!)
        ? null
        : switch (_depthAt(tapped, view, levelFt)) {
            NoReading() => strings.noData,
            final depth => describeDepth(depth, dry: strings.dry),
          };
    final bar = scaleBar(_floor, view, min(120, size.width / 3));
    final colors = Theme.of(context).colorScheme;
    final cells = RepaintBoundary(
      child: CustomPaint(
        painter: CellsPainter(
          backdrop: _backdrop,
          picture: _picture,
          edges: _edges,
          view: view,
        ),
      ),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        Semantics(
          label: strings.mapLabel,
          child: RawGestureDetector(
            behavior: HitTestBehavior.opaque,
            gestures: {
              _MapGestures: GestureRecognizerFactoryWithHandlers<_MapGestures>(
                _MapGestures.new,
                (gestures) => gestures
                  ..onStart = ((details) => _onScaleStart(details, size))
                  ..onUpdate = ((details) => _onScaleUpdate(details, size))
                  ..onAllLifted = ((canceled) =>
                      _onAllLifted(size, canceled: canceled)),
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
                speed: switch (_mph(fix, levelFt)) {
                  null => null,
                  final mph => strings.speed(mph),
                },
                style: DefaultTextStyle.of(context).style.merge(_speedStyle),
                textScaler: MediaQuery.textScalerOf(context)
                    .clamp(maxScaleFactor: 1.5),
              ),
            ),
          ),
        ),
        Positioned(
          left: 8,
          bottom: 8,
          child: IgnorePointer(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [
                // The top of the map is for the depth here, which can take
                // all of its width.
                Semantics(
                  label: strings.northUp,
                  child: CustomPaint(
                    size: RosePainter.size,
                    painter: RosePainter(northDeg: starNorthOnGrid(_floor)),
                  ),
                ),
                MapPlate(
                  child: Column(
                    children: [
                      Text(
                        bar.feet < feetPerMile
                            ? strings.feet(bar.feet)
                            : strings.miles(bar.feet ~/ feetPerMile),
                        style: const TextStyle(fontSize: 13),
                      ),
                      Container(
                        key: const ValueKey('scale bar'),
                        width: bar.px,
                        height: 6,
                        decoration: BoxDecoration(
                          border: Border(
                            left: BorderSide(color: colors.onSurface, width: 2),
                            right: BorderSide(
                              color: colors.onSurface,
                              width: 2,
                            ),
                            bottom: BorderSide(
                              color: colors.onSurface,
                              width: 2,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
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
        _labels(place, tappedDepth: tappedDepth, tappedAt: tappedAt),
      ],
    );
  }

  /// What is written over the map, and never one over the other.
  Widget _labels(
    _ReadoutPlace place, {
    String? tappedDepth,
    Offset? tappedAt,
  }) => IgnorePointer(
    child: CustomMultiChildLayout(
      delegate: _LabelsLayout(
        top: place.top,
        point: tappedDepth == null ? null : tappedAt,
      ),
      children: [
        if (widget.reading case final reading?)
          LayoutId(
            id: _Label.readout,
            child: MapReadout(reading, scale: place.scale),
          ),
        if (tappedDepth != null)
          LayoutId(
            id: _Label.tapped,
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
      ],
    ),
  );
}

/// Takes the touches that start on the map. That leaves no room for a tap
/// recognizer, so a touch that does not move is the tap.
class _MapGestures extends ScaleGestureRecognizer {
  /// Unlike [onEnd], comes once for a gesture of any number of fingers. True
  /// when the phone took the last of them away, for a gesture of its own.
  ValueChanged<bool>? onAllLifted;

  bool _canceled = false;

  @override
  void handleEvent(PointerEvent event) {
    _canceled = event is PointerCancelEvent;
    super.handleEvent(event);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    super.didStopTrackingLastPointer(pointer);
    onAllLifted?.call(_canceled);
  }

  /// Leaves the edge to the menu, but for one more finger of a pinch.
  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      (pointerCount > 0 || event.localPosition.dx >= menuEdge) &&
      super.isPointerAllowed(event);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}

enum _Label { readout, tapped }

/// How far down the readout goes, and the text size it has.
typedef _ReadoutPlace = ({double top, double scale});

const _ReadoutPlace _defaultPlace = (top: 0, scale: MapReadout.maxScale);

/// Puts the readout in the upper left corner, [top] from the edge. The depth of the tapped [point]
/// is centered above it, or goes below it when the readout or the edge of the
/// map is in the way.
class _LabelsLayout extends MultiChildLayoutDelegate {
  _LabelsLayout({required this.top, required this.point});

  static const _inset = 8.0;
  static Offset readoutAt(double top) => Offset(_inset, top + _inset);

  static double readoutWidth(double width) => max(0, width - 2 * _inset);

  static const _gap = 12.0;

  final double top;
  final Offset? point;

  @override
  void performLayout(Size size) {
    var readout = Rect.zero;
    if (hasChild(_Label.readout)) {
      // On a very short map the end of it is cut, which is never the depth.
      final room = BoxConstraints(maxWidth: readoutWidth(size.width));
      readout = readoutAt(top) & layoutChild(_Label.readout, room);
      positionChild(_Label.readout, readoutAt(top));
    }
    final point = this.point;
    if (point == null) return;
    final label = layoutChild(_Label.tapped, BoxConstraints.loose(size));
    final left = (point.dx - label.width / 2).clamp(
      0.0,
      size.width - label.width,
    );
    var at = Offset(left, point.dy - _gap - label.height);
    if (at.dy < 0 || (at & label).overlaps(readout)) {
      at = Offset(left, point.dy + _gap);
    }
    if ((at & label).overlaps(readout)) at = Offset(left, readout.bottom);
    positionChild(_Label.tapped, at);
  }

  @override
  bool shouldRelayout(_LabelsLayout old) =>
      old.point != point || old.top != top;
}

/// Painted cells, which part of the grid they are, and the bands they show.
typedef CellsPicture = ({
  ui.Image image,
  MapFrame frame,
  DepthBands? bands,

  /// Whether the bands were kept from the picture before it.
  bool keptBands,
});

/// The last pictures of the cells, moved to where the view has them now.
class CellsPainter extends CustomPainter {
  const CellsPainter({
    required this.backdrop,
    required this.picture,
    required this.edges,
    required this.view,
  });

  final CellsPicture? backdrop;
  final CellsPicture? picture;
  final List<CellsPicture> edges;
  final MapView view;

  @override
  void paint(Canvas canvas, Size size) {
    for (final picture in [?backdrop, ?this.picture, ...edges]) {
      final (:image, :frame, bands: _, keptBands: _) = picture;
      final pxPerCell = pow(2, frame.zoom);
      final from = Size(frame.width.toDouble(), frame.height.toDouble());
      final corner = view.toScreen((
        row: frame.top / pxPerCell,
        col: frame.left / pxPerCell,
      ), size);
      canvas.drawImageRect(
        image,
        Offset.zero & from,
        corner & from * (view.pxPerCell / pxPerCell),
        Paint()
          ..filterQuality = FilterQuality.none
          // Or there would be a faint line where two pieces meet.
          ..isAntiAlias = false,
      );
    }
  }

  @override
  bool shouldRepaint(CellsPainter old) =>
      old.backdrop != backdrop ||
      old.picture != picture ||
      old.edges != edges ||
      old.view.center != view.center ||
      old.view.exactZoom != view.exactZoom;
}

/// A star with a longer, red point to true north, under a red N. That is not
/// quite the top of the map, which is the survey grid's own north.
class RosePainter extends CustomPainter {
  const RosePainter({required this.northDeg});

  /// Clockwise from the top of the map.
  final double northDeg;

  static const size = Size(32, 46);

  static const _center = Offset(16, 30);

  /// North, and then clockwise.
  static const _points = [18.0, 12.0, 12.0, 12.0];
  static const _waist = 4.5;

  @override
  void paint(Canvas canvas, Size size) {
    final star = Path()
      ..addPolygon([
        for (final (i, length) in _points.indexed) ...[
          _center + Offset.fromDirection((i - 1) * pi / 2, length),
          _center + Offset.fromDirection((i - 0.5) * pi / 2, _waist),
        ],
      ], true);
    final north = Path()
      ..addPolygon([
        _center,
        _center + Offset.fromDirection(-0.75 * pi, _waist),
        _center + Offset(0, -_points.first),
        _center + Offset.fromDirection(-0.25 * pi, _waist),
      ], true);
    // Not text, whose size and place depend on the font.
    const letter = [Offset(12, 9), Offset(12, 0), Offset(20, 9), Offset(20, 0)];
    Paint stroke(Color color, double width) => Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    canvas
      ..translate(_center.dx, _center.dy)
      ..rotate(northDeg * pi / 180)
      ..translate(-_center.dx, -_center.dy)
      ..drawPath(star, stroke(MapColors.markEdge, 3))
      ..drawPoints(
        ui.PointMode.polygon,
        letter,
        stroke(MapColors.markEdge, 5.5),
      )
      ..drawPath(star, Paint()..color = MapColors.mark)
      ..drawPath(north, Paint()..color = MapColors.north)
      ..drawPoints(ui.PointMode.polygon, letter, stroke(MapColors.north, 2.5));
  }

  @override
  bool shouldRepaint(RosePainter old) => old.northDeg != northDeg;
}

const _speedStyle = TextStyle(fontSize: 18, fontWeight: FontWeight.bold);

/// The boat with its accuracy, heading, and speed, and the place that was
/// tapped.
class MarksPainter extends CustomPainter {
  MarksPainter({
    required this.boat,
    required this.accuracyPx,
    required this.heading,
    required this.headingOffsetDeg,
    required this.tapped,
    required this.speed,
    required this.style,
    required this.textScaler,
  }) : super(repaint: heading);

  static const boatRadius = 6.0;

  /// The boat with a heading, at 0 degrees, around its position.
  static const arrowhead = [
    Offset(0, -17),
    Offset(12, 13),
    Offset(0, 6),
    Offset(-12, 13),
  ];

  final Offset? boat;
  final double? accuracyPx;
  final ValueListenable<double?> heading;

  /// What turns a heading into a direction on the map.
  final double headingOffsetDeg;
  final Offset? tapped;

  /// Shown below the boat, clear of the arrowhead.
  final String? speed;
  final TextStyle style;
  final TextScaler textScaler;

  /// How far the arrowhead goes from the boat with its edge, wherever it points.
  static const reach = 20.0;

  /// The corners of the arrowhead, its tip first. Null without a heading.
  List<Offset>? get arrow {
    final (boat, heading) = (this.boat, this.heading.value);
    if (boat == null || heading == null) return null;
    final turn = (heading + headingOffsetDeg) * pi / 180;
    return [
      for (final corner in arrowhead)
        boat + Offset.fromDirection(corner.direction + turn, corner.distance),
    ];
  }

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
    final shape = Path();
    if (arrow case final corners?) {
      shape.addPolygon(corners, true);
    } else {
      shape.addOval(Rect.fromCircle(center: boat, radius: boatRadius));
    }
    canvas
      ..drawPath(
        shape,
        stroke(MapColors.markEdge, 5)..strokeJoin = StrokeJoin.round,
      )
      ..drawPath(shape, Paint()..color = MapColors.mark);
    if (speed case final speed?) {
      for (final paint in [
        stroke(MapColors.markEdge, 4)..strokeJoin = StrokeJoin.round,
        Paint()..color = MapColors.mark,
      ]) {
        final text = TextPainter(
          text: TextSpan(
            text: speed,
            style: style.copyWith(foreground: paint),
          ),
          textDirection: TextDirection.ltr,
          textScaler: textScaler,
        )..layout();
        text
          ..paint(canvas, boat + Offset(-text.width / 2, reach))
          ..dispose();
      }
    }
  }

  @override
  bool shouldRepaint(MarksPainter old) =>
      old.boat != boat ||
      old.accuracyPx != accuracyPx ||
      old.heading != heading ||
      old.headingOffsetDeg != headingOffsetDeg ||
      old.tapped != tapped ||
      old.speed != speed ||
      old.style != style ||
      old.textScaler != textScaler;
}
