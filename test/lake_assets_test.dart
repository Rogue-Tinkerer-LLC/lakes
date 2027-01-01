import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lakes/lake_assets.dart';

import 'fixtures.dart';

class _Bundle extends CachingAssetBundle {
  _Bundle(this._files);

  final Map<String, List<int>> _files;

  @override
  Future<ByteData> load(String key) async => key == 'AssetManifest.bin'
      ? const StandardMessageCodec().encodeMessage({
          for (final file in _files.keys)
            file: [
              {'asset': file},
            ],
        })!
      : ByteData.sublistView(Uint8List.fromList(_files[key]!));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('loadLake reads the grid named by lake.json', () async {
    // Not the fixtures' name, so a name written into the loader fails here.
    final json = lakeJson(cols: 2).replaceFirst('floor.gz', 'depths.bin');
    final bundle = _Bundle({
      'assets/lakes/somewhere/lake.json': utf8.encode(json),
      'assets/lakes/somewhere/depths.bin': gzipGrid([
        [100, 200],
      ]),
    });

    final lake = await loadLake(bundle, 'somewhere');

    expect(lake.floor.floorFt(latOf(0), lonOf(1)), closeTo(4720, 0.001));
  });

  test('loadLakes finds every lake in the bundle, by name', () async {
    // No grid here can be read.
    final bundle = _Bundle({
      'assets/lakes/a/lake.json': utf8.encode(lakeJson(id: 'a', name: 'Moss')),
      'assets/lakes/a/floor.gz': [],
      'assets/lakes/b/lake.json': utf8.encode(lakeJson(id: 'b', name: 'Fern')),
      'assets/lakes/b/floor.gz': [],
      'assets/legal/terms.md': [],
    });

    final lakes = await loadLakes(bundle);

    expect(
      [for (final lake in lakes) (lake.id, lake.name)],
      [('b', 'Fern'), ('a', 'Moss')],
    );
  });

  test('the app has every lake, by name', () async {
    final lakes = await loadLakes(rootBundle);

    expect(
      [for (final lake in lakes) (lake.id, lake.name)],
      [
        ('blue-mesa', 'Blue Mesa Reservoir'),
        ('clear-creek', 'Clear Creek Reservoir'),
        ('lake-isabel', 'Lake Isabel'),
        ('navajo', 'Navajo Reservoir'),
        ('pinewood', 'Pinewood Reservoir'),
        ('pueblo', 'Pueblo Reservoir'),
        ('shadow-mountain', 'Shadow Mountain Lake'),
      ],
    );
  });
}
