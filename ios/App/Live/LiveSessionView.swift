import SwiftUI
import SwiftData
import Charts
import LineupDesign

/// The live cardio screen: heart rate in zone colour, the last 10 minutes and time in zones.
struct LiveSessionView: View {
    let session: LiveSession
    @Environment(HeartRateMonitor.self) private var monitor
    @Environment(HealthSync.self) private var health
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.skyTheme) private var theme
    @State private var confirmEnd = false
    @State private var showDistance = false
    @State private var distance = 0.0

    private var zone: HeartZone { session.latest.map { session.zones.zone(for: $0) } ?? .below }
    private var live: Bool { monitor.isLive && session.latest != nil }

    var body: some View {
        NavigationStack {
            ScreenScroll {
                hero
                chartPanel
                zonesPanel
                if session.hasActivity {
                    Label("Showing on your Dynamic Island and Lock Screen", systemImage: "capsule")
                        .lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
                }
                Button("End and save") { confirmEnd = true }
                    .buttonStyle(LineupPressStyle(.primary))
                    .padding(.top, 4)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 6) {
                        Image(systemName: "dot.radiowaves.left.and.right")
                        Text(statusText).lineLimit(1)
                    }
                    .lineupFont(.footnote).fontWeight(.semibold)
                    .padding(.horizontal, 10)
                }
            }
        }
        .environment(\.skyTheme, theme)
        .onAppear {
            monitor.onReading = { [session] bpm in session.record(bpm) }
            monitor.start()
        }
        .onChange(of: monitor.status) { _, new in
            if case .connected = new {} else { session.markDisconnected() }
        }
        .confirmationDialog("End this session?", isPresented: $confirmEnd, titleVisibility: .visible) {
            Button("End and save") { showDistance = true }
            Button("Discard", role: .destructive) { Task { await finish(save: false) } }
        } message: {
            Text("Saving adds it to Cardio and this week's balance.")
        }
        .sheet(isPresented: $showDistance) { distanceSheet }
        .interactiveDismissDisabled()
    }

    private var statusText: String {
        switch monitor.status {
        case let .connected(name): live ? name : "\(name) · waiting"
        case let .connecting(name): "Reconnecting to \(name)"
        case .searching: "Looking for your Fitbit"
        case .bluetoothOff: "Bluetooth is off"
        case .notAllowed: "Bluetooth not allowed"
        case .off: "Not connected"
        }
    }

    // MARK: Hero

    private var hero: some View {
        TimelineView(.periodic(from: session.startedAt, by: 1)) { tl in
            VStack(spacing: 6) {
                Text(session.type.label).lineupFont(.placeTitle)
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "heart")
                        .font(.system(size: 36, weight: .regular))
                        .padding(.top, 16)
                        .foregroundStyle(Color(css: zone.hex))
                    Text(live ? "\(session.latest!)" : "—")
                        .lineupFont(.heroNumber)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(Color(css: zone.hex))
                        .lineupAnimation(.roll, value: session.latest)
                    Text("bpm").font(.system(size: 44, weight: .light)).padding(.top, 10)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .animation(LineupMotion.skyCrossFade, value: zone)
                HStack(spacing: 10) {
                    Text(live ? zone.label : (monitor.status == .searching ? "Looking for your Fitbit" : "Reconnecting…"))
                        .padding(.horizontal, 12).padding(.vertical, 3)
                        .background(live ? Color(css: zone.hex) : LineupColor.fillQuiet, in: Capsule())
                        .foregroundStyle(live ? LineupColor.onSolid : LineupColor.ink)
                    if live { Text(session.zones.range(zone)) }
                }
                .lineupFont(.title)
                Text([Fmt.clock(tl.date.timeIntervalSince(session.startedAt)) + " elapsed",
                      session.average.map { "avg \($0)" }, session.maximum.map { "max \($0)" }]
                    .compactMap { $0 }.joined(separator: " · "))
                    .lineupFont(.footnote).monospacedDigit().foregroundStyle(LineupColor.inkMuted)
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(live ? "\(session.latest!) beats per minute, \(zone.label)" : statusText)
        }
    }

    // MARK: Panels

    private var chartPanel: some View {
        let now = Date.now
        let windowStart = max(session.startedAt, now.addingTimeInterval(-600))
        let recent = session.samples.filter { $0.date >= windowStart }
        let z = session.zones
        let lo = Double(min(recent.map(\.bpm).min() ?? z.fatBurnFrom, z.fatBurnFrom) - 10)
        let hi = Double(max(recent.map(\.bpm).max() ?? z.peakFrom, z.peakFrom) + 8)
        let bands: [(HeartZone, Double, Double)] = [
            (.fatBurn, Double(z.fatBurnFrom), Double(z.cardioFrom)),
            (.cardio, Double(z.cardioFrom), Double(z.peakFrom)),
            (.peak, Double(z.peakFrom), hi),
        ]
        return GlassPanel("Last 10 minutes", icon: "waveform.path.ecg") {
            if recent.count < 2 {
                Text("Your heart rate line starts once readings come in.")
                    .lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
                    .frame(maxWidth: .infinity, minHeight: 120)
            } else {
                Chart {
                    ForEach(bands, id: \.0) { band in
                        RectangleMark(xStart: .value("From", windowStart), xEnd: .value("To", now),
                                      yStart: .value("Low", band.1), yEnd: .value("High", band.2))
                            .foregroundStyle(Color(css: band.0.hex).opacity(0.14))
                    }
                    ForEach(recent.indices, id: \.self) { i in
                        LineMark(x: .value("Time", recent[i].date), y: .value("bpm", recent[i].bpm))
                            .foregroundStyle(.white)
                            .lineStyle(StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round))
                            .interpolationMethod(.monotone)
                    }
                    if let last = recent.last {
                        PointMark(x: .value("Time", last.date), y: .value("bpm", last.bpm))
                            .symbol { Circle().fill(Color(css: z.zone(for: last.bpm).hex)).stroke(.white, lineWidth: 2).frame(width: 11, height: 11) }
                    }
                }
                .chartXScale(domain: windowStart...now)
                .chartYScale(domain: lo...hi)
                .chartXAxis(.hidden)
                .chartYAxis {
                    AxisMarks(position: .trailing, values: [Double(z.fatBurnFrom), Double(z.cardioFrom), Double(z.peakFrom)]) { value in
                        AxisGridLine().foregroundStyle(Color.hairline)
                        AxisValueLabel {
                            if let v = value.as(Double.self) {
                                Text("\(Int(v))").lineupFont(.dataLabel).foregroundStyle(LineupColor.inkMuted)
                            }
                        }
                    }
                }
                .frame(height: 130)
                .accessibilityLabel("Heart rate over the last 10 minutes")
            }
        }
    }

    private var zonesPanel: some View {
        GlassPanel("Time in zones", icon: "clock") {
            ZoneBar(seconds: session.zoneSeconds).frame(height: 14)
            ZoneLegend(zones: session.zones, seconds: session.zoneSeconds)
            Text("Fitbit's zones, from a resting heart rate of \(session.zones.resting) and a maximum of \(session.zones.maximum).")
                .lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
        }
    }

    // MARK: Ending

    private var distanceSheet: some View {
        SheetBody {
            SheetHeader(title: "Save session", onCancel: { showDistance = false }, primaryTitle: "Save") {
                showDistance = false
                Task { await finish(save: true) }
            }
            Text("Distance is optional. Add it if your \(session.type.label.lowercased()) shows one.")
                .lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
            StepperBox(label: "Distance", value: $distance,
                       step: session.type == .row || session.type == .ski ? 100 : 0.5,
                       unit: session.type == .row || session.type == .ski ? "m" : "km",
                       decimals: session.type == .row || session.type == .ski ? 0 : 2,
                       name: "distance", height: 56, fontSize: 32)
        }
        .presentationDetents([.medium])
    }

    private func finish(save: Bool) async {
        let end = Date.now
        monitor.onReading = nil
        monitor.stop()
        await session.endActivity()
        if save {
            let metres = session.type == .row || session.type == .ski ? distance : distance * 1000
            session.save(into: context, metres: metres, end: end)
            await health.saveCardio(type: session.type, start: session.startedAt, end: end, samples: session.samples)
        }
        dismiss()
    }
}

/// Time in each zone as one bar: silver, yellow, orange, coral.
struct ZoneBar: View {
    let seconds: [Double]

    var body: some View {
        let total = max(seconds.reduce(0, +), 1)
        GeometryReader { g in
            HStack(spacing: 2) {
                ForEach(HeartZone.allCases, id: \.self) { z in
                    let s = z.rawValue < seconds.count ? seconds[z.rawValue] : 0
                    if s > 0 {
                        Rectangle().fill(Color(css: z.hex))
                            .frame(width: max(2, (g.size.width - 6) * s / total))
                    }
                }
                if seconds.reduce(0, +) == 0 { Rectangle().fill(LineupColor.fillQuiet) }
            }
            .clipShape(Capsule())
        }
        .accessibilityHidden(true)
    }
}

struct ZoneLegend: View {
    let zones: HeartZones
    let seconds: [Double]
    @Environment(\.zoneLegendHidesTime) private var hidesTime

    var body: some View {
        VStack(spacing: 8) {
            ForEach(HeartZone.allCases.reversed(), id: \.self) { z in
                HStack(spacing: 10) {
                    Dot(hex: z.hex, size: 10)
                    Text(z == .below ? "Below" : z.name).fontWeight(.semibold)
                    Text(zones.range(z) + (z == .peak ? " bpm" : "")).foregroundStyle(LineupColor.inkMuted)
                    Spacer()
                    if !hidesTime {
                        Text(Fmt.clock(z.rawValue < seconds.count ? seconds[z.rawValue] : 0)).monospacedDigit()
                    }
                }
                .lineupFont(.body)
                .accessibilityElement(children: .combine)
            }
        }
    }
}
