import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'lake.dart';
import 'lake_assets.dart';
import 'strings.dart' as strings;
import 'theme.dart';

/// Adds this app's own license, and those of its data and its font, to the
/// licenses page. All of the lakes are in the app, whichever is open. The page lists whatever was added first at the top, so call
/// this before Flutter adds the packages.
void registerLicenses() => LicenseRegistry.addLicense(() async* {
  const names = [strings.appName];
  final lakes = await loadLakes(rootBundle);
  for (final lake in lakes) {
    yield LicenseEntryWithLineBreaks(
      names,
      strings.surveyLicense(
        publisher: lake.publisher,
        title: lake.surveyTitle,
        license: lake.license,
        highestFloorFt: lake.highestFloorFt.toStringAsFixed(0),
        cellFt: lake.area.cellFt.toStringAsFixed(0),
        surveyCellFt: lake.surveyCellFt?.toStringAsFixed(0),
        fromSoundings: lake.longestEdgeFt != null,
      ),
    );
  }
  final gauges = [for (final lake in lakes) ...lake.gaugeSources];
  yield LicenseEntryWithLineBreaks(
    names,
    [
      for (final gauge in gauges)
        if (gauge is UsgsGauge) strings.usgsCredit(gauge.station),
      strings.usgsNote,
    ].join('\n\n'),
  );
  yield LicenseEntryWithLineBreaks(
    names,
    [
      for (final gauge in gauges)
        if (gauge is StateGauge)
          strings.stateCredit(gauge.station, fromUsgs: gauge.fromUsgs),
      strings.stateDisclaimer,
    ].join('\n\n'),
  );
  yield LicenseEntryWithLineBreaks(
    names,
    [
      for (final gauge in gauges)
        if (gauge is UsaceGauge) strings.usaceCredit(gauge.location),
    ].join('\n\n'),
  );
  yield LicenseEntryWithLineBreaks(
    names,
    await rootBundle.loadString('LICENSE'),
  );
  yield LicenseEntryWithLineBreaks(const [
    fontFamily,
  ], await rootBundle.loadString('assets/fonts/Inter-LICENSE.txt'));
});
