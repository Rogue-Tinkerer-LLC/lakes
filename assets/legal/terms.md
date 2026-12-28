# Lake Pueblo (Depth Finder): Terms of Service

2026-12-28

## The short version

- **The depth is an estimate.** Nothing in the app measures the water under your boat.
- **It can be badly wrong.** Expect errors of up to ~10 ft on an ordinary day with a good water level. Near steep floor, or with a bad water level, the error can be larger than the whole depth.
- **It is not a depth sounder and not for navigation.** You are the operator. Watch the water, and carry a real depth sounder where depth matters.
- **Believe the shallow end.** When the app shows more than one number, plan on the smallest. The real depth can be less than that too.
- **We collect nothing.** The app looks up the lake level from the U.S. Geological Survey, with the State of Colorado as the backup. That is its only use of the network. Your position never leaves the phone.
- **The app is free and open source.** It comes with no warranty.

## 1. Agreement

These terms are between you and Rogue Tinkerer LLC, a Colorado limited liability company ("we", "us"). They cover the Lake Pueblo app for Android and iPhone (the "App"). By using the App you accept these terms. If you do not accept them, please do not use the App.

If you are under 18, please use the App only with a parent or guardian who accepts these terms.

## 2. What the App is, and what it is not

The App estimates the depth of the water at your phone's position on Pueblo Reservoir, Colorado. The lake is also called Lake Pueblo.

The App does one subtraction:

> depth = water level - lake floor elevation at your GPS position

The lake floor comes from a 2023 Bureau of Reclamation survey that is stored in the App. The position comes from your phone. The water level comes from one of these:

- **A level you type.** This is usually a published gauge reading. A level you enter replaces the gauge level below, even when the gauge is newer.
- **A level you set at the water's edge.** The App uses the surveyed ground height where the phone is.
- **The lake gauge.** The App looks this up from the U.S. Geological Survey (USGS), which runs the gauge. If that gives no usable level, it asks the Colorado Division of Water Resources, which passes on the same gauge. The App uses the gauge level when you have not entered one.
- **An automatic estimate from GPS altitude.** The App uses this when it has none of the others. **It is an estimate, not a measured level.**

A level you type or set is used for up to 7 days. A gauge level is used for up to 7 days from the time of the reading. The lookup can fail, and either agency can change or end it at any time. The App then uses the last gauge level it saved and shows its age. If it has none, you can enter a level, or use the GPS level. The GPS level is rough, and it is the least accurate by a wide margin.

The App is **not**:

- a depth sounder, a sonar, or any other instrument that senses the bottom
- a nautical chart, or an aid to navigation
- a warning system for rocks, shoals, shallow water, or anything else
- a source of rescue or emergency help

If the App and your eyes disagree, believe your eyes. If the App and a working depth sounder disagree, believe the depth sounder.

## 3. How wrong the depth can be

Please read this section before you rely on any number in the App.

Each table has two kinds of figures. "Measured or published" is what was measured or published. "Pessimistic figure" is deliberately pessimistic. **The pessimistic figures are not limits.** The real error can be larger.

Some errors make the App show too much water. Those are the dangerous ones, and they are marked **reads deep**. Any row without a mark can go either way.

### 3.1 The survey

The surveyors' report states no accuracy figure for the lake floor. The figures below are our own comparisons, unless the row says otherwise.

| Source of error | Measured or published | Pessimistic figure |
| --- | --- | --- |
| Survey surface against the raw sonar | 95% of 200,000 sonar points agree within ~0.7 ft. The floor is more than 1 ft shallower than the surface at 0.86% of points, and more than 3 ft at 0.04%. The sonar's own error is not included. | 3 ft |
| Cliffs and undercut banks | Largest disagreement with the sonar: 62 ft. The report found 7 to 66 ft between sonar and aerial laser (lidar) where the two overlap. | **70 ft** |
| Areas filled in between soundings | ~10% of the floor below 4861.72 ft has no sonar point in its 5 ft cell. ~2.5% has none within ~30 ft. The error there is unmeasured. | 10 ft (assumed) |
| The band just above ~4862 ft | Sonar thins out here. Only 39% of cells hold a sonar point from 4862 to 4866 ft. Only 0.6% do from 4870 to 4873 ft. The error there is unmeasured. | 10 ft (assumed) |
| Flat patches near 4873.6 ft | ~57 acres look like the water surface on the day of the lidar flight, stored as if it were floor. This is our inference. | Unknown. If we are right, they read too shallow or dry. |
| Survey elevation reference | The report found its control point within 0.16 ft of the design drawing. | 0.5 ft (assumed) |

### 3.2 Changes since 2023

Nobody has measured the floor again for the App. It does not know about anything that changed after the survey.

| Source of error | Measured or published | Pessimistic figure |
| --- | --- | --- |
| Sediment, **reads deep** | ~0.1 ft a year averaged over the lake, worked out from the storage loss in the report. It gathers unevenly, mostly at the upstream end. The report warns that one flood or wildfire season can bring decades' worth. | 5 ft. 10 ft or more at the upstream end or after a flood (assumed). |
| Rocks, trees, stumps, wrecks, and debris, **reads deep** | Unmeasured. The App cannot see them. The survey may have missed or smoothed over small ones. | **The whole depth** |
| Anything floating, placed, moved, dug, or built | Unmeasured. This includes docks, buoys, cables, and shoreline work. | **The whole depth** |

### 3.3 The copy of the survey in the App

The survey has 5 ft cells. The App carries those same cells, unchanged. It works out which cell your GPS position is in and reads that one.

| Source of error | Measured or published | Pessimistic figure |
| --- | --- | --- |
| App's copy against the raw sonar | 95% of 250,000 points agree within ~0.9 ft. The floor is more than 1 ft shallower than the App's copy at 1.7% of points. | 3 ft |
| App's copy against the full survey | All 40,551 cells we checked match the survey within 0.1 ft. | 0.1 ft |
| Finding the right cell from a GPS position | The App's formula is off by at most ~2 inches (0.155 ft). In our test, 0.9% of positions fell close enough to a cell edge to read the cell next door. Neighboring cells differ by under 0.8 ft 90% of the time and under 2.7 ft 99% of the time. At a cliff they can differ by 48 ft. | **3 ft**, or **48 ft** at a cliff |
| Rounding | The App drops the fraction of a foot, so it shows up to 1 ft less water. | 1 ft, always shallow |

### 3.4 Your phone's position

Phone accuracy depends on the phone, the case, the satellites, the weather, and nearby cliffs. These are horizontal errors:

| Phone | Published | Pessimistic figure |
| --- | --- | --- |
| Any smartphone, open sky | Typically ~16 ft (4.9 m), per GPS.gov. | See below |
| **Android** | Median error 12 ft (3.6 m) on a high-end phone and 22 ft (6.8 m) on a low-end one, while skiing. Largest error 286 ft (87 m). In a separate test of six older Samsung phones, the worst had a 95% radius of 59 ft (17.9 m). | **66 ft (20 m)**, with rare errors of 450 ft |
| **iPhone** | Median error 13 ft (4.1 m) on a high-end phone and 21 ft (6.4 m) on a low-end one, in the same skiing study. Largest error 442 ft (135 m). | **66 ft (20 m)**, with rare errors of 450 ft |

The App shows the phone's own accuracy figure as "Accuracy". That circle is smaller than it sounds. On Android it means a 68% chance that you are inside it. So you are outside it about one time in three. Apple calls it a "radius of uncertainty" and gives no percentage.

A position error matters little over flat floor and a lot over steep floor. This is how far the depth moves when the position is wrong, for the floor below 4861.72 ft:

| Position error | Half the time, under | 90% of the time, under | 99% of the time, under | Share of the lake over 3 ft |
| --- | --- | --- | --- | --- |
| 16 ft (5 m) | 0.2 ft | 2.2 ft | 8 ft | 7% |
| 33 ft (10 m) | 0.3 ft | 4.4 ft | 16 ft | 14% |
| **66 ft (20 m)** | 0.6 ft | **8.6 ft** | **28 ft** | 24% |
| 98 ft (30 m) | 0.9 ft | 12 ft | 38 ft | 30% |
| 328 ft (100 m) | 2.9 ft | 32 ft | 67 ft | 49% |

Three limits in the App add to this:

- It still shows a depth when the phone reports an accuracy as poor as 328 ft (100 m).
- The "Shallow" depth looks no farther than 98 ft (30 m) from you, however poor the GPS is.
- It keeps showing the last position for up to 15 seconds after the GPS goes quiet. A boat at 30 mph travels 660 ft in that time.

### 3.5 The water level

An error in the water level moves every depth on the lake by the same amount. A level that is too high makes everything **read deep**.

**A level from the lake gauge, one you type, or one you set at the water's edge:**

| Source of error | Measured or published | Pessimistic figure |
| --- | --- | --- |
| The level gets old | In state gauge records from 2011 to 2026, a 7-day change was over 1.6 ft 10% of the time and over 3.5 ft 1% of the time. The largest was 7.4 ft, during the June 2015 rise. | **10 ft** in 7 days. It **reads deep** when the lake is falling. |
| The gauge level the App looks up is wrong | The state's feed has false spikes, wrong values that stick for up to a day, and gaps. On 10/13/2026 it read ~91 ft low. USGS's readings since 2/26/2026 show no spikes, but a fresh reading could still be wrong. From either source, the App takes the middle of the last 8 readings, all under 24 hours old. It ignores them if they are more than 3 ft from the middle of the last 3 days. We replayed ~52,000 past moments from the state's feed. One result was more than 3 ft wrong, by 4.1 ft. | **5 ft**, or **50 ft** if the gauge is wrong for days |
| A published gauge reading you type is wrong | Of 5,814 daily values from the state, 55 were more than 4 ft away from the weeks around them, and 18 were more than 20 ft away. The worst was 47 ft. Most look like gauge faults. A single reading can be worse, such as the ~91 ft above. | **100 ft** |
| The gauge's height reference | Confirmed. USGS reports this gauge in NGVD 1929, the same reference as the survey. The state's and USGS's readings differ by 0.00 ft at the median and 0.17 ft at most. | 0.2 ft |
| A typing mistake | The App accepts any number from 4751.4 to 4898.7 ft. | **~147 ft** |
| A level set at the water's edge, gentle bank | At the median shoreline slope of 5.3%, a 16 ft (5 m) position error is ~0.9 ft of level. A 33 ft (10 m) error is ~1.8 ft. | 5 ft |
| A level set at the water's edge, steep bank | On the steepest tenth of the shoreline, a 16 ft (5 m) error is ~5.5 ft of level. With a 66 ft (20 m) error, one spot in a hundred is off by ~32 ft. | **35 ft** |
| A level set away from the water's edge | Unmeasured, because it depends on where you stand. Standing up the bank sets the level too high and **reads deep**. Setting it afloat makes it too low by the depth under you. The App refuses only when it already has a GPS level, and that level is more than 15 ft above the lake floor under the phone. | The height you are above or below the waterline |
| Waves, wakes, and wind | Unmeasured. A trough takes water away for a moment. | 3 ft (assumed) |

**A level from GPS altitude:**

| Source of error | Measured or published | Pessimistic figure |
| --- | --- | --- |
| **Android altitude** | Typical (RMS) error of 3 to 36 ft (1.0 to 11.1 m) across six older Samsung phones. A separate Xiaomi Mi 8 test, with positions computed from raw signals, had a 95% error of 37 ft (11.2 m) with two frequencies and 62 ft (19.0 m) with one. | **75 ft** |
| **iPhone altitude** | We found no independent study. One company's test of one iPhone 17 Pro was off by 4.6 ft. | **75 ft** (assumed to be no better than Android) |
| Averaging | The App needs 1 minute of readings and averages up to the last 24 hours. That smooths out noise. It does not remove an error that stays the same all day. In the Xiaomi test, that steady part was ~15 to 17 ft. | No credit given |
| Readings taken on land, **reads deep** | The App counts a reading only when it finds at least 10 ft of water under the phone. It uses the same GPS altitude to decide. An altitude more than 10 ft too high can let readings on land count. | Included in the altitude figures above |
| Phone height above the water | You enter this, from 0 to 30 ft. It starts at 3 ft. A wrong entry moves the level foot for foot. If the phone is 8 ft up and the entry says 3 ft, every depth **reads deep** by 5 ft. An entry that is too high reads shallow by the same rule. | **30 ft** |
| Height references | Android measures from one reference and iPhone from another. They are ~61 ft apart here. The App converts each one to within ~1 ft. Apple says some readings may, rarely, use an older reference that differs by up to ~16 ft (5 m). | 16 ft on iPhone, 1 ft on Android |

The phone height only affects a level from GPS.

The App does not show how steady its GPS readings were. **Steady readings do not measure how far the level is from the truth.** The real error can be many times larger.

### 3.6 Heading and speed

| Source of error | Measured or published | Pessimistic figure |
| --- | --- | --- |
| Compass heading | In a 2020 study the typical error was 24° with the phone still and 42° with it moving. The worst outdoor error was 51°. Motors, speakers, and metal make it worse. | **90°** |
| Compass north | The compass heading is from magnetic north. The GPS heading is from true north. The App marks a compass heading "(magnetic)" and leaves a GPS heading unmarked, and it switches between them as you speed up or slow down. | ~10° (unsourced) |
| GPS heading | Unmeasured. The App uses it only above 2 mph. It is where the boat is going, not where the bow points. | 45° (assumed), more when slow or turning |
| Speed | Median error 0.9 to 1.4 mph (0.41 to 0.63 m/s) across four phone models. Largest error 48 mph. | 5 mph, with rare errors of 50 mph |

Please do not steer by the heading or the speed.

### 3.7 The phone, the App, and everything else

| Source of error | Measured or published | Pessimistic figure |
| --- | --- | --- |
| GPS interference, faults, and "mock" positions | Unmeasured. A phone can report a wrong position with confidence. | **The whole depth** |
| Heat, cold, water, glare, and a dead battery | Unmeasured. The App keeps the screen on, which uses more battery. | No reading, or a frozen one |
| Bugs in the App, the phone's software, or our data work | Unmeasured. We test the App, and tests miss things. | **The whole depth** |
| The "level looks too low" message | It only catches a level that is too low, and only after 5 seconds above 10 mph. It never warns that a level is too high, which is the dangerous case. | No protection |
| No on-water test yet | As of this draft, the App has not been checked against a depth sounder on the lake. | Unknown |

### 3.8 All of it together

These are estimates made by adding up the rows above. They are not guarantees.

| Situation | How wrong the depth can be |
| --- | --- |
| **Ordinary day, good level.** A fresh, correct level from the gauge, or one that you typed or set at the water's edge, open sky, gentle floor. | Up to **~10 ft** |
| **Ordinary day, GPS level.** The same, with a level from GPS altitude and the right phone height. | Up to **~45 ft** |
| **Bad case, good level.** Weak GPS, steep floor, or a level several days old. | **~50 ft** |
| **Bad case, wrong level or GPS level.** | **More than 100 ft**, which is as much as the deepest water in the lake |
| **Rocks, trees, debris, a fault, or a bug** | **Any amount.** The App can show deep water where there is none. |

**A level from GPS altitude is rough.** Please do not read it as a measured level.

**The shallow end is the one to believe.** Plan on the smallest depth the App shows, then assume there may be less. Never treat a deep reading as proof that the water is deep.

## 4. Your responsibility as the operator

You are in charge of your boat and the people on it. The App does not change that. You agree to:

- keep a proper lookout, and never let the App take your eyes off the water
- slow down, or stay away, wherever shallow water would be a problem
- use a working depth sounder, or another direct method, wherever the depth matters
- check the water level yourself before you trust any depth
- obey buoys, signs, closures, speed limits, and the law, whatever the App shows
- set the water level only from a safe place, and never lean out of a boat to do it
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

The App's code is open source under the Apache License, Version 2.0. That license covers copying, changing, and sharing the code. It has its own warranty disclaimer (section 7) and its own limit of liability (section 8). Nothing in these terms takes away a right that license gives you.

These terms cover your use of the App as we publish it. If someone else publishes a changed version, that version is theirs and not ours.

## 8. Privacy

- **We collect nothing.** There are no accounts, no ads, no analytics, and no tracking.
- **The App makes one kind of network request.** It asks the U.S. Geological Survey, or USGS (api.waterdata.usgs.gov), for the lake level. Only if that gives no usable level does it ask the Colorado Division of Water Resources (dwr.state.co.us). Both connections are encrypted. It asks each time you open the App and when you return to it, at most once every 5 minutes while it runs. It never asks before you agree to these terms.
- **Each server the App asks sees a request.** It can see your phone's IP address, the time, and the standard details any web request carries. The request asks for the same gauge for everyone. It holds no position, no identifier, and nothing you typed. Each agency's own privacy policy covers what it does with this. Nothing goes to us.
- **Your location is used on the phone only.** The App uses it to look up the lake floor, work out the water level, and show your speed and heading. It does not save your position.
- **The App saves four things on your phone, and sends none of them anywhere:**
  - **The last water level you typed or set**, with how you set it and when. The App uses it to work out the depth and to show its age. Empty the water level field to remove it.
  - **The last gauge level**, with its source and the time of the reading. The App uses it for up to 7 days and then ignores it. The next successful lookup replaces it.
  - **The phone height you entered.** The App uses it to work out the water level from GPS altitude.
  - **Your agreement to these terms**, as the date of the terms and the time you agreed.
- **GPS altitude readings stay in memory.** They are gone when the App closes.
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

The App is published by Rogue Tinkerer LLC. Please ask questions about these terms on the project's issues page:

https://github.com/Rogue-Tinkerer-LLC/pueblo/issues
