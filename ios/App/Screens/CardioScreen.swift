import SwiftUI
import SwiftData
import Charts
import LineupDesign

struct CardioScreen: View {
    @Query(sort: \CardioSession.date, order: .reverse) private var sessions: [CardioSession]
    @Environment(HealthSync.self) private var health
    @AppStorage(Prefs.resetWeekday) private var resetWeekday = 2
    @AppStorage(Prefs.showOnIsland) private var showOnIsland = true
    @State private var showLog = false
    @State private var showHealth = false
    @State private var showStart = false
    @State private var pendingType: CardioType?
    @State private var liveSession: LiveSession?

    var body: some View {
        NavigationStack {
            ScreenScroll {
                let since = Week.start(of: .now, resetWeekday: resetWeekday)
                let lastStart = Calendar.current.date(byAdding: .day, value: -7, to: since) ?? since
                let week = sessions.filter { $0.date >= since }
                // Last week up to the same point, so a fresh week isn't compared with a finished one.
                let samePoint = lastStart.addingTimeInterval(Date.now.timeIntervalSince(since))
                let lastWeek = sessions.filter { $0.date >= lastStart && $0.date < samePoint }
                hero(week: week, lastWeek: lastWeek)
                Button { showStart = true } label: { Label("Start cardio", systemImage: "play.fill") }
                    .buttonStyle(LineupPressStyle(.primary))
                Button("Log a past session") { showLog = true }
                    .buttonStyle(LineupPressStyle(.plain))
                    .lineupFont(.footnote).fontWeight(.semibold)
                    .foregroundStyle(LineupColor.ink)
                if sessions.isEmpty {
                    emptyPanel
                } else {
                    weeklyPanel(since: since)
                    recentPanel
                    bestsPanel
                }
            }
            .navigationTitle("Cardio")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showHealth = true } label: { Image(systemName: "heart") }
                        .accessibilityLabel("Apple Health sync")
                }
            }
            .navigationDestination(for: CardioSession.self) { CardioDetail(session: $0) }
            .refreshable { await health.sync(context) }
        }
        .sheet(isPresented: $showLog) { LogCardioSheet() }
        .sheet(isPresented: $showHealth) { HealthSheet() }
        .sheet(isPresented: $showStart, onDismiss: {
            if let type = pendingType {
                pendingType = nil
                liveSession = LiveSession(type: type, zones: HeartZones.current(), showOnIsland: showOnIsland)
            }
        }) {
            StartCardioSheet { pendingType = $0 }
        }
        .fullScreenCover(item: $liveSession) { LiveSessionView(session: $0) }
    }

    @Environment(\.modelContext) private var context

    // MARK: Hero

    private func hero(week: [CardioSession], lastWeek: [CardioSession]) -> some View {
        let km = week.reduce(0) { $0 + $1.metres } / 1000
        let lastKm = lastWeek.reduce(0) { $0 + $1.metres } / 1000
        let diff = km - lastKm
        let verdict: (String, String?)? = lastWeek.isEmpty && week.isEmpty ? nil
            : abs(diff) < 0.05 ? ("Level with last week so far", nil)
            : ("\(Fmt.num(abs(diff))) km \(diff > 0 ? "ahead of" : "behind") last week", diff > 0 ? "arrow.up" : "arrow.down")
        var byType: [CardioType: Double] = [:]
        for s in week where s.metres > 0 { byType[s.type, default: 0] += s.metres }
        var parts = CardioType.allCases.compactMap { t in byType[t].map { "\(t.label) \(Fmt.num($0 / 1000))" } }
        if !parts.isEmpty { parts[parts.count - 1] += " km" }
        if let synced = health.lastSync, health.isConnected { parts.append("synced \(Fmt.timeOfDay(synced))") }
        return Hero(place: "This week", number: Fmt.num(km), unit: "km",
                    verdict: verdict?.0 ?? (week.isEmpty ? "Nothing yet this week" : nil), verdictIcon: verdict?.1,
                    note: parts.isEmpty ? nil : parts.joined(separator: " · "))
    }

    // MARK: Panels

    private var emptyPanel: some View {
        GlassPanel("Get started", icon: "heart") {
            Text("No cardio yet. Connect Apple Health to bring in your Fitbit runs and rides, or log one by hand.")
                .lineupFont(.body)
            QuietChip(title: "Connect Apple Health", icon: "heart") { showHealth = true }
        }
    }

    private func weeklyPanel(since: Date) -> some View {
        let cal = Calendar.current
        let weeks: [(start: Date, km: Double)] = (0..<8).reversed().map { back in
            let start = cal.date(byAdding: .day, value: -7 * back, to: since) ?? since
            let end = cal.date(byAdding: .day, value: 7, to: start) ?? start
            let km = sessions.filter { $0.date >= start && $0.date < end }.reduce(0) { $0 + $1.metres } / 1000
            return (start, km)
        }
        return GlassPanel("Weekly distance", icon: "chart.bar", trailing: { Text("8 weeks · km") }) {
            let labels = weeks.indices.map { $0 == weeks.count - 1 ? "Now" : Fmt.shortDate(weeks[$0].start) }
            Chart {
                ForEach(weeks.indices, id: \.self) { i in
                    BarMark(x: .value("Week", labels[i]), y: .value("km", weeks[i].km), width: .ratio(0.62))
                        .foregroundStyle(i == weeks.count - 1 ? Color.white : Color.white.opacity(0.4))
                        .cornerRadius(6)
                        .annotation(position: .top) {
                            if i == weeks.count - 1 {
                                Text(Fmt.num(weeks[i].km)).lineupFont(.dataLabel).foregroundStyle(LineupColor.ink)
                            }
                        }
                }
            }
            .chartXScale(domain: labels)
            .chartYAxis(.hidden)
            .chartXAxis {
                AxisMarks(values: [labels[0], labels[2], labels[4], labels[7]]) { value in
                    AxisValueLabel {
                        if let s = value.as(String.self) {
                            Text(s).lineupFont(.dataLabel)
                                .foregroundStyle(s == "Now" ? LineupColor.ink : LineupColor.inkMuted)
                        }
                    }
                }
            }
            .frame(height: 150)
            .accessibilityLabel("Weekly distance over 8 weeks, \(Fmt.num(weeks.last?.km ?? 0)) kilometres this week")
        }
    }

    private var recentPanel: some View {
        GlassPanel("Recent", icon: "clock") {
            VStack(spacing: 0) {
                ForEach(sessions.prefix(8)) { s in
                    RowDivider()
                    NavigationLink(value: s) { CardioRow(session: s) }.buttonStyle(.plain)
                }
            }
        }
    }

    private var bestsPanel: some View {
        let runs = sessions.filter { $0.type == .run && $0.metres >= 1000 && $0.seconds > 0 }
        let rides = sessions.filter { $0.type == .ride }
        let monthAgo = Calendar.current.date(byAdding: .month, value: -1, to: .now) ?? .now
        let bests: [(String, String)] = [
            (runs.map { $0.seconds / ($0.metres / 1000) }.min().map { "\(Fmt.clock($0)) /km" } ?? "No runs", "Best run pace"),
            (runs.map(\.metres).max().map { Fmt.distance($0) } ?? "No runs", "Longest run"),
            (rides.map(\.metres).max().map { Fmt.distance($0) } ?? "No rides", "Longest ride"),
            ("\(runs.filter { $0.date >= monthAgo }.count)", "Runs this month"),
        ]
        return GlassPanel("Bests", icon: "trophy") {
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], spacing: 12) {
                ForEach(bests, id: \.1) { value, label in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(value).font(.system(size: 24, weight: .light)).monospacedDigit()
                        Text(label).lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

struct CardioRow: View {
    let session: CardioSession

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: session.type.symbol)
                .frame(width: 36, height: 36)
                .background(LineupColor.fillQuiet, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(session.metres > 0 ? "\(session.title) · \(Fmt.distance(session.metres, type: session.type))" : session.title)
                    .lineupFont(.headline)
                Text([Fmt.clock(session.seconds),
                      Fmt.pace(seconds: session.seconds, metres: session.metres, type: session.type),
                      session.sourceName ?? (session.source == .manual ? "logged by hand" : nil)]
                    .compactMap { $0 }.joined(separator: " · "))
                    .lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
            }
            Spacer(minLength: 6)
            Text(Fmt.day(session.date)).lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
        }
        .frame(minHeight: 62)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// One run, ride or other session.
struct CardioDetail: View {
    let session: CardioSession
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDelete = false

    var body: some View {
        ScreenScroll {
            Hero(place: session.title,
                 number: session.metres > 0 ? (session.type == .row || session.type == .ski ? "\(Int(session.metres))" : Fmt.num(session.metres / 1000)) : Fmt.clock(session.seconds),
                 unit: session.metres > 0 ? (session.type == .row || session.type == .ski ? "m" : "km") : nil,
                 verdict: Fmt.pace(seconds: session.seconds, metres: session.metres, type: session.type).map { session.type == .ride ? "\($0) average" : "\($0) average" },
                 note: "\(Fmt.day(session.date)), \(Fmt.timeOfDay(session.date)) · counts toward Cardio this week")
            let stats: [(String, String, String)] = [
                ("Time", Fmt.clock(session.seconds), ""),
                session.avgHeartRate.map { ("Heart rate", "\(Int($0.rounded()))", " bpm avg") },
                session.maxHeartRate.map { ("Max heart rate", "\(Int($0.rounded()))", " bpm") },
                session.climbMetres.map { ("Climb", "\(Int($0.rounded()))", " m") },
                session.energyKcal.map { ("Energy", "\(Int($0.rounded()))", " kcal") },
            ].compactMap { $0 }
            GlassPanel("Session", icon: "waveform.path.ecg") {
                LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], spacing: 14) {
                    ForEach(stats, id: \.0) { label, value, unit in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(label).lineupFont(.panelCaps).foregroundStyle(LineupColor.inkMuted)
                            HStack(alignment: .firstTextBaseline, spacing: 0) {
                                Text(value).font(.system(size: 28, weight: .light)).monospacedDigit()
                                Text(unit).lineupFont(.body).foregroundStyle(LineupColor.inkMuted)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            if let zs = session.zoneSeconds, zs.reduce(0, +) > 0 {
                GlassPanel("Time in zones", icon: "clock") {
                    ZoneBar(seconds: zs).frame(height: 14)
                    ZoneLegend(zones: HeartZones.current(), seconds: zs)
                }
            }
            Text(session.source == .health
                 ? "From \(session.sourceName ?? "Apple Health"), via Apple Health"
                 : session.source == .live ? "Recorded live in NeonLift with your Fitbit's heart rate" : "Logged by hand")
                .lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
            if session.source != .health {
                Button("Delete session", role: .destructive) { confirmDelete = true }
                    .buttonStyle(LineupPressStyle(.secondary))
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Delete this session?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                context.delete(session)
                try? context.save()
                dismiss()
            }
        }
    }
}
