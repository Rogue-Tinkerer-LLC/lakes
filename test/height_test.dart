import 'package:flutter_test/flutter_test.dart';
import 'package:sonar/height.dart';

import 'fixtures.dart';

void main() {
  final heights = lakeOf([
    [0],
  ]).heights;

  group('HeightConversion', () {
    test('puts an ellipsoidal height on the survey datum', () {
      const height = Height.ellipsoidal(1463.27);

      expect(heights.toDatumFt(height, 38.27, -104.78), closeTo(4861.7, 0.1));
    });

    test('follows the tilt of the offset across the lake', () {
      const height = Height.ellipsoidal(1463.27);
      final center = heights.toDatumFt(height, 38.27, -104.78);

      expect(
        heights.toDatumFt(height, 38.27, -104.73) - center,
        closeTo(0.728, 0.001),
      );
      expect(
        heights.toDatumFt(height, 38.32, -104.78) - center,
        closeTo(-0.022, 0.001),
      );
    });

    test('puts a mean sea level height on the survey datum', () {
      const height = Height.meanSeaLevel(1482.0);

      expect(heights.toDatumFt(height, 38.27, -104.78), closeTo(4861.6, 0.1));
    });

    test('keeps the two kinds ~61 ft apart', () {
      final ellipsoidal = heights.toDatumFt(
        const Height.ellipsoidal(1463),
        38.27,
        -104.78,
      );
      final meanSeaLevel = heights.toDatumFt(
        const Height.meanSeaLevel(1463),
        38.27,
        -104.78,
      );

      expect(ellipsoidal - meanSeaLevel, closeTo(61.58, 0.001));
    });
  });
}
