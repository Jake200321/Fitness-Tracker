import SwiftUI
import SwiftData
import LineupDesign

struct TodayScreen: View {
    @Query(sort: \BodyweightEntry.date) private var weights: [BodyweightEntry]
    @Query(sort: \WorkoutGroup.order) private var groups: [WorkoutGroup]
    @Query(sort: \CardioSession.date, order: .reverse) private var cardio: [CardioSession]
    @Query private var entries: [Entry] // keeps the week panels live as sessions land
    @Environment(Cloud.self) private var cloud
    @AppStorage(Prefs.unit) private var unitRaw = "kg"
    @AppStorage(Prefs.resetWeekday) private var resetWeekday = 2
    @AppStorage(Prefs.radarHidden) private var radarHidden = ""

    @State private var showLogWeight = false
    @State private var showSettings = false
    @State private var showWeek = false
    @State private var workoutGroup: WorkoutGroup?

    private var unit: WeightUnit { WeightUnit(rawValue: unitRaw) ?? .kg }

    var body: some View {
        NavigationStack {
            ScreenScroll {
                hero
                Button("Log weight") { showLogWeight = true }
                    .buttonStyle(LineupPressStyle(.primary))
                    .padding(.bottom, 6)
                trendPanel
                ProgressPanel(unit: unit)
                weekPanel
                upNextPanel
                cardioPanel
                Text(cloud.isSignedIn ? "Synced to your NeonLift account." : "Your data stays on this phone.")
                    .lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
                    .padding(.top, 4)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Text("NeonLift").lineupFont(.headline).foregroundStyle(LineupColor.ink)
                        .fixedSize()
                }
                .sharedBackgroundVisibility(.hidden)
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "slider.horizontal.3") }
                        .accessibilityLabel("Settings")
                }
            }
            .navigationDestination(for: CardioSession.self) { CardioDetail(session: $0) }
            .navigationDestination(for: Exercise.self) { ExerciseDetail(exercise: $0) }
        }
        .sheet(isPresented: $showLogWeight) { LogWeightSheet() }
        .sheet(isPresented: $showSettings) { SettingsSheet() }
        .sheet(isPresented: $showWeek) { WeeklyBalanceSheet() }
        .fullScreenCover(item: $workoutGroup) { WorkoutFlow(group: $0) }
    }

    // MARK: Hero

    @ViewBuilder private var hero: some View {
        if let latest = weights.last {
            let prev = weights.dropLast().last
            let verdict: (String, String?)? = prev.map { p in
                let d = unit.fromKg(latest.kg) - unit.fromKg(p.kg)
                if abs(d) < 0.05 { return ("Same as \(Fmt.shortDate(p.date))", nil) }
                return ("\(d < 0 ? "Down" : "Up") \(Fmt.num(abs(d))) \(unit.rawValue) since \(Fmt.shortDate(p.date))",
                        d < 0 ? "arrow.down" : "arrow.up")
            }
            Hero(place: "Bodyweight", number: Fmt.num(unit.fromKg(latest.kg)), unit: unit.rawValue,
                 verdict: verdict?.0 ?? "First entry", verdictIcon: verdict?.1,
                 note: "Logged \(Fmt.day(latest.date).lowercasedFirst), \(Fmt.timeOfDay(latest.date))"
                    + (latest.source == .health ? " · Apple Health" : "") + " · \(weights.count) entries")
        } else {
            Hero(place: "Bodyweight", number: "—", unit: nil, verdict: "Nothing logged yet",
                 note: "Log your weight to start a trend.")
        }
    }

    // MARK: Panels

    @ViewBuilder private var trendPanel: some View {
        if weights.count >= 2 {
            let recent = Array(weights.suffix(24))
            GlassPanel("Trend", icon: "chart.line.uptrend.xyaxis", trailing: { Text("Last \(recent.count) entries") }) {
                Sparkline(values: recent.map(\.kg), hex: "#ffffff", lineWidth: 2.6, fill: true)
                    .frame(height: 64)
                HStack {
                    Text("\(Fmt.num(unit.fromKg(recent.first!.kg))) · \(Fmt.shortDate(recent.first!.date))")
                    Spacer()
                    Text("\(Fmt.num(unit.fromKg(recent.last!.kg))) · \(Fmt.day(recent.last!.date))")
                }
                .lineupFont(.dataLabel).foregroundStyle(LineupColor.inkMuted)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var weekPanel: some View {
        let since = Week.start(of: .now, resetWeekday: resetWeekday)
        let spokes = Balance.spokes(groups: groups, since: since, cardio: cardio, hidden: radarHidden)
        let done = spokes.reduce(0) { $0 + min($1.count, radarTarget) }
        let left = Week.daysLeft(now: .now, resetWeekday: resetWeekday)
        return Button { showWeek = true } label: {
            GlassPanel("This week", icon: "pentagon", trailing: {
                HStack(spacing: 6) {
                    Text("\(left) \(left == 1 ? "day" : "days") left")
                    Image(systemName: "chevron.right").imageScale(.small)
                }
            }) {
                HStack(spacing: 16) {
                    RadarView(spokes: spokes).frame(width: 104, height: 104)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(done) of \(spokes.count * radarTarget) done").lineupFont(.headline)
                        SpokeLegend(spokes: spokes, showBars: false)
                    }
                }
            }
        }
        .buttonStyle(LineupPressStyle(.plain))
    }

    @ViewBuilder private var upNextPanel: some View {
        if let next = Balance.upNext(groups: groups) {
            GlassPanel("Up next", icon: "dumbbell", trailing: {
                if let last = Balance.lastDone(next) { Text("Last done \(Fmt.day(last))") }
            }) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 8) {
                            Dot(hex: next.colorHex, size: 10)
                            Text(next.name).lineupFont(.title)
                        }
                        Text(next.orderedExercises.map(\.name).joined(separator: " · "))
                            .lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 8)
                    QuietChip(title: "Start", icon: "play.fill") { workoutGroup = next }
                        .accessibilityLabel("Start \(next.name)")
                }
            }
        }
    }

    @ViewBuilder private var cardioPanel: some View {
        if let latest = cardio.first {
            NavigationLink(value: latest) {
                GlassPanel("Latest cardio", icon: "waveform.path.ecg", trailing: {
                    HStack(spacing: 6) {
                        Text(latest.sourceName ?? "Logged by hand")
                        Image(systemName: "chevron.right").imageScale(.small)
                    }
                }) {
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(latest.title).lineupFont(.title)
                            Text([Fmt.clock(latest.seconds),
                                  Fmt.pace(seconds: latest.seconds, metres: latest.metres, type: latest.type),
                                  Fmt.day(latest.date)].compactMap { $0 }.joined(separator: " · "))
                                .lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
                        }
                        Spacer(minLength: 8)
                        if latest.metres > 0 {
                            Text(Fmt.distance(latest.metres, type: latest.type))
                                .font(.system(size: 30, weight: .thin)).monospacedDigit()
                        }
                    }
                }
            }
            .buttonStyle(LineupPressStyle(.plain))
        }
    }
}

extension String {
    /// "Today" → "today", for mid-sentence use.
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}
