// Weekly balance, "up next" and weekly counts, worked out from the stored sessions.

import Foundation

enum Balance {
    static let cardioID = "cardio"

    /// Every possible spoke: each group with exercises, then Cardio.
    static func allSpokes(groups: [WorkoutGroup], since: Date, cardio: [CardioSession],
                          calendar: Calendar = .current) -> [RadarSpoke] {
        var out: [RadarSpoke] = groups.filter { !($0.exercises ?? []).isEmpty }.map { g in
            let dates = (g.exercises ?? []).flatMap { $0.entries ?? [] }.map(\.date).filter { $0 >= since }
            return RadarSpoke(id: g.id.uuidString, name: g.name, hex: g.colorHex,
                              count: Week.distinctDays(dates, calendar: calendar))
        }
        let cardioCount = cardio.filter { $0.date >= since }.count
        out.append(RadarSpoke(id: cardioID, name: "Cardio", hex: Accent.cardio, count: cardioCount))
        return out
    }

    static func spokes(groups: [WorkoutGroup], since: Date, cardio: [CardioSession], hidden: String) -> [RadarSpoke] {
        let off = Set(hidden.split(separator: ",").map(String.init))
        return allSpokes(groups: groups, since: since, cardio: cardio).filter { !off.contains($0.id) }
    }

    static func lastDone(_ group: WorkoutGroup) -> Date? {
        (group.exercises ?? []).flatMap { $0.entries ?? [] }.map(\.date).max()
    }

    /// The lifts group to do next: one planned for today and not yet done, else the one done longest ago.
    static func upNext(groups: [WorkoutGroup], now: Date = .now, calendar: Calendar = .current) -> WorkoutGroup? {
        let candidates = groups.filter { $0.kind == .lifts && !($0.exercises ?? []).isEmpty }
        let weekday = calendar.component(.weekday, from: now)
        if let planned = candidates.first(where: { g in
            g.days.contains(weekday) && !(lastDone(g).map { calendar.isDate($0, inSameDayAs: now) } ?? false)
        }) {
            return planned
        }
        return candidates.sorted { a, b in
            switch (lastDone(a), lastDone(b)) {
            case (nil, nil): return a.order < b.order
            case (nil, _): return true
            case (_, nil): return false
            case let (x?, y?): return x == y ? a.order < b.order : x < y
            }
        }.first
    }

    /// Distinct group-days of lifting since `since`.
    static func workouts(groups: [WorkoutGroup], kind: GroupKind, since: Date, calendar: Calendar = .current) -> Int {
        groups.filter { $0.kind == kind }.reduce(0) { total, g in
            let dates = (g.exercises ?? []).flatMap { $0.entries ?? [] }.map(\.date).filter { $0 >= since }
            return total + Week.distinctDays(dates, calendar: calendar)
        }
    }
}
