# NeonLift for iPhone (SwiftUI)

The native rebuild of NeonLift, in the Lineup Glass style: sky backgrounds that follow the time of day,
Liquid Glass panels, one big number per screen. Design: the "NeonLift Redesign" Claude Design canvas.

## What's in it

- **Today**: bodyweight, trend, the weekly balance radar (Push, Pull, Legs, HYROX, Cardio), up next, latest cardio.
- **Lifts**: Push day, Pull day and Legs groups. Start a group to step through each exercise, prefilled from last time.
- **HYROX**: SkiErg 1000 m, Rowing machine 1000 m, 100 Wall balls and Lunge walk 100 m by default, each timed.
  Station total, race date countdown, and one-tap adds for the other four race stations.
- **Cardio**: indoor bike, runs, rides, rows, SkiErg and walks from your Fitbit through Apple Health, plus anything
  logged by hand. **Start cardio** records a live session with your heart rate on the Dynamic Island.
- **Settings**: sky (Auto, Clean, Dawn, Onshore, Sundown, Night), kg or lbs, Apple Health, backup export and import.

Data lives on the phone (SwiftData) and, once you sign in, in your NeonLift account too (Supabase). Weights are
stored in kg, distances in metres, times in seconds.

## Account and cloud sync

- **Supabase project:** Fitness-Tracker (`yccztpwsvjbltjygcmfq`, Sydney) in the jakescottt_ org (jake@scottsclan.com).
  Tables and security are in `../supabase/migrations/`: one table per app model, each row owned by the signed-in
  user (`user_id default auth.uid()`), row-level security so you only ever see your own rows, and
  `delete_my_account()` for Settings → Account → Delete account.
- **Sign up / log in:** email and password (`App/Cloud/AuthScreen.swift`). The confirmation and reset-password emails
  link to `neonlift://auth-callback`, which opens the app signed in, so open them on the iPhone.
- **Sync** (`App/Cloud/CloudSync.swift`): every record keeps its app UUID in the cloud. A couple of seconds after any
  change, and whenever the app opens, NeonLift sends up what changed and brings down what changed elsewhere. Deletes
  are kept as `deleted = true`. The first sync on a new phone merges its default groups into the account's.
- **Keys:** the app only has the URL and the publishable key (in `project.yml`), which are safe to ship because of
  row-level security. The secret key stays in the Supabase dashboard; never put it in the app.
- No Vercel yet: the app talks to Supabase directly. Vercel comes in if there's a web version or server-only work.

Debug: `-noCloud` runs without the account; `-importBackup <path>` imports a backup file at launch (simulator).

## Build and run

Needs Xcode 27 or later (iOS 26 SDK) and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
cd ios
xcodegen
open NeonLift.xcodeproj
```

Edit `project.yml`, not the `.xcodeproj`, then run `xcodegen` again. New Swift files under `App/` and `Tests/` are
picked up automatically.

Debug launch arguments (Scheme → Run → Arguments):

- `-inMemory`: start with an empty, throwaway store.
- `-sampleData`: fill the store with sample sessions so every screen has something to show.
- `-fakeHR`: a simulated heart rate monitor ("Fitbit Air (simulated)") so live cardio works in the simulator.

Tests: `xcodebuild test -scheme NeonLift -destination 'platform=iOS Simulator,name=iPhone 17'`.

## TestFlight

App Store Connect: NeonLift (app ID 6841299883) on the Valid8 Pty Ltd team, internal group "Jake" with automatic
distribution, so every uploaded build reaches the group's testers once Apple has processed it (10–30 minutes).
Builds expire after 90 days.

To ship a new build: bump `CURRENT_PROJECT_VERSION` in `project.yml` (each upload needs a new build number), then

```bash
xcodegen
xcodebuild archive -project NeonLift.xcodeproj -scheme NeonLift -configuration Release \
  -destination 'generic/platform=iOS' -archivePath build/NeonLift.xcarchive -allowProvisioningUpdates
xcodebuild -exportArchive -archivePath build/NeonLift.xcarchive -exportOptionsPlist ExportOptions.plist \
  -exportPath build/export -allowProvisioningUpdates
```

`ExportOptions.plist` uses method `app-store-connect`, destination `upload`, team `L2A9XPTY82`, automatic signing.
The app is iPhone only (`TARGETED_DEVICE_FAMILY: "1"` on both targets); claiming iPad would make Apple require
every orientation.

## Fitbit and Apple Health

Fitbit's own Web API was switched off on 2 November 2026, so NeonLift doesn't talk to Fitbit directly. Your Fitbit
already writes workouts to Apple Health; NeonLift reads them there (`App/Health/HealthSync.swift`):

- Reads workouts (run, ride, walk, row, SkiErg and other cardio), average heart rate, energy, climb and bodyweight.
- Writes finished lift and HYROX workouts back, so Apple Health has the whole week.
- Syncs when the app opens and on pull-to-refresh in Cardio. Each workout is added once (by its Health ID).

HealthKit needs a signed build on a real iPhone to see your Fitbit data; the simulator has no Health data of its own.

## Live heart rate on the Dynamic Island

Apple Health only gets Fitbit heart rate after a sync, so for live readings NeonLift connects to the Fitbit Air over
Bluetooth as a standard heart rate monitor (`App/Health/HeartRateMonitor.swift`, service 0x180D).

1. Once: in the Google Health app, open your Fitbit Air → Connections → **Share heart rate**.
2. Cardio → **Start cardio**, pick the type, check the monitor row shows a reading, then Start.
3. The heart rate shows on the Dynamic Island and Lock Screen (a Live Activity, `Widget/`), coloured by zone.
   It keeps updating while you watch something else (background Bluetooth).
4. End → the session saves with average and maximum heart rate and time in each zone, and is written to Apple
   Health. When Fitbit later syncs the same workout, it fills in the gaps rather than adding a second copy.

Zones use Fitbit's method on heart rate reserve (maximum minus resting): Fat burn (zone 1, yellow) from 40%,
Cardio (zone 2, orange) from 60%, Peak (zone 3, red) from 85%. Resting comes from Apple Health and maximum is
220 minus your age, both changeable in Settings → Heart rate zones. Shared code is in `Shared/LiveHeart.swift`.

## Moving your data from the web app

In the web app: Settings → Export data. On the phone: Settings → Import backup, and pick that file. Exercises are
matched by name (Bench Press, Squat and so on), old neon colours become Lineup colours, and pounds are converted.

## Design system

`Packages/LineupDesign` is a copy of the Lineup app's design package, with its tokens in `design/tokens.json`.
Its tests check the Swift values match the tokens. If Lineup Glass changes, copy both across together.
