import 'dart:async';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:lakes/depth_map.dart';
import 'package:lakes/map_colors.dart';
import 'package:lakes/map_image.dart';
import 'package:lakes/map_painter.dart';
import 'package:material_ui/material_ui.dart';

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

  // No depth can be told from a level without end, so painting it fails.
  const badLevelFt = double.infinity;

  test('a frame that fails does not stop the next one', () async {
    final floor = lakeOf([
      [1400],
    ]).floor;
    MapFrame frame(double levelFt) => (
      zoom: 0,
      left: 0,
      top: 0,
      width: 1,
      height: 1,
      levelFt: levelFt,
      colors: MapColors.light,
    );
    final painter = MapPainter.of(floor);
    const wait = Duration(seconds: 5);

    final bad = painter.paint(frame(badLevelFt)).timeout(wait);
    await expectLater(bad, throwsA(isA<RemoteError>()));

    final good = await painter.paint(frame(4860)).timeout(wait);
    expect(good.pixels, hasLength(1));
    expect(good.bands!.deepest, 20);
    MapPainter.release(floor);
  });

  testWidgets('the map is painted again after a frame that fails', (
    tester,
  ) async {
    final lake = lakeOf([
      for (var row = 0; row < 40; row++) List.filled(40, 1400),
    ]);
    addTearDown(() => MapPainter.release(lake.floor));
    final heading = ValueNotifier<double?>(null);
    addTearDown(heading.dispose);
    final errors = <Object>[];

    Future<void> show(double levelFt) async {
      await tester.pumpWidget(
        MaterialApp(
          home: DepthMap(
            lake: lake,
            fix: null,
            levelFt: levelFt,
            heading: heading,
          ),
        ),
      );
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    double? shownLevelFt() => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((paint) => paint.painter)
        .whereType<CellsPainter>()
        .single
        .picture
        ?.frame
        .levelFt;

    await runZonedGuarded(
      () => show(badLevelFt),
      (error, _) => errors.add(error),
    );
    expect(shownLevelFt(), isNull);

    await show(4860);
    expect(shownLevelFt(), 4860);
    expect(errors, isEmpty);
  });

  testWidgets('a frame that fails leaves no uncaught error', (tester) async {
    final lake = lakeOf([
      [1400],
    ]);
    addTearDown(() => MapPainter.release(lake.floor));
    final heading = ValueNotifier<double?>(null);
    addTearDown(heading.dispose);
    final errors = <Object>[];

    await runZonedGuarded(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: DepthMap(
            lake: lake,
            fix: null,
            levelFt: badLevelFt,
            heading: heading,
          ),
        ),
      );
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
    }, (error, _) => errors.add(error));

    expect(errors, isEmpty);
  });
}
