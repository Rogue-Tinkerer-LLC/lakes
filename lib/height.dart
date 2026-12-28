/// US survey feet per metre, the foot the survey's elevations are in.
const feetPerMetre = 3937 / 1200;

/// What a GPS height is measured from. In Colorado the two differ by ~61 ft.
enum HeightKind { ellipsoidal, meanSeaLevel }

class Height {
  const Height.ellipsoidal(this.metres) : kind = HeightKind.ellipsoidal;
  const Height.meanSeaLevel(this.metres) : kind = HeightKind.meanSeaLevel;

  final double metres;
  final HeightKind kind;
}

/// Turns GPS heights into feet on the survey's vertical datum.
class HeightConversion {
  const HeightConversion({
    required this.c,
    required this.lon0,
    required this.lat0,
    required this.perDegLon,
    required this.perDegLat,
    required this.mslToDatumFt,
  });

  factory HeightConversion.fromJson(Map<String, Object?> lake) {
    final plane = lake['ellipsoid_to_datum_ft'] as Map<String, Object?>;
    double number(String key) => (plane[key] as num).toDouble();
    return HeightConversion(
      c: number('c'),
      lon0: number('lon0'),
      lat0: number('lat0'),
      perDegLon: number('per_deg_lon'),
      perDegLat: number('per_deg_lat'),
      mslToDatumFt: (lake['msl_to_datum_ft'] as num).toDouble(),
    );
  }

  final double c;
  final double lon0;
  final double lat0;
  final double perDegLon;
  final double perDegLat;
  final double mslToDatumFt;

  double toDatumFt(Height height, double lat, double lon) {
    final offsetFt = switch (height.kind) {
      HeightKind.ellipsoidal =>
        c + perDegLon * (lon - lon0) + perDegLat * (lat - lat0),
      HeightKind.meanSeaLevel => mslToDatumFt,
    };
    return height.metres * feetPerMetre + offsetFt;
  }
}
