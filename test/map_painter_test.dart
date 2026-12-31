import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:lakes/map_painter.dart';

import 'fixtures.dart';

void main() {
  test('a released painter ends, and its lake can have a new one', () async {
    final floor = lakeOf([
      [1400],
    ]).floor;
    final painter = MapPainter.of(floor);
    expect(MapPainter.of(floor), same(painter));
    final ended = ReceivePort();
    (await painter.isolate).addOnExitListener(ended.sendPort);

    MapPainter.release(floor);

    await ended.first;
    expect(MapPainter.of(floor), isNot(same(painter)));
    MapPainter.release(floor);
  });

  test('a lake that was never painted can be released', () {
    MapPainter.release(
      lakeOf([
        [1400],
      ]).floor,
    );
  });
}
