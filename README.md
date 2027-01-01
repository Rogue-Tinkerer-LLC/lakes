# Colorado Lake Depths

[![License: MPL 2.0](https://img.shields.io/badge/license-MPL--2.0-blue)](LICENSE)
[![Dart ^3.14.4](https://img.shields.io/badge/Dart-%5E3.14.4-blue?logo=dart)](https://dart.dev)

Colorado Lake Depths is a depth map of seven lakes for Android and iPhone. Pueblo Reservoir, Shadow
Mountain Lake, Blue Mesa Reservoir, Clear Creek Reservoir, Lake Isabel, and Pinewood Reservoir are in
Colorado. Navajo Reservoir is in New Mexico and Colorado. The app is for reference only. It shows
estimated depths, worked out from a survey of each lake floor and the lake's water level.

**Estimate only. Not for navigation.** Nothing in the app measures the water. We make no claim about
how accurate any depth is, or that any water is safe.

<p>
  <a href="https://apps.apple.com/us/app/lake-pueblo/id6853307390"><img alt="Download on the App Store" src="docs/badges/app-store.svg" width="162"></a>
  <a href="https://play.google.com/store/apps/details?id=com.roguetinkerer.lakes"><img alt="Get it on Google Play" src="docs/badges/google-play.png" width="181"></a>
</p>

Not affiliated with Lake Pueblo State Park, Colorado Parks and Wildlife, the State of Colorado, New
Mexico State Parks, the State of New Mexico, Larimer County, Pueblo Water, the Bureau of Reclamation,
the U.S. Geological Survey, the U.S. Army Corps of Engineers, the National Park Service, or the U.S.
Forest Service.

## What it shows

- The estimated depth at your phone's position, and the least depth the survey shows nearby
- A map of each lake in shades of blue, where darker is deeper. Pinch to zoom, drag to move, and tap a
  place to see its estimated depth
- Your boat on the map, as an arrow that shows your heading
- Your speed, while you move over the lake

The water level comes from the lake gauge, or you can type one in. Each map is stored in the app, so it
needs no signal once it has a level for that lake. A level is used for up to 7 days, or less at some
lakes.

## Privacy

There are no accounts, no ads, and no tracking, and the app does not send your position anywhere. Its
only use of the network is to look up the lake levels. It asks our own server, which gets them from
the gauges below. One request is for every lake, so it does not say which one you are at. The full
[privacy policy](PRIVACY.md) and [terms of service](TERMS.md) are in the app too.

## Data sources

- **Pueblo Reservoir lake floor:** Bureau of Reclamation,
  [Pueblo Reservoir (Colorado) Sedimentation Survey Geospatial Data 2023](https://data.usbr.gov/catalog/4596/item/133939).
  CC0 1.0. Reclamation provides the data "as is" and is not responsible for any mistake made in
  preparing it.
- **Pueblo Reservoir water level:**
  [gauge 07099350](https://waterdata.usgs.gov/monitoring-location/USGS-07099350/).
  Credit: U.S. Geological Survey. Recent readings are provisional and may be revised.
- **Pueblo Reservoir backup water level:** Colorado Division of Water Resources,
  [station PUERESCO](https://dwr.state.co.us/Tools/Stations/PUERESCO), from U.S. Geological Survey
  gauge 07099350. The state's disclaimer is in the [terms of service](TERMS.md).
- **Shadow Mountain Lake floor:** Bureau of Reclamation,
  [Shadow Mountain Lake (Colorado) Sedimentation Survey Geospatial Data 2019](https://data.usbr.gov/catalog/8066/item/134218).
  CC0 1.0. Reclamation provides the data "as is" and is not responsible for any mistake made in
  preparing it.
- **Shadow Mountain Lake water level:** Colorado Division of Water Resources, [station SHARESCO](https://dwr.state.co.us/Tools/Stations/SHARESCO).
- **Blue Mesa Reservoir lake floor:** Bureau of Reclamation,
  [Blue Mesa Reservoir 2019 Sedimentation Survey](https://www.usbr.gov/tsc/techreferences/reservoir.html).
  Public domain, a work of the U.S. Government. Reclamation gives no warranty with its report on the
  survey, and is not responsible for any mistake made in preparing the data.
- **Blue Mesa Reservoir water level:** Colorado Division of Water Resources,
  [station BLMRESCO](https://dwr.state.co.us/Tools/Stations/BLMRESCO).
- **Navajo Reservoir lake floor:** Bureau of Reclamation,
  [Navajo Reservoir 2019 Sedimentation Survey](https://www.usbr.gov/tsc/techreferences/reservoir.html).
  Public domain, a work of the U.S. Government. Reclamation gives no warranty with its report on the
  survey, and is not responsible for any mistake made in preparing the data. The app merges the
  survey's 5 ft cells into 10 ft cells, each with the highest floor in it.
- **Navajo Reservoir water level:** U.S. Army Corps of Engineers,
  [Navajo](https://water.usace.army.mil/overview/spa/locations/navajo).
- **Clear Creek Reservoir lake floor:** U.S. Geological Survey,
  [Gridded bathymetry data of Clear Creek Reservoir, Chaffee County, Colorado, 2016](https://doi.org/10.5066/F7R49P0H).
  The U.S. Geological Survey gives no warranty for this data. The app merges the survey's 1 ft cells into
  5 ft cells, each with the highest floor in it.
- **Clear Creek Reservoir water level:** Colorado Division of Water Resources,
  [station CLRRESCO](https://dwr.state.co.us/Tools/Stations/CLRRESCO).
- **Lake Isabel floor:** Bureau of Reclamation,
  [Lake Isabel 2012 Reservoir Survey](https://www.usbr.gov/tsc/techreferences/reservoir.html).
  Public domain, a work of the U.S. Government. Reclamation gives no warranty with its report on the
  survey, and is not responsible for any mistake made in preparing the data. The app makes the floor
  from the survey's soundings.
- **Lake Isabel water level:** Colorado Division of Water Resources,
  [station LKISBLCO](https://dwr.state.co.us/Tools/Stations/LKISBLCO).
- **Pinewood Reservoir lake floor:** Bureau of Reclamation,
  [Pinewood Reservoir - Rattlesnake Dam 2012 Bathymetric Survey](https://www.usbr.gov/tsc/techreferences/reservoir.html).
  Public domain, a work of the U.S. Government. Reclamation gives no warranty with its report on the
  survey, and is not responsible for any mistake made in preparing the data. The app makes the floor
  from the survey's soundings.
- **Pinewood Reservoir water level:** Colorado Division of Water Resources,
  [station PINRESCO](https://dwr.state.co.us/Tools/Stations/PINRESCO).

## Building from source

You need [Flutter](https://docs.flutter.dev/get-started/install) with Dart 3.14.4 or later. Flutter
3.50.4 is known to work.

```
flutter pub get
flutter test
flutter run
```

To try a debug build away from the lake, give it a position:

```
flutter run --dart-define=FAKE_FIX=38.2700,-104.7800
```

The survey grids are already in `assets/lakes/`. The tool in `tools/grid` rebuilds them from
Reclamation's and the U.S. Geological Survey's data. See [its README](tools/grid/README.md).

## Support

Please ask questions, report problems, and suggest changes on the
[issues page](https://github.com/Rogue-Tinkerer-LLC/lakes/issues).

## License

Copyright 2026 Rogue Tinkerer, LLC

Licensed under the [Mozilla Public License 2.0](LICENSE).

The [Inter](https://github.com/rsms/inter) font keeps its own license, the
[SIL Open Font License 1.1](assets/fonts/Inter-LICENSE.txt).

This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0. If a copy of the
MPL was not distributed with this file, You can obtain one at <https://mozilla.org/MPL/2.0/>.
