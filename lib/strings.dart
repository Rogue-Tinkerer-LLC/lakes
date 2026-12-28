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
const waitingForGps = 'Waiting for GPS';
const locationOff = 'Location is off. Turn it on in Settings to see the depth.';
const permissionDenied =
    'This app needs your location to look up the depth. Allow it in Settings. '
    'Your position never leaves the phone.';
const approximateOnly =
    'This app needs your precise location to look up the depth. Allow precise '
    'location in Settings.';
const poorAccuracy = 'GPS is too rough here to give a depth.';
const levelTooLow =
    'The level in use looks too low. The boat is moving over ground the app '
    'reads as dry or under 2 ft. Check the level.';
const needsLevel = 'No water level yet';
const noReading = 'No reading';
const dryOrVeryShallow = 'Dry or very shallow';
const underOneFoot = 'Less than 1 ft';
String feet(int feet) => '$feet ft';

String shallowest(String depth) => 'Shallowest within GPS accuracy: $depth';

// The level in use.
String typedLevel(String feet, String age) => 'Level $feet ft, typed $age';
String detectedLevel(String feet, String age) =>
    'Level $feet ft, detected $age';
String gpsLevel(int feet, int spread) =>
    'Level about $feet ft from GPS, rough, plus or minus $spread ft';
const noLevel =
    "Type today's water level, or press Detect at the water's edge. After a "
    'few minutes on the lake, GPS will give a rough one.';
String staleLevel(String feet, String age) =>
    'The saved level, $feet ft, was set $age. It is too old to use.';

// Setting the level.
const levelLabel = 'Water level (ft)';
const detect = 'Detect';
const useLevel = 'Use this level';
const clearLevel = 'Clear';
String levelOutOfRange(String min, String max) =>
    'Enter a level from $min to $max ft.';
const detectNeedsGps = 'No GPS position yet. Try Detect again in a moment.';
const detectOffGrid =
    "The survey does not cover this spot. Try Detect at the water's edge.";
const detectTooHigh =
    "This spot is above the full lake. Try Detect at the water's edge.";
String steepBank(int spread) =>
    'The bank is steep here, so this level could be off by $spread ft. Try '
    'Detect again on a gentler spot.';
const phoneHeightLabel = 'Phone height above water (ft)';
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
