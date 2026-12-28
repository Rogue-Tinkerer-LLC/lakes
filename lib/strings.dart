/// Everything the app says, in one place.
library;

const appName = 'Lake Pueblo';
const appSubtitle = 'Depth Finder';

/// Always in view under the depth.
const caution = 'Estimate only. Not for navigation.';

// About.
String version(String name, String build) => 'Version $name ($build)';
const disclaimer =
    'Estimated depth from a 2023 survey. Not a depth sounder and not for '
    'navigation. Water level, silt, rocks, trees, and GPS error can make the '
    'real depth much less than shown.';
const notAffiliated =
    'Not affiliated with Lake Pueblo State Park, Colorado Parks and Wildlife, '
    'or the Bureau of Reclamation.';

String credit(String publisher, int year, String license) =>
    'Survey data: $publisher, $year. $license.';
const termsTitle = 'Terms of service';
const privacyTitle = 'Privacy policy';
const licensesTitle = 'Licenses';
const surveyLicense =
    'Lake floor data: Bureau of Reclamation, "Pueblo Reservoir (Colorado) '
    'Sedimentation Survey Geospatial Data 2023". CC0 1.0, a public domain '
    'dedication.\n\n'
    'This app keeps the survey\'s own cells. Elevations are rounded to 0.1 ft, '
    'and ground above 4900 ft is left out. Reclamation provides the data "as '
    'is" and is not responsible for any mistake made in preparing it.';

// The menu.
const settingsTitle = 'Settings';
const helpTitle = 'Help';
const aboutTitle = 'About';

// Links, which open in the phone's browser.
const sourceCodeUrl = 'https://github.com/Rogue-Tinkerer-LLC/pueblo';
const sourceCodeLabel = 'Source code';
const issuesUrl = 'https://github.com/Rogue-Tinkerer-LLC/pueblo/issues';
const issuesLabel = 'Ask a question or report a problem';
const noBrowser = 'No browser opened. The address is shown on the page.';

// Agreeing to the terms before first use.
const mustAgree = 'You must agree to these terms to use the app.';
const mustAgreeAgain =
    'The terms have changed. You must agree to the new ones to use the app.';
const agree = 'I agree';

// The circled i beside a label.
String explain(String label) => 'Explain $label';
const close = 'Close';

// In place of the depth.
const waitingForGps = 'Waiting for GPS.';
String lostGps(String age) =>
    'No recent GPS position, so there is no depth. The last one was $age.';
const locationOff =
    "Location is off. Turn it on in the phone's settings to see the depth.";
const permissionDenied =
    'This app needs your location to look up the depth. Allow it in the '
    "phone's settings. Your position never leaves the phone.";
const approximateOnly =
    'This app needs your precise location to look up the depth. Allow it in '
    "the phone's settings.";
String poorAccuracy(int feet) =>
    'GPS is too rough here to give a depth. It is only accurate to $feet ft.';
const levelTooLow =
    'No depth: the level in use looks too low. Check the water level.';
const needsLevel = 'Set the water level below to show the depth.';
const noReading =
    'The survey does not cover this spot, so there is no depth here.';
const dryOrVeryShallow = 'Dry or very shallow';
const underOneFoot = 'Less than 1 ft';
String feet(int feet) => '$feet ft';

String shallowestLabel(int radius) => 'Shallowest within $radius ft';
const shallowestInfo =
    'The least depth the survey shows within the GPS accuracy around you, but '
    'no farther than 98 ft away. The boat may be outside that circle. Plan on '
    'this number, not the larger one.';
String wideAccuracy(int accuracy, int radius) =>
    'GPS accuracy is poor: $accuracy ft. The boat could be outside the '
    '$radius ft searched for the shallowest spot.';

// Setting the level.
const levelLabel = 'Water level (ft)';
const levelInfo =
    "Type today's water level and press Use, or use one of the two Set "
    'buttons. The level is good for 7 days. Without one, GPS gives a rough '
    'level after a few minutes in water at least 10 ft deep.';
const useLevel = 'Use';
const clearLevel = 'Clear';
const setAtEdge = "Set at water's edge";
const edgeInfo =
    'Stand where the water meets the land, then press the button. The level '
    'is set to the height of the ground there. Standing uphill from the water '
    'makes the depth read too deep.';
const setFromGps = 'Set from GPS';
const setFromGpsInfo =
    'Saves the level worked out from GPS height. It needs 2 minutes of '
    'readings taken on the water, where it is at least 10 ft deep. $_gpsRough '
    'Use it only when you have no better level.';
const _gpsRough =
    'The result is rough, because GPS height can be off by tens of feet.';
const gpsNotStarted =
    'Set from GPS needs 2 minutes on water at least 10 ft deep.';
String gpsNotReady(String timeLeft) =>
    'Set from GPS needs about $timeLeft more on the water.';
String gpsLevelOutOfRange(int feet) =>
    'GPS puts the level at $feet ft, which this lake cannot reach. The level '
    'was not changed.';
String levelOutOfRange(String min, String max) =>
    'Enter a level from $min to $max ft.';
const detectNeedsGps = 'No good GPS position yet. Try again in a moment.';
const detectOffGrid =
    'The survey does not cover this spot. This button only works standing at '
    "the water's edge.";
const detectTooHigh =
    'This spot is above the full lake. This button only works standing at the '
    "water's edge.";
const overWater =
    'The phone looks to be over water. This button only works standing at the '
    "water's edge. The level was not changed.";
String steepBank(int spread) =>
    'The bank is steep here, so this level could be off by $spread ft '
    'or more. Try again on a gentler spot.';

// The level in use.
const levelInUseLabel = 'Level in use';
String typedLevel(String feet, String age) => '$feet ft, typed $age';
String detectedLevel(String feet, String age) =>
    "$feet ft, set at the water's edge $age";
String setGpsLevel(String feet, String age) =>
    '$feet ft, rough, set from GPS $age';
String gpsLevel(String feet) => 'About $feet ft, rough, from GPS';
const noLevel = 'None yet';
String staleLevel(String feet, String age) =>
    'None. The saved level, $feet ft, was set $age. It is too old to use.';

// Settings.
const phoneHeightLabel = 'Phone height above water (ft)';
const phoneHeightInfo =
    'Only used for a level from GPS. If this number is too low, the depth '
    'reads too deep. It does not change a level you already set from GPS.';
String phoneHeightOutOfRange(String min, String max, String inUse) =>
    'Enter a height from $min to $max ft. Still using $inUse ft.';

// Help, along with the explanations above and below.
const helpLevelTitle = 'Setting the water level';
const helpTypeTitle = 'Type it';
const helpType =
    'The best choice when you can look up the published level. Type it and '
    'press Use. A typing mistake or an old level makes every depth wrong.';
const helpNoLevelTitle = 'If you do not set a level';
const helpNoLevel =
    'GPS gives a rough level after a few minutes in water at least 10 ft '
    'deep. A level you set is used for 7 days. After that the app asks again.';
const helpReadingsTitle = 'What the readings mean';
const helpDepthTitle = 'Depth';
const helpDepth =
    'The water level minus the lake floor at your GPS position, rounded down '
    'to a whole foot. It is worked out from a survey, not measured.';
const helpShallowestTitle = 'Shallowest nearby';
const helpUnknownTitle = 'What the app cannot know';
const helpBottomTitle = 'What is on the bottom now';
const helpBottom =
    'The survey is from 2023. The app does not know about silt, rocks, trees, '
    'or anything else that has moved or built up since. The real depth can be '
    'much less than shown.';
const helpPositionTitle = 'Exactly where you are';
const helpPosition =
    'GPS can be off by many feet. Over a steep floor, that changes the depth a '
    'lot.';
const helpWrongLevelTitle = 'Whether the level is right';
const helpWrongLevel =
    'If you are moving fast over ground the app reads as dry or under 2 ft, it '
    'says the level looks too low and hides the depth. It cannot tell when the '
    'level is too high, which makes every depth read too deep.';
const helpSupportTitle = 'Questions and problems';

// The rest of the readings.
const speedLabel = 'Speed';
String speed(int mph) => '$mph mph';
const headingLabel = 'Heading';
const headingInfo =
    'When the boat is moving, this is the direction it is going, from true '
    'north. Otherwise it is where the phone points, from magnetic north. Do '
    'not steer by it.';
String gpsHeading(String heading) => '$heading true (GPS)';
String compassHeading(String heading) => '$heading magnetic (compass)';
const accuracyLabel = 'GPS accuracy';
const accuracyInfo =
    'How close the phone thinks its position is. The boat can be farther off '
    'than this.';
const positionLabel = 'Position';
String position(String lat, String lon) => '$lat, $lon';
const floorLabel = 'Lake floor here';
const floorInfo =
    'The elevation of the lake floor at this spot, from the 2023 survey. The '
    'depth is the water level minus this number.';
String floorHere(String feet) => '$feet ft';

// For comparing GPS against the published gauge.
const gpsLevelLabel = 'GPS level';
const gpsLevelInfo =
    'The water level worked out from GPS height. $_gpsRough Steady readings '
    'can still be wrong. Compare it with the published level.';
String gpsEstimate(int feet, int spread, int minutes) =>
    'About $feet ft, rough. Steady to $spread ft over $minutes min.';
const noGpsEstimate = 'Not enough readings on the water yet';
const rawHeightLabel = 'Raw GPS height';
const rawHeightInfo =
    'The height the phone reports, in meters, before the app converts it. '
    'Android measures it from the ellipsoid and iPhone from sea level. The '
    'two are about 61 ft apart here.';
String rawEllipsoidal(String metres, String accuracy) =>
    '$metres m, ellipsoidal, $accuracy';
String rawMeanSeaLevel(String metres, String accuracy) =>
    '$metres m, above mean sea level, $accuracy';
String verticalAccuracy(String metres) => 'vertical accuracy $metres m';
const noVerticalAccuracy = 'vertical accuracy not reported';
const noRawHeight = 'None right now';
