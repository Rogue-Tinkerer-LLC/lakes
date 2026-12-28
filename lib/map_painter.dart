import 'dart:async';
import 'dart:isolate';

import 'lake.dart';
import 'map_bands.dart';
import 'map_floor.dart';
import 'map_image.dart';

typedef _Request = ({
  int id,
  MapFrame frame,
  DepthBands? bands,
  bool keepBands,
});
typedef _Reply = ({int id, TransferableTypedData pixels, DepthBands? bands});

/// Paints cells on an isolate of its own, since one picture takes longer than a
/// frame of the screen. It keeps its own copy of the grid, for the same reason:
/// sending that along each time would take as long.
class MapPainter {
  MapPainter._(FloorGrid floor) {
    _replies.handler = _onReply;
    unawaited(Isolate.spawn(_serve, (floor, _replies.sendPort)));
  }

  /// Started once for each lake, when first asked for.
  factory MapPainter.of(FloorGrid floor) =>
      _painters[floor] ??= MapPainter._(floor);

  static final _painters = Expando<MapPainter>();

  final _replies = RawReceivePort();
  final _requests = Completer<SendPort>();
  final _waiting = <int, Completer<PaintedCells>>{};
  int _lastId = 0;

  /// Like [paintCells].
  Future<PaintedCells> paint(
    MapFrame frame, {
    DepthBands? bands,
    bool keepBands = false,
  }) async {
    final id = ++_lastId;
    final done = _waiting[id] = Completer();
    (await _requests.future).send((
      id: id,
      frame: frame,
      bands: bands,
      keepBands: keepBands,
    ));
    return done.future;
  }

  void _onReply(Object? message) {
    if (message is SendPort) {
      _requests.complete(message);
    } else if (message is _Reply) {
      _waiting.remove(message.id)!.complete((
        pixels: message.pixels.materialize().asUint32List(),
        bands: message.bands,
      ));
    }
  }

  static void _serve((FloorGrid, SendPort) start) {
    final (floor, replies) = start;
    LakeOverview? overview;
    final requests = RawReceivePort();
    requests.handler = (_Request request) {
      if (blockOf(request.frame) >= LakeOverview.firstBlock) {
        overview ??= LakeOverview.of(floor);
      }
      final painted = paintCells(
        floor,
        overview,
        request.frame,
        were: request.bands,
        keepBands: request.keepBands,
      );
      final _Reply reply = (
        id: request.id,
        pixels: TransferableTypedData.fromList([painted.pixels]),
        bands: painted.bands,
      );
      replies.send(reply);
    };
    replies.send(requests.sendPort);
  }
}
