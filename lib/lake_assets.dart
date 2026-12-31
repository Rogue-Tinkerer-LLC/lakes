import 'dart:isolate';

import 'package:flutter/services.dart';

import 'lake.dart';

const _folder = 'assets/lakes';

/// Every lake that the app has a map of, by name. They are found and not
/// listed, so that one more is only its folder and a line in `pubspec.yaml`.
Future<List<LakeInfo>> loadLakes(AssetBundle bundle) async {
  final manifest = await AssetManifest.loadFromAssetBundle(bundle);
  final lakes = await [
    for (final asset in manifest.listAssets())
      if (asset.startsWith('$_folder/') && asset.endsWith('/lake.json'))
        bundle.loadString(asset, cache: false).then(LakeInfo.decode),
  ].wait;
  return lakes..sort((a, b) => a.name.compareTo(b.name));
}

/// Unpacking the grid takes long enough to stall the UI, so it runs apart.
Future<Lake> loadLake(AssetBundle bundle, String id) async {
  // Neither file is kept in the bundle, since a lake can be closed again.
  final json = await bundle.loadString('$_folder/$id/lake.json', cache: false);
  final grid = await bundle.load('$_folder/$id/${Lake.gridFile(json)}');
  final bytes = grid.buffer.asUint8List(grid.offsetInBytes, grid.lengthInBytes);
  return Isolate.run(() => Lake.decode(json, bytes));
}
