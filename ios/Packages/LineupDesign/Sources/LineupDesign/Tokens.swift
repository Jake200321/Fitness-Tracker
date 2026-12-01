// Plain token values (no SwiftUI), so they build and test on any platform, Linux CI included.
// Every value here must equal design/tokens.json; TokenParityTests fails if they drift.

import Foundation

// MARK: - Motion

/// A spring in Apple's model: how long it feels (seconds) and how much it overshoots (0 = none).
/// SwiftUI takes the same numbers: `.spring(duration:bounce:)`. See design/README.md → Motion.
public enum LineupSpringToken: String, CaseIterable, Sendable {
    case release                     // back up after a press
    case selectLead = "select-lead"  // leading edge of a sliding selection
    case selectTrail = "select-trail" // trailing edge, so the selection stretches toward the tap
    case grow                        // shared-element open: + into composer, card into detail
    case close                       // shared-element close, back into its source
    case sheet                       // a sheet settling; the page behind sinking
    case `throw`                     // a sheet released fast
    case alert                       // a dialog settling from scale 1.12
    case roll                        // numbers rolling, arrows turning
    case reward                      // Helpful tap, tally bump

    public var duration: Double {
        switch self {
        case .release: 0.35
        case .selectLead: 0.30
        case .selectTrail: 0.46
        case .grow: 0.50
        case .close: 0.42
        case .sheet: 0.50
        case .throw: 0.42
        case .alert: 0.40
        case .roll: 0.45
        case .reward: 0.50
        }
    }

    public var bounce: Double {
        switch self {
        case .release: 0.15
        case .selectLead: 0.2
        case .selectTrail: 0.1
        case .grow: 0.15
        case .close: 0
        case .sheet: 0
        case .throw: 0.2
        case .alert: 0.15
        case .roll: 0.15
        case .reward: 0.3
        }
    }

    /// Physics form (mass 1), for anything that wants stiffness and damping.
    public var stiffness: Double { pow(2 * .pi / duration, 2) }
    public var damping: Double {
        bounce >= 0 ? (1 - bounce) * 4 * .pi / duration : 4 * .pi / (duration * (1 + bounce))
    }
}

public enum LineupMotionValues {
    /// Every pressable sinks to this scale.
    public static let pressScale = 0.96
    /// Press-down time, cubic-bezier(0.3, 0, 0.5, 1).
    public static let pressDuration = 0.09
    public static let pressCurve = (0.3, 0.0, 0.5, 1.0)
    /// Colour, opacity, and every move under Reduce Motion. cubic-bezier(0.25, 0.1, 0.25, 1).
    public static let fadeDuration = 0.2
    public static let fadeCurve = (0.25, 0.1, 0.25, 1.0)
    /// Theme skies cross-fade this slowly.
    public static let skyCrossFadeDuration = 0.7
    /// Exits: a quick fade and a small shrink.
    public static let exitScale = 0.96
    public static let exitDuration = 0.16
}

// MARK: - Colour (CSS strings, exactly as in design/tokens.json)

public enum LineupTheme: String, CaseIterable, Sendable {
    case clean, dawn, onshore, sundown, night

    /// sky-top, sky-mid, sky-bottom. The page is a top-to-bottom gradient with stops at 0, 0.4 and 1.
    public var skyHex: (top: String, mid: String, bottom: String) {
        switch self {
        case .clean: ("#1c4f80", "#2f6ca6", "#4f8cc4")
        case .dawn: ("#23264a", "#5b4a78", "#b9737a")
        case .onshore: ("#2e3b46", "#4a5a66", "#6e7e8a")
        case .sundown: ("#8c3b36", "#3e1a22", "#0a0709")
        case .night: ("#000000", "#000000", "#0b0b10")
        }
    }
}

public enum LineupColorValue {
    /// Theme-independent colours. The glass-* and blur tokens are for the canvas and web only:
    /// the app uses the system's Liquid Glass instead.
    public static let all: [String: String] = [
        "hairline": "rgba(255,255,255,0.16)",
        "ink": "#ffffff",
        "ink-muted": "rgba(255,255,255,0.88)",
        "solid": "#ffffff",
        "on-solid": "#10283f",
        "fill-quiet": "rgba(255,255,255,0.14)",
        "fill-selected": "rgba(255,255,255,0.92)",
        "action-blue": "#2f8cff",
        "alert": "#e5483e",
        "rate-poor": "#c9d6e2",
        "rate-fair": "#ffe066",
        "rate-good": "#7cf0b0",
        "rate-epic": "#4de3ff",
        "wind-calm": "#a8e6ff",
        "wind-light": "#7cf0b0",
        "wind-moderate": "#ffe066",
        "wind-fresh": "#ffa94d",
        "wind-strong": "#ff7b72",
        "scrim": "rgba(6,16,28,0.5)",
    ]

    /// Rating 1–10 to its colour token.
    public static func ratingToken(_ score: Int) -> String {
        switch score {
        case ...3: "rate-poor"
        case 4...5: "rate-fair"
        case 6...7: "rate-good"
        default: "rate-epic"
        }
    }

    /// Wind speed (km/h) to its colour token.
    public static func windToken(kmh: Double) -> String {
        switch kmh {
        case ..<8: "wind-calm"
        case ..<15: "wind-light"
        case ..<22: "wind-moderate"
        case ..<30: "wind-fresh"
        default: "wind-strong"
        }
    }

    /// Parses "#rrggbb" or "rgba(r,g,b,a)" into 0–1 components.
    public static func rgba(_ css: String) -> (r: Double, g: Double, b: Double, a: Double)? {
        let s = css.trimmingCharacters(in: .whitespaces).lowercased()
        if s.hasPrefix("#"), s.count == 7, let v = UInt32(s.dropFirst(), radix: 16) {
            return (Double((v >> 16) & 0xff) / 255, Double((v >> 8) & 0xff) / 255, Double(v & 0xff) / 255, 1)
        }
        if s.hasPrefix("rgba("), s.hasSuffix(")") {
            let parts = s.dropFirst(5).dropLast().split(separator: ",").compactMap {
                Double($0.trimmingCharacters(in: .whitespaces))
            }
            guard parts.count == 4 else { return nil }
            return (parts[0] / 255, parts[1] / 255, parts[2] / 255, parts[3])
        }
        return nil
    }
}

// MARK: - Spacing and radius (points)

public enum LineupSpace {
    public static let s1 = 4.0   // icon to label
    public static let s2 = 8.0   // inside and between chips
    public static let s3 = 12.0  // between glass panels; panel padding
    public static let s4 = 16.0  // screen side margin
    public static let s5 = 22.0  // floating bar distance from the bottom edge
    public static let s6 = 44.0  // minimum touch target
}

public enum LineupRadius {
    public static let chip = 8.0
    public static let control = 10.0
    public static let panel = 16.0
    public static let card = 22.0
    public static let sheet = 30.0
    public static let pill = 999.0
}

// MARK: - Compass

/// Wind and swell arrows point where the wind or swell is going, with the heading underneath.
public enum LineupCompass {
    static let points = ["N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE",
                         "S", "SSW", "SW", "WSW", "W", "WNW", "NW", "NNW"]
    static let spoken = ["north", "north-north-east", "north-east", "east-north-east",
                         "east", "east-south-east", "south-east", "south-south-east",
                         "south", "south-south-west", "south-west", "west-south-west",
                         "west", "west-north-west", "north-west", "north-north-west"]

    static func index(_ degrees: Double) -> Int {
        let d = degrees.truncatingRemainder(dividingBy: 360) + (degrees < 0 ? 360 : 0)
        return Int((d / 22.5).rounded()) % 16
    }

    /// "SSW" for 202.5°.
    public static func point(fromDegrees degrees: Double) -> String { points[index(degrees)] }
    /// "south-south-west", for VoiceOver.
    public static func spokenPoint(fromDegrees degrees: Double) -> String { spoken[index(degrees)] }
    /// How far to rotate an up-pointing arrow so it points where the wind or swell is going.
    public static func arrowRotation(fromDegrees degrees: Double) -> Double {
        (degrees + 180).truncatingRemainder(dividingBy: 360)
    }
}
