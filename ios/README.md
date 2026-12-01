# NeonLift for iPhone (SwiftUI)

The native rebuild of NeonLift, in the Lineup Glass style: sky backgrounds that follow the time of day,
Liquid Glass panels, one big number per screen. Design: the "NeonLift Redesign" Claude Design canvas.

## What's in it

- **Today**: bodyweight, trend, the weekly balance radar (Push, Pull, Legs, HYROX, Cardio), up next, latest cardio.
- **Lifts**: Push day, Pull day and Legs groups. Start a group to step through each exercise, prefilled from last time.
- **HYROX**: SkiErg 1000 m, Rowing machine 1000 m, 100 Wall balls and Lunge walk 100 m by default, each timed.
  Station total, race date countdown, and one-tap adds for the other four race stations.
- **Cardio**: runs, rides and walks from your Fitbit through Apple Health, plus anything logged by hand.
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

Tests: `xcodebuild test -scheme NeonLift -destination 'platform=iOS Simulator,name=iPhone 17'`.

## Fitbit and Apple Health

Fitbit's own Web API was switched off on 2 November 2026, so NeonLift doesn't talk to Fitbit directly. Your Fitbit
already writes workouts to Apple Health; NeonLift reads them there (`App/Health/HealthSync.swift`):

- Reads workouts (run, ride, walk, row, SkiErg and other cardio), average heart rate, energy, climb and bodyweight.
- Writes finished lift and HYROX workouts back, so Apple Health has the whole week.
- Syncs when the app opens and on pull-to-refresh in Cardio. Each workout is added once (by its Health ID).

HealthKit needs a signed build on a real iPhone to see your Fitbit data; the simulator has no Health data of its own.

## Moving your data from the web app

In the web app: Settings → Export data. On the phone: Settings → Import backup, and pick that file. Exercises are
matched by name (Bench Press, Squat and so on), old neon colours become Lineup colours, and pounds are converted.

## Design system

`Packages/LineupDesign` is a copy of the Lineup app's design package, with its tokens in `design/tokens.json`.
Its tests check the Swift values match the tokens. If Lineup Glass changes, copy both across together.
