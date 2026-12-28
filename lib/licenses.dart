import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'strings.dart' as strings;

/// Adds this app's own license and the survey's to the licenses page. The page
/// lists whatever was added first at the top, so call this before Flutter adds
/// the packages.
void registerLicenses() => LicenseRegistry.addLicense(() async* {
  const names = [strings.appName];
  yield const LicenseEntryWithLineBreaks(names, strings.surveyLicense);
  yield LicenseEntryWithLineBreaks(
    names,
    await rootBundle.loadString('LICENSE'),
  );
});
