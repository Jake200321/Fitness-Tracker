import SwiftUI
import SwiftData
import LineupDesign

@main
struct NeonLiftApp: App {
    let container: ModelContainer
    @State private var health = HealthSync()
    @State private var heart = HeartRateMonitor()
    @State private var cloud = Cloud()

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
        // -importBackup <path>: import a backup file at launch (the simulator's file picker can't be driven).
        if let i = args.firstIndex(of: "-importBackup"), i + 1 < args.count,
           let data = FileManager.default.contents(atPath: args[i + 1]) {
            _ = try? BackupImporter.importData(data, into: container.mainContext)
        }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(health)
                .environment(heart)
                .environment(cloud)
                .preferredColorScheme(.dark)
                .onOpenURL { cloud.handle($0) }
                .task { cloud.start(container) }
        }
        .modelContainer(container)
    }
}

struct RootView: View {
    @AppStorage(Prefs.sky) private var sky = "auto"
    @Environment(HealthSync.self) private var health
    @Environment(Cloud.self) private var cloud
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var phase
    @State private var askSignIn = false

    var body: some View {
        @Bindable var cloud = cloud
        TimelineView(.everyMinute) { timeline in
            let theme = SkyChoice.resolve(sky, at: timeline.date)
            Group {
                if askSignIn {
                    AuthScreen { withAnimation(LineupMotion.skyCrossFade) { askSignIn = false } }
                } else {
                    tabs
                }
            }
            .environment(\.skyTheme, theme)
        }
        .sheet(isPresented: $cloud.needsNewPassword) { NewPasswordSheet() }
        .onChange(of: cloud.status) { _, status in
            // First launch, or after logging out: offer the account once until "Not now".
            askSignIn = status == .signedOut && !cloud.skippedSignIn
        }
        .task(id: phase) {
            if phase == .active {
                await health.syncIfConnected(context)
                await cloud.sync()
            }
        }
    }

    private var tabs: some View {
            TabView {
                Tab("Today", systemImage: "calendar") { TodayScreen() }
                Tab("Lifts", systemImage: "dumbbell") { LiftsScreen() }
                Tab("HYROX", systemImage: "stopwatch") { HyroxScreen() }
                Tab("Cardio", systemImage: "figure.run") { CardioScreen() }
            }
            .tint(.white)
    }
}
