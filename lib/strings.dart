/// Everything the app says, in one place.
library;

const appName = 'Lake Pueblo';
const appSubtitle = 'Depth Finder';

const disclaimer =
    'Estimated depth from a 2023 survey. Not a depth sounder and not for '
    'navigation. Water level, silt, rocks, trees, and GPS error can make the '
    'real depth much less than shown.';
const notAffiliated =
    'Not affiliated with Lake Pueblo State Park, Colorado Parks and Wildlife, '
    'or the Bureau of Reclamation.';

String credit(String publisher, int year, String license) =>
    'Survey data: $publisher, $year. $license.';

// In place of the depth.
const waitingForGps =
    'Waiting for GPS. The depth will show once there is a position.';
String lostGps(String age) =>
    'No recent GPS position, so there is no depth. The last one was $age.';
const locationOff = 'Location is off. Turn it on in Settings to see the depth.';
const permissionDenied =
    'This app needs your location to look up the depth. Allow it in Settings. '
    'Your position never leaves the phone.';
const approximateOnly =
    'This app needs your precise location to look up the depth. Allow precise '
    'location in Settings.';
String poorAccuracy(int feet) =>
    'GPS is too rough here to give a depth. It is only accurate to $feet ft.';
const levelTooLow =
    'The level in use looks too low, so no depth is shown. The boat is moving '
    'over ground the app reads as dry or under 2 ft. Check the level.';
const needsLevel =
    'There is no current water level, so there is no depth. Set one below.';
const noReading =
    'The survey does not cover this spot, so there is no depth here.';
const dryOrVeryShallow = 'Dry or very shallow';
const underOneFoot = 'Less than 1 ft';
String feet(int feet) => '$feet ft';

String shallowest(int radius, String depth) =>
    'Shallowest within $radius ft: $depth';
String wideAccuracy(int accuracy, int radius) =>
    'GPS accuracy is poor: $accuracy ft. The boat could be outside the '
    '$radius ft searched for the shallowest spot.';

// The level in use.
String typedLevel(String feet, String age) => 'Level $feet ft, typed $age';
String detectedLevel(String feet, String age) =>
    "Level $feet ft, set at the water's edge $age";
String setGpsLevel(String feet, String age) =>
    'Level $feet ft, rough, set from GPS $age';
String gpsLevel(int feet, int spread, int minutes) =>
    'Level about $feet ft from GPS. ${_rough(spread, minutes)}';
String _rough(int spread, int minutes) =>
    'Rough: GPS height can be off by tens of feet. Readings steady to '
    '$spread ft over $minutes min.';
const noLevel =
    "Type today's water level, or use one of the two Set buttons. After a few "
    'minutes in water at least 10 ft deep, GPS will give a rough one.';
String staleLevel(String feet, String age) =>
    'The saved level, $feet ft, was set $age. It is too old to use.';

// Setting the level.
const levelHeading = 'Water level';
const levelLabel = 'Water level (ft)';
const setAtEdge = "Set at water's edge";
const edgeInstruction =
    "To set at water's edge, stand where the water meets the land. Standing "
    'uphill from the water makes the depth read too deep.';
const setFromGps = 'Set from GPS';
const gpsNotStarted =
    'Set from GPS needs 2 minutes of GPS height readings taken on the water, '
    'where it is at least 10 ft deep.';
String gpsNotReady(String timeLeft) =>
    '$gpsNotStarted About $timeLeft still needed.';
String gpsLevelOutOfRange(int feet) =>
    'GPS puts the level at $feet ft, which this lake cannot reach. The level '
    'was not changed.';
const useLevel = 'Use this level';
const clearLevel = 'Clear';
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
const phoneHeightLabel = 'Phone height above water (ft)';
const phoneHeightHelp =
    'Entering less than the real height makes the depth read too deep. '
    'Changing this does not change a level already set from GPS.';
String phoneHeightOutOfRange(String min, String max, String inUse) =>
    'Enter a height from $min to $max ft. Still using $inUse ft.';

// The rest of the readings.
String speed(int mph) => 'Speed: $mph mph';
String gpsHeading(String heading) => 'Heading: $heading (true, GPS course)';
String compassHeading(String heading) =>
    'Heading: $heading (magnetic, compass)';
String gpsAccuracy(int feet) => 'GPS accuracy: $feet ft';
String position(String lat, String lon) => 'Position: $lat, $lon';
String floorHere(String feet) => 'Lake floor here: $feet ft elevation';

// For comparing GPS against the published gauge.
const gpsCheckHeading = 'GPS height check';
String gpsEstimate(int feet, int spread, int minutes) =>
    'GPS level about $feet ft. ${_rough(spread, minutes)}';
const noGpsEstimate = 'GPS level: not enough readings on the water yet';
String rawEllipsoidal(String metres, String accuracy) =>
    'Raw GPS height: $metres m, ellipsoidal, $accuracy';
String rawMeanSeaLevel(String metres, String accuracy) =>
    'Raw GPS height: $metres m, above mean sea level, $accuracy';
String verticalAccuracy(String metres) => 'vertical accuracy $metres m';
const noVerticalAccuracy = 'vertical accuracy not reported';
const noRawHeight = 'Raw GPS height: none right now';
