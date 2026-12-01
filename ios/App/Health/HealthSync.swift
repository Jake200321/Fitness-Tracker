// Apple Health: reads workouts (your Fitbit's runs and rides land here), heart rate and bodyweight,
// and writes finished lift and HYROX workouts back.

import Foundation
import HealthKit
import Observation
import SwiftData

@MainActor
@Observable
final class HealthSync {
    private let store = HKHealthStore()
    private(set) var isSyncing = false
    private(set) var lastNewCount = 0
    private(set) var lastError: String?

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    var isConnected: Bool { UserDefaults.standard.bool(forKey: Prefs.healthConnected) }

    var lastSync: Date? {
        let t = UserDefaults.standard.double(forKey: Prefs.lastHealthSync)
        return t > 0 ? Date(timeIntervalSince1970: t) : nil
    }

    private static func flag(_ key: String) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? true
    }

    private var readTypes: Set<HKObjectType> {
        [
            HKObjectType.workoutType(),
            HKQuantityType(.heartRate),
            HKQuantityType(.bodyMass),
            HKQuantityType(.activeEnergyBurned),
            HKQuantityType(.distanceWalkingRunning),
            HKQuantityType(.distanceCycling),
            HKQuantityType(.distanceRowing),
            HKQuantityType(.distanceCrossCountrySkiing),
        ]
    }

    /// Asks for access (the system shows its own sheet), then syncs.
    func connect(_ context: ModelContext) async {
        guard isAvailable else {
            lastError = "Apple Health isn't available on this device."
            return
        }
        do {
            try await store.requestAuthorization(toShare: [HKObjectType.workoutType()], read: readTypes)
            UserDefaults.standard.set(true, forKey: Prefs.healthConnected)
            lastError = nil
            await sync(context)
        } catch {
            lastError = error.localizedDescription
        }
    }

    func disconnect() {
        UserDefaults.standard.set(false, forKey: Prefs.healthConnected)
    }

    func syncIfConnected(_ context: ModelContext) async {
        guard isConnected else { return }
        await sync(context)
    }

    func sync(_ context: ModelContext) async {
        guard isAvailable, !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }
        let since = Calendar.current.date(byAdding: .day, value: -180, to: .now) ?? .now
        var added = 0
        if Self.flag(Prefs.healthReadWorkouts) { added += await importWorkouts(context, since: since) }
        if Self.flag(Prefs.healthReadWeight) { await importBodyMass(context, since: since) }
        lastNewCount = added
        UserDefaults.standard.set(Date.now.timeIntervalSince1970, forKey: Prefs.lastHealthSync)
        try? context.save()
    }

    // MARK: Workouts

    private func importWorkouts(_ context: ModelContext, since: Date) async -> Int {
        let predicate = HKQuery.predicateForSamples(withStart: since, end: nil)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.workout(predicate)],
            sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)],
            limit: 500
        )
        let workouts: [HKWorkout]
        do {
            workouts = try await descriptor.result(for: store)
        } catch {
            lastError = error.localizedDescription
            return 0
        }
        let known = Set(((try? context.fetch(FetchDescriptor<CardioSession>())) ?? []).compactMap(\.healthID))
        let ours = Bundle.main.bundleIdentifier
        let readHeart = Self.flag(Prefs.healthReadHeart)
        var added = 0
        for w in workouts {
            if w.sourceRevision.source.bundleIdentifier == ours { continue }
            guard let type = Self.cardioType(w.workoutActivityType) else { continue }
            let id = w.uuid.uuidString
            if known.contains(id) { continue }
            let session = CardioSession(date: w.startDate, type: type, metres: Self.distance(w) ?? 0,
                                        seconds: w.duration, source: .health)
            session.healthID = id
            session.sourceName = w.sourceRevision.source.name
            if readHeart, let hr = w.statistics(for: HKQuantityType(.heartRate))?.averageQuantity() {
                session.avgHeartRate = hr.doubleValue(for: .count().unitDivided(by: .minute()))
            }
            if let kcal = w.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity() {
                session.energyKcal = kcal.doubleValue(for: .kilocalorie())
            }
            if let climb = w.metadata?[HKMetadataKeyElevationAscended] as? HKQuantity {
                session.climbMetres = climb.doubleValue(for: .meter())
            }
            context.insert(session)
            added += 1
        }
        return added
    }

    nonisolated static func cardioType(_ type: HKWorkoutActivityType) -> CardioType? {
        switch type {
        case .running: .run
        case .cycling: .ride
        case .walking, .hiking: .walk
        case .rowing: .row
        case .crossCountrySkiing: .ski
        case .elliptical, .mixedCardio, .highIntensityIntervalTraining, .stairClimbing, .swimming, .other: .other
        default: nil
        }
    }

    private static func distance(_ w: HKWorkout) -> Double? {
        let ids: [HKQuantityTypeIdentifier] = [
            .distanceWalkingRunning, .distanceCycling, .distanceRowing, .distanceCrossCountrySkiing, .distanceSwimming,
        ]
        for id in ids {
            if let q = w.statistics(for: HKQuantityType(id))?.sumQuantity() { return q.doubleValue(for: .meter()) }
        }
        return nil
    }

    // MARK: Bodyweight

    /// One reading a day from a connected scale, never over a weight you typed in.
    private func importBodyMass(_ context: ModelContext, since: Date) async {
        let samples = await bodyMassSamples(since: since, limit: 400)
        let cal = Calendar.current
        let existing = (try? context.fetch(FetchDescriptor<BodyweightEntry>())) ?? []
        var days = Set(existing.map { cal.startOfDay(for: $0.date) })
        for s in samples { // newest first, so the day's latest reading wins
            let day = cal.startOfDay(for: s.date)
            if days.contains(day) { continue }
            days.insert(day)
            context.insert(BodyweightEntry(date: s.date, kg: s.kg, source: .health))
        }
    }

    /// The newest scale reading, for "Use Apple Health reading".
    func latestBodyMass() async -> (kg: Double, date: Date)? {
        guard isAvailable, isConnected else { return nil }
        return await bodyMassSamples(since: .distantPast, limit: 1).first
    }

    private func bodyMassSamples(since: Date, limit: Int) async -> [(kg: Double, date: Date)] {
        let predicate = HKQuery.predicateForSamples(withStart: since, end: nil)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(.bodyMass), predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)],
            limit: limit
        )
        guard let samples = try? await descriptor.result(for: store) else { return [] }
        return samples.map { ($0.quantity.doubleValue(for: .gramUnit(with: .kilo)), $0.startDate) }
    }

    // MARK: Writing

    /// Saves a finished workout so Apple Health has the whole week.
    func saveWorkout(start: Date, end: Date, hyrox: Bool) async {
        guard isAvailable, isConnected, Self.flag(Prefs.healthWrite) else { return }
        let config = HKWorkoutConfiguration()
        config.activityType = hyrox ? .crossTraining : .traditionalStrengthTraining
        let builder = HKWorkoutBuilder(healthStore: store, configuration: config, device: .local())
        do {
            try await builder.beginCollection(at: start)
            try await builder.endCollection(at: max(end, start.addingTimeInterval(60)))
            _ = try await builder.finishWorkout()
        } catch {
            lastError = error.localizedDescription
        }
    }
}
