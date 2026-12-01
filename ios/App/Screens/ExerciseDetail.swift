import SwiftUI
import SwiftData
import Charts
import LineupDesign

/// One exercise or HYROX station: latest reading, verdict, progress chart and history.
struct ExerciseDetail: View {
    @Bindable var exercise: Exercise
    @Environment(\.modelContext) private var context
    @AppStorage(Prefs.unit) private var unitRaw = "kg"
    @State private var showLog = false
    @State private var showEdit = false
    @State private var pendingDelete: Entry?

    private var unit: WeightUnit { WeightUnit(rawValue: unitRaw) ?? .kg }
    private var tracking: Tracking { exercise.tracking }
    private var history: [Entry] { exercise.sortedEntries }

    var body: some View {
        ScreenScroll {
            hero
            Button { showLog = true } label: {
                Label(tracking.isTimed ? "Log a time" : "Log session",
                      systemImage: tracking.isTimed ? "stopwatch" : "plus")
            }
            .buttonStyle(LineupPressStyle(.primary))
            .padding(.bottom, 6)
            if tracking.isTimed, !history.isEmpty { statsPanel }
            if history.count >= 2 { chartPanel }
            historyPanel
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showEdit = true } label: { Image(systemName: "pencil") }
                    .accessibilityLabel("Edit \(exercise.name)")
            }
        }
        .sheet(isPresented: $showLog) { LogEntrySheet(exercise: exercise) }
        .sheet(isPresented: $showEdit) { ExerciseEditor(exercise: exercise, defaultGroup: exercise.group) }
        .confirmationDialog("Delete this session?", isPresented: Binding(get: { pendingDelete != nil },
                                                                          set: { if !$0 { pendingDelete = nil } }),
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let e = pendingDelete { context.delete(e); try? context.save() }
                pendingDelete = nil
            }
        }
    }

    // MARK: Hero

    @ViewBuilder private var hero: some View {
        let values = history.map { Progress.metric($0, tracking: tracking) }
        if let last = history.last {
            let v = Progress.verdict(values: values, tracking: tracking, unit: unit)
            let detail: String = tracking.isTimed
                ? exercise.spec(unit)
                : "\(last.reps) reps × \(last.sets) \(last.sets == 1 ? "set" : "sets")"
            let note = [exercise.group?.name, detail, Fmt.day(last.date)].compactMap { $0 }.joined(separator: " · ")
            Hero(place: exercise.name, placeColor: exercise.color,
                 number: tracking.isTimed ? Fmt.clock(last.seconds) : (last.weightKg > 0 ? Fmt.num(unit.fromKg(last.weightKg)) : "Body"),
                 unit: tracking.isTimed || last.weightKg <= 0 ? nil : unit.rawValue,
                 verdict: v?.text, verdictIcon: v?.icon, note: note)
        } else {
            Hero(place: exercise.name, placeColor: exercise.color, number: "—",
                 verdict: "Not logged yet",
                 note: [exercise.group?.name, exercise.spec(unit)].compactMap { $0 }.joined(separator: " · "))
        }
    }

    // MARK: Panels

    private var statsPanel: some View {
        let best = exercise.bestEntry
        return GlassPanel("At a glance", icon: "gauge.with.dots.needle.33percent") {
            HStack(alignment: .top) {
                if tracking == .timeDistance, let best, exercise.target > 0 {
                    stat("Best pace", Fmt.clock(best.seconds / (exercise.target / 500)), "per 500 m")
                } else if let best {
                    stat("Best", Fmt.clock(best.seconds), Fmt.day(best.date))
                }
                stat("Sessions", "\(history.count)", history.first.map { "since \(Fmt.shortDate($0.date))" } ?? "")
                if let first = history.first, let last = history.last, history.count > 1 {
                    stat("Change", Fmt.gap(last.seconds - first.seconds), "since first")
                }
            }
        }
    }

    private func stat(_ label: String, _ value: String, _ note: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).lineupFont(.panelCaps).foregroundStyle(LineupColor.inkMuted)
            Text(value).font(.system(size: 24, weight: .light)).monospacedDigit()
            Text(note).lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var chartPanel: some View {
        let color = Color(css: exercise.color)
        // Times plot as negatives so faster sits higher; labels show them positive.
        let points = history.map { (date: $0.date, value: tracking.isTimed ? -$0.seconds : unit.fromKg($0.weightKg)) }
        let lo = points.map(\.value).min() ?? 0, hi = points.map(\.value).max() ?? 1
        let pad = max((hi - lo) * 0.2, tracking.isTimed ? 5 : 2.5)
        return GlassPanel(tracking.isTimed ? "Time over \(exercise.spec(unit).components(separatedBy: " ·").first ?? "")" : "Top set over time",
                          icon: "chart.line.uptrend.xyaxis",
                          trailing: { Text(tracking.isTimed ? "Faster is higher" : "\(history.count) sessions") }) {
            Chart {
                ForEach(points.indices, id: \.self) { i in
                    AreaMark(x: .value("Date", points[i].date), yStart: .value("Base", lo - pad),
                             yEnd: .value("Value", points[i].value))
                        .foregroundStyle(LinearGradient(colors: [color.opacity(0.3), color.opacity(0)], startPoint: .top, endPoint: .bottom))
                        .interpolationMethod(.monotone)
                    LineMark(x: .value("Date", points[i].date), y: .value("Value", points[i].value))
                        .foregroundStyle(color)
                        .lineStyle(StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round))
                        .interpolationMethod(.monotone)
                }
                if let last = points.last {
                    PointMark(x: .value("Date", last.date), y: .value("Value", last.value))
                        .symbol { Circle().fill(.white).stroke(color, lineWidth: 2.5).frame(width: 11, height: 11) }
                }
            }
            .chartYScale(domain: (lo - pad)...(hi + pad))
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                    AxisGridLine().foregroundStyle(Color.hairline)
                    AxisValueLabel {
                        if let v = value.as(Double.self) {
                            Text(tracking.isTimed ? Fmt.clock(abs(v)) : Fmt.num(v)).lineupFont(.dataLabel)
                                .foregroundStyle(LineupColor.inkMuted)
                        }
                    }
                }
            }
            .chartXAxis(.hidden)
            .frame(height: 170)
            .accessibilityLabel("\(exercise.name) over time")
            HStack {
                Text(Fmt.day(points.first!.date))
                Spacer()
                Text(Fmt.day(points.last!.date))
            }
            .lineupFont(.dataLabel).foregroundStyle(LineupColor.inkMuted)
            .padding(.leading, 34)
            .accessibilityHidden(true)
        }
    }

    private var historyPanel: some View {
        let best = exercise.bestEntry
        return GlassPanel("History", icon: "clock") {
            if history.isEmpty {
                Text(tracking.isTimed ? "No times yet. Log one to start the chart." : "No sessions yet. Log one to start the chart.")
                    .lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
            } else {
                VStack(spacing: 0) {
                    ForEach(history.reversed()) { entry in
                        RowDivider()
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 8) {
                                    Text(tracking.isTimed ? Fmt.clock(entry.seconds) : Fmt.weight(entry.weightKg, unit))
                                        .font(.system(size: tracking.isTimed ? 20 : 17, weight: tracking.isTimed ? .light : .semibold))
                                        .monospacedDigit()
                                    if entry.id == best?.id, history.count > 1 {
                                        Text("Best").lineupFont(.dataLabel)
                                            .padding(.horizontal, 8).padding(.vertical, 1)
                                            .background(Color(css: exercise.color), in: RoundedRectangle(cornerRadius: LineupRadius.chip))
                                            .foregroundStyle(LineupColor.onSolid)
                                    }
                                }
                                if !tracking.isTimed {
                                    Text("\(entry.reps) reps × \(entry.sets) \(entry.sets == 1 ? "set" : "sets")")
                                        .lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
                                }
                            }
                            Spacer(minLength: 8)
                            Text(Fmt.day(entry.date)).lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
                            Button { pendingDelete = entry } label: {
                                Image(systemName: "xmark").imageScale(.small)
                                    .frame(width: 44, height: 44).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(LineupColor.inkMuted)
                            .accessibilityLabel("Delete session from \(Fmt.day(entry.date))")
                        }
                        .frame(minHeight: 54)
                    }
                }
            }
        }
    }
}
