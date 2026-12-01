import SwiftUI
import SwiftData
import LineupDesign

/// Progress on the lifts you care about: last, best, how many sessions, and the line so far.
struct ProgressPanel: View {
    @Query(sort: \Exercise.name) private var exercises: [Exercise]
    @Query private var entries: [Entry] // keeps the rows live as sessions land
    let unit: WeightUnit
    @State private var picking = false

    /// The ones you picked, or (until you pick) your six most-logged.
    static func shown(_ all: [Exercise]) -> [Exercise] {
        let picked = all.filter(\.onToday)
        if !picked.isEmpty { return picked.sorted(by: order) }
        return Array(all.filter { !($0.entries ?? []).isEmpty && $0.tracking == .weightReps }
            .sorted { ($0.entries?.count ?? 0) > ($1.entries?.count ?? 0) }
            .prefix(6))
    }

    /// Group order, then position in the group; ungrouped last.
    static func order(_ a: Exercise, _ b: Exercise) -> Bool {
        let ga = a.group?.order ?? .max, gb = b.group?.order ?? .max
        if ga != gb { return ga < gb }
        return a.order == b.order ? a.name < b.name : a.order < b.order
    }

    var body: some View {
        let shown = Self.shown(exercises)
        GlassPanel("Progress", icon: "chart.xyaxis.line", trailing: {
            Button("Edit") { picking = true }
                .font(.system(size: 15, weight: .semibold))
                .accessibilityLabel("Choose lifts for Progress")
        }) {
            if shown.isEmpty {
                Text("Log a lift and its progress shows here.")
                    .lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
            } else {
                VStack(spacing: 0) {
                    ForEach(shown) { ex in
                        if ex.id != shown.first?.id { RowDivider() }
                        NavigationLink(value: ex) { ProgressRow(exercise: ex, unit: unit) }
                            .buttonStyle(.plain)
                    }
                }
            }
        }
        .sheet(isPresented: $picking) { PickProgressSheet() }
    }
}

struct ProgressRow: View {
    let exercise: Exercise
    let unit: WeightUnit

    var body: some View {
        let sorted = exercise.sortedEntries
        let values = sorted.suffix(30).map { Progress.metric($0, tracking: exercise.tracking) }
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Dot(hex: exercise.color)
                    Text(exercise.name).lineupFont(.headline).lineLimit(1)
                }
                Text(line(sorted)).lineupFont(.footnote).monospacedDigit()
                    .foregroundStyle(LineupColor.inkMuted).lineLimit(1).minimumScaleFactor(0.85)
            }
            Spacer(minLength: 8)
            if values.count >= 2 {
                Sparkline(values: values, hex: exercise.color, lowerIsBetter: exercise.tracking.isTimed, fill: true)
                    .frame(width: 96, height: 36)
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: 62)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// "Last 80 kg · Best 80 · 29 sessions", or times for HYROX stations.
    private func line(_ sorted: [Entry]) -> String {
        guard let last = sorted.last else { return "Not logged yet" }
        let n = sorted.count
        let count = "\(n) \(n == 1 ? "session" : "sessions")"
        if exercise.tracking.isTimed {
            let best = exercise.bestEntry.map { Fmt.clock($0.seconds) } ?? "—"
            return "Last \(Fmt.clock(last.seconds)) · Best \(best) · \(count)"
        }
        let best = exercise.bestEntry.map { Fmt.num(unit.fromKg($0.weightKg)) } ?? "—"
        return "Last \(Fmt.weight(last.weightKg, unit)) · Best \(best) · \(count)"
    }
}

/// Pick which exercises show in Progress on Today.
struct PickProgressSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \Exercise.name) private var exercises: [Exercise]
    @State private var picked: Set<UUID> = []

    var body: some View {
        SheetBody {
            SheetHeader(title: "Progress on Today", onCancel: { dismiss() }, primaryTitle: "Save") {
                for ex in exercises { ex.onToday = picked.contains(ex.id) }
                try? context.save()
                dismiss()
            }
            Text("Pick the lifts to follow. Pick none and Today shows your six most-logged.")
                .lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
            VStack(spacing: 0) {
                ForEach(exercises.sorted(by: ProgressPanel.order)) { ex in
                    if ex.id != exercises.sorted(by: ProgressPanel.order).first?.id { RowDivider() }
                    Button {
                        if picked.contains(ex.id) { picked.remove(ex.id) } else { picked.insert(ex.id) }
                    } label: {
                        HStack(spacing: 10) {
                            Dot(hex: ex.color)
                            Text(ex.name).lineupFont(.body).fontWeight(.semibold)
                            Spacer()
                            Text("\(ex.entries?.count ?? 0)").lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
                            Image(systemName: picked.contains(ex.id) ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 22))
                                .foregroundStyle(picked.contains(ex.id) ? LineupColor.ink : LineupColor.inkMuted)
                        }
                        .frame(minHeight: 48)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(picked.contains(ex.id) ? .isSelected : [])
                }
            }
        }
        .onAppear { picked = Set(exercises.filter(\.onToday).map(\.id)) }
    }
}
