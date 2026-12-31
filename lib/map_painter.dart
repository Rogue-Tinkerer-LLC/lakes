import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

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
typedef _Failure = ({int id, RemoteError error});

/// Paints cells on an isolate of its own, since one picture takes longer than a
/// frame of the screen. It keeps its own copy of the grid, for the same reason:
/// sending that along each time would take as long.
class MapPainter {
  MapPainter._(FloorGrid floor) {
    _replies.handler = _onReply;
    isolate = Isolate.spawn(_serve, (floor, _replies.sendPort));
  }

  /// Started once for each lake, when first asked for.
  factory MapPainter.of(FloorGrid floor) =>
      _painters[floor] ??= MapPainter._(floor);

  /// Ends the one for a lake that is no longer shown, with its copy of the grid.
  /// A picture still on its way never comes.
  static void release(FloorGrid floor) {
    _painters[floor]?._close();
    _painters[floor] = null;
  }

  static final _painters = Expando<MapPainter>();

  @visibleForTesting
  late final Future<Isolate> isolate;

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

  void _close() {
    _replies.close();
    unawaited(isolate.then((isolate) => isolate.kill()));
  }

  void _onReply(Object? message) {
    if (message is SendPort) {
      _requests.complete(message);
    } else if (message is _Reply) {
      _waiting.remove(message.id)!.complete((
        pixels: message.pixels.materialize().asUint32List(),
        bands: message.bands,
      ));
    } else if (message is _Failure) {
      _waiting
          .remove(message.id)!
          .completeError(message.error, message.error.stackTrace);
    }
  }

  static void _serve((FloorGrid, SendPort) start) {
    final (floor, replies) = start;
    LakeOverview? overview;
    final requests = RawReceivePort();
    requests.handler = (_Request request) {
      // Uncaught, an error would end the isolate, and with it all later pictures.
      try {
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
      } catch (error, stack) {
        final _Failure failure = (
          id: request.id,
          error: RemoteError('$error', '$stack'),
        );
        replies.send(failure);
      }
    };
    replies.send(requests.sendPort);
  }
}
