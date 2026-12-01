// A cardio session recorded live: heart rate samples, time in each zone, and the Live Activity
// that puts the heart rate on the Dynamic Island and Lock Screen.

import ActivityKit
import Foundation
import Observation
import SwiftData

@MainActor
@Observable
final class LiveSession: Identifiable {
    let id = UUID()
    let type: CardioType
    let startedAt = Date()
    let zones: HeartZones
    private(set) var samples: [(date: Date, bpm: Int)] = []
    /// Seconds below zones, in fat burn, cardio and peak.
    private(set) var zoneSeconds: [Double] = [0, 0, 0, 0]
    private(set) var hasActivity = false

    private var activity: Activity<LiveHeartAttributes>?
    private var lastPush = Date.distantPast

    init(type: CardioType, zones: HeartZones, showOnIsland: Bool) {
        self.type = type
        self.zones = zones
        if showOnIsland { startActivity() }
    }

    var latest: Int? { samples.last?.bpm }
    var average: Int? { samples.isEmpty ? nil : samples.reduce(0) { $0 + $1.bpm } / samples.count }
    var maximum: Int? { samples.map(\.bpm).max() }

    /// Adds a reading. The gap since the last one (capped at 5 s, so a dropout doesn't count) goes to that reading's zone.
    func record(_ bpm: Int, at now: Date = .now) {
        if let last = samples.last {
            zoneSeconds[zones.zone(for: last.bpm).rawValue] += min(now.timeIntervalSince(last.date), 5)
        }
        samples.append((now, bpm))
        if now.timeIntervalSince(lastPush) >= 1 {
            lastPush = now
            push(connected: true)
        }
    }

    /// Shows the reading as stale on the island while the Fitbit reconnects.
    func markDisconnected() { push(connected: false) }

    // MARK: Live Activity

    private func content(connected: Bool) -> LiveHeartAttributes.ContentState {
        let bpm = latest ?? 0
        return .init(bpm: bpm, zone: zones.zone(for: bpm), average: average ?? 0,
                     connected: connected && latest != nil, zoneSeconds: zoneSeconds)
    }

    private func startActivity() {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let attributes = LiveHeartAttributes(activity: type.label, startedAt: startedAt, zones: zones)
        activity = try? Activity.request(attributes: attributes,
                                         content: ActivityContent(state: content(connected: false), staleDate: nil))
        hasActivity = activity != nil
    }

    /// Activity isn't Sendable, so each update looks it up by id inside its own task.
    private func push(connected: Bool) {
        guard let id = activity?.id else { return }
        let update = ActivityContent(state: content(connected: connected), staleDate: Date.now.addingTimeInterval(15))
        Task {
            for a in Activity<LiveHeartAttributes>.activities where a.id == id { await a.update(update) }
        }
    }

    func endActivity() async {
        guard let id = activity?.id else { return }
        activity = nil
        hasActivity = false
        let final = ActivityContent(state: content(connected: false), staleDate: nil)
        for a in Activity<LiveHeartAttributes>.activities where a.id == id {
            await a.end(final, dismissalPolicy: .immediate)
        }
    }

    // MARK: Saving

    /// Saves the session to Cardio. Distance is optional (an indoor bike may not give one).
    @discardableResult
    func save(into context: ModelContext, metres: Double, end: Date = .now) -> CardioSession {
        let session = CardioSession(date: startedAt, type: type, metres: metres,
                                    seconds: end.timeIntervalSince(startedAt), source: .live)
        session.avgHeartRate = average.map(Double.init)
        session.maxHeartRate = maximum.map(Double.init)
        session.zoneSeconds = zoneSeconds
        session.sourceName = "NeonLift"
        context.insert(session)
        try? context.save()
        return session
    }
}
