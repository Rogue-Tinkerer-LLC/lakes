# Colorado Lake Depths: Privacy Policy

2027-01-03

## The short version

The app collects nothing, except the rough location explained below. There are no accounts, no ads, no analytics, and no tracking. The app gets water levels from our own small server. That server keeps no record of who asked. The app uses the internet only to look up water levels. The server runs on Cloudflare, which sees your phone's IP address, the number that identifies your internet connection.

## Your location

Location is the only permission the app asks you for. The app uses your precise location on your phone, while the app is open. It opens the map of the lake you are on or near. It shows where you are, the depth there, your direction, and your speed. It does not save your position or send it anywhere.

You do not have to allow location. Without it, you can still move the map and tap a place to see its estimated depth. You can turn location off at any time in your phone's settings.

## Looking up the water level

To find the water level, the app asks our own server, at lakes.roguetinkerer.com. Our server gets the gauge readings from the U.S. Geological Survey, the Colorado Division of Water Resources, and the U.S. Army Corps of Engineers. Those agencies see our server, not your phone.

One request gets every lake, so it does not say which lake you are looking at or are at. The connection is encrypted. The app asks when you open it. It asks again while it is open, once a new reading is due. It asks even if you typed your own level. It never asks before you agree to the terms of service.

The app does not send your position, an account or device ID, or anything you typed.

Our server runs on Cloudflare. Cloudflare handles every request, so it sees your IP address, the time, and the usual details that come with any web request. Our server keeps gauge readings and nothing about who asked, and its request logging is off. Cloudflare still counts requests and records security events, which can include your IP address. We can see those. Cloudflare's own privacy policy says what it does with what it sees.

That is why Google Play lists approximate location, and the App Store lists coarse location, for this app. It means only a rough location, such as a country, that can be guessed from your network address (your IP address). Cloudflare sees that address. Our server does not record it, and your phone's GPS position never leaves your phone. Cloudflare also shows us request counts by country, and we can see its security records for about a month at most. We do not use any of this to identify or follow anyone.

Versions before 2.0.0 do not use our server. They ask the U.S. Geological Survey and the Colorado Division of Water Resources directly. Each agency they ask sees your phone's IP address and which lake's gauge was asked for. If your location opened that map, the agency can work out that you are at or near that lake. Its own privacy policy says what it does with what it sees. It may keep it.

## What stays on your phone

The app saves these in its private storage on your phone:

- **The water level you typed** for each lake, and when. The app stops using it after 7 days at most, or less at some lakes, and deletes it the next time that lake's map is open. A new level you type replaces it.
- **The last gauge level** for each lake, with where it came from and its time. The app uses the gauge level for up to 7 days, or less at some lakes. The gauge level stays on your phone until a newer one replaces it, or until our server answers that it has no level for that lake. If your phone cannot reach our server, the gauge level stays.
- **The map you opened last.**
- **Your settings.**
- **Your agreement to the terms of service**, as the date of the terms, a fingerprint of their exact text (a SHA-256 hash), and the time you agreed.

The app never saves your position. Deleting the app removes what it saved. Your phone's own backup may still hold a copy, and may put it back if you install the app again. We never see it.

## Outside the app

Google and Apple run your phone's location service and the app store. They may show us store totals or crash reports under their own terms and privacy policies. A link in the app, such as one to GitHub or a gauge's page, opens in your browser only when you tap it. The site it opens sees your IP address, which can show roughly where you are, and which page you opened.

## Changes

If we change any of this in a way that matters, we change this page and its date. The app then asks you to agree to its terms again.

## Contact

The app is published by Rogue Tinkerer, LLC. Please ask questions about this policy on the project's issues page. Anything you post there is public.

https://github.com/Rogue-Tinkerer-LLC/lakes/issues
