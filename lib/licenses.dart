import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'strings.dart' as strings;
import 'theme.dart';

/// Adds this app's own license, and those of its data and its font, to the
/// licenses page. The page lists whatever was added first at the top, so call
/// this before Flutter adds the packages.
void registerLicenses() => LicenseRegistry.addLicense(() async* {
  const names = [strings.appName];
  yield const LicenseEntryWithLineBreaks(names, strings.surveyLicense);
  yield const LicenseEntryWithLineBreaks(names, strings.usgsLicense);
  yield const LicenseEntryWithLineBreaks(names, strings.stateLicense);
  yield LicenseEntryWithLineBreaks(
    names,
    await rootBundle.loadString('LICENSE'),
  );
  yield LicenseEntryWithLineBreaks(const [
    fontFamily,
  ], await rootBundle.loadString('assets/fonts/Inter-LICENSE.txt'));
});
