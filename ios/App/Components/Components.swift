// Reusable NeonLift pieces built on Lineup Glass: hero, glass panel with a trailing accessory,
// steppers, time field, segmented control, sheet header, radar, sparkline and dots.

import SwiftUI
import LineupDesign

extension EnvironmentValues {
    /// The sky the screens are drawn on, resolved from the Sky setting (Auto follows the clock).
    @Entry var skyTheme: LineupTheme = .clean
}

extension Color {
    static let hairline = Color.white.opacity(0.16)
    static let divider = Color.white.opacity(0.22)
}

// MARK: - Hero

/// One reading first: place title, the big thin number, a one-line verdict and a source line.
struct Hero: View {
    var place: String?
    var placeColor: String?
    var number: String
    var unit: String?
    var verdict: String?
    var verdictIcon: String?
    var note: String?

    var body: some View {
        VStack(spacing: 4) {
            if let place {
                HStack(spacing: 10) {
                    if let placeColor { Dot(hex: placeColor, size: 10) }
                    Text(place).lineupFont(.placeTitle).lineLimit(1).minimumScaleFactor(0.6)
                }
            }
            HStack(alignment: .top, spacing: 6) {
                Text(number)
                    .lineupFont(.heroNumber)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                if let unit {
                    Text(unit).font(.system(size: 44, weight: .light)).padding(.top, 10)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.4)
            if let verdict {
                HStack(spacing: 6) {
                    if let verdictIcon { Image(systemName: verdictIcon).fontWeight(.bold) }
                    Text(verdict)
                }
                .lineupFont(.title)
                .multilineTextAlignment(.center)
            }
            if let note {
                Text(note).lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
                    .multilineTextAlignment(.center)
            }
        }
        .foregroundStyle(LineupColor.ink)
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Glass panel

/// A Liquid Glass panel with an uppercase header, an SF Symbol and an optional trailing accessory.
struct GlassPanel<Trailing: View, Content: View>: View {
    let title: String
    let icon: String
    let trailing: Trailing
    let content: Content

    init(_ title: String, icon: String, @ViewBuilder trailing: () -> Trailing, @ViewBuilder content: () -> Content) {
        self.title = title
        self.icon = icon
        self.trailing = trailing()
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: icon).imageScale(.small)
                Text(title).lineupFont(.panelCaps)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                trailing.lineupFont(.footnote)
            }
            .foregroundStyle(LineupColor.inkMuted)
            content.foregroundStyle(LineupColor.ink)
        }
        .padding(LineupSpace.s3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: LineupRadius.panel))
    }
}

extension GlassPanel where Trailing == EmptyView {
    init(_ title: String, icon: String, @ViewBuilder content: () -> Content) {
        self.init(title, icon: icon, trailing: { EmptyView() }, content: content)
    }
}

/// A quiet glass chip ("Start", "Add").
struct QuietChip: View {
    let title: String
    var icon: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let icon { Image(systemName: icon).imageScale(.small) }
                Text(title)
            }
            .lineupFont(.footnote).fontWeight(.semibold)
            .foregroundStyle(LineupColor.ink)
            .padding(.horizontal, 12)
            .frame(minHeight: 32)
            .background(LineupColor.fillQuiet, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.hairline, lineWidth: 0.5))
            .contentShape(Capsule())
        }
        .buttonStyle(LineupPressStyle(.plain))
    }
}

struct Dot: View {
    let hex: String
    var size: CGFloat = 8
    var body: some View {
        Circle().fill(Color(css: hex)).frame(width: size, height: size).accessibilityHidden(true)
    }
}

/// Divider between rows inside a panel.
struct RowDivider: View {
    var body: some View { Rectangle().fill(Color.divider).frame(height: 0.5) }
}

// MARK: - Steppers and fields

/// − [ value ] + with a typed field in the middle.
struct StepperBox: View {
    var label: String?
    @Binding var value: Double
    var step: Double
    var minimum: Double = 0
    var unit: String?
    var decimals = 1
    var name: String
    var height: CGFloat = 52
    var fontSize: CGFloat = 28

    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let label { Text(label).lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted) }
            HStack(spacing: 8) {
                button("minus", "Less \(name)") { value = clamp(value - step) }
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    TextField(name, value: $value, format: .number.precision(.fractionLength(0...decimals)))
                        .keyboardType(decimals > 0 ? .decimalPad : .numberPad)
                        .multilineTextAlignment(.center)
                        .font(.system(size: fontSize, weight: .light))
                        .monospacedDigit()
                        .focused($focused)
                        .fixedSize()
                    if let unit {
                        Text(unit).lineupFont(.body).foregroundStyle(LineupColor.inkMuted)
                            .lineLimit(1).fixedSize()
                    }
                }
                .frame(maxWidth: .infinity, minHeight: height)
                .overlay(RoundedRectangle(cornerRadius: LineupRadius.control).strokeBorder(Color.hairline, lineWidth: 0.5))
                .contentShape(Rectangle())
                .onTapGesture { focused = true }
                button("plus", "More \(name)") { value = clamp(value + step) }
            }
        }
        .sensoryFeedback(.selection, trigger: value)
    }

    private func clamp(_ v: Double) -> Double { max(minimum, (v * 100).rounded() / 100) }

    private func button(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .medium))
                .frame(width: 48, height: height)
                .background(LineupColor.fillQuiet, in: RoundedRectangle(cornerRadius: LineupRadius.control))
                .overlay(RoundedRectangle(cornerRadius: LineupRadius.control).strokeBorder(Color.hairline, lineWidth: 0.5))
        }
        .buttonStyle(LineupPressStyle(.plain))
        .foregroundStyle(LineupColor.ink)
        .accessibilityLabel(label)
    }
}

/// Minutes and seconds, for timed stations and cardio.
struct TimeField: View {
    var label: String = "Time"
    @Binding var seconds: Double
    var showHours = false

    var body: some View {
        let h = Int(seconds) / 3600
        let m = (Int(seconds) % 3600) / 60
        let s = Int(seconds) % 60
        VStack(alignment: .leading, spacing: 8) {
            Text(label).lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
            HStack(spacing: 8) {
                if showHours {
                    part(h, "h", range: 0...23) { seconds = Double($0 * 3600 + m * 60 + s) }
                }
                part(m, "min", range: 0...59) { seconds = Double(h * 3600 + $0 * 60 + s) }
                part(s, "sec", range: 0...59) { seconds = Double(h * 3600 + m * 60 + $0) }
            }
        }
    }

    private func part(_ value: Int, _ unit: String, range: ClosedRange<Int>, set: @escaping (Int) -> Void) -> some View {
        Picker(unit, selection: Binding(get: { value }, set: set)) {
            ForEach(Array(range), id: \.self) { Text(String(format: unit == "sec" ? "%02d" : "%d", $0)).tag($0) }
        }
        .pickerStyle(.wheel)
        .frame(maxWidth: .infinity)
        .frame(height: 110)
        .clipped()
        .overlay(alignment: .trailing) {
            Text(unit).lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted).padding(.trailing, 10)
                .allowsHitTesting(false)
        }
        .background(LineupColor.fillQuiet, in: RoundedRectangle(cornerRadius: LineupRadius.control))
    }
}

/// A date row in a quiet field.
struct DateRow: View {
    var label = "Date"
    @Binding var date: Date

    var body: some View {
        DatePicker(label, selection: $date, in: ...Date.now, displayedComponents: .date)
            .lineupFont(.headline).fontWeight(.regular)
            .padding(.horizontal, 14)
            .frame(minHeight: 48)
            .background(LineupColor.fillQuiet, in: RoundedRectangle(cornerRadius: LineupRadius.control))
            .overlay(RoundedRectangle(cornerRadius: LineupRadius.control).strokeBorder(Color.hairline, lineWidth: 0.5))
    }
}

/// A quiet text field.
struct FieldBox: View {
    let label: String
    @Binding var text: String
    var prompt = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).lineupFont(.footnote).foregroundStyle(LineupColor.inkMuted)
            TextField(label, text: $text, prompt: Text(prompt).foregroundStyle(LineupColor.ink.opacity(0.5)))
                .lineupFont(.headline).fontWeight(.regular)
                .padding(.horizontal, 14)
                .frame(minHeight: 48)
                .background(LineupColor.fillQuiet, in: RoundedRectangle(cornerRadius: LineupRadius.control))
                .overlay(RoundedRectangle(cornerRadius: LineupRadius.control).strokeBorder(Color.hairline, lineWidth: 0.5))
        }
    }
}

// MARK: - Segmented control

/// 2–5 options on quiet fill; the selected one is a white thumb that slides.
struct Segmented<Value: Hashable>: View {
    let options: [(value: Value, label: String)]
    @Binding var selection: Value
    @Namespace private var thumb

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options.indices, id: \.self) { i in
                let option = options[i]
                let selected = option.value == selection
                Button {
                    withLineupAnimation(.selectLead) { selection = option.value }
                } label: {
                    Text(option.label)
                        .lineupFont(.body).fontWeight(.semibold)
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .foregroundStyle(selected ? LineupColor.onSolid : LineupColor.ink)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background {
                            if selected {
                                RoundedRectangle(cornerRadius: LineupRadius.chip)
                                    .fill(LineupColor.fillSelected)
                                    .matchedGeometryEffect(id: "thumb", in: thumb)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(LineupColor.fillQuiet, in: RoundedRectangle(cornerRadius: LineupRadius.control))
        .sensoryFeedback(.selection, trigger: selection)
    }
}

// MARK: - Sheets

/// Cancel · title · white pill, the top row of every sheet.
struct SheetHeader: View {
    let title: String
    var cancelTitle: String? = "Cancel"
    var onCancel: (() -> Void)?
    let primaryTitle: String
    var primaryEnabled = true
    let onPrimary: () -> Void

    var body: some View {
        ZStack {
            Text(title).lineupFont(.title).lineLimit(1).padding(.horizontal, 96)
            HStack {
                if let cancelTitle, let onCancel {
                    Button(cancelTitle, action: onCancel)
                        .buttonStyle(LineupPressStyle(.plain))
                        .foregroundStyle(LineupColor.ink)
                }
                Spacer()
                Button(primaryTitle, action: onPrimary)
                    .buttonStyle(LineupPressStyle(.primary))
                    .disabled(!primaryEnabled)
            }
        }
        .foregroundStyle(LineupColor.ink)
    }
}

/// Scrolling sheet body with the standard padding and a keyboard Done button.
struct SheetBody<Content: View>: View {
    @Environment(\.skyTheme) private var theme
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) { content }
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 30)
        }
        .scrollDismissesKeyboard(.interactively)
        .foregroundStyle(LineupColor.ink)
        .presentationDragIndicator(.visible)
        .presentationBackground { SheetSky(theme: theme) }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") {
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                }
            }
        }
    }
}

/// A sheet's background: the current sky under a light dark veil, so sheets follow the theme.
struct SheetSky: View {
    let theme: LineupTheme
    var body: some View {
        ZStack {
            LineupSky(theme)
            Color.black.opacity(0.18)
        }
        .ignoresSafeArea()
    }
}

struct CapsLabel: View {
    let text: String
    var body: some View {
        Text(text).lineupFont(.panelCaps).foregroundStyle(LineupColor.inkMuted).padding(.top, 4)
            .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Radar

struct RadarSpoke: Identifiable {
    let id: String
    let name: String
    let hex: String
    let count: Int

    var fraction: Double { min(Double(count), Double(radarTarget)) / Double(radarTarget) }
}

/// The weekly balance radar: one spoke per group plus Cardio, filled as sessions land.
struct RadarView: View {
    let spokes: [RadarSpoke]
    var labels = false

    var body: some View {
        Canvas { ctx, size in
            let n = spokes.count
            guard n >= 3 else { return }
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let r = min(size.width, size.height) / 2 * (labels ? 0.6 : 0.9)
            func pt(_ i: Int, _ f: Double) -> CGPoint {
                let a = (-90 + Double(i) * 360 / Double(n)) * .pi / 180
                return CGPoint(x: c.x + r * f * cos(a), y: c.y + r * f * sin(a))
            }
            func polygon(_ f: (Int) -> Double) -> Path {
                var p = Path()
                for i in 0..<n { i == 0 ? p.move(to: pt(i, f(i))) : p.addLine(to: pt(i, f(i))) }
                p.closeSubpath()
                return p
            }
            for ring in [0.5, 1.0] { ctx.stroke(polygon { _ in ring }, with: .color(.divider), lineWidth: 1) }
            for i in 0..<n {
                var p = Path(); p.move(to: c); p.addLine(to: pt(i, 1))
                ctx.stroke(p, with: .color(.divider), lineWidth: 1)
            }
            let data = polygon { max(spokes[$0].fraction, 0.03) }
            ctx.fill(data, with: .color(.white.opacity(0.2)))
            ctx.stroke(data, with: .color(.white), style: StrokeStyle(lineWidth: labels ? 2.4 : 2, lineJoin: .round))
            for i in 0..<n {
                let q = pt(i, spokes[i].fraction)
                let d = labels ? 10.0 : 7.0
                ctx.fill(Path(ellipseIn: CGRect(x: q.x - d / 2, y: q.y - d / 2, width: d, height: d)),
                         with: .color(Color(css: spokes[i].hex)))
            }
            if labels {
                for i in 0..<n {
                    let q = pt(i, 1.2)
                    let anchor: UnitPoint = q.x > c.x + 2 ? .leading : q.x < c.x - 2 ? .trailing : .center
                    ctx.draw(Text(spokes[i].name).font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.88)), at: q, anchor: anchor)
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Weekly balance: " + spokes.map { "\($0.name) \(min($0.count, radarTarget)) of \(radarTarget)" }.joined(separator: ", "))
    }
}

/// Spoke rows: dot, name, bar and count.
struct SpokeLegend: View {
    let spokes: [RadarSpoke]
    var showBars = true

    var body: some View {
        VStack(alignment: .leading, spacing: showBars ? 10 : 4) {
            ForEach(spokes) { s in
                HStack(spacing: 8) {
                    Dot(hex: s.hex, size: showBars ? 10 : 8)
                    Text(s.name).lineLimit(1)
                        .fontWeight(showBars ? .semibold : .regular)
                    Spacer(minLength: 4)
                    if showBars {
                        Capsule().fill(LineupColor.fillQuiet).frame(width: 72, height: 6)
                            .overlay(alignment: .leading) {
                                Capsule().fill(Color(css: s.hex)).frame(width: 72 * s.fraction, height: 6)
                            }
                    }
                    Text("\(min(s.count, radarTarget))/\(radarTarget)")
                        .monospacedDigit()
                        .foregroundStyle(LineupColor.inkMuted)
                }
                .lineupFont(showBars ? .body : .footnote)
            }
        }
    }
}

// MARK: - Sparkline

/// A small trend line. Times plot with faster higher.
struct Sparkline: View {
    let values: [Double]
    let hex: String
    var lowerIsBetter = false
    var lineWidth: CGFloat = 2.2
    var fill = false

    var body: some View {
        GeometryReader { g in
            let pts = points(in: g.size)
            ZStack {
                if fill, pts.count > 1 {
                    Path { p in
                        p.move(to: CGPoint(x: pts[0].x, y: g.size.height))
                        pts.forEach { p.addLine(to: $0) }
                        p.addLine(to: CGPoint(x: pts.last!.x, y: g.size.height))
                        p.closeSubpath()
                    }
                    .fill(LinearGradient(colors: [Color(css: hex).opacity(0.25), .clear], startPoint: .top, endPoint: .bottom))
                }
                Path { p in
                    guard let first = pts.first else { return }
                    p.move(to: first)
                    pts.dropFirst().forEach { p.addLine(to: $0) }
                }
                .stroke(Color(css: hex), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
                if let last = pts.last {
                    Circle().fill(Color(css: hex)).frame(width: lineWidth * 2.4, height: lineWidth * 2.4).position(last)
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func points(in size: CGSize) -> [CGPoint] {
        guard !values.isEmpty else { return [] }
        let lo = values.min()!, hi = values.max()!
        let span = hi - lo == 0 ? 1 : hi - lo
        let inset: CGFloat = lineWidth * 1.5
        return values.enumerated().map { i, v in
            let x = values.count == 1 ? size.width - inset : inset + (size.width - inset * 2) * CGFloat(i) / CGFloat(values.count - 1)
            var f = (v - lo) / span
            if lowerIsBetter { f = 1 - f }
            if hi == lo { f = 0.5 }
            return CGPoint(x: x, y: inset + (size.height - inset * 2) * CGFloat(1 - f))
        }
    }
}

// MARK: - Screen scaffold

/// Sky background and standard padding for a tab's scrolling content.
struct ScreenScroll<Content: View>: View {
    @Environment(\.skyTheme) private var theme
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(spacing: LineupSpace.s3) { content }
                .padding(.horizontal, LineupSpace.s4)
                .padding(.bottom, 24)
        }
        .foregroundStyle(LineupColor.ink)
        .background { LineupSky(theme) }
        .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
    }
}
