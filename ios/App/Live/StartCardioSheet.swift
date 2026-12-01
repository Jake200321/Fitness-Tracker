import SwiftUI
import LineupDesign

/// Pick the cardio type, check the Fitbit is sharing heart rate, then start a live session.
struct StartCardioSheet: View {
    let onStart: (CardioType) -> Void
    @Environment(HeartRateMonitor.self) private var monitor
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Prefs.showOnIsland) private var showOnIsland = true
    @State private var type: CardioType = .bike
    @State private var starting = false

    private let zones = HeartZones.current()

    var body: some View {
        SheetBody {
            SheetHeader(title: "Start cardio", onCancel: { dismiss() }, primaryTitle: "Start") {
                starting = true
                onStart(type)
                dismiss()
            }
            CardioTypeGrid(selection: $type, tall: true)

            CapsLabel(text: "Heart rate")
            monitorRow

            Toggle(isOn: $showOnIsland) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Show on Dynamic Island").lineupFont(.headline).fontWeight(.regular)
                    Text("Heart rate in zone colours, and on the Lock Screen")
                        .lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
                }
            }
            .tint(Color(css: "#7cf0b0"))
            .frame(minHeight: 56)

            HStack(spacing: 14) {
                ForEach([HeartZone.fatBurn, .cardio, .peak], id: \.self) { z in
                    HStack(spacing: 6) {
                        Dot(hex: z.hex)
                        Text("\(z.name) \(zones.range(z))")
                    }
                }
            }
            .lineupFont(.footnote).fontWeight(.semibold)
            Text("Fitbit's zones from your resting heart rate (\(zones.resting)) and maximum (\(zones.maximum)). Change them in Settings.")
                .lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
            Text("First time: in the Google Health app, open your Fitbit Air → Connections → Share heart rate.")
                .lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
                .padding(.top, 4)
        }
        .onAppear { monitor.start() }
        .onDisappear { if !starting { monitor.stop() } }
    }

    private var monitorRow: some View {
        let zone = monitor.bpm.map { zones.zone(for: $0) } ?? .below
        return HStack(spacing: 12) {
            Image(systemName: "dot.radiowaves.left.and.right").font(.system(size: 20))
            VStack(alignment: .leading, spacing: 2) {
                Text(monitor.deviceName ?? "Heart rate monitor").lineupFont(.headline)
                Text(statusLine).lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
            }
            Spacer()
            if monitor.isLive, let bpm = monitor.bpm {
                VStack(alignment: .trailing, spacing: 0) {
                    Text("\(bpm)").font(.system(size: 28, weight: .light)).monospacedDigit()
                        .foregroundStyle(Color(css: zone.hex))
                        .contentTransition(.numericText())
                    Text(zone.name).lineupFont(.dataLabel).foregroundStyle(LineupColor.inkMuted)
                }
            } else if case .searching = monitor.status {
                ProgressView().tint(.white)
            }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 64)
        .background(LineupColor.fillQuiet, in: RoundedRectangle(cornerRadius: LineupRadius.panel))
        .overlay(RoundedRectangle(cornerRadius: LineupRadius.panel).strokeBorder(Color.hairline, lineWidth: 0.5))
        .accessibilityElement(children: .combine)
    }

    private var statusLine: String {
        switch monitor.status {
        case .connected: monitor.isLive ? "Connected · sharing heart rate" : (monitor.issue ?? "Connected · waiting for a reading")
        case .connecting: "Connecting…"
        case .searching: monitor.issue ?? "Looking… turn on Share heart rate in Google Health"
        case .bluetoothOff: "Turn Bluetooth on to see live heart rate"
        case .notAllowed: "Allow Bluetooth for NeonLift in Settings"
        case .off: "Not connected"
        }
    }
}

/// The six cardio types as tiles.
struct CardioTypeGrid: View {
    @Binding var selection: CardioType
    var tall = false
    static let types: [CardioType] = [.bike, .run, .ride, .row, .ski, .walk]

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            ForEach(Self.types, id: \.self) { t in
                let on = t == selection
                Button {
                    withLineupAnimation(.selectLead) { selection = t }
                } label: {
                    VStack(spacing: tall ? 6 : 2) {
                        if tall { Image(systemName: t.symbol).font(.system(size: 22)) }
                        Text(t.label).lineupFont(.body).fontWeight(.semibold).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity, minHeight: tall ? 76 : 44)
                    .foregroundStyle(on ? LineupColor.onSolid : LineupColor.ink)
                    .background(on ? LineupColor.fillSelected : LineupColor.fillQuiet,
                                in: RoundedRectangle(cornerRadius: tall ? LineupRadius.panel : LineupRadius.control))
                    .overlay(RoundedRectangle(cornerRadius: tall ? LineupRadius.panel : LineupRadius.control)
                        .strokeBorder(Color.hairline, lineWidth: 0.5))
                    .contentShape(Rectangle())
                }
                .buttonStyle(LineupPressStyle(.plain))
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .sensoryFeedback(.selection, trigger: selection)
    }
}

/// Resting and maximum heart rate, which set the zones.
struct ZonesSheet: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Prefs.hrResting) private var resting = 0
    @AppStorage(Prefs.hrMax) private var maximum = 0
    @AppStorage(Prefs.hrRestingHealth) private var restingHealth = 0
    @AppStorage(Prefs.hrMaxHealth) private var maxHealth = 0
    @State private var restValue = 60.0
    @State private var maxValue = 190.0

    var body: some View {
        let preview = HeartZones(resting: Int(restValue), maximum: Int(maxValue))
        SheetBody {
            SheetHeader(title: "Heart rate zones", onCancel: { dismiss() }, primaryTitle: "Save") {
                resting = Int(restValue) == restingHealth ? 0 : Int(restValue)
                maximum = Int(maxValue) == maxHealth ? 0 : Int(maxValue)
                dismiss()
            }
            StepperBox(label: "Resting heart rate", value: $restValue, step: 1, minimum: 30, unit: "bpm", decimals: 0,
                       name: "resting heart rate", height: 52, fontSize: 26)
            StepperBox(label: "Maximum heart rate", value: $maxValue, step: 1, minimum: 120, unit: "bpm", decimals: 0,
                       name: "maximum heart rate", height: 52, fontSize: 26)
            Text(healthNote).lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
            if restingHealth > 0 || maxHealth > 0 {
                Button("Use Apple Health values") {
                    if restingHealth > 0 { restValue = Double(restingHealth) }
                    if maxHealth > 0 { maxValue = Double(maxHealth) }
                }
                .buttonStyle(LineupPressStyle(.secondary))
            }
            CapsLabel(text: "Your zones")
            ZoneLegend(zones: preview, seconds: [])
                .environment(\.zoneLegendHidesTime, true)
            Text("Fitbit's method: Fat burn from 40%, Cardio from 60% and Peak from 85% of your heart rate reserve (maximum minus resting).")
                .lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
        }
        .onAppear {
            let z = HeartZones.current()
            restValue = Double(z.resting)
            maxValue = Double(z.maximum)
        }
    }

    private var healthNote: String {
        var parts: [String] = []
        if restingHealth > 0 { parts.append("resting \(restingHealth)") }
        if maxHealth > 0 { parts.append("maximum \(maxHealth) (220 minus your age)") }
        return parts.isEmpty
            ? "Connect Apple Health to fill these in from your Fitbit's resting heart rate and your age."
            : "From Apple Health: " + parts.joined(separator: ", ") + "."
    }
}

extension EnvironmentValues {
    @Entry var zoneLegendHidesTime = false
}
