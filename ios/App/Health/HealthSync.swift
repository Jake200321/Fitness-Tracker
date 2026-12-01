// Apple Health: reads workouts (your Fitbit's runs and rides land here), heart rate and bodyweight,
// and writes finished workouts and logged bodyweight back.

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
            HKQuantityType(.restingHeartRate),
            HKCharacteristicType(.dateOfBirth),
        ]
    }

    private var shareTypes: Set<HKSampleType> {
        [HKObjectType.workoutType(), HKQuantityType(.heartRate), HKQuantityType(.bodyMass)]
    }

    /// Asks for access (the system shows its own sheet), then syncs.
    func connect(_ context: ModelContext) async {
        guard isAvailable else {
            lastError = "Apple Health isn't available on this device."
            return
        }
        do {
            try await store.requestAuthorization(toShare: shareTypes, read: readTypes)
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
        if Self.flag(Prefs.healthReadHeart) { await readZoneInputs() }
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
        let existing = (try? context.fetch(FetchDescriptor<CardioSession>())) ?? []
        let known = Set(existing.compactMap(\.healthID))
        let ours = Bundle.main.bundleIdentifier
        let readHeart = Self.flag(Prefs.healthReadHeart)
        var added = 0
        for w in workouts {
            if w.sourceRevision.source.bundleIdentifier == ours { continue }
            let indoor = (w.metadata?[HKMetadataKeyIndoorWorkout] as? NSNumber)?.boolValue ?? false
            guard let type = Self.cardioType(w.workoutActivityType, indoor: indoor) else { continue }
            let id = w.uuid.uuidString
            if known.contains(id) { continue }
            // A session you recorded live in NeonLift that your Fitbit also logged: fill in, don't duplicate.
            if let twin = existing.first(where: { $0.healthID == nil && $0.source != .health
                && Self.overlap($0.date, $0.seconds, w.startDate, w.duration) > 0.5 }) {
                twin.healthID = id
                if twin.metres <= 0 { twin.metres = Self.distance(w) ?? 0 }
                if twin.energyKcal == nil, let kcal = w.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity() {
                    twin.energyKcal = kcal.doubleValue(for: .kilocalorie())
                }
                continue
            }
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

    /// Share of the shorter session that overlaps the other, 0–1.
    nonisolated static func overlap(_ aStart: Date, _ aSeconds: Double, _ bStart: Date, _ bSeconds: Double) -> Double {
        let start = max(aStart, bStart)
        let end = min(aStart.addingTimeInterval(aSeconds), bStart.addingTimeInterval(bSeconds))
        let shorter = max(min(aSeconds, bSeconds), 1)
        return max(0, end.timeIntervalSince(start)) / shorter
    }

    nonisolated static func cardioType(_ type: HKWorkoutActivityType, indoor: Bool = false) -> CardioType? {
        switch type {
        case .running: .run
        case .cycling: indoor ? .bike : .ride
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
        return await bodyMassSamples(since: .distantPast, limit: 10).first
    }

    /// Readings from scales and other apps, newest first. NeonLift's own are left out so they don't come back in.
    private func bodyMassSamples(since: Date, limit: Int) async -> [(kg: Double, date: Date)] {
        let predicate = HKQuery.predicateForSamples(withStart: since, end: nil)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(.bodyMass), predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)],
            limit: limit
        )
        guard let samples = try? await descriptor.result(for: store) else { return [] }
        let ours = Bundle.main.bundleIdentifier
        return samples
            .filter { $0.sourceRevision.source.bundleIdentifier != ours }
            .map { ($0.quantity.doubleValue(for: .gramUnit(with: .kilo)), $0.startDate) }
    }

    /// Saves a weight you logged, so Apple Health (and Google Health, through it) has it.
    /// One a day, like the app: logging again the same day replaces NeonLift's earlier reading.
    func saveBodyMass(kg: Double, date: Date) async {
        guard isAvailable, isConnected, Self.flag(Prefs.healthWrite) else { return }
        let type = HKQuantityType(.bodyMass)
        do {
            // Connected before bodyweight could be written: ask once for the new permission.
            if store.authorizationStatus(for: type) == .notDetermined {
                try await store.requestAuthorization(toShare: shareTypes, read: readTypes)
            }
            guard store.authorizationStatus(for: type) == .sharingAuthorized else { return }
            let cal = Calendar.current
            let day = cal.startOfDay(for: date)
            let sameDay = NSCompoundPredicate(andPredicateWithSubpredicates: [
                HKQuery.predicateForSamples(withStart: day, end: cal.date(byAdding: .day, value: 1, to: day)),
                HKQuery.predicateForObjects(from: .default()),
            ])
            _ = try? await store.deleteObjects(of: type, predicate: sameDay)
            let sample = HKQuantitySample(type: type, quantity: HKQuantity(unit: .gramUnit(with: .kilo), doubleValue: kg),
                                          start: date, end: date)
            try await store.save(sample)
        } catch {
            lastError = error.localizedDescription
        }
    }

    // MARK: Heart rate zones

    /// Latest resting heart rate and 220 − age, kept for the zone settings.
    private func readZoneInputs() async {
        let predicate = HKQuery.predicateForSamples(withStart: Calendar.current.date(byAdding: .day, value: -30, to: .now), end: nil)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(.restingHeartRate), predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)],
            limit: 1
        )
        if let rest = try? await descriptor.result(for: store).first {
            let bpm = Int(rest.quantity.doubleValue(for: .count().unitDivided(by: .minute())).rounded())
            UserDefaults.standard.set(bpm, forKey: Prefs.hrRestingHealth)
        }
        if let dob = try? store.dateOfBirthComponents().date,
           let age = Calendar.current.dateComponents([.year], from: dob, to: .now).year, age > 10 {
            UserDefaults.standard.set(220 - age, forKey: Prefs.hrMaxHealth)
        }
    }

    // MARK: Writing

    /// Saves a live cardio session with its heart rate samples.
    func saveCardio(type: CardioType, start: Date, end: Date, samples: [(date: Date, bpm: Int)]) async {
        guard isAvailable, isConnected, Self.flag(Prefs.healthWrite) else { return }
        let config = HKWorkoutConfiguration()
        switch type {
        case .bike: config.activityType = .cycling; config.locationType = .indoor
        case .ride: config.activityType = .cycling; config.locationType = .outdoor
        case .run: config.activityType = .running
        case .walk: config.activityType = .walking
        case .row: config.activityType = .rowing
        case .ski: config.activityType = .crossCountrySkiing
        case .other: config.activityType = .mixedCardio
        }
        let builder = HKWorkoutBuilder(healthStore: store, configuration: config, device: .local())
        let unit = HKUnit.count().unitDivided(by: .minute())
        let hr = HKQuantityType(.heartRate)
        let hrSamples: [HKSample] = samples.map {
            HKQuantitySample(type: hr, quantity: HKQuantity(unit: unit, doubleValue: Double($0.bpm)), start: $0.date, end: $0.date)
        }
        do {
            try await builder.beginCollection(at: start)
            if !hrSamples.isEmpty { try await builder.addSamples(hrSamples) }
            try await builder.endCollection(at: max(end, start.addingTimeInterval(60)))
            _ = try await builder.finishWorkout()
        } catch {
            lastError = error.localizedDescription
        }
    }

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
