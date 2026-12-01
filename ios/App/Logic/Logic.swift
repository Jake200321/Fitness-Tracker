// Pure logic: preferences keys, units, formatting, the weekly period, bests and verdicts.
// Kept free of views so the unit tests can cover it.

import Foundation
import LineupDesign

// MARK: - Preferences

enum Prefs {
    static let unit = "unit"                       // "kg" | "lbs"
    static let sky = "sky"                         // "auto" | LineupTheme raw value
    static let resetWeekday = "resetWeekday"       // Calendar weekday the week starts on
    static let raceDate = "raceDate"               // timeIntervalSince1970, 0 = not set
    static let radarHidden = "radarHidden"         // comma-separated spoke ids left off the radar
    static let healthConnected = "healthConnected"
    static let healthReadWorkouts = "healthReadWorkouts"
    static let healthReadHeart = "healthReadHeart"
    static let healthReadWeight = "healthReadWeight"
    static let healthWrite = "healthWrite"
    static let skippedSignIn = "skippedSignIn"     // chose "Not now" on the log-in screen
    static let lastCloudSync = "lastCloudSync"
    static let lastHealthSync = "lastHealthSync"
    static let seeded = "seededDefaults"
    static let hrResting = "hrResting"             // your own resting heart rate, 0 = use Apple Health or default
    static let hrMax = "hrMax"                     // your own maximum, 0 = use age from Apple Health or default
    static let hrRestingHealth = "hrRestingHealth" // latest resting heart rate from Apple Health
    static let hrMaxHealth = "hrMaxHealth"         // 220 − age, from Apple Health's date of birth
    static let showOnIsland = "showOnIsland"
}

extension HeartZones {
    static let defaultResting = 60
    static let defaultMaximum = 190

    /// Your setting, else Apple Health, else 60 and 190.
    static func current(_ d: UserDefaults = .standard) -> HeartZones {
        func pick(_ own: String, _ health: String, _ fallback: Int) -> Int {
            let o = d.integer(forKey: own), h = d.integer(forKey: health)
            return o > 0 ? o : h > 0 ? h : fallback
        }
        return HeartZones(resting: pick(Prefs.hrResting, Prefs.hrRestingHealth, defaultResting),
                          maximum: pick(Prefs.hrMax, Prefs.hrMaxHealth, defaultMaximum))
    }
}

/// Sessions per spoke that fill it on the weekly radar.
let radarTarget = 2

// MARK: - Units

enum WeightUnit: String, CaseIterable, Sendable {
    case kg, lbs

    static let lbPerKg = 2.2046226218

    func fromKg(_ kg: Double) -> Double { self == .kg ? kg : kg * Self.lbPerKg }
    func toKg(_ value: Double) -> Double { self == .kg ? value : value / Self.lbPerKg }
    /// Plate step for a working set.
    var plateStep: Double { self == .kg ? 2.5 : 5 }
}

// MARK: - Formatting

enum Fmt {
    /// "80", "77.5", "82.4". Drops a trailing ".0".
    static func num(_ value: Double, decimals: Int = 1) -> String {
        let p = pow(10, Double(decimals))
        let r = (value * p).rounded() / p
        if r == r.rounded() { return String(Int(r)) }
        return String(format: "%.\(decimals)f", r)
    }

    /// Weight in the chosen unit, "Body" for bodyweight exercises.
    static func weight(_ kg: Double, _ unit: WeightUnit) -> String {
        kg <= 0 ? "Body" : "\(num(unit.fromKg(kg))) \(unit.rawValue)"
    }

    /// "4:21", "28:14", "1:02:05".
    static func clock(_ seconds: Double) -> String {
        let s = max(0, Int(seconds.rounded()))
        let h = s / 3600, m = (s % 3600) / 60, x = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, x) : String(format: "%d:%02d", m, x)
    }

    /// A signed gap in seconds, "−0:12" / "+0:03".
    static func gap(_ seconds: Double) -> String {
        (seconds < 0 ? "−" : "+") + clock(abs(seconds))
    }

    /// "5.2 km" or "1000 m".
    static func distance(_ metres: Double, type: CardioType? = nil) -> String {
        if type == .row || type == .ski || metres < 1000 { return "\(Int(metres.rounded())) m" }
        return "\(num(metres / 1000)) km"
    }

    /// Pace for a cardio session: "/km" for runs and walks, "km/h" for rides, "/500 m" for rowers and SkiErgs.
    static func pace(seconds: Double, metres: Double, type: CardioType) -> String? {
        guard seconds > 0, metres > 0 else { return nil }
        switch type {
        case .ride, .bike: return "\(num(metres / 1000 / (seconds / 3600))) km/h"
        case .row, .ski: return "\(clock(seconds / (metres / 500))) /500 m"
        default: return "\(clock(seconds / (metres / 1000))) /km"
        }
    }

    nonisolated(unsafe) private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_AU")
        f.dateFormat = "EEE d MMM"
        return f
    }()

    nonisolated(unsafe) private static let shortFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_AU")
        f.dateFormat = "d MMM"
        return f
    }()

    nonisolated(unsafe) private static let longFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_AU")
        f.dateFormat = "EEE d MMM yyyy"
        return f
    }()

    /// "Today", "Yesterday", then "Fri 27 Nov".
    static func day(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "Today" }
        if let y = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: y) {
            return "Yesterday"
        }
        return dayFormatter.string(from: date)
    }

    /// "27 Nov".
    static func shortDate(_ date: Date) -> String { shortFormatter.string(from: date) }

    /// "Sat 14 Mar 2027".
    static func longDate(_ date: Date) -> String { longFormatter.string(from: date) }

    /// "6:42am".
    static func timeOfDay(_ date: Date, calendar: Calendar = .current) -> String {
        let h = calendar.component(.hour, from: date), m = calendar.component(.minute, from: date)
        let h12 = h % 12 == 0 ? 12 : h % 12
        return String(format: "%d:%02d%@", h12, m, h < 12 ? "am" : "pm")
    }

    static func weekdayName(_ weekday: Int) -> String {
        ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"][(weekday - 1 + 7) % 7]
    }
}

// MARK: - The weekly period

enum Week {
    /// Midnight on the most recent `resetWeekday` (1 = Sunday … 7 = Saturday), today included.
    static func start(of now: Date, resetWeekday: Int, calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: now)
        let weekday = calendar.component(.weekday, from: today)
        let back = (weekday - resetWeekday + 7) % 7
        return calendar.date(byAdding: .day, value: -back, to: today) ?? today
    }

    /// Whole days until the next reset (1 on the last day).
    static func daysLeft(now: Date, resetWeekday: Int, calendar: Calendar = .current) -> Int {
        let start = start(of: now, resetWeekday: resetWeekday, calendar: calendar)
        let next = calendar.date(byAdding: .day, value: 7, to: start) ?? start
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: next).day ?? 0
        return max(1, days)
    }

    /// Number of distinct calendar days among `dates`.
    static func distinctDays(_ dates: [Date], calendar: Calendar = .current) -> Int {
        Set(dates.map { calendar.startOfDay(for: $0) }).count
    }
}

// MARK: - Sky

enum SkyChoice {
    /// "auto" follows the time of day: dawn, clean through the day, sundown, then night.
    static func resolve(_ choice: String, at date: Date, calendar: Calendar = .current) -> LineupTheme {
        if let fixed = LineupTheme(rawValue: choice) { return fixed }
        let h = calendar.component(.hour, from: date)
        switch h {
        case 5..<8: return .dawn
        case 8..<17: return .clean
        case 17..<20: return .sundown
        default: return .night
        }
    }

    static let names: [(id: String, name: String, note: String)] = [
        ("auto", "Auto", "By time of day"),
        ("clean", "Clean", "Day blue"),
        ("dawn", "Dawn", "First light"),
        ("onshore", "Onshore", "Slate grey"),
        ("sundown", "Sundown", "Dusk red"),
        ("night", "Night", "Black, stars"),
    ]
}

// MARK: - Accent colours

enum Accent {
    /// The Lineup Glass scale colours, used for groups and ungrouped exercises.
    static let all: [(hex: String, name: String)] = [
        ("#4de3ff", "Cyan"), ("#ff7b72", "Coral"), ("#7cf0b0", "Mint"),
        ("#ffa94d", "Orange"), ("#ffe066", "Yellow"), ("#a8e6ff", "Sky"), ("#c9d6e2", "Silver"),
    ]

    static let cardio = "#ffe066"

    /// Maps the old neon colours from the web app onto the nearest Lineup colour.
    static func fromNeon(_ hex: String) -> String {
        let map: [String: String] = [
            "#00f0ff": "#4de3ff", "#ff2bd6": "#ff7b72", "#39ff14": "#7cf0b0", "#ff9e2c": "#ffa94d",
            "#b14dff": "#c9d6e2", "#f5ff3d": "#ffe066", "#2cffd4": "#7cf0b0", "#ff5c7a": "#ff7b72",
            "#7c8bff": "#a8e6ff", "#ff7b2c": "#ffa94d",
        ]
        return map[hex.lowercased()] ?? (all.contains { $0.hex == hex.lowercased() } ? hex.lowercased() : "#4de3ff")
    }
}

// MARK: - Bests and verdicts

enum Progress {
    /// Is `a` better than `b` for this kind of tracking?
    static func isBetter(_ a: Double, than b: Double, tracking: Tracking) -> Bool {
        tracking.isTimed ? a < b : a > b
    }

    /// The figure that counts for an entry: weight, or time.
    static func metric(_ entry: Entry, tracking: Tracking) -> Double {
        tracking.isTimed ? entry.seconds : entry.weightKg
    }

    /// The verdict line under a hero number, comparing the latest entry with the ones before it.
    static func verdict(values: [Double], tracking: Tracking, unit: WeightUnit) -> (text: String, icon: String?)? {
        guard let last = values.last else { return nil }
        let earlier = values.dropLast()
        guard let prev = earlier.last else { return ("First one logged", nil) }
        let bestBefore = earlier.reduce(earlier.first!) { isBetter($1, than: $0, tracking: tracking) ? $1 : $0 }
        let diff = last - prev
        if tracking.isTimed {
            let gap = Int(abs(diff).rounded())
            if isBetter(last, than: bestBefore, tracking: tracking) {
                return ("New best · \(Int((bestBefore - last).rounded())) s faster", "arrow.up")
            }
            if gap == 0 { return ("Same as last time", nil) }
            return diff < 0 ? ("\(gap) s faster than last time", "arrow.up") : ("\(gap) s slower than last time", "arrow.down")
        } else {
            let shown = Fmt.num(abs(unit.fromKg(last) - unit.fromKg(prev)))
            if isBetter(last, than: bestBefore, tracking: tracking) {
                return ("New best · up \(Fmt.num(unit.fromKg(last) - unit.fromKg(bestBefore))) \(unit.rawValue)", "arrow.up")
            }
            if abs(diff) < 0.01 { return ("Same as last session", nil) }
            return diff > 0
                ? ("Up \(shown) \(unit.rawValue) on last session", "arrow.up")
                : ("Down \(shown) \(unit.rawValue) on last session", "arrow.down")
        }
    }
}

extension Exercise {
    var sortedEntries: [Entry] { (entries ?? []).sorted { $0.date < $1.date } }

    var bestEntry: Entry? {
        sortedEntries.reduce(nil) { best, e in
            guard let best else { return e }
            return Progress.isBetter(Progress.metric(e, tracking: tracking), than: Progress.metric(best, tracking: tracking), tracking: tracking) ? e : best
        }
    }

    /// "1000 m", "100 reps · 6 kg ball", "8 reps".
    func spec(_ unit: WeightUnit) -> String {
        switch tracking {
        case .weightReps:
            return "\(Int(target)) reps"
        case .timeDistance:
            let load = loadKg > 0 ? " · \(Fmt.weight(loadKg, unit))" : ""
            return "\(Int(target)) m\(load)"
        case .timeReps:
            let load = loadKg > 0 ? " · \(Fmt.weight(loadKg, unit)) ball" : ""
            return "\(Int(target)) reps\(load)"
        }
    }

    /// "80 kg × 5 · 3 sets" or "4:21".
    func summary(_ entry: Entry, _ unit: WeightUnit) -> String {
        switch tracking {
        case .weightReps:
            return "\(Fmt.weight(entry.weightKg, unit)) × \(entry.reps) · \(entry.sets) \(entry.sets == 1 ? "set" : "sets")"
        case .timeDistance, .timeReps:
            return Fmt.clock(entry.seconds)
        }
    }

    /// "80 kg · 5×3" for compact rows.
    func compact(_ entry: Entry, _ unit: WeightUnit) -> String {
        switch tracking {
        case .weightReps: return "\(Fmt.weight(entry.weightKg, unit)) · \(entry.reps)×\(entry.sets)"
        case .timeDistance, .timeReps: return Fmt.clock(entry.seconds)
        }
    }
}

extension CardioType {
    var label: String {
        switch self {
        case .bike: "Indoor bike"
        case .run: "Run"
        case .ride: "Ride"
        case .walk: "Walk"
        case .row: "Row"
        case .ski: "SkiErg"
        case .other: "Cardio"
        }
    }

    var symbol: String {
        switch self {
        case .bike: "figure.indoor.cycle"
        case .run: "figure.run"
        case .ride: "figure.outdoor.cycle"
        case .walk: "figure.walk"
        case .row: "figure.rower"
        case .ski: "figure.skiing.crosscountry"
        case .other: "heart"
        }
    }
}

extension CardioSession {
    /// "Morning run", "Evening ride", "Row".
    var title: String {
        guard type == .run || type == .ride || type == .walk else { return type.label }
        let h = Calendar.current.component(.hour, from: date)
        let part = h < 5 ? "Night" : h < 12 ? "Morning" : h < 17 ? "Afternoon" : h < 21 ? "Evening" : "Night"
        return "\(part) \(type.label.lowercased())"
    }
}
