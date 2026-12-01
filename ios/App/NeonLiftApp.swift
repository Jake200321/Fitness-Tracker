import SwiftUI
import SwiftData
import LineupDesign

@main
struct NeonLiftApp: App {
    let container: ModelContainer
    @State private var health = HealthSync()
    @State private var heart = HeartRateMonitor()

    init() {
        let args = ProcessInfo.processInfo.arguments
        let schema = Schema(NeonLiftSchema.models)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: args.contains("-inMemory"))
        do {
            container = try ModelContainer(for: schema, configurations: config)
        } catch {
            fatalError("Could not open the NeonLift store: \(error)")
        }
        let defaults = UserDefaults.standard
        if args.contains("-inMemory") { defaults.set(false, forKey: Prefs.seeded) }
        Seed.ensureDefaults(container.mainContext, defaults: defaults)
        #if DEBUG
        if args.contains("-sampleData") { Seed.loadSample(container.mainContext) }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(health)
                .environment(heart)
                .preferredColorScheme(.dark)
        }
        .modelContainer(container)
    }
}

struct RootView: View {
    @AppStorage(Prefs.sky) private var sky = "auto"
    @Environment(HealthSync.self) private var health
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var phase

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            let theme = SkyChoice.resolve(sky, at: timeline.date)
            TabView {
                Tab("Today", systemImage: "calendar") { TodayScreen() }
                Tab("Lifts", systemImage: "dumbbell") { LiftsScreen() }
                Tab("HYROX", systemImage: "stopwatch") { HyroxScreen() }
                Tab("Cardio", systemImage: "figure.run") { CardioScreen() }
            }
            .tint(.white)
            .environment(\.skyTheme, theme)
        }
        .task(id: phase) {
            if phase == .active { await health.syncIfConnected(context) }
        }
    }
}
