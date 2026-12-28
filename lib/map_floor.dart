import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'lake.dart';

/// Stands for ground the survey has no reading for. It is higher than any
/// reading, so a block that holds some of it counts as ground.
const noReadingValue = 0xFFFF;

/// The highest floor in each square block of [block] by [block] cells, as grid
/// values, row by row. The window is counted in blocks from the northwest
/// corner, and can reach past the grid.
Uint16List shallowestBlocks(
  FloorGrid floor, {
  required int block,
  required int top,
  required int left,
  required int rows,
  required int cols,
}) {
  final highest = Uint16List(rows * cols);
  final west = left * block;
  final east = west + cols * block;
  for (var i = 0; i < rows * block; i++) {
    final row = top * block + i;
    final at = i ~/ block * cols;
    void noReading(int from, int to) {
      if (from >= to) return;
      highest.fillRange(
        at + (from - west) ~/ block,
        at + (to - 1 - west) ~/ block + 1,
        noReadingValue,
      );
    }

    var next = west;
    if (row >= 0 && row < floor.rows) {
      for (var run = floor.rowRuns[row]; run < floor.rowRuns[row + 1]; run++) {
        final col = floor.runCols[run];
        if (col >= east) break;
        // From a column to its place in the values.
        final shift = floor.runValues[run] - col;
        final start = max(col, west);
        final end = min(floor.runValues[run + 1] - shift, east);
        if (start >= end) continue;
        noReading(next, start);
        for (var c = start; c < end; c++) {
          final to = at + (c - west) ~/ block;
          final value = floor.values[c + shift];
          if (value > highest[to]) highest[to] = value;
        }
        next = end;
      }
    }
    noReading(next, east);
  }
  return highest;
}

/// The whole lake in ever larger blocks, for a map zoomed out so far that
/// reading every cell in view would take too long.
class LakeOverview {
  LakeOverview._(this._levels);

  factory LakeOverview.of(FloorGrid floor) {
    final rows = (floor.rows / firstBlock).ceil();
    final cols = (floor.cols / firstBlock).ceil();
    var level = _Level(
      rows,
      cols,
      shallowestBlocks(
        floor,
        block: firstBlock,
        top: 0,
        left: 0,
        rows: rows,
        cols: cols,
      ),
    );
    final levels = {firstBlock: level};
    for (var block = firstBlock * 2; block <= lastBlock; block *= 2) {
      levels[block] = level = level.halved();
    }
    return LakeOverview._(levels);
  }

  /// Smaller blocks than this are quick to read from the grid itself.
  static const firstBlock = 4;
  static const lastBlock = 32;

  final Map<int, _Level> _levels;

  int get bytes =>
      _levels.values.fold(0, (sum, level) => sum + level.values.lengthInBytes);

  /// The same as [shallowestBlocks], for a [block] that this holds.
  Uint16List window({
    required int block,
    required int top,
    required int left,
    required int rows,
    required int cols,
  }) => _levels[block]!.window(top, left, rows, cols);
}

class _Level {
  const _Level(this.rows, this.cols, this.values);

  final int rows;
  final int cols;
  final Uint16List values;

  Uint16List window(int top, int left, int rows, int cols) {
    final window = Uint16List(rows * cols)
      ..fillRange(0, rows * cols, noReadingValue);
    final firstCol = max(left, 0);
    final lastCol = min(left + cols, this.cols);
    if (firstCol >= lastCol) return window;
    for (var row = max(top, 0); row < min(top + rows, this.rows); row++) {
      final to = (row - top) * cols - left;
      window.setRange(
        to + firstCol,
        to + lastCol,
        values,
        row * this.cols + firstCol,
      );
    }
    return window;
  }

  _Level halved() {
    final rows = (this.rows / 2).ceil();
    final cols = (this.cols / 2).ceil();
    // Even, so that every new block has its four.
    final from = window(0, 0, rows * 2, cols * 2);
    final values = Uint16List(rows * cols);
    for (var row = 0; row < rows; row++) {
      for (var col = 0; col < cols; col++) {
        final a = (row * 2) * (cols * 2) + col * 2;
        final b = a + cols * 2;
        values[row * cols + col] = max(
          max(from[a], from[a + 1]),
          max(from[b], from[b + 1]),
        );
      }
    }
    return _Level(rows, cols, values);
  }
}

final _overviews = Expando<Future<LakeOverview>>();

/// Built once for each lake, when first asked for, and apart from the UI, which
/// it would stall.
Future<LakeOverview> overviewOf(FloorGrid floor) =>
    _overviews[floor] ??= Isolate.run(() => LakeOverview.of(floor));
