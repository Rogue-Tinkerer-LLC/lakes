import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonar/main.dart';

import 'fixtures.dart';

class _Bundle extends CachingAssetBundle {
  _Bundle(this._files);

  final Map<String, List<int>> _files;

  @override
  Future<ByteData> load(String key) async =>
      ByteData.sublistView(Uint8List.fromList(_files[key]!));
}

void main() {
  test('loadLake reads the grid named by lake.json', () async {
    final bundle = _Bundle({
      'somewhere/lake.json': utf8.encode(lakeJson(cols: 2)),
      'somewhere/floor.u16.gz': gzipGrid([
        [100, 200],
      ]),
    });

    final lake = await loadLake(bundle, 'somewhere');

    expect(lake.floor.floorFt(latOf(0), lonOf(1)), closeTo(4720, 0.001));
  });
}
