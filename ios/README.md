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

Data stays on the phone (SwiftData). Weights are stored in kg, distances in metres, times in seconds.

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
