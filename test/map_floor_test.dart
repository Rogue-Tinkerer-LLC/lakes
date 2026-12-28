import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonar/map_floor.dart';

import 'fixtures.dart';

void main() {
  // Uneven on purpose: 70 rows by 90 columns, with gaps between the runs.
  final random = Random(1);
  final rows = [
    for (var row = 0; row < 70; row++)
      [
        for (var col = 0; col < 90; col++)
          (col ~/ 7 + row ~/ 9) % 5 == 0 ? null : random.nextInt(2000),
      ],
  ];
  final floor = lakeOf(rows).floor;

  /// The slow and plain way.
  int highest(List<List<int?>> rows, int block, int top, int left) {
    var highest = 0;
    for (var row = top * block; row < (top + 1) * block; row++) {
      for (var col = left * block; col < (left + 1) * block; col++) {
        final inside =
            row >= 0 && row < rows.length && col >= 0 && col < rows[0].length;
        highest = max(
          highest,
          (inside ? rows[row][col] : null) ?? noReadingValue,
        );
      }
    }
    return highest;
  }

  for (final block in [1, 2, 4, 8, 16, 32]) {
    test('blocks of $block hold the highest floor in them', () {
      final (top, left, height, width) = (-2, -1, 80, 95);
      final expected = [
        for (var row = 0; row < height; row++)
          for (var col = 0; col < width; col++)
            highest(rows, block, top + row, left + col),
      ];
      expect(
        shallowestBlocks(
          floor,
          block: block,
          top: top,
          left: left,
          rows: height,
          cols: width,
        ),
        expected,
      );
      if (block < LakeOverview.firstBlock) return;
      expect(
        LakeOverview.of(
          floor,
        ).window(block: block, top: top, left: left, rows: height, cols: width),
        expected,
      );
    });
  }

  test('a window inside the grid is only that part', () {
    expect(
      shallowestBlocks(floor, block: 1, top: 30, left: 40, rows: 2, cols: 20),
      [
        for (final row in [30, 31])
          for (var col = 40; col < 60; col++) rows[row][col] ?? noReadingValue,
      ],
    );
  });

  test('a single high cell is there at every size of block', () {
    final hump = lakeOf([
      for (var row = 0; row < 64; row++)
        [for (var col = 0; col < 64; col++) row == 37 && col == 21 ? 900 : 100],
    ]).floor;
    final overview = LakeOverview.of(hump);
    for (final block in [4, 8, 16, 32]) {
      final n = 64 ~/ block;
      final values = overview.window(
        block: block,
        top: 0,
        left: 0,
        rows: n,
        cols: n,
      );
      expect(values.where((value) => value == 900), hasLength(1));
      expect(values[37 ~/ block * n + 21 ~/ block], 900);
    }
  });

  test('the overview is built once', () async {
    final built = await overviewOf(floor);
    expect(await overviewOf(floor), same(built));
  });
}
