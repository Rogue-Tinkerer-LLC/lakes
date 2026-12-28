import 'package:material_ui/material_ui.dart';

import 'depth_map.dart';
import 'strings.dart' as strings;

/// The map on a page of its own.
class MapPage extends StatelessWidget {
  const MapPage({super.key, required this.map});

  final DepthMap map;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text(strings.mapTitle)),
    body: SafeArea(bottom: false, child: map),
    bottomNavigationBar: const SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: Text(
          strings.caution,
          style: TextStyle(fontSize: 16),
          textAlign: TextAlign.center,
        ),
      ),
    ),
  );
}
