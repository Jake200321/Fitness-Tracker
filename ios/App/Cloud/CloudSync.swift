// Keeps SwiftData and the Supabase tables in step.
//
// Each record keeps its app UUID in the cloud. A sync sends up what changed since the last one (compared by
// a fingerprint of each row), marks rows deleted on this phone as deleted up there, then brings down anything
// changed elsewhere since the last pull. The first sync on a phone pulls first, and folds this phone's default
// groups and exercises into ones with the same name already in the account, so a reinstall doesn't duplicate.

import CryptoKit
import Foundation
import Supabase
import SwiftData

// MARK: - Rows (column names as in supabase/migrations)

struct CloudGroupRow: Codable, Sendable, Equatable {
    var id: UUID
    var name: String
    var color_hex: String
    var kind: String
    var sort_order: Int
    var days: [Int]
    var deleted = false
}

struct CloudExerciseRow: Codable, Sendable, Equatable {
    var id: UUID
    var name: String
    var color_hex: String
    var tracking: String
    var target: Double
    var load_kg: Double
    var sort_order: Int
    var on_today: Bool
    var group_id: UUID?
    var deleted = false
}

struct CloudEntryRow: Codable, Sendable, Equatable {
    var id: UUID
    var date: String
    var weight_kg: Double
    var reps: Int
    var sets: Int
    var seconds: Double
    var exercise_id: UUID?
    var workout_id: UUID?
    var deleted = false
}

struct CloudWorkoutRow: Codable, Sendable, Equatable {
    var id: UUID
    var started_at: String
    var ended_at: String?
    var group_id: UUID?
    var group_name: String
    var deleted = false
}

struct CloudBodyweightRow: Codable, Sendable, Equatable {
    var id: UUID
    var date: String
    var kg: Double
    var source: String
    var deleted = false
}

struct CloudCardioRow: Codable, Sendable, Equatable {
    var id: UUID
    var date: String
    var type: String
    var metres: Double
    var seconds: Double
    var avg_heart_rate: Double?
    var max_heart_rate: Double?
    var zone_seconds: [Double]?
    var energy_kcal: Double?
    var climb_metres: Double?
    var source: String
    var source_name: String?
    var health_id: String?
    var deleted = false
}

private struct Meta: Decodable { let id: UUID; let updated_at: String; let deleted: Bool }

// MARK: - Dates

enum CloudDate {
    private nonisolated(unsafe) static let withFraction: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private nonisolated(unsafe) static let plain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    /// Milliseconds, UTC: "2026-12-01T08:00:00.123Z".
    static func string(_ date: Date) -> String { withFraction.string(from: date) }

    /// Reads Postgres timestamps too ("…:00.123456+00:00").
    static func date(_ s: String) -> Date? {
        let trimmed = s.replacingOccurrences(of: #"(\.\d{3})\d+"#, with: "$1", options: .regularExpression)
        return withFraction.date(from: trimmed) ?? plain.date(from: trimmed)
    }

    /// Same instant, give or take the millisecond the cloud keeps.
    static func same(_ a: Date, _ b: Date) -> Bool { abs(a.timeIntervalSince(b)) < 0.002 }
}

// MARK: - Local records as rows

extension WorkoutGroup {
    var row: CloudGroupRow { .init(id: id, name: name, color_hex: colorHex, kind: kindRaw, sort_order: order, days: days) }
    func apply(_ r: CloudGroupRow) {
        if name != r.name { name = r.name }
        if colorHex != r.color_hex { colorHex = r.color_hex }
        if kindRaw != r.kind { kindRaw = r.kind }
        if order != r.sort_order { order = r.sort_order }
        if days != r.days { days = r.days }
    }
}

extension Exercise {
    var row: CloudExerciseRow {
        .init(id: id, name: name, color_hex: colorHex, tracking: trackingRaw, target: target, load_kg: loadKg,
              sort_order: order, on_today: onToday, group_id: group?.id)
    }
    func apply(_ r: CloudExerciseRow, groups: [UUID: WorkoutGroup]) {
        if name != r.name { name = r.name }
        if colorHex != r.color_hex { colorHex = r.color_hex }
        if trackingRaw != r.tracking { trackingRaw = r.tracking }
        if target != r.target { target = r.target }
        if loadKg != r.load_kg { loadKg = r.load_kg }
        if order != r.sort_order { order = r.sort_order }
        if onToday != r.on_today { onToday = r.on_today }
        let g = r.group_id.flatMap { groups[$0] }
        if group?.id != g?.id { group = g }
    }
}

extension Entry {
    var row: CloudEntryRow {
        .init(id: id, date: CloudDate.string(date), weight_kg: weightKg, reps: reps, sets: sets, seconds: seconds,
              exercise_id: exercise?.id, workout_id: workout?.id)
    }
    func apply(_ r: CloudEntryRow, exercises: [UUID: Exercise], workouts: [UUID: Workout]) {
        if let d = CloudDate.date(r.date), !CloudDate.same(d, date) { date = d }
        if weightKg != r.weight_kg { weightKg = r.weight_kg }
        if reps != r.reps { reps = r.reps }
        if sets != r.sets { sets = r.sets }
        if seconds != r.seconds { seconds = r.seconds }
        let e = r.exercise_id.flatMap { exercises[$0] }
        if exercise?.id != e?.id { exercise = e }
        let w = r.workout_id.flatMap { workouts[$0] }
        if workout?.id != w?.id { workout = w }
    }
}

extension Workout {
    var row: CloudWorkoutRow {
        .init(id: id, started_at: CloudDate.string(startedAt), ended_at: endedAt.map(CloudDate.string),
              group_id: groupID, group_name: groupName)
    }
    func apply(_ r: CloudWorkoutRow) {
        if let d = CloudDate.date(r.started_at), !CloudDate.same(d, startedAt) { startedAt = d }
        let end = r.ended_at.flatMap(CloudDate.date)
        if end == nil { if endedAt != nil { endedAt = nil } }
        else if let end, endedAt.map({ !CloudDate.same($0, end) }) ?? true { endedAt = end }
        if groupID != r.group_id { groupID = r.group_id }
        if groupName != r.group_name { groupName = r.group_name }
    }
}

extension BodyweightEntry {
    var row: CloudBodyweightRow { .init(id: id, date: CloudDate.string(date), kg: kg, source: sourceRaw) }
    func apply(_ r: CloudBodyweightRow) {
        if let d = CloudDate.date(r.date), !CloudDate.same(d, date) { date = d }
        if kg != r.kg { kg = r.kg }
        if sourceRaw != r.source { sourceRaw = r.source }
    }
}

extension CardioSession {
    var row: CloudCardioRow {
        .init(id: id, date: CloudDate.string(date), type: typeRaw, metres: metres, seconds: seconds,
              avg_heart_rate: avgHeartRate, max_heart_rate: maxHeartRate, zone_seconds: zoneSeconds,
              energy_kcal: energyKcal, climb_metres: climbMetres, source: sourceRaw, source_name: sourceName,
              health_id: healthID)
    }
    func apply(_ r: CloudCardioRow) {
        if let d = CloudDate.date(r.date), !CloudDate.same(d, date) { date = d }
        if typeRaw != r.type { typeRaw = r.type }
        if metres != r.metres { metres = r.metres }
        if seconds != r.seconds { seconds = r.seconds }
        if avgHeartRate != r.avg_heart_rate { avgHeartRate = r.avg_heart_rate }
        if maxHeartRate != r.max_heart_rate { maxHeartRate = r.max_heart_rate }
        if zoneSeconds != r.zone_seconds { zoneSeconds = r.zone_seconds }
        if energyKcal != r.energy_kcal { energyKcal = r.energy_kcal }
        if climbMetres != r.climb_metres { climbMetres = r.climb_metres }
        if sourceRaw != r.source { sourceRaw = r.source }
        if sourceName != r.source_name { sourceName = r.source_name }
        if healthID != r.health_id { healthID = r.health_id }
    }
}

// MARK: - The sync

@MainActor
struct CloudSync {
    let client: SupabaseClient
    let context: ModelContext
    let userID: UUID

    enum Table: String, CaseIterable, Codable {
        case exercise_groups, exercises, workout_sessions, entries, bodyweight, cardio_sessions
    }

    /// What was last sent or received, per user: the newest cloud change seen and each row's fingerprint.
    struct State: Codable {
        var lastPull: String?
        var sent: [String: [String: String]] = [:]
    }

    private static var folder: URL {
        URL.applicationSupportDirectory.appending(path: "NeonLiftCloud", directoryHint: .isDirectory)
    }
    private var stateURL: URL { Self.folder.appending(path: "\(userID.uuidString).json") }

    static func forget() { try? FileManager.default.removeItem(at: folder) }

    func run() async throws {
        var state = loadState()
        let firstTime = state.lastPull == nil
        if firstTime {
            try await pull(&state, firstTime: true)
            try await push(&state)
        } else {
            try await push(&state)
            try await pull(&state, firstTime: false)
        }
        if context.hasChanges { try context.save() }
        saveState(state)
    }

    // MARK: Push

    private func push(_ state: inout State) async throws {
        try await push(.exercise_groups, all(WorkoutGroup.self).map(\.row), &state)
        try await push(.exercises, all(Exercise.self).map(\.row), &state)
        try await push(.workout_sessions, all(Workout.self).map(\.row), &state)
        try await push(.entries, all(Entry.self).map(\.row), &state)
        try await push(.bodyweight, all(BodyweightEntry.self).map(\.row), &state)
        try await push(.cardio_sessions, all(CardioSession.self).map(\.row), &state)
    }

    private func push<R: Codable & Sendable & Identified>(_ table: Table, _ rows: [R], _ state: inout State) async throws {
        var sent = state.sent[table.rawValue] ?? [:]
        let changed = rows.filter { sent[$0.id.uuidString] != Self.fingerprint($0) }
        for chunk in changed.chunked(200) {
            try await client.from(table.rawValue).upsert(chunk, onConflict: "id").execute()
            for r in chunk { sent[r.id.uuidString] = Self.fingerprint(r) }
            state.sent[table.rawValue] = sent // keep progress if a later chunk fails
        }
        let here = Set(rows.map(\.id.uuidString))
        let gone = sent.keys.filter { !here.contains($0) }
        for chunk in gone.chunked(100) {
            try await client.from(table.rawValue).update(["deleted": true]).in("id", values: chunk).execute()
            for id in chunk { sent[id] = nil }
            state.sent[table.rawValue] = sent
        }
        state.sent[table.rawValue] = sent
    }

    // MARK: Pull

    private func pull(_ state: inout State, firstTime: Bool) async throws {
        let since = state.lastPull
        var newest = since
        func fetch<R: Decodable>(_ table: Table, _: R.Type) async throws -> [(R, Meta)] {
            var out: [(R, Meta)] = []
            var from = 0
            let page = 1000
            while true {
                var query = client.from(table.rawValue).select()
                if let since { query = query.gte("updated_at", value: since) }
                let data = try await query.order("updated_at").range(from: from, to: from + page - 1).execute().data
                let rows = try JSONDecoder().decode([R].self, from: data)
                let metas = try JSONDecoder().decode([Meta].self, from: data)
                out += zip(rows, metas).map { ($0, $1) }
                for m in metas where newest.map({ m.updated_at > $0 }) ?? true { newest = m.updated_at }
                if rows.count < page { break }
                from += page
            }
            return out
        }

        let groupRows = try await fetch(.exercise_groups, CloudGroupRow.self)
        let exerciseRows = try await fetch(.exercises, CloudExerciseRow.self)
        let workoutRows = try await fetch(.workout_sessions, CloudWorkoutRow.self)
        let entryRows = try await fetch(.entries, CloudEntryRow.self)
        let weightRows = try await fetch(.bodyweight, CloudBodyweightRow.self)
        let cardioRows = try await fetch(.cardio_sessions, CloudCardioRow.self)

        var groups = index(all(WorkoutGroup.self))
        apply(groupRows, .exercise_groups, &groups, &state, make: { WorkoutGroup(name: $0.name, colorHex: $0.color_hex, kind: .lifts, order: 0) },
              update: { $0.apply($1) })
        var exercises = index(all(Exercise.self))
        apply(exerciseRows, .exercises, &exercises, &state, make: { Exercise(name: $0.name, tracking: .weightReps, target: 0) },
              update: { [groups] in $0.apply($1, groups: groups) })
        var workouts = index(all(Workout.self))
        apply(workoutRows, .workout_sessions, &workouts, &state, make: { Workout(cloudID: $0.id) }, update: { $0.apply($1) })
        var entries = index(all(Entry.self))
        apply(entryRows, .entries, &entries, &state, make: { Entry(cloudID: $0.id) },
              update: { [exercises, workouts] in $0.apply($1, exercises: exercises, workouts: workouts) })
        var weights = index(all(BodyweightEntry.self))
        apply(weightRows, .bodyweight, &weights, &state, make: { BodyweightEntry(date: .now, kg: $0.kg) }, update: { $0.apply($1) })
        var cardio = index(all(CardioSession.self))
        apply(cardioRows, .cardio_sessions, &cardio, &state,
              make: { CardioSession(date: .now, type: .other, metres: $0.metres, seconds: $0.seconds) }, update: { $0.apply($1) })

        if firstTime {
            foldDuplicates(remoteGroups: Set(groupRows.filter { !$0.1.deleted }.map(\.1.id)),
                           remoteExercises: Set(exerciseRows.filter { !$0.1.deleted }.map(\.1.id)))
        }
        state.lastPull = newest ?? state.lastPull ?? CloudDate.string(.distantPast)
    }

    /// Inserts, updates or deletes local records to match the cloud. Rows that are just this phone's own
    /// changes coming back are skipped, so an edit made mid-sync isn't undone.
    private func apply<R: Identified & Encodable, M: PersistentModel & HasUUID>(
        _ rows: [(R, Meta)], _ table: Table, _ local: inout [UUID: M], _ state: inout State,
        make: (R) -> M, update: (M, R) -> Void
    ) {
        var sent = state.sent[table.rawValue] ?? [:]
        for (row, meta) in rows {
            let key = row.id.uuidString
            if meta.deleted {
                if let m = local[row.id] { context.delete(m); local[row.id] = nil }
                sent[key] = nil
                continue
            }
            let print = Self.fingerprint(row)
            if sent[key] == print, local[row.id] != nil { continue }
            let m: M
            if let existing = local[row.id] {
                m = existing
            } else {
                m = make(row)
                m.id = row.id
                context.insert(m)
                local[row.id] = m
            }
            update(m, row)
            sent[key] = print
        }
        state.sent[table.rawValue] = sent
    }

    /// First sync on this phone: a default group or exercise made here before signing in is merged into the
    /// account's one with the same name, keeping any sessions logged against it.
    private func foldDuplicates(remoteGroups: Set<UUID>, remoteExercises: Set<UUID>) {
        let groups = all(WorkoutGroup.self)
        for g in groups where !remoteGroups.contains(g.id) {
            guard let twin = groups.first(where: { remoteGroups.contains($0.id) && $0.name.lowercased() == g.name.lowercased() })
            else { continue }
            for e in g.exercises ?? [] { e.group = twin }
            context.delete(g)
        }
        let exercises = all(Exercise.self)
        for e in exercises where !remoteExercises.contains(e.id) {
            guard let twin = exercises.first(where: { remoteExercises.contains($0.id) && $0.name.lowercased() == e.name.lowercased() })
            else { continue }
            for entry in e.entries ?? [] { entry.exercise = twin }
            context.delete(e)
        }
    }

    // MARK: Helpers

    private func all<M: PersistentModel>(_: M.Type) -> [M] { (try? context.fetch(FetchDescriptor<M>())) ?? [] }

    private func index<M: HasUUID>(_ items: [M]) -> [UUID: M] {
        Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    }

    nonisolated static func fingerprint<R: Encodable>(_ row: R) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = (try? encoder.encode(row)) ?? Data()
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func loadState() -> State {
        guard let data = try? Data(contentsOf: stateURL) else { return State() }
        return (try? JSONDecoder().decode(State.self, from: data)) ?? State()
    }

    private func saveState(_ state: State) {
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(state) { try? data.write(to: stateURL, options: .atomic) }
    }
}

// MARK: - Small protocols

protocol Identified { var id: UUID { get } }
extension CloudGroupRow: Identified {}
extension CloudExerciseRow: Identified {}
extension CloudEntryRow: Identified {}
extension CloudWorkoutRow: Identified {}
extension CloudBodyweightRow: Identified {}
extension CloudCardioRow: Identified {}

protocol HasUUID: AnyObject { var id: UUID { get set } }
extension WorkoutGroup: HasUUID {}
extension Exercise: HasUUID {}
extension Entry: HasUUID {}
extension Workout: HasUUID {}
extension BodyweightEntry: HasUUID {}
extension CardioSession: HasUUID {}

extension Array {
    func chunked(_ size: Int) -> [[Element]] {
        stride(from: 0, to: count, by: size).map { Array(self[$0..<Swift.min($0 + size, count)]) }
    }
}
