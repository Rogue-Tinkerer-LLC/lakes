/// Everything the app says, in one place.
library;

const appName = 'Colorado Lake Depths';

/// Under every reading, and next to every map.
const caution = 'Estimate only. Not for navigation.';

/// Under the caution, on a lake whose level moves fast.
const fastLevel = 'This lake rises and falls fast. Depths may read too deep.';

/// Under the caution, on a lake whose survey is soundings.
const betweenLines =
    'Depths here are estimated between survey lines. Rocks there may be missed.';

// About.
String version(String name, String build) => 'Version $name ($build)';
String disclaimer(int year) =>
    'Estimated depth from a $year survey. Not a depth sounder and not for '
    'navigation. Water level, silt, rocks, trees, and GPS error can make the '
    'real depth much less than shown.';
const notAffiliated =
    'Not affiliated with Lake Pueblo State Park, Colorado Parks and Wildlife, '
    'the State of Colorado, New Mexico State Parks, the State of New Mexico, '
    'Larimer County, Pueblo Water, the Bureau of Reclamation, the U.S. '
    'Geological Survey, the U.S. Army Corps of Engineers, the National Park '
    'Service, or the U.S. Forest Service.';

String credit(String publisher, int year, String license) =>
    'Survey data: $publisher, $year. $license.';
String surveyLicense({
  required String publisher,
  required String title,
  required String license,
  required String highestFloorFt,
  required String cellFt,

  /// Null when the cells are the survey's own.
  String? surveyCellFt,

  /// Whether the survey is soundings, and has no cells.
  bool fromSoundings = false,
}) {
  final (terms, reclamationWarranty) = switch (license) {
    'CC0-1.0' => (
      'CC0 1.0, a public domain dedication',
      'Reclamation provides the data "as is" and is not responsible for any '
          'mistake made in preparing it.',
    ),
    // Its data comes with no terms. Only the report on the survey has any.
    'Public Domain' => (
      'Public domain, a work of the U.S. Government',
      'Reclamation gives no warranty with its report on the survey, and is not '
          'responsible for any mistake made in preparing the data.',
    ),
    _ => (
      license,
      'Reclamation is not responsible for any mistake made in preparing the '
          'data.',
    ),
  };
  final warranty = publisher == 'U.S. Geological Survey'
      ? 'The U.S. Geological Survey gives no warranty for this data. Neither it '
            'nor the U.S. Government is liable for damages from its use.'
      : reclamationWarranty;
  final cells = fromSoundings
      ? "This app makes the lake floor from the survey's soundings. Each "
            '$cellFt ft cell takes the shallowest of the measurements around it. '
            'Elevations are rounded up to 0.1 ft'
      : surveyCellFt == null
      ? "This app keeps the survey's own cells. Elevations are rounded up to "
            '0.1 ft'
      : "This app merges the survey's $surveyCellFt ft cells into $cellFt ft "
            'cells, each with the highest floor in it. Elevations are rounded '
            'up to 0.1 ft';
  return 'Lake floor data: $publisher, "$title". $terms.\n\n'
      '$cells, '
      'and ground above $highestFloorFt ft is left out. $warranty';
}

/// The number alone, as the survey's own pages show it.
String _gaugeNumber(String station) => station.replaceFirst('USGS-', '');
String usgsCredit(String station) =>
    'Water level data: gauge ${_gaugeNumber(station)}. Credit: U.S. Geological '
    'Survey.';
String usgsStationUrl(String station) =>
    'https://waterdata.usgs.gov/monitoring-location/$station/';
const usgsNote =
    'Recent USGS readings are provisional. They have not received final '
    'approval and may be revised. You use them at your own risk.';
String stateCredit(String station, {String? fromUsgs}) =>
    'Water level data: Colorado Division of Water Resources, station $station'
    '${fromUsgs == null ? '' : ', from U.S. Geological Survey gauge '
              '${_gaugeNumber(fromUsgs)}'}.';
String stateStationUrl(String station) =>
    'https://dwr.state.co.us/Tools/Stations/$station';

String usaceCredit(String location) =>
    'Water level data: U.S. Army Corps of Engineers, $location.';
String usaceLocationUrl(String office, String location) =>
    'https://water.usace.army.mil/overview/${office.toLowerCase()}/locations/'
    '${location.toLowerCase()}';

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

// The menu.
const mapsTitle = 'Maps';
const settingsTitle = 'Settings';
const aboutTitle = 'About';
const helpTitle = 'Help';
const termsTitle = 'Terms of service';
const privacyTitle = 'Privacy policy';
const licensesTitle = 'Licenses';
const dedication =
    'This app is dedicated to Travis Thomsen, my brother in Christ.';

// Settings.
const keepScreenOnTitle = 'Keep the screen on';
const keepScreenOnCost = 'Uses more battery.';
const keepScreenOnChargingTitle = 'Keep the screen on while charging';

// Links, which open in the phone's browser.
const sourceCodeUrl = 'https://github.com/Rogue-Tinkerer-LLC/lakes';
const sourceCodeLabel = 'Source code';
const issuesUrl = 'https://github.com/Rogue-Tinkerer-LLC/lakes/issues';
const issuesLabel = 'Ask a question or report a problem';
const noBrowser = 'No browser opened. The address is shown on the page.';
const noBrowserSeeAbout =
    'No browser opened. The address is shown on the About page.';

// Agreeing to the terms before first use.
const mustAgree =
    'You must agree to these terms to use the app. Please read sections 3 to 6. '
    'They say how wrong the depth can be, what is up to you, and what we are not '
    'liable for.';
const mustAgreeAgain =
    'The terms have changed. You must agree to the new ones to use the app. Please '
    'read sections 3 to 6. They say how wrong the depth can be, what is up to '
    'you, and what we are not liable for.';
const agree = 'I agree';
const pageNotLoaded = 'This page could not be loaded. Reinstall the app.';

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
    'To show the depth where you are, the app needs your location. Allow it in the '
    "phone's settings. The app does not send it anywhere.";
const approximateOnly =
    'To show the depth where you are, the app needs your precise location. Allow '
    "it in the phone's settings.";
String poorAccuracy(int feet) =>
    'GPS is too rough here to give a depth. The phone puts its error at '
    '$feet ft.';
const levelTooLow =
    'No depth: the level in use looks too low. Check the water level.';
const enterLevel = 'Enter the water level.';
const noReading =
    'The app has no lake floor data for this location, so there is no depth '
    'reading available.';
const dryOrVeryShallow = 'Dry or very shallow';
const underOneFoot = 'Under 1 ft';
String feet(int feet) => '$feet ft';
String miles(int miles) => miles == 1 ? '1 mile' : '$miles miles';

const shallowestLabel = 'Shallow';
String shallowest(String depth, int radius) =>
    '$depth within a $radius ft radius';
const dry = 'Dry';
const shallowestInfo =
    'The least depth the survey shows within the distance given. That distance '
    'is how close the phone thinks its GPS position is, up to 98 ft. It is also '
    '98 ft when the phone does not say. The boat can be farther off than that.';
String wideAccuracy(int accuracy, int radius) =>
    'GPS accuracy is poor: $accuracy ft. The boat could be outside the '
    '$radius ft searched for the shallowest spot.';

// The map.

/// For a tap. Either the survey missed the spot, or its ground is too high to
/// be in the grid.
const noData = 'No data here';
const recenter = 'Center on the boat';

/// For a screen reader.
const mapLabel = 'Map';
const northUp = 'North is up';

/// Under the boat.
String speed(int mph) => '$mph mph';

/// For the button that opens the level, when there is none.
const levelNeeded = 'Water level needed';

// Setting the level.
const levelLabel = 'Water level';
String levelInfo(String limit) =>
    'The app looks up the gauge level and shows it in fainter text. A '
    'level you enter replaces it for $limit. The line under the field says '
    'where the level came from and how old it is. Without a level there is no '
    'depth.';
const ft = 'ft';
const clearLevel = 'Clear the field';
String levelOutOfRange(String min, String max) => 'Enter $min to $max ft.';
String levelOffBothScales(
  String min,
  String max,
  String gaugeMin,
  String gaugeMax,
) => 'Enter $min to $max ft, or $gaugeMin to $gaugeMax on the gauge.';

// The gauges' own pages, under the level.
const checkGaugeTitle = 'Check the gauge';
String usgsPage(String station) => 'USGS gauge ${_gaugeNumber(station)}';
String statePage(String station) => 'Colorado DWR station $station';
String usacePage(String location) => 'Corps of Engineers: $location';

// Where the level in use came from.
String typedLevel(String age) => 'Entered $age';
String usgsLevel(String age) => 'USGS gauge, $age';
String stateLevel(String age) => 'State gauge, $age';
String usaceLevel(String age) => 'Army Corps gauge, $age';

/// Where the gauge's page gives the height above its own zero.
String levelOnGauge(String feet, String gauge) => '$feet ft (gauge $gauge)';

/// The time is the phone's own, with the date unless that is today.
String levelUntil(String time) => 'Applied until $time';

// Help, along with the explanations above and below.
const helpLevelTitle = 'Setting the water level';
const helpAnchorTitle = 'The anchor button';
const helpAnchor =
    'Tap the anchor at the top right to see the water level or to enter one. '
    'Tap it again, or tap the map, to go back. A level out of range keeps the '
    'field open once, to tell you why. When the app has no water level, the '
    'anchor flashes and shows a !, and the field opens by itself once.';
const helpGaugeTitle = 'Lake gauge';
const usgs = 'the U.S. Geological Survey';
const state = 'the State of Colorado';
const usace = 'the U.S. Army Corps of Engineers';
String helpGauge(String agency, {String? backup}) =>
    'The app looks up the level while it is open. It asks our server, which '
    'gets the gauge readings from $agency'
    '${backup == null ? '' : ', with $backup as backup'}. The level is the '
    'middle of several recent readings. Tap the anchor to see the level. When '
    'the field is empty, the fainter text in it is the level in use. The line '
    'under it says where the level came from and how old it is. The level '
    'comes from readings that government agencies publish. We provide it as a '
    'courtesy. We do not check it against the lake, and we are not responsible '
    'for its accuracy.';
const helpLookupTitle = 'If the lookup fails';
String helpLookup(String limit) =>
    'If the app cannot reach our server, it keeps using the last gauge level '
    'for up to $limit. If our server answers that it has no level for that '
    'lake, the app stops using the last gauge level. If the phone\'s clock is '
    'far ahead, the level can look too old to use.';
const helpTypeTitle = 'Your own level';

/// With [onGauge], the gauge's page gives the height above its own zero.
String helpType(String limit, {bool onGauge = false}) =>
    'A level you enter replaces the gauge level. It is used for $limit, or until '
    'you enter another. '
    '${onGauge ? 'Enter the number the gauge page gives, or the elevation of '
              'the lake surface, in feet.' : 'Enter the elevation of the lake '
              'surface in feet, as the gauge pages give it.'} '
    'The X only clears the field so you can type. It does not bring the gauge '
    'level back. A typing mistake or an old level makes every depth wrong.';
const helpNoLevelTitle = 'Enter the water level';
const helpNoLevel =
    'This message means the app has no level, so it cannot show a depth or '
    'the map. The links under the water level field open the gauge pages, '
    "where you can find today's level. Type it in the water level field. If "
    'the field is not showing, tap the anchor at the top right.';
const helpReadingsTitle = 'What the readings mean';
const helpDepthTitle = 'Depth';
const helpDepth =
    'The water level minus the lake floor at your GPS position, rounded down '
    'to a whole foot. It is worked out from a survey, not measured.';
const helpMapTitle = 'The map';
const helpMapMoveTitle = 'Moving it';
const helpMapMove =
    'Drag the map to move it, and pinch to zoom from close in to the whole '
    'lake. Tap a place to see its estimated depth. After you drag the map, a '
    'button in the corner centers it on the boat again. When the app opens, the '
    'map stays empty for up to 10 seconds while it waits for a good GPS '
    'position. If none comes, it shows the whole lake.';
const helpMapShadesTitle = 'Shades of blue';
const helpMapShades =
    'Darker is deeper. The key at the bottom says which depths each shade '
    'means. Up to 10 ft, the shades are the same in every view. Past that, '
    'they change as the boat or the view moves, with the smallest steps between '
    'shades for the most common depths near the middle of the map. The last '
    'number is the deepest water the survey shows at this level. Dots inside a '
    'shade are steps within it. More dots of the lighter shade mean shallower '
    'water. '
    'Zoomed far out, there are no dots.';
const helpMapMarksTitle = 'Lines, gray, and the star';
const helpMapMarks =
    'Slanted lines mark depths under 3 ft, the first part of the key. The line '
    'along the shore is where the water should end. Gray is dry or was not '
    'surveyed. The star with an N shows north.';
const helpMapBoatTitle = 'The boat';
const helpMapBoat =
    'The arrow shows where the phone points. Above 2 mph, it shows where the '
    'boat is going, if GPS can tell. With no heading, the boat is a dot. Its '
    'speed is under it while it moves over water. The circle around it is how '
    'close the phone thinks its GPS position is. Without a good GPS position, '
    'the map shows no boat. Do not steer by the map or the arrow.';
const helpMapWrongTitle = 'How it can be wrong';
const helpMapWrong =
    'The map uses the same survey and water level as the depth, so it is wrong '
    'wherever they are. Zoomed out, each point shows the shallowest spot in a '
    'wider area, and small features run together.';
const helpBatteryTitle = 'Battery use';
const helpBattery =
    'If you allow location, the app uses GPS the whole time it is open. This '
    'uses more battery.';
const helpUnknownTitle = 'What the app cannot know';
const helpBottomTitle = 'What is on the bottom now';
String helpBottom(int year) =>
    'The survey is from $year. The app does not know about silt, rocks, trees, '
    'or anything else that has moved or built up since. The real depth can be '
    'much less than shown.';
const helpPositionTitle = 'Exactly where you are';
const helpPosition =
    'GPS can be off by many feet. Over a steep floor, that changes the depth a '
    'lot.';
const helpWrongLevelTitle = 'Whether the level is right';
const helpWrongLevel =
    'If you go over 10 mph for 5 seconds where the app reads dry or under 2 ft, '
    'it says the level looks too low and hides the depth and the map. It misses '
    'some low levels. It cannot tell when the level is too high. That makes '
    'every depth read too deep.';
const helpSupportTitle = 'Questions and problems';
