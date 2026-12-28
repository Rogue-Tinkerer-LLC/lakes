/// Everything the app says, in one place.
library;

const appName = 'Lake Pueblo';
const appSubtitle = 'Depth Finder';
const mainTitle = '$appName $appSubtitle';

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
    'the State of Colorado, the Bureau of Reclamation, or the U.S. Geological '
    'Survey.';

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

const usgsCredit =
    'Water level data: gauge 07099350. Credit: U.S. Geological Survey.';
const usgsStationUrl =
    'https://waterdata.usgs.gov/monitoring-location/USGS-07099350/';
const usgsNote =
    'Recent USGS readings are provisional. They have not received final '
    'approval and may be revised. You use them at your own risk.';
const usgsLicense = '$usgsCredit\n\n$usgsNote';
const stateCredit =
    'Water level data: Colorado Division of Water Resources, station PUERESCO, '
    'from U.S. Geological Survey gauge 07099350.';
const stateStationUrl = 'https://dwr.state.co.us/Tools/Stations/PUERESCO';

/// The state's terms ask for these exact words.
const stateDisclaimer =
    'The data presented here may have been modified, processed, or '
    'incorporated into other data, products, or analyses, and may differ from '
    'the original source data obtained from the State of Colorado. The State '
    'of Colorado has not verified the appropriateness or accuracy of the '
    "data's use for this purpose. THE STATE OF COLORADO MAKES NO "
    'REPRESENTATIONS OR WARRANTY AS TO THE COMPLETENESS, ACCURACY, '
    'TIMELINESS, OR CONTENT OF ANY DATA MADE AVAILABLE UNDER THESE TERMS OF '
    'SERVICE. THE STATE OF COLORADO EXPRESSLY DISCLAIMS ALL WARRANTIES, '
    'WHETHER EXPRESS OR IMPLIED, INCLUDING ANY IMPLIED WARRANTIES OF '
    'MERCHANTABILITY OR FITNESS FOR A PARTICULAR PURPOSE. The source data is '
    'subject to change as corrections, modifications, and updates are made. '
    "Use of the data is at one's own risk.";
const stateLicense = '$stateCredit\n\n$stateDisclaimer';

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
const awaitingCalibration = 'Awaiting calibration.';
const noReading =
    'The survey does not cover this spot, so there is no depth here.';
const dryOrVeryShallow = 'Dry or very shallow';
const underOneFoot = 'Under 1 ft';
String feet(int feet) => '$feet ft';

const shallowestLabel = 'Shallow';
String shallowest(String depth, int radius) => '$depth within $radius ft';
const dry = 'Dry';
const shallowestInfo =
    'The least depth the survey shows within the GPS accuracy around you, but '
    'no farther than 98 ft away. The boat may be outside that circle. Plan on '
    'this number, not the larger one.';
String wideAccuracy(int accuracy, int radius) =>
    'GPS accuracy is poor: $accuracy ft. The boat could be outside the '
    '$radius ft searched for the shallowest spot.';

// Setting the level.
const levelLabel = 'Water level';
const levelInfo =
    'When the app opens, it looks up the level from the U.S. Geological '
    "Survey's gauge and shows it in fainter text. The State of Colorado is the "
    'backup. A level you enter replaces it and is used for 7 days.\n\n'
    'With no connection, the app uses the last gauge level for up to 7 days '
    "and shows its age. If it has none, type today's level, or use the "
    '$setAtEdge button. You can also leave the field blank to use the rough '
    'GPS level, marked ~. That takes 1 minute over water at least 10 ft deep. '
    'Until then the app shows "Awaiting calibration" instead of a depth.';
const noGpsLevel = 'No GPS level';
const ft = 'ft';
const clearLevel = 'Clear the water level';
const setAtEdge = "Set at water's edge";
const edgeInfo =
    'Stand where the water meets the land, then press the button. The level '
    'is set to the height of the ground there. Standing uphill from the water '
    'makes the depth read too deep.';
const gpsNotStarted = 'GPS lock requires 1 minute over open water.';
String gpsNotReady(String timeLeft) => 'Scanning for GPS. ETA $timeLeft.';
String levelOutOfRange(String min, String max) => 'Enter $min to $max ft.';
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

// Where the level in use came from.
String typedLevel(String age) => 'Entered $age';
String detectedLevel(String age) => "Set at the water's edge $age";
String usgsLevel(String age) => 'USGS gauge, $age';
String stateLevel(String age) => 'State gauge, $age';
const liveGpsLevel = 'Rough, using the GPS level';
const noLevel = 'No level in use';
String staleLevel(String age) => 'Set $age, too old to use';

// Settings.
const phoneHeightLabel = 'Phone height above water (ft)';
const phoneHeightInfo =
    'Only used for a level from GPS. If this number is too low, the depth '
    'reads too deep.';
String phoneHeightOutOfRange(String min, String max, String inUse) =>
    'Enter a height from $min to $max ft. Still using $inUse ft.';

// Help, along with the explanations above and below.
const helpLevelTitle = 'Setting the water level';
const helpGaugeTitle = 'Lake gauge';
const helpGauge =
    "The app looks up today's level when it opens. It comes from the U.S. "
    "Geological Survey's gauge at Pueblo Reservoir. If that lookup fails, the "
    'app asks the Colorado Division of Water Resources, which passes on the '
    'same gauge.\n\n'
    'The app takes the middle of the last 8 readings. It ignores them when they are far '
    'from the last 3 days, because the gauge is sometimes wrong.\n\n'
    'The level shows in the empty water level field in fainter text. A level '
    'you enter replaces it. Clear the field to go back to the gauge.\n\n'
    'With no connection, the app uses the last gauge level for up to 7 days '
    'and shows its age. The $setAtEdge button shows only when both '
    'lookups fail or there is no gauge level yet.';
const helpTypeTitle = 'Type it';
const helpType =
    'The best choice when the app has no gauge level and you can look up the '
    'published one. The app uses it as you type. A typing mistake or an old level makes every depth wrong.';
const helpNoLevelTitle = 'If there is no level';
const helpNoLevel =
    'With no gauge level and a blank field, the app uses the rough GPS level. '
    'That takes 1 minute over water at least 10 ft deep. Until then the app '
    'shows "Awaiting calibration" instead of a depth. A level you set is used '
    'for 7 days.';
const helpReadingsTitle = 'What the readings mean';
const helpDepthTitle = 'Depth';
const helpDepth =
    'The water level minus the lake floor at your GPS position, rounded down '
    'to a whole foot. It is worked out from a survey, not measured.';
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
    'north. A heading marked magnetic is where the phone points, from '
    'magnetic north. Do not steer by it.';
String magneticHeading(String heading) => '$heading (magnetic)';
const accuracyLabel = 'Accuracy';
const accuracyInfo =
    'How close the phone thinks its GPS position is. The boat can be farther off '
    'than this.';
const positionLabel = 'Position';

// For comparing GPS against the published gauge.
const gpsLevelLabel = 'GPS level';
const gpsLevelInfo =
    'The water level worked out from GPS height. The result is rough, because '
    'GPS height can be off by tens of feet. Compare it with the published '
    'level. With no gauge level, an empty water level field uses it after 1 '
    'minute over water at least 10 ft deep. Until then the app shows '
    '"Awaiting calibration" instead of a depth.';
const noGpsEstimate = 'None yet';
