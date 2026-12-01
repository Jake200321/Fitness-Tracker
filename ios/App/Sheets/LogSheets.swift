import SwiftUI
import SwiftData
import LineupDesign

// MARK: - Log weight

struct LogWeightSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(HealthSync.self) private var health
    @Query(sort: \BodyweightEntry.date) private var weights: [BodyweightEntry]
    @AppStorage(Prefs.unit) private var unitRaw = "kg"
    @State private var date = Date()
    @State private var value = 0.0
    @State private var healthReading: (kg: Double, date: Date)?

    private var unit: WeightUnit { WeightUnit(rawValue: unitRaw) ?? .kg }

    var body: some View {
        SheetBody {
            SheetHeader(title: "Log weight", onCancel: { dismiss() }, primaryTitle: "Save", primaryEnabled: value > 0, onPrimary: save)
            DateRow(date: $date)
            StepperBox(value: $value, step: 0.1, unit: unit.rawValue, name: "bodyweight", height: 72, fontSize: 48)
            if let r = healthReading {
                Button { value = unit.fromKg(r.kg).roundedTo(0.1) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "heart")
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Use Apple Health reading").lineupFont(.headline)
                            Text("\(Fmt.weight(r.kg, unit)) from your scale, \(Fmt.day(r.date).lowercasedFirst) \(Fmt.timeOfDay(r.date))")
                                .lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .frame(minHeight: 56)
                    .overlay(RoundedRectangle(cornerRadius: LineupRadius.control).strokeBorder(Color.hairline, lineWidth: 0.5))
                    .contentShape(Rectangle())
                }
                .buttonStyle(LineupPressStyle(.plain))
            }
            if let last = weights.last(where: { !Calendar.current.isDate($0.date, inSameDayAs: date) }) {
                let d = value - unit.fromKg(last.kg)
                Text(abs(d) < 0.05 ? "Same as \(Fmt.shortDate(last.date)) (\(Fmt.weight(last.kg, unit)))"
                     : "\(d < 0 ? "Down" : "Up") \(Fmt.num(abs(d))) \(unit.rawValue) since \(Fmt.shortDate(last.date)) (\(Fmt.weight(last.kg, unit)))")
                    .lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
                    .frame(maxWidth: .infinity)
            }
        }
        .presentationDetents([.medium, .large])
        .task {
            if value == 0, let last = weights.last { value = unit.fromKg(last.kg).roundedTo(0.1) }
            healthReading = await health.latestBodyMass()
        }
    }

    /// One entry a day: logging again the same day replaces it.
    private func save() {
        let kg = unit.toKg(value)
        if let same = weights.first(where: { Calendar.current.isDate($0.date, inSameDayAs: date) }) {
            same.kg = kg
            same.date = date
            same.sourceRaw = DataSource.manual.rawValue
        } else {
            context.insert(BodyweightEntry(date: date, kg: kg))
        }
        try? context.save()
        let (health, date) = (health, date)
        Task { await health.saveBodyMass(kg: kg, date: date) }
        dismiss()
    }
}

// MARK: - Log a session or a time

struct LogEntrySheet: View {
    let exercise: Exercise
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Prefs.unit) private var unitRaw = "kg"
    @State private var date = Date()
    @State private var weight = 0.0
    @State private var reps = 5.0
    @State private var sets = 3.0
    @State private var seconds = 0.0
    @State private var loaded = false

    private var unit: WeightUnit { WeightUnit(rawValue: unitRaw) ?? .kg }

    var body: some View {
        SheetBody {
            SheetHeader(title: exercise.name, onCancel: { dismiss() }, primaryTitle: "Save",
                        primaryEnabled: exercise.tracking.isTimed ? seconds > 0 : (reps > 0 && sets > 0), onPrimary: save)
            DateRow(date: $date)
            CapsLabel(text: exercise.tracking.isTimed ? "Time · \(exercise.spec(unit))" : "Working set")
            if exercise.tracking.isTimed {
                TimeField(label: "Time", seconds: $seconds)
            } else {
                StepperBox(label: "Weight (\(unit.rawValue))", value: $weight, step: unit.plateStep,
                           unit: weight > 0 ? unit.rawValue : "body", name: "weight", height: 56, fontSize: 32)
                HStack(spacing: 12) {
                    StepperBox(label: "Reps", value: $reps, step: 1, minimum: 1, decimals: 0, name: "reps", height: 52, fontSize: 26)
                    StepperBox(label: "Sets", value: $sets, step: 1, minimum: 1, decimals: 0, name: "sets", height: 52, fontSize: 26)
                }
            }
            VStack(spacing: 4) {
                Text(exercise.tracking.isTimed ? Fmt.clock(seconds)
                     : "\(weight > 0 ? "\(Fmt.num(weight)) \(unit.rawValue)" : "Body") × \(Int(reps)) reps · \(Int(sets)) \(Int(sets) == 1 ? "set" : "sets")")
                    .lineupFont(.title).monospacedDigit()
                if let last = exercise.sortedEntries.last {
                    Text("Last time \(exercise.summary(last, unit)), \(Fmt.day(last.date))")
                        .lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 6)
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            if let last = exercise.sortedEntries.last {
                weight = unit.fromKg(last.weightKg).roundedTo(0.5)
                reps = Double(max(last.reps, 1))
                sets = Double(max(last.sets, 1))
                seconds = last.seconds
            } else {
                weight = unit.fromKg(exercise.loadKg).roundedTo(0.5)
                reps = exercise.target > 0 ? exercise.target : 5
            }
        }
    }

    private func save() {
        let timed = exercise.tracking.isTimed
        context.insert(Entry(date: date, exercise: exercise,
                             weightKg: timed ? exercise.loadKg : unit.toKg(weight),
                             reps: timed ? Int(exercise.target) : Int(reps),
                             sets: timed ? 1 : Int(sets),
                             seconds: timed ? seconds : 0))
        try? context.save()
        dismiss()
    }
}

// MARK: - Log cardio

struct LogCardioSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var exercises: [Exercise]
    @State private var type: CardioType = .bike
    @State private var date = Date()
    @State private var distance = 15.0  // km, or metres for row and SkiErg
    @State private var seconds = 2700.0

    private var metresMode: Bool { type == .row || type == .ski }
    private var metres: Double { metresMode ? distance : distance * 1000 }

    /// The HYROX station a 1000 m row or SkiErg also counts for.
    private var station: Exercise? {
        guard metresMode, Int(distance) == 1000 else { return nil }
        let key = type == .row ? "row" : "ski"
        return exercises.first { $0.group?.kind == .hyrox && $0.tracking == .timeDistance && Int($0.target) == 1000
            && $0.name.lowercased().contains(key) }
    }

    var body: some View {
        SheetBody {
            SheetHeader(title: "Log cardio", onCancel: { dismiss() }, primaryTitle: "Save",
                        primaryEnabled: seconds > 0, onPrimary: save)
            CardioTypeGrid(selection: $type)
            DateRow(date: $date)
            StepperBox(label: type == .bike ? "Distance (if your bike shows one)" : "Distance", value: $distance,
                       step: metresMode ? 100 : (type == .ride || type == .bike ? 0.5 : 0.1),
                       unit: metresMode ? "m" : "km", decimals: metresMode ? 0 : 2, name: "distance", height: 56, fontSize: 32)
            TimeField(label: "Time", seconds: $seconds,
                      showHours: type == .ride || type == .bike || type == .walk || seconds >= 3600)
            VStack(spacing: 4) {
                Text(Fmt.pace(seconds: seconds, metres: metres, type: type) ?? "—").lineupFont(.title).monospacedDigit()
                Text(station != nil ? "This also counts as your HYROX \(station!.name) time."
                     : metresMode ? "Log 1000 m to count it as a HYROX station time."
                     : "Runs and rides from your Fitbit arrive on their own through Apple Health.")
                    .lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 6)
        }
        .onChange(of: type) { old, new in
            let wasMetres = old == .row || old == .ski, isMetres = new == .row || new == .ski
            if wasMetres != isMetres {
                distance = isMetres ? 1000 : 5
                seconds = isMetres ? 240 : 1800
            }
        }
    }

    private func save() {
        context.insert(CardioSession(date: date, type: type, metres: metres, seconds: seconds))
        if let station {
            context.insert(Entry(date: date, exercise: station, weightKg: station.loadKg,
                                 reps: Int(station.target), sets: 1, seconds: seconds))
        }
        try? context.save()
        dismiss()
    }
}

// MARK: - Race date

struct RaceDateSheet: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Prefs.raceDate) private var raceDate = 0.0
    @State private var date = Calendar.current.date(from: DateComponents(year: 2027, month: 3, day: 14)) ?? .now

    var body: some View {
        SheetBody {
            SheetHeader(title: "Race date", onCancel: { dismiss() }, primaryTitle: "Save") {
                raceDate = Calendar.current.startOfDay(for: date).timeIntervalSince1970
                dismiss()
            }
            DatePicker("Race date", selection: $date, in: Date.now..., displayedComponents: .date)
                .datePickerStyle(.graphical)
                .tint(.white)
            if raceDate > 0 {
                Button("Clear race date") { raceDate = 0; dismiss() }
                    .buttonStyle(LineupPressStyle(.secondary))
                    .frame(maxWidth: .infinity)
            }
        }
        .onAppear { if raceDate > 0 { date = Date(timeIntervalSince1970: raceDate) } }
    }
}
