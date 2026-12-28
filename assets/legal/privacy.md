# Lake Pueblo (Depth Finder): Privacy Policy

2026-12-28

## The short version

We collect nothing. There are no accounts, no ads, no analytics, and no tracking. The app makes one kind of network request, to look up the lake level from the U.S. Geological Survey, with the State of Colorado as the backup. Nothing you do in the app reaches us.

## Your location

The app asks for your precise location. It uses it on the phone, while the app is open, to look up the lake floor, work out the water level, and show your speed, heading, and position. It does not save your position or send it anywhere.

## The lake level lookup

The app asks the U.S. Geological Survey, or USGS (api.waterdata.usgs.gov), for the lake level. Only if that gives no usable level does it ask the Colorado Division of Water Resources (dwr.state.co.us). Both connections are encrypted. It asks each time you open the app and when you return to it, at most once every 5 minutes while it runs. It never asks before you agree to the terms of service.

Each server the app asks can see your phone's IP address, the time, and the standard details any web request carries. The request holds no position, no identifier, and nothing you typed. Each agency's own privacy policy covers what it does with this.

The lookup can fail, and either agency can change or end it at any time. The app then works without it.

## What stays on your phone

The app saves four things in its private storage on your phone:

- **The water level you typed**, and when. The app removes it after 7 days, or when you empty the water level field.
- **The last gauge level**, with its source and the time of the reading. The app uses it for up to 7 days and then ignores it. The next successful lookup replaces it.
- **The phone height you entered** in Settings.
- **Your agreement to the terms of service**, as the date of the terms and the time you agreed.

GPS readings are kept only in memory. They are gone when the app closes.

Deleting the app removes what it saved. Your phone's own backup may still hold a copy. That backup is between you and Google or Apple. We never see it.

## Permissions

Location is the only permission the app asks you for. The Android version also has the network permission, which Android grants without asking. iPhone has no such permission.

## Links

A few links open a web page in your browser, such as the project's GitHub page. Nothing opens until you tap one. The web site you reach has its own privacy policy, and anything you post on GitHub is public.

## Your phone and its app store

Google and Apple run the location service, the store, and any crash reporting you turned on. They may show us store totals or crash reports under their own terms.

## Changes

If a later version changes any of this, this page will change with it, and so will the date at the top.

## Contact

The app is published by Rogue Tinkerer LLC. Please ask questions about this policy on the project's issues page:

https://github.com/Rogue-Tinkerer-LLC/pueblo/issues
