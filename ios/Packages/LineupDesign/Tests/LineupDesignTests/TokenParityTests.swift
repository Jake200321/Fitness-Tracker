// Fails if the Swift values drift from design/tokens.json, the single source of truth.

import Foundation
import Testing
@testable import LineupDesign

private let tokensURL = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent() // LineupDesignTests
    .deletingLastPathComponent() // Tests
    .deletingLastPathComponent() // LineupDesign
    .deletingLastPathComponent() // Packages
    .deletingLastPathComponent() // repo root
    .appendingPathComponent("design/tokens.json")

private func tokens() throws -> [String: Any] {
    let data = try Data(contentsOf: tokensURL)
    return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
}

private func list(_ group: String) throws -> [[String: Any]] {
    let g = try #require(try tokens()[group] as? [String: Any])
    return try #require(g["tokens"] as? [[String: Any]])
}

private func points(_ css: Any?) -> Double? {
    (css as? String).flatMap { Double($0.replacingOccurrences(of: "px", with: "")) }
}

@Test func everySpringMatchesTokensJSON() throws {
    let json = Dictionary(uniqueKeysWithValues: try list("motion").map { ($0["name"] as! String, $0) })
    for token in LineupSpringToken.allCases {
        let t = try #require(json[token.rawValue], "\(token.rawValue) missing from tokens.json")
        #expect(t["duration"] as? Double == token.duration, "\(token.rawValue) duration")
        #expect(t["bounce"] as? Double == token.bounce, "\(token.rawValue) bounce")
        if let k = t["stiffness"] as? Double { #expect(abs(k - token.stiffness) < 0.1, "\(token.rawValue) stiffness") }
        if let c = t["damping"] as? Double { #expect(abs(c - token.damping) < 0.1, "\(token.rawValue) damping") }
    }
    let springsInJSON = json.values.filter { $0["bounce"] != nil }.count
    #expect(springsInJSON == LineupSpringToken.allCases.count, "tokens.json has a spring the Swift package lacks")
    #expect(json["press"]?["duration"] as? Double == LineupMotionValues.pressDuration)
    #expect(json["fade"]?["duration"] as? Double == LineupMotionValues.fadeDuration)
}

@Test func coloursMatchTokensJSON() throws {
    let json = Dictionary(uniqueKeysWithValues: try list("color").map { ($0["name"] as! String, $0["value"]!) })
    for (name, css) in LineupColorValue.all {
        #expect(json[name] as? String == css, "\(name)")
    }
    for theme in LineupTheme.allCases {
        let sky = theme.skyHex
        #expect((json["sky-top"] as? [String: String])?[theme.rawValue] == sky.top, "\(theme) sky-top")
        #expect((json["sky-mid"] as? [String: String])?[theme.rawValue] == sky.mid, "\(theme) sky-mid")
        #expect((json["sky-bottom"] as? [String: String])?[theme.rawValue] == sky.bottom, "\(theme) sky-bottom")
    }
    let themes = try #require((try tokens()["color"] as? [String: Any])?["themes"] as? [[String: Any]])
    #expect(themes.compactMap { $0["id"] as? String } == LineupTheme.allCases.map(\.rawValue))
}

@Test func spacingAndRadiusMatchTokensJSON() throws {
    let space = Dictionary(uniqueKeysWithValues: try list("spacing").map { ($0["name"] as! String, points($0["value"])) })
    #expect(space["space-1"] == LineupSpace.s1)
    #expect(space["space-2"] == LineupSpace.s2)
    #expect(space["space-3"] == LineupSpace.s3)
    #expect(space["space-4"] == LineupSpace.s4)
    #expect(space["space-5"] == LineupSpace.s5)
    #expect(space["space-6"] == LineupSpace.s6)
    let radius = Dictionary(uniqueKeysWithValues: try list("radius").map { ($0["name"] as! String, points($0["value"])) })
    #expect(radius["radius-chip"] == LineupRadius.chip)
    #expect(radius["radius-control"] == LineupRadius.control)
    #expect(radius["radius-panel"] == LineupRadius.panel)
    #expect(radius["radius-card"] == LineupRadius.card)
    #expect(radius["radius-sheet"] == LineupRadius.sheet)
    #expect(radius["radius-pill"] == LineupRadius.pill)
}

@Test func colourParsing() {
    let ink = LineupColorValue.rgba("#ffffff")
    #expect(ink?.r == 1 && ink?.a == 1)
    let scrim = LineupColorValue.rgba("rgba(6,16,28,0.5)")
    #expect(scrim?.a == 0.5)
    #expect(LineupColorValue.rgba("blue") == nil)
}

@Test func ratingAndWindBands() {
    #expect(LineupColorValue.ratingToken(3) == "rate-poor")
    #expect(LineupColorValue.ratingToken(4) == "rate-fair")
    #expect(LineupColorValue.ratingToken(7) == "rate-good")
    #expect(LineupColorValue.ratingToken(8) == "rate-epic")
    #expect(LineupColorValue.windToken(kmh: 7.9) == "wind-calm")
    #expect(LineupColorValue.windToken(kmh: 8) == "wind-light")
    #expect(LineupColorValue.windToken(kmh: 15) == "wind-moderate")
    #expect(LineupColorValue.windToken(kmh: 22) == "wind-fresh")
    #expect(LineupColorValue.windToken(kmh: 30) == "wind-strong")
}

@Test func compassHeadingsAndArrows() {
    #expect(LineupCompass.point(fromDegrees: 0) == "N")
    #expect(LineupCompass.point(fromDegrees: 202.5) == "SSW")
    #expect(LineupCompass.point(fromDegrees: 135) == "SE")
    #expect(LineupCompass.point(fromDegrees: 355) == "N")
    #expect(LineupCompass.point(fromDegrees: -22.5) == "NNW")
    #expect(LineupCompass.spokenPoint(fromDegrees: 202.5) == "south-south-west")
    // Wind from the south-west (225°) is going north-east: the arrow turns 45°.
    #expect(LineupCompass.arrowRotation(fromDegrees: 225) == 45)
    #expect(LineupCompass.arrowRotation(fromDegrees: 0) == 180)
}
