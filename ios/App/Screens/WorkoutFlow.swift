import SwiftUI
import SwiftData
import LineupDesign

/// A group done in order: each exercise prefilled from last time, saved as you go.
struct WorkoutFlow: View {
    let group: WorkoutGroup
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.skyTheme) private var theme
    @Environment(HealthSync.self) private var health
    @AppStorage(Prefs.unit) private var unitRaw = "kg"

    @State private var plan: [Exercise] = []
    @State private var index = 0
    @State private var started = Date()
    @State private var workout: Workout?
    @State private var done: [UUID: String] = [:]
    @State private var weight = 0.0   // display unit
    @State private var reps = 5.0
    @State private var sets = 3.0
    @State private var seconds = 0.0
    @State private var confirmLeave = false
    @State private var savedCount = 0

    private var unit: WeightUnit { WeightUnit(rawValue: unitRaw) ?? .kg }
    private var finished: Bool { index >= plan.count }
    private var current: Exercise? { finished ? nil : plan[index] }

    var body: some View {
        NavigationStack {
            ScreenScroll {
                TimelineView(.periodic(from: started, by: 1)) { tl in
                    Hero(place: group.name, placeColor: group.colorHex,
                         number: Fmt.clock((workout?.endedAt ?? tl.date).timeIntervalSince(started)),
                         verdict: finished
                            ? (done.count == plan.count ? "All \(plan.count) done" : "\(done.count) of \(plan.count) done")
                            : "Exercise \(index + 1) of \(plan.count)",
                         note: "Started \(Fmt.timeOfDay(started))")
                }
                if let current { nowPanel(current) } else { donePanel }
                listPanel
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { if savedCount > 0 && !finished { confirmLeave = true } else { dismiss() } } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel("Leave workout")
                }
                if !finished {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Finish") { finish() }
                    }
                }
            }
            .confirmationDialog("Leave this workout?", isPresented: $confirmLeave, titleVisibility: .visible) {
                Button("Finish and save") { finish(); dismiss() }
                Button("Leave without finishing", role: .destructive) { dismiss() }
            } message: {
                Text("Exercises you've saved stay logged either way.")
            }
        }
        .environment(\.skyTheme, theme)
        .onAppear(perform: start)
        .sensoryFeedback(.success, trigger: savedCount)
    }

    // MARK: Panels

    private func nowPanel(_ ex: Exercise) -> some View {
        GlassPanel("Now", icon: "dumbbell") {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(ex.name).lineupFont(.title)
                    Text(ex.sortedEntries.last.map { "Last time \(ex.summary($0, unit)), \(Fmt.day($0.date))" } ?? ex.spec(unit))
                        .lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
                }
                if ex.tracking.isTimed {
                    TimeField(label: ex.spec(unit), seconds: $seconds)
                } else {
                    StepperBox(value: $weight, step: unit.plateStep, unit: weight > 0 ? unit.rawValue : "body", name: "weight")
                    HStack(spacing: 12) {
                        StepperBox(label: "Reps", value: $reps, step: 1, minimum: 1, decimals: 0, name: "reps", height: 48, fontSize: 22)
                        StepperBox(label: "Sets", value: $sets, step: 1, minimum: 1, decimals: 0, name: "sets", height: 48, fontSize: 22)
                    }
                }
                Button(index == plan.count - 1 ? "Save and finish" : "Save and next") { saveCurrent() }
                    .buttonStyle(LineupPressStyle(.primary))
                    .frame(maxWidth: .infinity)
                    .disabled(ex.tracking.isTimed && seconds <= 0)
                Button("Skip this one") { advance() }
                    .buttonStyle(LineupPressStyle(.plain))
                    .lineupFont(.footnote)
                    .foregroundStyle(LineupColor.inkMuted)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var donePanel: some View {
        VStack(spacing: 8) {
            Image(systemName: "checkmark")
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(LineupColor.onSolid)
                .frame(width: 44, height: 44)
                .background(LineupColor.solid, in: Circle())
            Text("\(group.name) done").lineupFont(.title)
            Text("\(done.count) of \(plan.count) exercises · saved to this week")
                .lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
            Button("Done") { dismiss() }
                .buttonStyle(LineupPressStyle(.primary))
                .padding(.top, 6)
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .glassEffect(.regular, in: .rect(cornerRadius: LineupRadius.panel))
    }

    private var listPanel: some View {
        GlassPanel("\(group.name) · in order", icon: "list.bullet") {
            VStack(spacing: 0) {
                ForEach(plan.indices, id: \.self) { i in
                    let ex = plan[i]
                    let isDone = done[ex.id] != nil
                    let isNow = i == index
                    RowDivider()
                    HStack(spacing: 12) {
                        ZStack {
                            Circle().strokeBorder(isNow ? Color.white : Color.white.opacity(0.5), lineWidth: isDone ? 0 : (isNow ? 2 : 1.5))
                            if isDone {
                                Circle().fill(LineupColor.solid)
                                Image(systemName: "checkmark").font(.system(size: 12, weight: .heavy)).foregroundStyle(LineupColor.onSolid)
                            } else if isNow {
                                Circle().fill(Color.white).frame(width: 8, height: 8)
                            }
                        }
                        .frame(width: 24, height: 24)
                        .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(ex.name).lineupFont(.body).fontWeight(.semibold)
                            Text(done[ex.id] ?? (isNow ? "Now" : ex.sortedEntries.last.map { "Last \(ex.summary($0, unit))" } ?? ex.spec(unit)))
                                .lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
                        }
                        Spacer()
                        Text(isDone ? "Done" : isNow ? "Now" : i < index ? "Skipped" : "Next")
                            .lineupFont(.dataLabel).foregroundStyle(LineupColor.inkMuted)
                    }
                    .frame(minHeight: 54)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    // MARK: Actions

    private func start() {
        guard plan.isEmpty else { return }
        plan = group.orderedExercises
        started = .now
        load()
    }

    /// Prefill from the last session, or the exercise's starting values.
    private func load() {
        guard let ex = current else { return }
        if let last = ex.sortedEntries.last {
            weight = unit.fromKg(last.weightKg).roundedTo(0.5)
            reps = Double(last.reps)
            sets = Double(last.sets)
            seconds = last.seconds
        } else {
            weight = unit.fromKg(ex.loadKg).roundedTo(0.5)
            reps = ex.target > 0 ? ex.target : 5
            sets = 3
            seconds = 0
        }
    }

    private func saveCurrent() {
        guard let ex = current else { return }
        if workout == nil {
            let w = Workout(startedAt: started, group: group)
            context.insert(w)
            workout = w
        }
        let entry = Entry(date: .now, exercise: ex,
                          weightKg: ex.tracking.isTimed ? ex.loadKg : unit.toKg(weight),
                          reps: ex.tracking.isTimed ? Int(ex.target) : Int(reps),
                          sets: ex.tracking.isTimed ? 1 : Int(sets),
                          seconds: ex.tracking.isTimed ? seconds : 0)
        context.insert(entry)
        entry.workout = workout
        try? context.save()
        done[ex.id] = ex.summary(entry, unit)
        savedCount += 1
        advance()
        if finished { finish() }
    }

    private func advance() {
        withLineupAnimation(.grow) { index += 1 }
        load()
    }

    private func finish() {
        guard let workout, workout.endedAt == nil else {
            if workout == nil { dismiss() }
            return
        }
        workout.endedAt = .now
        try? context.save()
        index = plan.count
        let start = workout.startedAt, end = Date.now, hyrox = group.kind == .hyrox
        Task { await health.saveWorkout(start: start, end: end, hyrox: hyrox) }
    }
}

extension Double {
    func roundedTo(_ step: Double) -> Double { (self / step).rounded() * step }
}
