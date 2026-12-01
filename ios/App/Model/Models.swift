// The NeonLift data model (SwiftData). Weights are always stored in kilograms, distances in
// metres and times in seconds; the views convert for display.

import Foundation
import SwiftData

enum GroupKind: String, Codable, CaseIterable, Sendable {
    case lifts, hyrox
}

/// What an exercise records, and so what "best" means.
enum Tracking: String, Codable, CaseIterable, Sendable {
    /// Working set: weight × reps × sets. Best = heaviest.
    case weightReps
    /// Time to cover a distance (SkiErg 1000 m, lunges 100 m). Best = fastest.
    case timeDistance
    /// Time to finish a number of reps (100 wall balls). Best = fastest.
    case timeReps

    var isTimed: Bool { self != .weightReps }
}

enum CardioType: String, Codable, CaseIterable, Sendable {
    /// `bike` is an indoor or exercise bike; `ride` is cycling outdoors.
    case bike, run, ride, walk, row, ski, other
}

enum DataSource: String, Codable, Sendable {
    /// `live` is a session recorded in NeonLift with live heart rate.
    case manual, health, imported, live
}

@Model
final class WorkoutGroup {
    var id: UUID = UUID()
    var name: String = ""
    var colorHex: String = "#4de3ff"
    var kindRaw: String = GroupKind.lifts.rawValue
    var order: Int = 0
    /// Usual training days, as Calendar weekdays (1 = Sunday … 7 = Saturday).
    var days: [Int] = []
    @Relationship(deleteRule: .nullify, inverse: \Exercise.group)
    var exercises: [Exercise]? = []

    init(name: String, colorHex: String, kind: GroupKind, order: Int, days: [Int] = []) {
        self.name = name
        self.colorHex = colorHex
        self.kindRaw = kind.rawValue
        self.order = order
        self.days = days
    }

    var kind: GroupKind {
        get { GroupKind(rawValue: kindRaw) ?? .lifts }
        set { kindRaw = newValue.rawValue }
    }

    var orderedExercises: [Exercise] {
        (exercises ?? []).sorted { $0.order == $1.order ? $0.name < $1.name : $0.order < $1.order }
    }
}

@Model
final class Exercise {
    var id: UUID = UUID()
    var name: String = ""
    /// Used only when the exercise has no group; grouped exercises take the group's colour.
    var colorHex: String = "#4de3ff"
    var trackingRaw: String = Tracking.weightReps.rawValue
    /// Reps per set (weight × reps), metres (time · distance) or reps (time · reps).
    var target: Double = 0
    /// Starting weight (weight × reps) or the load carried (ball, sandbag), in kg. 0 = none / bodyweight.
    var loadKg: Double = 0
    var order: Int = 0
    /// Shown in Progress on Today. If none are picked, Today shows your most-logged lifts.
    var onToday: Bool = false
    var group: WorkoutGroup?
    @Relationship(deleteRule: .cascade, inverse: \Entry.exercise)
    var entries: [Entry]? = []

    init(name: String, tracking: Tracking, target: Double, loadKg: Double = 0, order: Int = 0,
         colorHex: String = "#4de3ff", group: WorkoutGroup? = nil) {
        self.name = name
        self.trackingRaw = tracking.rawValue
        self.target = target
        self.loadKg = loadKg
        self.order = order
        self.colorHex = colorHex
        self.group = group
    }

    var tracking: Tracking {
        get { Tracking(rawValue: trackingRaw) ?? .weightReps }
        set { trackingRaw = newValue.rawValue }
    }

    var color: String { group?.colorHex ?? colorHex }
}

/// One logged session of one exercise.
@Model
final class Entry {
    var id: UUID = UUID()
    var date: Date = Date()
    var weightKg: Double = 0
    var reps: Int = 0
    var sets: Int = 0
    var seconds: Double = 0
    var exercise: Exercise?
    var workout: Workout?

    /// An empty entry, filled in from the cloud.
    init(cloudID: UUID) { self.id = cloudID }

    init(date: Date, exercise: Exercise, weightKg: Double = 0, reps: Int = 0, sets: Int = 0, seconds: Double = 0) {
        self.date = date
        self.exercise = exercise
        self.weightKg = weightKg
        self.reps = reps
        self.sets = sets
        self.seconds = seconds
    }
}

/// A group done start to finish in the workout flow.
@Model
final class Workout {
    var id: UUID = UUID()
    var startedAt: Date = Date()
    var endedAt: Date?
    var groupID: UUID?
    var groupName: String = ""
    @Relationship(deleteRule: .nullify, inverse: \Entry.workout)
    var entries: [Entry]? = []

    /// An empty workout, filled in from the cloud.
    init(cloudID: UUID) { self.id = cloudID }

    init(startedAt: Date, group: WorkoutGroup) {
        self.startedAt = startedAt
        self.groupID = group.id
        self.groupName = group.name
    }
}

@Model
final class BodyweightEntry {
    var id: UUID = UUID()
    var date: Date = Date()
    var kg: Double = 0
    var sourceRaw: String = DataSource.manual.rawValue

    init(date: Date, kg: Double, source: DataSource = .manual) {
        self.date = date
        self.kg = kg
        self.sourceRaw = source.rawValue
    }

    var source: DataSource { DataSource(rawValue: sourceRaw) ?? .manual }
}

@Model
final class CardioSession {
    var id: UUID = UUID()
    var date: Date = Date()
    var typeRaw: String = CardioType.run.rawValue
    var metres: Double = 0
    var seconds: Double = 0
    var avgHeartRate: Double?
    var maxHeartRate: Double?
    /// Seconds below zones, in fat burn, cardio and peak (live sessions).
    var zoneSeconds: [Double]?
    var energyKcal: Double?
    var climbMetres: Double?
    var sourceRaw: String = DataSource.manual.rawValue
    /// The app that recorded it in Apple Health (e.g. "Fitbit").
    var sourceName: String?
    /// The Apple Health workout's UUID, so a sync never adds it twice.
    var healthID: String?

    init(date: Date, type: CardioType, metres: Double, seconds: Double, source: DataSource = .manual) {
        self.date = date
        self.typeRaw = type.rawValue
        self.metres = metres
        self.seconds = seconds
        self.sourceRaw = source.rawValue
    }

    var type: CardioType {
        get { CardioType(rawValue: typeRaw) ?? .other }
        set { typeRaw = newValue.rawValue }
    }

    var source: DataSource { DataSource(rawValue: sourceRaw) ?? .manual }
}

enum NeonLiftSchema {
    static let models: [any PersistentModel.Type] = [
        WorkoutGroup.self, Exercise.self, Entry.self, Workout.self, BodyweightEntry.self, CardioSession.self,
    ]
}
