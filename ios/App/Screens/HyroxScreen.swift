import SwiftUI
import SwiftData
import LineupDesign

struct HyroxScreen: View {
    @Query(sort: \WorkoutGroup.order) private var groups: [WorkoutGroup]
    @Query private var entries: [Entry]
    @Query(sort: \CardioSession.date, order: .reverse) private var cardio: [CardioSession]
    @Environment(\.modelContext) private var context
    @AppStorage(Prefs.unit) private var unitRaw = "kg"
    @AppStorage(Prefs.raceDate) private var raceDate = 0.0
    @AppStorage(Prefs.resetWeekday) private var resetWeekday = 2

    @State private var showRaceDate = false
    @State private var showNewStation = false
    @State private var workoutGroup: WorkoutGroup?

    private var unit: WeightUnit { WeightUnit(rawValue: unitRaw) ?? .kg }
    private var hyrox: WorkoutGroup? { groups.first { $0.kind == .hyrox } }
    private var stations: [Exercise] { hyrox?.orderedExercises ?? [] }

    var body: some View {
        NavigationStack {
            ScreenScroll {
                hero
                if let hyrox, !stations.isEmpty {
                    Button { workoutGroup = hyrox } label: { Label("Start station workout", systemImage: "play.fill") }
                        .buttonStyle(LineupPressStyle(.primary))
                        .padding(.bottom, 6)
                }
                racePanel
                stationsPanel
                runningPanel
                otherStationsPanel
            }
            .navigationTitle("HYROX")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showNewStation = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel("Add a station")
                }
            }
            .navigationDestination(for: Exercise.self) { ExerciseDetail(exercise: $0) }
            .navigationDestination(for: CardioSession.self) { CardioDetail(session: $0) }
        }
        .sheet(isPresented: $showRaceDate) { RaceDateSheet() }
        .sheet(isPresented: $showNewStation) { ExerciseEditor(exercise: nil, defaultGroup: hyrox, defaultTracking: .timeDistance) }
        .fullScreenCover(item: $workoutGroup) { WorkoutFlow(group: $0) }
    }

    // MARK: Hero

    /// Best time on each station, added up, and how that total moved in the last 30 days.
    @ViewBuilder private var hero: some View {
        let timed = stations.compactMap { s in s.bestEntry.map { (s, $0) } }
        if timed.isEmpty {
            Hero(place: "Station total", number: "—", verdict: "No station times yet",
                 note: "Log a time on each station to see your total.")
        } else {
            let total = timed.reduce(0) { $0 + $1.1.seconds }
            let monthAgo = Calendar.current.date(byAdding: .day, value: -30, to: .now) ?? .now
            // Stations timed a month ago: their best then against their best now.
            let pairs: [(then: Double, now: Double)] = timed.compactMap { s, best in
                s.sortedEntries.filter { $0.date <= monthAgo }.map(\.seconds).min().map { ($0, best.seconds) }
            }
            let verdict: (String, String?)? = {
                guard !pairs.isEmpty else { return nil }
                let gap = pairs.reduce(0) { $0 + $1.then - $1.now }
                if gap < 1 { return ("No faster than a month ago", nil) }
                return ("\(Fmt.clock(gap)) faster this month", "arrow.up")
            }()
            let note = timed.count == stations.count
                ? "Your best time on each of the \(stations.count) stations, added up"
                : "\(timed.count) of \(stations.count) stations timed so far"
            Hero(place: "Station total", number: Fmt.clock(total), verdict: verdict?.0, verdictIcon: verdict?.1, note: note)
        }
    }

    // MARK: Panels

    private var racePanel: some View {
        GlassPanel("Race", icon: "flag") {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    if raceDate > 0 {
                        let date = Date(timeIntervalSince1970: raceDate)
                        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: .now),
                                                                   to: Calendar.current.startOfDay(for: date)).day ?? 0
                        Text(Fmt.longDate(date)).lineupFont(.title)
                        Text(days < 0 ? "Race done" : days < 14 ? "\(days) \(days == 1 ? "day" : "days") to go" : "\(days / 7) weeks to go")
                            .lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
                    } else {
                        Text("March 2027").lineupFont(.title)
                        Text("Add the race date to count the weeks down").lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
                    }
                }
                Spacer(minLength: 8)
                QuietChip(title: raceDate > 0 ? "Change" : "Set date", icon: "calendar") { showRaceDate = true }
            }
        }
    }

    private var stationsPanel: some View {
        GlassPanel("Stations", icon: "stopwatch", trailing: { Text("Best time") }) {
            if stations.isEmpty {
                Text("No stations yet. Add one with +.").lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
            } else {
                VStack(spacing: 0) {
                    ForEach(stations) { s in
                        RowDivider()
                        NavigationLink(value: s) { StationRow(station: s, unit: unit) }
                            .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var runningPanel: some View {
        let since = Week.start(of: .now, resetWeekday: resetWeekday)
        let runs = cardio.filter { $0.type == .run && $0.metres >= 1000 && $0.seconds > 0 }
        let weekRuns = runs.filter { $0.date >= since }
        let bestPace = runs.map { $0.seconds / ($0.metres / 1000) }.min()
        let weekPace: Double? = weekRuns.isEmpty ? nil
            : weekRuns.reduce(0) { $0 + $1.seconds } / (weekRuns.reduce(0) { $0 + $1.metres } / 1000)
        return GlassPanel("Running · 8 × 1 km in the race", icon: "figure.run") {
            if runs.isEmpty {
                Text("No runs yet. Connect Apple Health in Cardio to bring in your Fitbit runs.")
                    .lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
            } else {
                HStack(alignment: .top) {
                    paceStat(bestPace, "Best average pace")
                    paceStat(weekPace, "This week")
                }
            }
        }
    }

    private func paceStat(_ secondsPerKm: Double?, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(secondsPerKm.map { Fmt.clock($0) } ?? "No runs").font(.system(size: 28, weight: .light)).monospacedDigit()
                if secondsPerKm != nil { Text("/km").lineupFont(.body).foregroundStyle(LineupColor.inkMuted) }
            }
            Text(label).lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var otherStationsPanel: some View {
        let names = Set(stations.map { $0.name.lowercased() })
        let missing = Seed.otherStations.filter { !names.contains($0.name.lowercased()) }
        if let hyrox, !missing.isEmpty {
            GlassPanel("Other race stations", icon: "plus") {
                Text("The race has 8 stations. Add these when you can train them.")
                    .lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
                FlowRow(spacing: 8) {
                    ForEach(missing, id: \.name) { m in
                        QuietChip(title: m.name, icon: "plus") {
                            let ex = Exercise(name: m.name, tracking: m.tracking, target: m.target,
                                              order: stations.count, colorHex: hyrox.colorHex)
                            context.insert(ex)
                            ex.group = hyrox
                            try? context.save()
                        }
                        .accessibilityLabel("Add \(m.name)")
                    }
                }
            }
        }
    }
}

/// Station name and spec, its trend (faster higher), best time and change since the first.
struct StationRow: View {
    let station: Exercise
    let unit: WeightUnit

    var body: some View {
        let times = station.sortedEntries.map(\.seconds)
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(station.name).lineupFont(.headline)
                Text(station.spec(unit)).lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
            }
            Spacer(minLength: 6)
            if times.count >= 2 {
                Sparkline(values: times, hex: station.color, lowerIsBetter: true).frame(width: 56, height: 28)
            }
            VStack(alignment: .trailing, spacing: 0) {
                Text(times.min().map { Fmt.clock($0) } ?? "—").font(.system(size: 22, weight: .light)).monospacedDigit()
                if let first = times.first, let best = times.min(), times.count > 1 {
                    Text(Fmt.gap(best - first)).lineupFont(.dataLabel).monospacedDigit().foregroundStyle(LineupColor.inkMuted)
                }
            }
            .frame(minWidth: 56, alignment: .trailing)
            Image(systemName: "chevron.right").imageScale(.small).foregroundStyle(LineupColor.inkMuted)
        }
        .frame(minHeight: 62)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Wraps chips onto as many lines as they need.
struct FlowRow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, maxX: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0, x + s.width > width { x = 0; y += rowH + spacing; rowH = 0 }
            x += s.width + spacing
            maxX = max(maxX, x - spacing)
            rowH = max(rowH, s.height)
        }
        return CGSize(width: min(maxX, width), height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX, x + s.width > bounds.maxX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            rowH = max(rowH, s.height)
        }
    }
}
