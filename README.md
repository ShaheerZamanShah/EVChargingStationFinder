# Volt — EV charger finder & navigator

A Flutter app for iOS and Android that shows every EV charger on a dark, high-contrast map, finds the chargers you can reach on your remaining range, and gives live turn-by-turn directions to the one you choose.

## Features

- **Live charger map.** A native GPU map (MapLibre) with vector tiles: smooth pan, zoom, rotate and tilt, 3D buildings up close. Chargers load as soon as the map stops moving, and the list switches to "In this area" when you pan away from yourself. Pins group into clusters when you zoom out, and each pin is coloured by type: green for fast DC, blue for AC, amber for partly working, grey for offline.
- **Filters.** Fast DC, CCS, Type 2, CHAdeMO, Tesla/NACS and open 24/7.
- **Nearby list.** The closest chargers, with real **driving** distance and drive time (OSRM distance matrix).
- **Range finder.** Enter the range your car shows, in km or mi, and optionally keep a 10% reserve. Volt draws the reach circle, checks road distances, and ranks every charger you can reach. Each result shows the distance, the drive time and how much range you'll have left when you arrive.
- **Route preview.** Tap any charger to see its route, distance, drive time, arrival time and connectors. The preview updates while you move.
- **Live navigation.** The map turns so your direction of travel is up, and the camera follows you more loosely at higher speed. You get the next turn plus the one after it, with remaining distance, time and arrival time updated on every GPS fix. Volt reroutes automatically when you go off route, detects arrival, and keeps the screen on.
- **Place search.** Search addresses and towns (Photon) as well as loaded chargers.
- **Saved chargers.** Save favourites. Settings and the last map position are kept between sessions.
- **Light and dark mode.** System, Light or Dark, switched instantly from the Layers button or Preferences.
- **Map styles.** Auto (follows light/dark), Day and Night.

Design mockups for the screens: <https://claude.ai/artifact/CWnAZPw9iR4SeeKKWqEjoq>

## Run

```bash
flutter pub get
flutter run            # Android device/emulator, or iOS simulator on a Mac
```

Android builds need **JDK 21** (required by `maplibre_gl`). If Flutter picks an older JDK, point Gradle at JDK 21 for the build, e.g. `GRADLE_OPTS=-Dorg.gradle.java.home=/path/to/jdk-21 flutter build apk`, or set it once with `flutter config --jdk-dir /path/to/jdk-21`.

iOS builds need iOS 15.5+ and a Mac with Xcode: open `ios/Runner.xcworkspace`, set your signing team, then run `flutter run` or archive.

## Data sources (no API keys required)

| What | Default | Optional upgrade |
|---|---|---|
| Chargers | OpenStreetMap via public Overpass servers | `--dart-define=OVERPASS_URL=…` (our own server, see below) and `--dart-define=OCM_API_KEY=…` (Open Charge Map: free key, merged in, adds live status) |
| Routing & distance matrix | OSRM public servers | `--dart-define=OSRM_URL=https://your-osrm` |
| Map | Volt Day / Night styles built from OpenFreeMap Liberty (bundled in `assets/map/`) | regenerate with `python tool/build_map_styles.py` |
| Search | Photon (komoot) | — |

The public servers are fine for development and light use but have fair-use limits. Before a production launch you should:

1. Host Overpass yourself (see "Own charger server on Railway") and add an Open Charge Map key.
2. Use a commercial or self-hosted OSRM (or a similar routing API).
3. Nothing to do for the map: OpenFreeMap allows commercial use with no key.

Charger requests to the public Overpass servers are "hedged": the first server is asked immediately, and the next one joins every 4 s until one answers.

### Where chargers come from

1. **Inside Pakistan, our own Overpass server** (`OVERPASS_URL`) is asked first. If it's down or takes over 10 s, the public servers take over. If it finds nothing, the public servers are asked as well, because the coverage box is only approximate.
2. **Outside Pakistan**, or with no `OVERPASS_URL`, the public Overpass servers are used.
3. **With `OCM_API_KEY`**, Open Charge Map is asked at the same time. Its stations are merged in: a station both sources list (within 60 m) keeps the OpenStreetMap record and takes OCM's live status. If every Overpass server fails, OCM's results alone are shown.
4. **The bundled Pakistan dataset** and community stations are always on the map, with or without a network.

## Own charger server on Railway

`deploy/overpass/Dockerfile` runs an Overpass server holding only Pakistan's OpenStreetMap data, kept up to date from Geofabrik's daily updates. All its settings are in the Dockerfile, so no Railway variables are needed. It fits the Hobby plan.

1. **Create the service.** In Railway: **New Project → Deploy from GitHub repo** → this repository. In the service's **Settings**:
   - **Root Directory:** `deploy/overpass`
   - **Watch Paths:** `/deploy/overpass/**` (app changes then don't restart the server)
   - **Restart policy:** On failure
   - **Serverless / app sleeping:** off (a sleeping server can't apply its hourly updates and wakes too slowly)
2. **Add a volume** mounted at `/db`. The default size (5 GB on Hobby) is enough: the download is about 160 MB and the finished database is a few times that.
3. **Memory:** allow up to **4 GB** for the first start. Once the database is built, 2 GB is enough.
4. **Deploy and watch the deploy logs.** The first start downloads the extract and builds the database (roughly 20–60 minutes). In order you should see `Running preprocessing command`, `Database created. Now updating it.`, then `Overpass container ready to receive requests`. Later restarts reuse the volume and take seconds.
5. **Settings → Networking → Generate Domain**, target port **80**.
6. **Check it answers.** This should return a count of Islamabad stations, not an error:

   ```powershell
   $q = '[out:json];node["amenity"="charging_station"](33.5,72.8,33.8,73.2);out count;'
   Invoke-RestMethod -Method Post -Uri https://YOUR-DOMAIN.up.railway.app/api/interpreter -Body @{ data = $q }
   ```

7. **Usage limits** (Workspace → Usage): an email alert at about $7 and a hard limit at about $10. The server address is built into the app, so anyone could find and use it. If the limit is reached, Railway stops the server and the app falls back to the public servers and the bundled dataset.

If the first start fails partway, delete the volume, add a new one at `/db`, and redeploy: the database is only built when the volume has no finished database.

## Release build

```powershell
flutter build appbundle --release --obfuscate --split-debug-info=build/symbols `
  --dart-define=OVERPASS_URL=https://YOUR-DOMAIN.up.railway.app/api/interpreter `
  --dart-define=OCM_API_KEY=YOUR_OCM_KEY
```

Keep `build/symbols` for each release: crash reports from obfuscated builds can only be read with it.

## Pakistan charger dataset

`assets/data/pk_chargers.json` ships inside the app, so Pakistani stations appear instantly and work without a network. It holds 180 stations, built from four research files in `data_research/`:
- **Operator locators:** PSO, Shell, Attock Petroleum, HUBCO Green and BYD.
- **The NEECA charging-infrastructure registry.**
- **Charger directories:** Sarai, EVraah, zVolta and Open Charge Map.
- **News reports.**

The merge step (`tool/merge_chargers.py`):
- Removes duplicates and keeps the most precise coordinate for each station.
- Drops planned sites.
- Drops sites known only from the registry when their location is approximate. Those can be added through the app once confirmed.

To refresh the dataset, update the research files and run `python tool/merge_chargers.py`.

## Community chargers and owner tools

- **Users** add a missing charger with the map's **+** button or by long-pressing the map. They place a pin and fill a short form. Submissions show on their own map as *pending review*.
- **The owner** opens **Owner tools**: heart button → scroll down → tap **"Volt 1.1"** five times. Without a server, the owner sets a PIN the first time. Owner tools have a **Review** queue (approve or reject) and a **Published** list (remove). Chargers the owner adds go live immediately.

### Connecting Firebase (shared across all users)

Until this is set up, submissions and approvals stay on the phone they were made on.

1. Create a Firebase project. Enable **Firestore** and, under **Authentication**, the **Anonymous** and **Email/Password** providers.
2. Create the owner account (Authentication → Users → Add user).
3. Put that email in place of `OWNER_EMAIL` in `firebase/firestore.rules`, then deploy it: `firebase deploy --only firestore:rules`.
4. Build with your project ID and web API key (Project settings → General):

```bash
flutter build apk --release --dart-define=FIREBASE_PROJECT_ID=your-project --dart-define=FIREBASE_API_KEY=AIza...
```

No native Firebase SDK or config files are needed: the app talks to Firestore and Firebase Auth over their REST APIs. Users get anonymous accounts automatically. The owner signs in with the email and password from step 2.

## Performance testing

Build with `--dart-define=PERF_LOG=true`. With a phone connected over USB, run `tool/perf_gestures.sh`. It drives pans, zooms and sheet drags, then prints frame-time percentiles and the share of janky frames.

## Project layout

```
lib/
  core/       theme tokens, config, formatting, geo maths (snapping, bearings)
  models/     Charger, Connector, RoutePlan/RouteStep/RouteProgress, Place
  services/   Overpass + Open Charge Map, OSRM route/table, Photon, location, prefs
  state/      AppState — modes (browse/range/detail/navigating), live progress & rerouting
  ui/
    map/      MapLibre map + layers (volt_map), style picker, pre-rendered pin images
    sheets/   nearby/range lists, charger details, navigation UI, modal sheets
    screens/  home (map) and search
deploy/
  overpass/   Dockerfile for our own Overpass server (Railway)
```

## Tests

```bash
flutter analyze
flutter test
```

## Copyright

Copyright (c) 2026 The Volt founders. All rights reserved.

This is proprietary software. No part of this repository may be copied, modified or distributed without written permission. See [LICENSE](LICENSE).
