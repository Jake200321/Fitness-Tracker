import SwiftUI
import SwiftData
import LineupDesign

// MARK: - Group editor

/// New or edit a group: name, colour, exercises in order, usual days.
struct GroupEditor: View {
    let group: WorkoutGroup?
    let kind: GroupKind
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.skyTheme) private var theme
    @Query(sort: \Exercise.name) private var allExercises: [Exercise]
    @Query(sort: \WorkoutGroup.order) private var groups: [WorkoutGroup]

    @State private var name = ""
    @State private var colorHex = Accent.all[1].hex
    @State private var items: [Exercise] = []
    @State private var days: Set<Int> = []
    @State private var loaded = false
    @State private var showNewExercise = false
    @State private var confirmDelete = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    FieldBox(label: "Name", text: $name, prompt: "Pull day")
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Colour").lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
                        Swatches(selection: $colorHex)
                    }
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

                Section {
                    ForEach(items) { ex in
                        Text(ex.name).lineupFont(.headline).fontWeight(.regular)
                    }
                    .onMove { items.move(fromOffsets: $0, toOffset: $1) }
                    .onDelete { items.remove(atOffsets: $0) }
                    Menu {
                        let others = allExercises.filter { ex in !items.contains { $0.id == ex.id } }
                        ForEach(others) { ex in
                            Button(ex.group.map { "\(ex.name) (from \($0.name))" } ?? ex.name) { items.append(ex) }
                        }
                        Divider()
                        Button("New exercise…", systemImage: "plus") { showNewExercise = true }
                    } label: {
                        Label("Add exercise", systemImage: "plus").lineupFont(.headline)
                    }
                } header: {
                    CapsLabel(text: "Exercises · in order")
                }
                .listRowBackground(LineupColor.fillQuiet)

                Section {
                    HStack(spacing: 6) {
                        ForEach([2, 3, 4, 5, 6, 7, 1], id: \.self) { d in
                            let on = days.contains(d)
                            Button {
                                if on { days.remove(d) } else { days.insert(d) }
                            } label: {
                                Text(String(Fmt.weekdayName(d).prefix(1)))
                                    .lineupFont(.body).fontWeight(.semibold)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .foregroundStyle(on ? LineupColor.onSolid : LineupColor.ink)
                                    .background(on ? LineupColor.fillSelected : LineupColor.fillQuiet, in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Fmt.weekdayName(d))
                            .accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                    Text("Up next on Today follows these days.").lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
                } header: {
                    CapsLabel(text: "Usual days")
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

                if group != nil {
                    Section {
                        Button("Delete group", role: .destructive) { confirmDelete = true }
                    } footer: {
                        Text("Its exercises and their history stay, under Other exercises.")
                    }
                    .listRowBackground(LineupColor.fillQuiet)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .environment(\.editMode, .constant(.active))
            .foregroundStyle(LineupColor.ink)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .principal) { Text(group == nil ? "New group" : "Edit group").lineupFont(.title) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .confirmationDialog("Delete \(group?.name ?? "this group")?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete group", role: .destructive) {
                    if let group { context.delete(group); try? context.save() }
                    dismiss()
                }
            }
        }
        .presentationDragIndicator(.visible)
        .presentationBackground { SheetSky(theme: theme) }
        .sheet(isPresented: $showNewExercise) {
            ExerciseEditor(exercise: nil, defaultGroup: group, onCreate: { items.append($0) })
        }
        .onAppear(perform: load)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let group {
            name = group.name
            colorHex = group.colorHex
            items = group.orderedExercises
            days = Set(group.days)
        }
    }

    private func save() {
        let g: WorkoutGroup
        if let group {
            g = group
        } else {
            g = WorkoutGroup(name: "", colorHex: colorHex, kind: kind, order: (groups.map(\.order).max() ?? -1) + 1)
            context.insert(g)
        }
        g.name = name.trimmingCharacters(in: .whitespaces)
        g.colorHex = colorHex
        g.days = Array(days).sorted()
        for ex in g.exercises ?? [] where !items.contains(where: { $0.id == ex.id }) { ex.group = nil }
        for (i, ex) in items.enumerated() {
            ex.group = g
            ex.order = i
        }
        try? context.save()
        dismiss()
    }
}

struct Swatches: View {
    @Binding var selection: String

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Accent.all, id: \.hex) { c in
                Button { selection = c.hex } label: {
                    Circle().fill(Color(css: c.hex)).frame(width: 30, height: 30)
                        .padding(3)
                        .overlay(Circle().strokeBorder(Color.white, lineWidth: selection == c.hex ? 2 : 0))
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(c.name)
                .accessibilityAddTraits(selection == c.hex ? .isSelected : [])
            }
        }
    }
}

// MARK: - Exercise editor

struct ExerciseEditor: View {
    let exercise: Exercise?
    var defaultGroup: WorkoutGroup?
    var defaultTracking: Tracking = .weightReps
    var onCreate: ((Exercise) -> Void)?

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \WorkoutGroup.order) private var groups: [WorkoutGroup]
    @AppStorage(Prefs.unit) private var unitRaw = "kg"

    @State private var name = ""
    @State private var groupID: UUID?
    @State private var tracking: Tracking = .weightReps
    @State private var target = 5.0
    @State private var load = 0.0
    @State private var colorHex = Accent.all[0].hex
    @State private var loaded = false
    @State private var confirmDelete = false

    private var unit: WeightUnit { WeightUnit(rawValue: unitRaw) ?? .kg }

    var body: some View {
        SheetBody {
            SheetHeader(title: exercise == nil ? "New exercise" : "Edit exercise", onCancel: { dismiss() },
                        primaryTitle: "Save", primaryEnabled: !name.trimmingCharacters(in: .whitespaces).isEmpty && target > 0,
                        onPrimary: save)
            FieldBox(label: "Name", text: $name, prompt: "Barbell Row")
            VStack(alignment: .leading, spacing: 8) {
                Text("Group").lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
                let options: [(value: UUID?, label: String)] = groups.map { (Optional($0.id), $0.name) } + [(nil, "None")]
                if options.count <= 5 {
                    Segmented(options: options.map { ($0.value, shortName($0.label)) }, selection: $groupID)
                } else {
                    Picker("Group", selection: $groupID) {
                        ForEach(options, id: \.label) { Text($0.label).tag($0.value) }
                    }
                    .pickerStyle(.menu)
                }
            }
            if groupID == nil {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Colour").lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
                    Swatches(selection: $colorHex)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Tracks").lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
                Segmented(options: [(.weightReps, "Weight × reps"), (.timeDistance, "Time · dist"), (.timeReps, "Time · reps")],
                          selection: $tracking)
                Text(tracking.isTimed ? (tracking == .timeDistance ? "Best = fastest time over the distance."
                                                                   : "Best = fastest time to finish the reps.")
                                      : "Best = heaviest working set.")
                    .lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
            }
            HStack(alignment: .top, spacing: 12) {
                StepperBox(label: tracking == .timeDistance ? "Distance (m)" : tracking == .timeReps ? "Reps" : "Reps per set",
                           value: $target, step: tracking == .timeDistance ? 50 : 1, minimum: 1, decimals: 0,
                           name: "target", height: 48, fontSize: 22)
                StepperBox(label: tracking == .weightReps ? "Start weight" : "Load (optional)",
                           value: $load, step: tracking == .weightReps ? unit.plateStep : 1, unit: unit.rawValue,
                           name: "load", height: 48, fontSize: 22)
            }
            if exercise != nil {
                Button("Delete exercise", role: .destructive) { confirmDelete = true }
                    .buttonStyle(LineupPressStyle(.secondary))
                    .frame(maxWidth: .infinity)
                    .padding(.top, 10)
            }
        }
        .confirmationDialog("Delete \(exercise?.name ?? "this exercise") and all its sessions?",
                            isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let exercise { context.delete(exercise); try? context.save() }
                dismiss()
            }
        } message: {
            Text("This can't be undone.")
        }
        .onChange(of: tracking) { _, new in
            guard loaded else { return }
            target = new == .timeDistance ? 1000 : new == .timeReps ? 100 : 8
        }
        .onAppear(perform: loadValues)
    }

    private func shortName(_ s: String) -> String {
        s.replacingOccurrences(of: " day", with: "")
    }

    private func loadValues() {
        guard !loaded else { return }
        if let exercise {
            name = exercise.name
            groupID = exercise.group?.id
            tracking = exercise.tracking
            target = exercise.target
            load = unit.fromKg(exercise.loadKg).roundedTo(0.5)
            colorHex = exercise.colorHex
        } else {
            groupID = defaultGroup?.id
            tracking = defaultTracking
            target = defaultTracking == .timeDistance ? 1000 : defaultTracking == .timeReps ? 100 : 8
        }
        DispatchQueue.main.async { loaded = true }
    }

    private func save() {
        let group = groups.first { $0.id == groupID }
        let ex: Exercise
        if let exercise {
            ex = exercise
        } else {
            ex = Exercise(name: "", tracking: tracking, target: target, order: (group?.exercises?.count ?? 0))
            context.insert(ex)
        }
        ex.name = name.trimmingCharacters(in: .whitespaces)
        ex.tracking = tracking
        ex.target = target
        ex.loadKg = unit.toKg(load)
        ex.colorHex = colorHex
        if ex.group?.id != group?.id {
            ex.group = group
            ex.order = (group?.exercises?.count ?? 1) - 1
        }
        try? context.save()
        if exercise == nil { onCreate?(ex) }
        dismiss()
    }
}
