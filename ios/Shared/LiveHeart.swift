// Shared by the app and the widget extension: Fitbit's heart rate zones and the Live Activity's data.

import Foundation
#if canImport(ActivityKit)
import ActivityKit
#endif

/// Fitbit's three zones (worked out from heart rate reserve), plus below zones.
enum HeartZone: Int, Codable, CaseIterable, Hashable, Sendable {
    case below = 0, fatBurn, cardio, peak

    var name: String { ["Below zones", "Fat burn", "Cardio", "Peak"][rawValue] }

    /// "Zone 2 · Cardio".
    var label: String { self == .below ? "Below zones" : "Zone \(rawValue) · \(name)" }

    /// Lineup Glass scale colours: silver, yellow, orange, coral.
    var hex: String { ["#c9d6e2", "#ffe066", "#ffa94d", "#ff7b72"][rawValue] }
}

/// Zone boundaries from resting and maximum heart rate, the way Fitbit does it:
/// Fat burn from 40%, Cardio from 60%, Peak from 85% of heart rate reserve.
struct HeartZones: Codable, Hashable, Sendable {
    var resting: Int
    var maximum: Int

    private var reserve: Double { Double(max(maximum - resting, 1)) }
    private func at(_ fraction: Double) -> Int { Int((Double(resting) + fraction * reserve).rounded(.up)) }

    var fatBurnFrom: Int { at(0.40) }
    var cardioFrom: Int { at(0.60) }
    var peakFrom: Int { at(0.85) }

    func zone(for bpm: Int) -> HeartZone {
        if bpm >= peakFrom { return .peak }
        if bpm >= cardioFrom { return .cardio }
        if bpm >= fatBurnFrom { return .fatBurn }
        return .below
    }

    /// "111–137", "171+", "under 111".
    func range(_ zone: HeartZone) -> String {
        switch zone {
        case .below: "under \(fatBurnFrom)"
        case .fatBurn: "\(fatBurnFrom)–\(cardioFrom - 1)"
        case .cardio: "\(cardioFrom)–\(peakFrom - 1)"
        case .peak: "\(peakFrom)+"
        }
    }
}

#if canImport(ActivityKit)
/// What the Dynamic Island and Lock Screen show during a live cardio session.
struct LiveHeartAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var bpm: Int
        var zone: HeartZone
        var average: Int
        var connected: Bool
        /// Seconds in below, fat burn, cardio and peak.
        var zoneSeconds: [Double]
    }

    /// "Indoor bike".
    var activity: String
    var startedAt: Date
    var zones: HeartZones
}
#endif
