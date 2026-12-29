# Lake Pueblo Depth Map: Terms of Service

2026-12-30

## The short version

- **The depth is an estimate.** Nothing in the app measures the water under your boat.
- **It can be badly wrong.** The error can be more than the whole depth. The real depth can be less than any number shown.
- **It is a depth map, for reference only.** It is not a depth sounder and not for navigation. You are the operator. Watch the water, and carry a real depth sounder where depth matters.
- **We collect nothing.** The app looks up the lake level from the U.S. Geological Survey, with the State of Colorado as the backup. That is its only use of the network. Your position never leaves the phone.
- **The app is free and open source.** It comes with no warranty.

## 1. Agreement

These terms are between you and Rogue Tinkerer, LLC, a Colorado limited liability company ("we", "us"). They cover the Lake Pueblo app for Android and iPhone (the "App"). By using the App you accept these terms. If you do not accept them, please do not use the App.

If you are under 18, please use the App only with a parent or guardian who accepts these terms.

## 2. What the App is, and what it is not

The App is a depth map of Pueblo Reservoir, Colorado, for reference only. It shows estimated depths, including at your phone's position. The lake is also called Lake Pueblo.

The App does one subtraction:

> depth = water level - lake floor elevation at your GPS position

The lake floor comes from a 2023 Bureau of Reclamation survey that is stored in the App. The position comes from your phone. The water level comes from one of these:

- **A level you type.** This is usually a published gauge reading. A level you enter replaces the gauge level below, even when the gauge is newer.
- **The lake gauge.** The App looks this up from the U.S. Geological Survey (USGS), which runs the gauge. If that gives no usable level, it asks the Colorado Division of Water Resources, which passes on the same gauge. It uses neither if your phone's clock is far behind. The App uses the gauge level when you have not entered one.

A level you type is used for up to 7 days. A gauge level is used for up to 7 days from the time of the reading. The App goes by your phone's clock. The lookup can fail, and either agency can change or end it at any time. The App then uses the last gauge level it saved and shows its age. If it has none, you can enter a level. Without a level, the App shows no depth.

The App is **not**:

- a depth sounder, a sonar, or any other instrument that senses the bottom
- a nautical chart, or an aid to navigation
- a warning system for rocks, shoals, shallow water, or anything else
- a source of rescue or emergency help

If the App and your eyes disagree, go by your eyes. If the App and a working depth sounder disagree, go by the depth sounder.

## 3. How wrong the depth can be

**We make no claim about how accurate any depth is.** A depth can be wrong by more than the whole depth of the water, and the App can show water where there is none. The real depth can be less than any depth the App shows.

### 3.1 What can make it wrong

Any of these can, and they add up:

- **The survey.** It has errors of its own, larger at cliffs and undercut banks. Parts of the floor were filled in where soundings were few or missing. Some flat ground may be the water's surface on the day of the survey.
- **Changes since 2023.** Silt builds up, and a flood or wildfire can bring a lot at once. The App cannot see rocks, trees, stumps, wrecks, debris, docks, cables, or anything else that was missed, moved, or built.
- **Your position.** It depends on the phone, its case, the satellites, the weather, and nearby cliffs. Over a steep floor, a small error changes the depth a lot. The distance in the "Shallow" line is the phone's own guess at its error, up to 98 ft, and the boat can be farther off. The App still shows a depth until that guess passes 328 ft. It keeps the last position for up to 15 seconds after the GPS goes quiet.
- **The water level.** An error here moves every depth on the lake, and a level that is too high makes them all read too deep. A level gets old. The gauge or a published reading can be wrong for days, and the App's checks can miss it. You can mistype a level. A wrong phone clock makes its age wrong. Waves, wakes, and wind move the water. The "level looks too low" message misses some low levels and every high one.
- **The arrow and the speed.** Metal, motors, and speakers throw off the phone's compass, which turns the arrow on the map. Above 2 mph, the arrow follows the GPS course until you slow down. That is where the boat is going, not where the bow points. The correction from magnetic to true north is fixed, and the real one drifts. The speed comes from GPS and can be wrong too. Please do not steer by the arrow or the speed.
- **The phone and the App.** GPS can be jammed, faulty, or faked. Heat, cold, water, glare, or a dead battery can stop or freeze the App. The App, the phone's software, and our copy of the survey can have bugs. Nobody has checked the App against a depth sounder on the lake.

### 3.2 The map

All of that applies to every spot on the map. It is not a nautical chart, and it shows no routes, hazards, buoys, or markers.

- **Only the key under the map says what a shade of blue means.** Past 10 ft, the shades change as the boat or the view moves. Dots inside a shade are steps within it, and they are estimates too.
- **Nothing on the map marks safe water.** The shoreline and the slanted lines, which mark water under 3 ft, are estimates too.
- **Gray is dry land or a place the survey did not cover.** They look the same.
- **Zoomed out, the map is coarser.** Each point, and each depth you tap, is the shallowest spot in a wider area. Small features run together.
- **The boat can be in the wrong place or point the wrong way.** The circle around it is the phone's own guess at its error, and the boat can be outside it.

## 4. Your responsibility as the operator

You are in charge of your boat and the people on it. The App does not change that. You agree to:

- keep a proper lookout, and never let the App take your eyes off the water
- slow down, or stay away, wherever shallow water would be a problem
- use a working depth sounder, or another direct method, wherever the depth matters
- check the water level yourself
- obey buoys, signs, closures, speed limits, and the law, whatever the App shows
- carry the safety gear the law requires, and a way to call for help that is not this phone

Please do not use the App to decide where it is safe to swim, dive, jump, wade, anchor, run at speed, or walk on ice.

Boating is dangerous. People are injured and killed doing it. You accept that risk when you go out, with or without the App.

## 5. No warranty

THE APP AND ITS DATA ARE PROVIDED "AS IS", WITHOUT WARRANTIES OF ANY KIND, EXPRESS OR IMPLIED. THAT INCLUDES ANY WARRANTY OF TITLE, NON-INFRINGEMENT, MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE, OR ACCURACY.

In plain words, we do not promise that the App is right, that it will work, or that it suits what you want to do with it. Some places do not allow this kind of exclusion, so parts of it may not apply to you.

## 6. Limit of liability

TO THE FULLEST EXTENT THE LAW ALLOWS, WE ARE NOT LIABLE FOR ANY DAMAGES THAT COME FROM USING THE APP OR BEING UNABLE TO USE IT. THAT INCLUDES INJURY, DEATH, DAMAGE TO A BOAT OR OTHER PROPERTY, RESCUE AND TOWING COSTS, AND ANY DIRECT, INDIRECT, SPECIAL, INCIDENTAL, OR CONSEQUENTIAL DAMAGES.

In plain words, the App is free, and you use it at your own risk. Nothing in these terms limits liability that the law does not allow us to limit.

## 7. The source code

The App's code is open source under the Mozilla Public License, version 2.0. That license covers copying, changing, and sharing the code. Anyone who shares a changed version must also share their changes to our files under the same license. It has its own warranty disclaimer (section 6) and its own limit of liability (section 7). It does not cover the survey data, which section 9 describes. Nothing in these terms takes away a right that license gives you.

These terms cover your use of the App as we publish it. If someone else publishes a changed version, that version is theirs and not ours.

## 8. Privacy

- **We collect nothing.** There are no accounts, no ads, no analytics, and no tracking.
- **The App makes one kind of network request.** It asks the U.S. Geological Survey, or USGS (api.waterdata.usgs.gov), for the lake level. Only if that gives no usable level does it ask the Colorado Division of Water Resources (dwr.state.co.us). Both connections are encrypted. It asks each time you open the App and when you return to it, at most once every 5 minutes while it runs. It never asks before you agree to these terms.
- **Each server the App asks sees a request.** It can see your phone's IP address, the time, and the standard details any web request carries. The request asks for the same gauge for everyone. It holds no position, no identifier, and nothing you typed. Each agency's own privacy policy covers what it does with this. Nothing goes to us.
- **Your location is used on the phone only.** The App uses it to look up the lake floor and show your place on the map, your heading, and your speed. It does not save your position.
- **The App saves three things on your phone, and sends none of them anywhere:**
  - **The last water level you typed**, and when. The App uses it to work out the depth and to show its age. The App removes it after 7 days. A new level you type replaces it.
  - **The last gauge level**, with its source and the time of the reading. The App uses it for up to 7 days and then ignores it. A newer reading replaces it.
  - **Your agreement to these terms**, as the date of the terms and the time you agreed.
- **Deleting the App removes what it saved.** Your phone's own backup may still hold a copy. That backup is between you and Google or Apple. We never see it.
- **Your phone and its app store have their own rules.** Google and Apple run the location service, the store, and any crash reporting you turned on. They may show us store totals or crash reports under their own terms. The App itself sends us nothing.

If a later version changes any of this, we will say so before it takes effect.

## 9. The data, and who we are not

The lake floor comes from the Bureau of Reclamation's "Pueblo Reservoir (Colorado) Sedimentation Survey Geospatial Data 2023". The file that comes with the data marks it CC0 1.0, a public domain dedication. We kept the survey's own cells. We rounded each floor elevation to 0.1 ft, left out ground above 4900 ft, and stored the result in a smaller file.

Reclamation provides its data "as is" and gives no warranty that it is complete, accurate, useful, or up to date. Reclamation accepts no responsibility for errors in the data. Any mistake we made while preparing it is ours and not theirs.

Water level data: gauge 07099350. Credit: U.S. Geological Survey. USGS runs the gauge, and its data is in the public domain. Recent USGS readings are provisional. They have not received final approval and may be revised. You use them at your own risk.

The state is the backup. Water level data: Colorado Division of Water Resources, station PUERESCO, from U.S. Geological Survey gauge 07099350. The state may change or end access at any time. It asks us to include this:

> The data presented here may have been modified, processed, or incorporated into other data, products, or analyses, and may differ from the original source data obtained from the State of Colorado. The State of Colorado has not verified the appropriateness or accuracy of the data's use for this purpose. THE STATE OF COLORADO MAKES NO REPRESENTATIONS OR WARRANTY AS TO THE COMPLETENESS, ACCURACY, TIMELINESS, OR CONTENT OF ANY DATA MADE AVAILABLE UNDER THESE TERMS OF SERVICE. THE STATE OF COLORADO EXPRESSLY DISCLAIMS ALL WARRANTIES, WHETHER EXPRESS OR IMPLIED, INCLUDING ANY IMPLIED WARRANTIES OF MERCHANTABILITY OR FITNESS FOR A PARTICULAR PURPOSE. The source data is subject to change as corrections, modifications, and updates are made. Use of the data is at one's own risk.

The App is not affiliated with, endorsed by, or approved by the Bureau of Reclamation, the U.S. Geological Survey, Lake Pueblo State Park, Colorado Parks and Wildlife, or the State of Colorado. "Lake Pueblo" is used only as the name of the lake.

## 10. App stores

These terms are between you and us. They are not with Apple or Google. Neither company has to support the App or answer claims about it. Apple and its subsidiaries may enforce these terms for the iPhone version.

## 11. Changes to these terms

We may update these terms. The date at the top will change when we do. New terms arrive with an App update. When they change in substance, the App asks you to agree to the new terms before you can use it.

## 12. Governing law

These terms are governed by the laws of the State of Colorado, United States. If one part of these terms turns out to be invalid, the rest still applies.

## 13. Contact

The App is published by Rogue Tinkerer, LLC. Please ask questions about these terms on the project's issues page:

https://github.com/Rogue-Tinkerer-LLC/lakes/issues
