import 'package:material_ui/material_ui.dart';

import 'depth_map.dart';
import 'strings.dart' as strings;

/// What the main screen says of the depth here. Without a [shallow] value the
/// [text] says why there is no depth.
typedef Reading = ({String text, String? shallow, String? notice});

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

/// The depth here, for a corner of the map.
class MapReadout extends StatelessWidget {
  const MapReadout(this.reading, {super.key});

  final Reading reading;

  @override
  Widget build(BuildContext context) {
    final shallow = reading.shallow;
    final lines = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          reading.text,
          style: TextStyle(
            fontSize: shallow == null ? 18 : 44,
            height: shallow == null ? null : 1.1,
            fontWeight: FontWeight.bold,
          ),
        ),
        if (shallow != null)
          Text(
            '${strings.shallowestLabel}: $shallow',
            style: const TextStyle(fontSize: 16),
          ),
        if (reading.notice case final notice?)
          Text(
            notice,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
      ],
    );
    // Larger, it would cover the boat.
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.5,
      child: MapPlate(child: lines),
    );
  }
}
