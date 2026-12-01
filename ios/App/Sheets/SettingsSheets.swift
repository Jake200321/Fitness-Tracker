import SwiftUI
import SwiftData
import LineupDesign

// MARK: - Settings

struct SettingsSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(HealthSync.self) private var health
    @Environment(Cloud.self) private var cloud
    @AppStorage(Prefs.sky) private var sky = "auto"
    @AppStorage(Prefs.unit) private var unitRaw = "kg"
    @AppStorage(Prefs.resetWeekday) private var resetWeekday = 2

    @State private var showHealth = false
    @State private var showAccount = false
    @State private var showWeek = false
    @State private var showZones = false
    @State private var exporting: BackupDocument?

    private var zonesSummary: String {
        let z = HeartZones.current()
        return "\(z.fatBurnFrom) · \(z.cardioFrom) · \(z.peakFrom)"
    }
    @State private var importing = false
    @State private var confirmErase = false
    @State private var message: String?

    var body: some View {
        SheetBody {
            SheetHeader(title: "Settings", cancelTitle: nil, onCancel: nil, primaryTitle: "Done") { dismiss() }

            CapsLabel(text: "Sky")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(SkyChoice.names, id: \.id) { option in
                    SkyTile(id: option.id, name: option.name, note: option.note, selected: sky == option.id) {
                        withAnimation(LineupMotion.skyCrossFade) { sky = option.id }
                    }
                }
            }

            CapsLabel(text: "Units")
            Segmented(options: [("kg", "kg"), ("lbs", "lbs")], selection: $unitRaw)

            VStack(spacing: 0) {
                row("person.crop.circle", "Account", value: cloud.email ?? "Not signed in") { showAccount = true }
                RowDivider()
                row("heart", "Apple Health", value: health.isConnected ? "Connected" : "Not connected") { showHealth = true }
                RowDivider()
                row("heart.text.square", "Heart rate zones", value: zonesSummary) { showZones = true }
                RowDivider()
                row("pentagon", "Weekly balance", value: "Resets \(Fmt.weekdayName(resetWeekday))") { showWeek = true }
                RowDivider()
                row("square.and.arrow.down", "Export backup") {
                    if let data = try? AppBackup.encode(AppBackup.make(context)) { exporting = BackupDocument(data: data) }
                }
                RowDivider()
                row("square.and.arrow.up", "Import backup", value: "Web app too") { importing = true }
                RowDivider()
                row("trash", "Erase all data") { confirmErase = true }
            }
            .padding(.top, 6)

            if let message {
                Text(message).lineupFont(.footnote).foregroundStyle(LineupColor.ink)
                    .frame(maxWidth: .infinity)
            }
            Text(cloud.isSignedIn ? "Your data is on this phone and in your NeonLift account."
                                  : "Your data stays on this phone. Sign in to keep a copy in the cloud.")
                .lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
                .frame(maxWidth: .infinity)
                .padding(.top, 8)
        }
        .sheet(isPresented: $showHealth) { HealthSheet() }
        .sheet(isPresented: $showAccount) { AccountSheet() }
        .sheet(isPresented: $showWeek) { WeeklyBalanceSheet() }
        .sheet(isPresented: $showZones) { ZonesSheet() }
        .fileExporter(isPresented: Binding(get: { exporting != nil }, set: { if !$0 { exporting = nil } }),
                      document: exporting, contentType: .json,
                      defaultFilename: "neonlift-backup-\(Date.now.formatted(.iso8601.year().month().day()))") { result in
            if case .success = result { message = "Backup saved." }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            guard case let .success(url) = result else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            do {
                let r = try BackupImporter.importData(try Data(contentsOf: url), into: context)
                message = "Imported \(r.sessions) sessions, \(r.weights) weights and \(r.cardio) cardio sessions."
                    + (r.newExercises > 0 ? " \(r.newExercises) new exercises are under Other exercises." : "")
            } catch {
                message = "That file isn't a NeonLift backup."
            }
        }
        .confirmationDialog("Erase all data?", isPresented: $confirmErase, titleVisibility: .visible) {
            Button("Erase everything", role: .destructive, action: eraseAll)
        } message: {
            Text("Every session, weight and cardio entry on this phone goes, and from your account too if you're signed in. This can't be undone. Export a backup first if you might want it.")
        }
    }

    private func row(_ icon: String, _ title: String, value: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon).frame(width: 22)
                Text(title).lineupFont(.headline).fontWeight(.regular)
                Spacer(minLength: 8)
                if let value { Text(value).lineupFont(.body).foregroundStyle(LineupColor.inkMuted).lineLimit(1) }
                Image(systemName: "chevron.right").imageScale(.small).foregroundStyle(LineupColor.inkMuted)
            }
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func eraseAll() {
        try? context.delete(model: Entry.self)
        try? context.delete(model: Workout.self)
        try? context.delete(model: Exercise.self)
        try? context.delete(model: WorkoutGroup.self)
        try? context.delete(model: BodyweightEntry.self)
        try? context.delete(model: CardioSession.self)
        Seed.insertDefaults(context)
        try? context.save()
        message = "Everything erased. The default groups are back."
    }
}

struct SkyTile: View {
    let id: String
    let name: String
    let note: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .bottomLeading) {
                LineupSky(SkyChoice.resolve(id, at: .now))
                VStack(alignment: .leading, spacing: 0) {
                    Text(name).lineupFont(.body).fontWeight(.semibold)
                    Text(note).lineupFont(.dataLabel).foregroundStyle(LineupColor.inkMuted)
                }
                .padding(10)
            }
            .frame(height: 76)
            .clipShape(RoundedRectangle(cornerRadius: LineupRadius.panel))
            .overlay(RoundedRectangle(cornerRadius: LineupRadius.panel).strokeBorder(selected ? Color.white : Color.hairline,
                                                                                    lineWidth: selected ? 2 : 0.5))
            .overlay(alignment: .topTrailing) {
                if selected {
                    Image(systemName: "checkmark").font(.system(size: 11, weight: .heavy))
                        .foregroundStyle(LineupColor.onSolid)
                        .frame(width: 20, height: 20).background(Color.white, in: Circle())
                        .padding(8)
                }
            }
            .foregroundStyle(LineupColor.ink)
        }
        .buttonStyle(LineupPressStyle(.plain))
        .accessibilityLabel("\(name) sky, \(note)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - This week

struct WeeklyBalanceSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \WorkoutGroup.order) private var groups: [WorkoutGroup]
    @Query private var cardio: [CardioSession]
    @Query private var entries: [Entry]
    @AppStorage(Prefs.resetWeekday) private var resetWeekday = 2
    @AppStorage(Prefs.radarHidden) private var radarHidden = ""

    var body: some View {
        let since = Week.start(of: .now, resetWeekday: resetWeekday)
        let all = Balance.allSpokes(groups: groups, since: since, cardio: cardio)
        let hidden = Set(radarHidden.split(separator: ",").map(String.init))
        let shown = all.filter { !hidden.contains($0.id) }
        let left = Week.daysLeft(now: .now, resetWeekday: resetWeekday)
        SheetBody {
            SheetHeader(title: "This week", cancelTitle: nil, onCancel: nil, primaryTitle: "Done") { dismiss() }
            if shown.count >= 3 {
                RadarView(spokes: shown, labels: true).frame(height: 250)
            } else {
                Text("Pick at least 3 spokes below to draw the radar.")
                    .lineupFont(.body).foregroundStyle(LineupColor.inkMuted)
                    .frame(maxWidth: .infinity, minHeight: 120)
            }
            Text("Resets every **\(Fmt.weekdayName(resetWeekday))** · **\(left) \(left == 1 ? "day" : "days")** left")
                .lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
                .frame(maxWidth: .infinity)
            SpokeLegend(spokes: shown)
            CapsLabel(text: "Spokes")
            FlowRow(spacing: 8) {
                ForEach(all) { s in
                    let on = !hidden.contains(s.id)
                    Button {
                        var h = hidden
                        if on { h.insert(s.id) } else { h.remove(s.id) }
                        radarHidden = h.sorted().joined(separator: ",")
                    } label: {
                        Text(s.name).lineupFont(.body).fontWeight(.semibold)
                            .padding(.horizontal, 14).frame(minHeight: 36)
                            .foregroundStyle(on ? LineupColor.onSolid : LineupColor.ink)
                            .background(on ? Color(css: s.hex) : LineupColor.fillQuiet, in: Capsule())
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(LineupPressStyle(.plain))
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            Picker(selection: $resetWeekday) {
                ForEach([2, 3, 4, 5, 6, 7, 1], id: \.self) { Text(Fmt.weekdayName($0)).tag($0) }
            } label: {
                Text("Resets every")
            }
            .pickerStyle(.navigationLink)
            .lineupFont(.headline).fontWeight(.regular)
            .padding(.horizontal, 14)
            .frame(minHeight: 48)
            .background(LineupColor.fillQuiet, in: RoundedRectangle(cornerRadius: LineupRadius.control))
        }
    }
}

// MARK: - Apple Health

struct HealthSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(HealthSync.self) private var health
    @AppStorage(Prefs.healthReadWorkouts) private var readWorkouts = true
    @AppStorage(Prefs.healthReadHeart) private var readHeart = true
    @AppStorage(Prefs.healthReadWeight) private var readWeight = true
    @AppStorage(Prefs.healthWrite) private var write = true

    var body: some View {
        SheetBody {
            SheetHeader(title: "Apple Health", cancelTitle: nil, onCancel: nil, primaryTitle: "Done") { dismiss() }
            VStack(spacing: 6) {
                Image(systemName: "heart")
                    .font(.system(size: 26))
                    .frame(width: 56, height: 56)
                    .background(LineupColor.fillQuiet, in: Circle())
                Text(health.isConnected ? "Connected" : "Not connected").lineupFont(.title)
                Group {
                    if !health.isAvailable {
                        Text("Apple Health isn't available on this device.")
                    } else if health.isSyncing {
                        Text("Syncing…")
                    } else if let last = health.lastSync, health.isConnected {
                        Text("Last sync \(Fmt.day(last).lowercasedFirst) \(Fmt.timeOfDay(last)) · \(health.lastNewCount) new \(health.lastNewCount == 1 ? "workout" : "workouts")")
                    } else {
                        Text("Your Fitbit's runs and rides arrive here once you connect.")
                    }
                }
                .lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted).multilineTextAlignment(.center)
                if let error = health.lastError {
                    Text(error).lineupFont(.footnote).foregroundStyle(LineupColor.ink).multilineTextAlignment(.center)
                }
                if health.isAvailable {
                    if health.isConnected {
                        Button { Task { await health.sync(context) } } label: { Label("Sync now", systemImage: "arrow.triangle.2.circlepath") }
                            .buttonStyle(LineupPressStyle(.secondary))
                            .disabled(health.isSyncing)
                            .padding(.top, 6)
                    } else {
                        Button("Connect Apple Health") { Task { await health.connect(context) } }
                            .buttonStyle(LineupPressStyle(.primary))
                            .padding(.top, 6)
                    }
                }
            }
            .frame(maxWidth: .infinity)

            CapsLabel(text: "NeonLift reads")
            VStack(spacing: 0) {
                toggle("Workouts", "Runs, rides and walks from your Fitbit", $readWorkouts)
                RowDivider()
                toggle("Heart rate", "Average for each workout", $readHeart)
                RowDivider()
                toggle("Bodyweight", "Readings from a connected scale", $readWeight)
            }
            CapsLabel(text: "NeonLift writes")
            toggle("Workouts and bodyweight", "Lifts, HYROX, live cardio and weights you log, so Apple Health (and Google Health) has your whole week", $write)

            Text("Your Fitbit sends workouts to Apple Health and NeonLift reads them there. Nothing leaves your phone. To change what Apple Health shares, open the Health app → Profile → Apps → NeonLift.")
                .lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
                .padding(.top, 8)
        }
    }

    private func toggle(_ title: String, _ note: String, _ value: Binding<Bool>) -> some View {
        Toggle(isOn: value) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).lineupFont(.headline).fontWeight(.regular)
                Text(note).lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
            }
        }
        .tint(Color(css: "#7cf0b0"))
        .frame(minHeight: 56)
    }
}
