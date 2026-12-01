// Default groups and exercises on first launch, and (debug builds only) sample history.

import Foundation
import SwiftData

@MainActor
enum Seed {
    /// Push, Pull, Legs and HYROX with their default exercises, once per install.
    static func ensureDefaults(_ context: ModelContext, defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: Prefs.seeded) else { return }
        let existing = (try? context.fetchCount(FetchDescriptor<WorkoutGroup>())) ?? 0
        if existing == 0 { insertDefaults(context) }
        defaults.set(true, forKey: Prefs.seeded)
        try? context.save()
    }

    static func insertDefaults(_ context: ModelContext) {
        func group(_ name: String, _ hex: String, _ kind: GroupKind, _ order: Int,
                   _ items: [(String, Tracking, Double, Double)]) {
            let g = WorkoutGroup(name: name, colorHex: hex, kind: kind, order: order)
            context.insert(g)
            for (i, item) in items.enumerated() {
                let e = Exercise(name: item.0, tracking: item.1, target: item.2, loadKg: item.3, order: i, colorHex: hex)
                context.insert(e)
                e.group = g
            }
        }
        group("Push day", "#4de3ff", .lifts, 0, [
            ("Bench Press", .weightReps, 5, 40), ("Military Press", .weightReps, 5, 30),
            ("Incline DB Press", .weightReps, 8, 16), ("Tricep Dips", .weightReps, 10, 0),
        ])
        group("Pull day", "#ff7b72", .lifts, 1, [
            ("Deadlift", .weightReps, 5, 60), ("Barbell Row", .weightReps, 8, 40),
            ("Pull-ups", .weightReps, 8, 0), ("Bicep Curl", .weightReps, 10, 10),
        ])
        group("Legs", "#7cf0b0", .lifts, 2, [
            ("Squat", .weightReps, 5, 60), ("Romanian Deadlift", .weightReps, 8, 50),
            ("Leg Press", .weightReps, 10, 100), ("Calf Raise", .weightReps, 12, 40),
        ])
        group("HYROX", "#ffa94d", .hyrox, 3, [
            ("SkiErg", .timeDistance, 1000, 0), ("Rowing machine", .timeDistance, 1000, 0),
            ("Wall balls", .timeReps, 100, 6), ("Lunge walk", .timeDistance, 100, 20),
        ])
    }

    /// The four HYROX stations that aren't defaults, offered as one-tap adds.
    static let otherStations: [(name: String, tracking: Tracking, target: Double)] = [
        ("Sled push", .timeDistance, 50), ("Sled pull", .timeDistance, 50),
        ("Burpee broad jumps", .timeDistance, 80), ("Farmers carry", .timeDistance, 200),
    ]

    #if DEBUG
    /// Fake history so every screen has something to show in the simulator (`-sampleData`).
    static func loadSample(_ context: ModelContext) {
        guard ((try? context.fetchCount(FetchDescriptor<Entry>())) ?? 0) == 0 else { return }
        let cal = Calendar.current
        let now = Date()
        func daysAgo(_ d: Int, hour: Int = 18) -> Date {
            let day = cal.date(byAdding: .day, value: -d, to: now)!
            return cal.date(bySettingHour: hour, minute: 10, second: 0, of: day)!
        }
        let exercises = (try? context.fetch(FetchDescriptor<Exercise>())) ?? []
        func ex(_ name: String) -> Exercise? { exercises.first { $0.name == name } }

        let lifts: [(String, [Double], Int)] = [
            ("Bench Press", [60, 62.5, 62.5, 65, 67.5, 67.5, 70, 72.5, 72.5, 75, 75, 77.5, 77.5, 80], 5),
            ("Military Press", [40, 42.5, 42.5, 45, 45, 47.5, 47.5, 50, 52.5, 50, 50], 5),
            ("Squat", [80, 85, 85, 90, 92.5, 95, 97.5, 100, 102.5, 105, 107.5, 107.5, 110], 5),
            ("Deadlift", [110, 115, 120, 122.5, 125, 130, 132.5, 135, 140, 145, 140, 140], 5),
            ("Barbell Row", [55, 57.5, 60, 62.5, 65, 67.5, 70], 8),
        ]
        for (name, weights, reps) in lifts {
            guard let e = ex(name) else { continue }
            for (i, w) in weights.enumerated() {
                let ago = (weights.count - 1 - i) * 6 + (name == "Bench Press" ? 0 : 2)
                context.insert(Entry(date: daysAgo(ago), exercise: e, weightKg: w, reps: reps, sets: 3))
            }
        }
        let stations: [(String, [Double])] = [
            ("SkiErg", [273, 275, 270, 271, 268, 266, 267, 264, 263, 261]),
            ("Rowing machine", [254, 252, 250, 249, 247, 245]),
            ("Wall balls", [431, 422, 415, 410, 400]),
            ("Lunge walk", [271, 266, 262, 258, 255]),
        ]
        for (name, times) in stations {
            guard let e = ex(name) else { continue }
            for (i, t) in times.enumerated() {
                context.insert(Entry(date: daysAgo((times.count - 1 - i) * 7 + 1), exercise: e, seconds: t))
            }
        }
        let weights: [Double] = [84.6, 84.3, 84.4, 83.9, 83.7, 83.8, 83.4, 83.1, 83.2, 82.8, 83.0, 82.4]
        for (i, w) in weights.enumerated() {
            context.insert(BodyweightEntry(date: daysAgo((weights.count - 1 - i) * 7, hour: 6), kg: w))
        }
        let cardio: [(Int, CardioType, Double, Double, Double?)] = [
            (0, .run, 5200, 1694, 152), (3, .ride, 22000, 3270, 128), (4, .run, 8100, 2702, 155),
            (5, .walk, 3100, 2300, nil), (8, .run, 6400, 2150, 150), (11, .run, 12400, 4310, 149),
            (15, .ride, 48000, 7200, 131), (18, .run, 5000, 1600, 158),
        ]
        for (ago, type, m, s, hr) in cardio {
            let c = CardioSession(date: daysAgo(ago, hour: 6), type: type, metres: m, seconds: s,
                                  source: type == .walk ? .manual : .health)
            c.avgHeartRate = hr
            c.energyKcal = type == .walk ? nil : (s / 60 * 14.5).rounded()
            c.climbMetres = type == .run ? 38 : nil
            c.sourceName = type == .walk ? nil : "Fitbit"
            context.insert(c)
        }
        try? context.save()
    }
    #endif
}
