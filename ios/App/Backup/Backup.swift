// Export a JSON backup, and import either that or a backup from the NeonLift web app (neonlift.v1).

import Foundation
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Web app backup (pure parsing, unit-tested)

struct WebBackup: Sendable {
    /// Web app names that mean one of the app's default exercises.
    static let aliases = ["curls": "bicep curl", "curl": "bicep curl", "bicep curls": "bicep curl"]

    struct Exercise: Sendable, Equatable { let id: String; let name: String; let colorHex: String }
    struct Session: Sendable, Equatable { let exerciseID: String; let day: DateComponents; let weightKg: Double; let reps: Int; let sets: Int }
    struct Weight: Sendable, Equatable { let day: DateComponents; let kg: Double }

    var exercises: [Exercise]
    var sessions: [Session]
    var weights: [Weight]

    /// Parses the web app's export. Old per-set sessions become one working set (heaviest set, its reps, set count).
    static func parse(_ data: Data) throws -> WebBackup {
        let raw = try JSONDecoder().decode(Raw.self, from: data)
        let toKg: (Double) -> Double = raw.unit == "lbs" ? { $0 / WeightUnit.lbPerKg } : { $0 }
        let exercises = raw.exercises.map { Exercise(id: $0.id, name: $0.name, colorHex: Accent.fromNeon($0.color ?? "")) }
        let sessions: [Session] = raw.sessions.compactMap { s in
            guard let day = Self.day(s.date) else { return nil }
            if let list = s.setList, !list.isEmpty {
                let top = list.max { ($0.weight ?? 0) < ($1.weight ?? 0) }!
                return Session(exerciseID: s.exerciseId, day: day, weightKg: toKg(top.weight ?? 0),
                               reps: top.reps ?? 5, sets: list.count)
            }
            guard let w = s.weight else { return nil }
            return Session(exerciseID: s.exerciseId, day: day, weightKg: toKg(w), reps: s.reps ?? 5, sets: s.sets ?? 1)
        }
        let weights: [Weight] = (raw.bodyweight ?? []).compactMap { b in
            Self.day(b.date).map { Weight(day: $0, kg: toKg(b.weight)) }
        }
        return WebBackup(exercises: exercises, sessions: sessions, weights: weights)
    }

    static func day(_ iso: String) -> DateComponents? {
        let p = iso.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return DateComponents(year: p[0], month: p[1], day: p[2], hour: 12)
    }

    private struct Raw: Decodable {
        let unit: String?
        let exercises: [RawExercise]
        let sessions: [RawSession]
        let bodyweight: [RawWeight]?
    }

    private struct RawExercise: Decodable { let id: String; let name: String; let color: String? }
    private struct RawWeight: Decodable { let date: String; let weight: Double }
    private struct RawSet: Decodable { let weight: Double?; let reps: Int? }

    private struct RawSession: Decodable {
        let exerciseId: String
        let date: String
        let weight: Double?
        let reps: Int?
        let sets: Int?
        let setList: [RawSet]?

        enum CodingKeys: String, CodingKey { case exerciseId, date, weight, reps, sets }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            exerciseId = try c.decode(String.self, forKey: .exerciseId)
            date = try c.decode(String.self, forKey: .date)
            weight = try? c.decode(Double.self, forKey: .weight)
            reps = try? c.decode(Int.self, forKey: .reps)
            if let n = try? c.decode(Int.self, forKey: .sets) {
                sets = n
                setList = nil
            } else {
                sets = nil
                setList = try? c.decode([RawSet].self, forKey: .sets)
            }
        }
    }
}

// MARK: - NeonLift backup (this app)

struct AppBackup: Codable {
    var app = "NeonLift"
    var version = 2
    var exportedAt = Date()
    var groups: [G]
    var exercises: [E]
    var entries: [En]
    var bodyweight: [B]
    var cardio: [C]

    struct G: Codable { let id: UUID; let name: String; let colorHex: String; let kind: String; let order: Int; let days: [Int] }
    struct E: Codable { let id: UUID; let name: String; let colorHex: String; let tracking: String; let target: Double; let loadKg: Double; let order: Int; let groupID: UUID? }
    struct En: Codable { let date: Date; let exerciseID: UUID; let weightKg: Double; let reps: Int; let sets: Int; let seconds: Double }
    struct B: Codable { let date: Date; let kg: Double; let source: String }
    struct C: Codable { let date: Date; let type: String; let metres: Double; let seconds: Double; let avgHeartRate: Double?; let energyKcal: Double?; let climbMetres: Double?; let source: String; let sourceName: String?; let healthID: String? }

    @MainActor
    static func make(_ context: ModelContext) -> AppBackup {
        let groups = (try? context.fetch(FetchDescriptor<WorkoutGroup>())) ?? []
        let exercises = (try? context.fetch(FetchDescriptor<Exercise>())) ?? []
        let entries = (try? context.fetch(FetchDescriptor<Entry>())) ?? []
        let weights = (try? context.fetch(FetchDescriptor<BodyweightEntry>())) ?? []
        let cardio = (try? context.fetch(FetchDescriptor<CardioSession>())) ?? []
        return AppBackup(
            groups: groups.map { G(id: $0.id, name: $0.name, colorHex: $0.colorHex, kind: $0.kindRaw, order: $0.order, days: $0.days) },
            exercises: exercises.map { E(id: $0.id, name: $0.name, colorHex: $0.colorHex, tracking: $0.trackingRaw, target: $0.target, loadKg: $0.loadKg, order: $0.order, groupID: $0.group?.id) },
            entries: entries.compactMap { e in e.exercise.map { En(date: e.date, exerciseID: $0.id, weightKg: e.weightKg, reps: e.reps, sets: e.sets, seconds: e.seconds) } },
            bodyweight: weights.map { B(date: $0.date, kg: $0.kg, source: $0.sourceRaw) },
            cardio: cardio.map { C(date: $0.date, type: $0.typeRaw, metres: $0.metres, seconds: $0.seconds, avgHeartRate: $0.avgHeartRate, energyKcal: $0.energyKcal, climbMetres: $0.climbMetres, source: $0.sourceRaw, sourceName: $0.sourceName, healthID: $0.healthID) }
        )
    }

    static func encode(_ backup: AppBackup) throws -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        return try enc.encode(backup)
    }

    static func decode(_ data: Data) -> AppBackup? {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        guard let b = try? dec.decode(AppBackup.self, from: data), b.app == "NeonLift" else { return nil }
        return b
    }
}

// MARK: - Importing

@MainActor
enum BackupImporter {
    struct Result { var sessions = 0; var weights = 0; var cardio = 0; var newExercises = 0 }

    /// Adds what's in the file to what's here. Sessions already present (same exercise, day and numbers) are skipped.
    static func importData(_ data: Data, into context: ModelContext) throws -> Result {
        if let app = AppBackup.decode(data) { return importApp(app, context) }
        return importWeb(try WebBackup.parse(data), context)
    }

    private static func existingExercises(_ context: ModelContext) -> [Exercise] {
        (try? context.fetch(FetchDescriptor<Exercise>())) ?? []
    }

    private static func importWeb(_ backup: WebBackup, _ context: ModelContext) -> Result {
        var result = Result()
        let cal = Calendar.current
        var exercises = existingExercises(context)
        var byWebID: [String: Exercise] = [:]
        let used = Set(backup.sessions.map(\.exerciseID))
        for e in backup.exercises where used.contains(e.id) { // an exercise with no sessions isn't worth adding
            let name = WebBackup.aliases[e.name.lowercased()] ?? e.name.lowercased()
            if let match = exercises.first(where: { $0.name.lowercased() == name }) {
                byWebID[e.id] = match
            } else {
                let ex = Exercise(name: e.name, tracking: .weightReps, target: 5, colorHex: e.colorHex)
                context.insert(ex)
                exercises.append(ex)
                byWebID[e.id] = ex
                result.newExercises += 1
            }
        }
        for s in backup.sessions {
            guard let ex = byWebID[s.exerciseID], let date = cal.date(from: s.day) else { continue }
            let dup = (ex.entries ?? []).contains {
                cal.isDate($0.date, inSameDayAs: date) && abs($0.weightKg - s.weightKg) < 0.01 && $0.reps == s.reps && $0.sets == s.sets
            }
            if dup { continue }
            context.insert(Entry(date: date, exercise: ex, weightKg: s.weightKg, reps: s.reps, sets: s.sets))
            result.sessions += 1
        }
        result.weights = addWeights(backup.weights.compactMap { w in cal.date(from: w.day).map { ($0, w.kg, DataSource.imported) } }, context)
        try? context.save()
        return result
    }

    private static func importApp(_ b: AppBackup, _ context: ModelContext) -> Result {
        var result = Result()
        let cal = Calendar.current
        var groups = (try? context.fetch(FetchDescriptor<WorkoutGroup>())) ?? []
        var groupMap: [UUID: WorkoutGroup] = [:]
        for g in b.groups {
            if let match = groups.first(where: { $0.id == g.id || $0.name.lowercased() == g.name.lowercased() }) {
                groupMap[g.id] = match
            } else {
                let ng = WorkoutGroup(name: g.name, colorHex: g.colorHex, kind: GroupKind(rawValue: g.kind) ?? .lifts, order: g.order, days: g.days)
                context.insert(ng)
                groups.append(ng)
                groupMap[g.id] = ng
            }
        }
        var exercises = existingExercises(context)
        var exMap: [UUID: Exercise] = [:]
        for e in b.exercises {
            if let match = exercises.first(where: { $0.id == e.id || $0.name.lowercased() == e.name.lowercased() }) {
                exMap[e.id] = match
            } else {
                let ne = Exercise(name: e.name, tracking: Tracking(rawValue: e.tracking) ?? .weightReps, target: e.target,
                                  loadKg: e.loadKg, order: e.order, colorHex: e.colorHex)
                context.insert(ne)
                ne.group = e.groupID.flatMap { groupMap[$0] }
                exercises.append(ne)
                exMap[e.id] = ne
                result.newExercises += 1
            }
        }
        for en in b.entries {
            guard let ex = exMap[en.exerciseID] else { continue }
            let dup = (ex.entries ?? []).contains {
                abs($0.date.timeIntervalSince(en.date)) < 1 && abs($0.weightKg - en.weightKg) < 0.01 && $0.seconds == en.seconds
            }
            if dup { continue }
            context.insert(Entry(date: en.date, exercise: ex, weightKg: en.weightKg, reps: en.reps, sets: en.sets, seconds: en.seconds))
            result.sessions += 1
        }
        result.weights = addWeights(b.bodyweight.map { ($0.date, $0.kg, DataSource(rawValue: $0.source) ?? .imported) }, context)
        let existingCardio = (try? context.fetch(FetchDescriptor<CardioSession>())) ?? []
        for c in b.cardio {
            if let id = c.healthID, existingCardio.contains(where: { $0.healthID == id }) { continue }
            if existingCardio.contains(where: { abs($0.date.timeIntervalSince(c.date)) < 1 && $0.metres == c.metres }) { continue }
            let s = CardioSession(date: c.date, type: CardioType(rawValue: c.type) ?? .other, metres: c.metres, seconds: c.seconds,
                                  source: DataSource(rawValue: c.source) ?? .imported)
            s.avgHeartRate = c.avgHeartRate
            s.energyKcal = c.energyKcal
            s.climbMetres = c.climbMetres
            s.sourceName = c.sourceName
            s.healthID = c.healthID
            context.insert(s)
            result.cardio += 1
        }
        _ = cal
        try? context.save()
        return result
    }

    /// One bodyweight a day; days already logged here keep their entry.
    private static func addWeights(_ items: [(Date, Double, DataSource)], _ context: ModelContext) -> Int {
        let cal = Calendar.current
        var days = Set(((try? context.fetch(FetchDescriptor<BodyweightEntry>())) ?? []).map { cal.startOfDay(for: $0.date) })
        var added = 0
        for (date, kg, source) in items {
            let day = cal.startOfDay(for: date)
            if days.contains(day) { continue }
            days.insert(day)
            context.insert(BodyweightEntry(date: date, kg: kg, source: source))
            added += 1
        }
        return added
    }
}

// MARK: - File document for the share sheet

struct BackupDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
