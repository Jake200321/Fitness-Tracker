import SwiftUI
import SwiftData
import LineupDesign

struct LiftsScreen: View {
    @Query(sort: \WorkoutGroup.order) private var groups: [WorkoutGroup]
    @Query(sort: \Exercise.name) private var exercises: [Exercise]
    @Query private var entries: [Entry]
    @AppStorage(Prefs.unit) private var unitRaw = "kg"
    @AppStorage(Prefs.resetWeekday) private var resetWeekday = 2

    @State private var showNewGroup = false
    @State private var editingGroup: WorkoutGroup?
    @State private var showNewExercise = false
    @State private var workoutGroup: WorkoutGroup?

    private var unit: WeightUnit { WeightUnit(rawValue: unitRaw) ?? .kg }
    private var liftGroups: [WorkoutGroup] { groups.filter { $0.kind == .lifts } }
    private var ungrouped: [Exercise] { exercises.filter { $0.group == nil } }

    var body: some View {
        NavigationStack {
            ScreenScroll {
                let since = Week.start(of: .now, resetWeekday: resetWeekday)
                let count = Balance.workouts(groups: groups, kind: .lifts, since: since)
                let next = Balance.upNext(groups: groups)
                Hero(number: "\(count)", unit: count == 1 ? "workout" : "workouts",
                     verdict: next.map { "\($0.name) is up next" },
                     note: "This week · resets \(Fmt.weekdayName(resetWeekday))")
                if let next {
                    Button { workoutGroup = next } label: { Label("Start \(next.name)", systemImage: "play.fill") }
                        .buttonStyle(LineupPressStyle(.primary))
                        .padding(.bottom, 6)
                }
                ForEach(liftGroups) { group in
                    GroupPanel(group: group, unit: unit,
                               onStart: { workoutGroup = group },
                               onEdit: { editingGroup = group })
                }
                if !ungrouped.isEmpty {
                    GlassPanel("Other exercises", icon: "square.stack") {
                        ExerciseRows(exercises: ungrouped, unit: unit)
                    }
                }
                Button { showNewExercise = true } label: { Label("New exercise", systemImage: "plus") }
                    .buttonStyle(LineupPressStyle(.secondary))
            }
            .navigationTitle("Lifts")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showNewGroup = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel("New group")
                }
            }
            .navigationDestination(for: Exercise.self) { ExerciseDetail(exercise: $0) }
        }
        .sheet(isPresented: $showNewGroup) { GroupEditor(group: nil, kind: .lifts) }
        .sheet(item: $editingGroup) { GroupEditor(group: $0, kind: $0.kind) }
        .sheet(isPresented: $showNewExercise) { ExerciseEditor(exercise: nil, defaultGroup: nil) }
        .fullScreenCover(item: $workoutGroup) { WorkoutFlow(group: $0) }
    }
}

/// A group: name, when it was last done, Start, and its exercises.
struct GroupPanel: View {
    let group: WorkoutGroup
    let unit: WeightUnit
    let onStart: () -> Void
    let onEdit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Dot(hex: group.colorHex)
                Text(group.name).lineupFont(.panelCaps).foregroundStyle(LineupColor.inkMuted)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 6)
                if let last = Balance.lastDone(group) {
                    Text(Fmt.day(last)).lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
                }
                QuietChip(title: "Start", icon: "play.fill", action: onStart)
                    .accessibilityLabel("Start \(group.name)")
                    .disabled(group.orderedExercises.isEmpty)
                Menu {
                    Button("Edit group", systemImage: "pencil", action: onEdit)
                } label: {
                    Image(systemName: "ellipsis").frame(width: 32, height: 32).contentShape(Rectangle())
                }
                .foregroundStyle(LineupColor.ink)
                .accessibilityLabel("\(group.name) options")
            }
            if group.orderedExercises.isEmpty {
                Text("No exercises yet. Edit the group to add some.")
                    .lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
            } else {
                ExerciseRows(exercises: group.orderedExercises, unit: unit)
            }
        }
        .padding(LineupSpace.s3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: LineupRadius.panel))
        .foregroundStyle(LineupColor.ink)
    }
}

/// Exercise rows linking to their detail page.
struct ExerciseRows: View {
    let exercises: [Exercise]
    let unit: WeightUnit

    var body: some View {
        VStack(spacing: 0) {
            ForEach(exercises) { ex in
                RowDivider()
                NavigationLink(value: ex) {
                    HStack(spacing: 10) {
                        if ex.group == nil { Dot(hex: ex.color) }
                        Text(ex.name).lineupFont(.body).fontWeight(.semibold)
                        Spacer(minLength: 8)
                        Text(ex.sortedEntries.last.map { ex.compact($0, unit) } ?? "Not logged")
                            .lineupFont(.footnote).monospacedDigit().foregroundStyle(LineupColor.inkMuted)
                        Image(systemName: "chevron.right").imageScale(.small).foregroundStyle(LineupColor.inkMuted)
                    }
                    .frame(minHeight: 46)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}
