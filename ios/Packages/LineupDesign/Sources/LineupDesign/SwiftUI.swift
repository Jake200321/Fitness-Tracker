// The SwiftUI side of Lineup Glass: colours, type, springs with Reduce Motion, press style,
// glass panel, sky and data arrow. Values come from Tokens.swift. Rules: design/README.md.

#if canImport(SwiftUI)
import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// MARK: - Colour

public extension Color {
    /// A colour from a design token name, e.g. `Color(lineup: "on-solid")`.
    init(lineup name: String) {
        let c = LineupColorValue.rgba(LineupColorValue.all[name] ?? "#ff00ff") ?? (1, 0, 1, 1)
        self.init(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: c.a)
    }

    init(css: String) {
        let c = LineupColorValue.rgba(css) ?? (1, 0, 1, 1)
        self.init(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: c.a)
    }
}

public enum LineupColor {
    public static var ink: Color { Color(lineup: "ink") }
    public static var inkMuted: Color { Color(lineup: "ink-muted") }
    public static var solid: Color { Color(lineup: "solid") }
    public static var onSolid: Color { Color(lineup: "on-solid") }
    public static var fillQuiet: Color { Color(lineup: "fill-quiet") }
    public static var fillSelected: Color { Color(lineup: "fill-selected") }
    public static var actionBlue: Color { Color(lineup: "action-blue") }
    public static var alert: Color { Color(lineup: "alert") }
    public static var scrim: Color { Color(lineup: "scrim") }
    public static func rating(_ score: Int) -> Color { Color(lineup: LineupColorValue.ratingToken(score)) }
    public static func wind(kmh: Double) -> Color { Color(lineup: LineupColorValue.windToken(kmh: kmh)) }
}

// MARK: - Type

/// The type scale. Apply with `.lineupFont(.title)`; every style grows with Dynamic Type.
public enum LineupTextStyle: Sendable {
    case heroNumber, heroUnit, largeTitle, placeTitle, title, headline, body, footnote, panelCaps, dataLabel

    var size: CGFloat {
        switch self {
        case .heroNumber: 100
        case .heroUnit: 44
        case .largeTitle: 34
        case .placeTitle: 32
        case .title: 20
        case .headline: 17
        case .body: 15
        case .footnote: 13
        case .panelCaps, .dataLabel: 12
        }
    }

    var weight: Font.Weight {
        switch self {
        case .heroNumber, .heroUnit: .thin // CSS 200
        case .largeTitle: .bold
        case .placeTitle, .body, .footnote: .regular
        case .title, .headline, .panelCaps, .dataLabel: .semibold
        }
    }

    /// Tracking in em, as in the tokens.
    var trackingEm: CGFloat {
        switch self {
        case .heroNumber: -0.04
        case .largeTitle: -0.01
        case .panelCaps: 0.02
        default: 0
        }
    }

    var relativeTo: Font.TextStyle {
        switch self {
        case .heroNumber, .heroUnit, .largeTitle, .placeTitle: .largeTitle
        case .title: .title3
        case .headline: .headline
        case .body: .subheadline
        case .footnote: .footnote
        case .panelCaps, .dataLabel: .caption
        }
    }

    /// The hero number may grow a little with Dynamic Type, but must stay on one line.
    var maxScale: CGFloat { self == .heroNumber || self == .heroUnit ? 1.25 : 10 }
}

struct LineupFontModifier: ViewModifier {
    let style: LineupTextStyle
    @ScaledMetric private var scaled: CGFloat

    init(style: LineupTextStyle) {
        self.style = style
        _scaled = ScaledMetric(wrappedValue: style.size, relativeTo: style.relativeTo)
    }

    func body(content: Content) -> some View {
        let size = min(scaled, style.size * style.maxScale)
        content
            .font(.system(size: size, weight: style.weight))
            .tracking(style.trackingEm * size)
            .textCase(style == .panelCaps ? .uppercase : nil)
    }
}

public extension View {
    func lineupFont(_ style: LineupTextStyle) -> some View { modifier(LineupFontModifier(style: style)) }
}

// MARK: - Motion

public extension LineupSpringToken {
    var animation: Animation { .spring(duration: duration, bounce: bounce) }
}

public enum LineupMotion {
    public static var pressDown: Animation {
        let c = LineupMotionValues.pressCurve
        return .timingCurve(c.0, c.1, c.2, c.3, duration: LineupMotionValues.pressDuration)
    }

    public static var fade: Animation {
        let c = LineupMotionValues.fadeCurve
        return .timingCurve(c.0, c.1, c.2, c.3, duration: LineupMotionValues.fadeDuration)
    }

    public static var skyCrossFade: Animation {
        let c = LineupMotionValues.fadeCurve
        return .timingCurve(c.0, c.1, c.2, c.3, duration: LineupMotionValues.skyCrossFadeDuration)
    }

    /// The animation to use for a token, honouring Reduce Motion (a short fade, no spring).
    public static func animation(_ token: LineupSpringToken, reduceMotion: Bool) -> Animation {
        reduceMotion ? fade : token.animation
    }

    /// Reduce Motion as the system reports it, for code outside a view (`withLineupAnimation`).
    @MainActor public static var systemReduceMotion: Bool {
        #if canImport(UIKit)
        UIAccessibility.isReduceMotionEnabled
        #elseif canImport(AppKit)
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        #else
        false
        #endif
    }
}

/// `withAnimation` for a Lineup spring. Under Reduce Motion it becomes a 0.2s fade curve.
@MainActor @discardableResult
public func withLineupAnimation<Result>(_ token: LineupSpringToken, _ body: () throws -> Result) rethrows -> Result {
    try withAnimation(LineupMotion.animation(token, reduceMotion: LineupMotion.systemReduceMotion), body)
}

struct LineupAnimationModifier<Value: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let token: LineupSpringToken
    let value: Value

    func body(content: Content) -> some View {
        content.animation(LineupMotion.animation(token, reduceMotion: reduceMotion), value: value)
    }
}

struct LineupTransitionModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.transition(
            reduceMotion
                ? .opacity
                : .asymmetric(
                    insertion: .opacity.combined(with: .scale(scale: LineupMotionValues.exitScale)),
                    removal: .opacity.combined(with: .scale(scale: LineupMotionValues.exitScale))
                        .animation(.timingCurve(0.25, 0.1, 0.25, 1, duration: LineupMotionValues.exitDuration))
                )
        )
    }
}

public extension View {
    /// Animate changes to `value` with a Lineup spring (a fade under Reduce Motion).
    func lineupAnimation<Value: Equatable>(_ token: LineupSpringToken, value: Value) -> some View {
        modifier(LineupAnimationModifier(token: token, value: value))
    }

    /// Appear with a fade and slight grow; leave quicker with a fade and small shrink.
    /// Under Reduce Motion, a plain fade.
    func lineupTransition() -> some View { modifier(LineupTransitionModifier()) }
}

// MARK: - Press style

/// Every tappable thing: sinks to 0.96 in 90ms, springs back with `release`.
/// `.primary` is the one white pill per screen; `.secondary` is quiet glass; `.plain` adds only the press.
public struct LineupPressStyle: ButtonStyle {
    public enum Kind: Sendable { case primary, secondary, plain }
    let kind: Kind

    public init(_ kind: Kind = .plain) { self.kind = kind }

    public func makeBody(configuration: Configuration) -> some View {
        PressBody(configuration: configuration, kind: kind)
    }

    struct PressBody: View {
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.isEnabled) private var isEnabled
        let configuration: Configuration
        let kind: Kind

        var body: some View {
            let pressed = configuration.isPressed && isEnabled
            styled(configuration.label)
                .contentShape(Capsule())
                .scaleEffect(pressed && !reduceMotion ? LineupMotionValues.pressScale : 1)
                .opacity(pressed && reduceMotion ? 0.7 : 1)
                .animation(pressed ? LineupMotion.pressDown : LineupMotion.animation(.release, reduceMotion: reduceMotion),
                           value: pressed)
        }

        @ViewBuilder
        func styled(_ label: some View) -> some View {
            switch kind {
            case .plain:
                label.frame(minWidth: LineupSpace.s6, minHeight: LineupSpace.s6)
            case .primary:
                label
                    .lineupFont(.headline)
                    .foregroundStyle(isEnabled ? LineupColor.onSolid : LineupColor.ink.opacity(0.8))
                    .padding(.horizontal, 22)
                    .frame(minHeight: LineupSpace.s6)
                    .background(isEnabled ? LineupColor.solid : Color.white.opacity(0.25), in: Capsule())
            case .secondary:
                label
                    .lineupFont(.headline)
                    .foregroundStyle(LineupColor.ink.opacity(isEnabled ? 1 : 0.8))
                    .padding(.horizontal, 18)
                    .frame(minHeight: LineupSpace.s6)
                    .glassEffect(.regular.interactive(), in: Capsule())
            }
        }
    }
}

// MARK: - Glass panel

/// A Liquid Glass panel with an uppercase header and an SF Symbol. Body text always sits on one of these.
public struct LineupPanel<Content: View>: View {
    let title: String
    let systemImage: String
    let content: Content

    public init(_ title: String, systemImage: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.systemImage = systemImage
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: LineupSpace.s2) {
            Label(title, systemImage: systemImage)
                .lineupFont(.panelCaps)
                .imageScale(.small)
                .foregroundStyle(LineupColor.inkMuted)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(title)
                .accessibilityAddTraits(.isHeader)
            content
                .foregroundStyle(LineupColor.ink)
        }
        .padding(LineupSpace.s3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: LineupRadius.panel))
    }
}

// MARK: - Sky

/// The page background: a gradient that follows the conditions, with stars at night.
/// Themes cross-fade over 0.7s and never snap.
public struct LineupSky: View {
    let theme: LineupTheme

    public init(_ theme: LineupTheme) { self.theme = theme }

    public var body: some View {
        ZStack {
            layer(theme).id(theme).transition(.opacity)
        }
        .animation(LineupMotion.skyCrossFade, value: theme)
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    @ViewBuilder
    func layer(_ t: LineupTheme) -> some View {
        let hex = t.skyHex
        ZStack {
            LinearGradient(stops: [
                .init(color: Color(css: hex.top), location: 0),
                .init(color: Color(css: hex.mid), location: 0.4),
                .init(color: Color(css: hex.bottom), location: 1),
            ], startPoint: .top, endPoint: .bottom)
            if t == .night { Stars() }
        }
    }

    struct Stars: View {
        var body: some View {
            Canvas { context, size in
                var seed: UInt64 = 0x5EED
                func next() -> Double {
                    seed = seed &* 6364136223846793005 &+ 1442695040888963407
                    return Double(seed >> 33) / Double(1 << 31)
                }
                for _ in 0..<70 {
                    let x = next() * size.width
                    let y = next() * size.height * 0.6
                    let r = 0.5 + next() * 0.9
                    context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: r * 2, height: r * 2)),
                                 with: .color(.white.opacity(0.35 + next() * 0.5)))
                }
            }
        }
    }
}

// MARK: - Data arrow

/// An arrow pointing where the wind or swell is going, with its heading (and speed) underneath.
public struct LineupDataArrow: View {
    let fromDegrees: Double
    let speedKmh: Double?
    let kind: String

    /// Wind: pass `speedKmh` and the arrow takes the wind colour. Swell: leave it nil (white arrow).
    public init(fromDegrees: Double, speedKmh: Double? = nil) {
        self.fromDegrees = fromDegrees
        self.speedKmh = speedKmh
        self.kind = speedKmh == nil ? "Swell" : "Wind"
    }

    public var body: some View {
        VStack(spacing: LineupSpace.s1) {
            Image(systemName: "arrow.up")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(speedKmh.map { LineupColor.wind(kmh: $0) } ?? LineupColor.ink)
                .rotationEffect(.degrees(LineupCompass.arrowRotation(fromDegrees: fromDegrees)))
                .lineupAnimation(.roll, value: fromDegrees)
            Text(LineupCompass.point(fromDegrees: fromDegrees))
                .lineupFont(.dataLabel)
            if let speedKmh {
                Text("\(Int(speedKmh.rounded())) km/h").lineupFont(.dataLabel)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    var accessibilityText: String {
        var s = "\(kind) from \(LineupCompass.spokenPoint(fromDegrees: fromDegrees))"
        if let speedKmh { s += ", \(Int(speedKmh.rounded())) kilometres an hour" }
        return s
    }
}
#endif
