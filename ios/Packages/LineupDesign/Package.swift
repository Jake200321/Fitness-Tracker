// swift-tools-version: 6.2
// Lineup Glass in Swift: tokens, springs, glass panel, press style, sky.
// The app target and the widget extension both depend on this package.
// Rules: design/README.md. Token values: design/tokens.json (the tests check they match).
import PackageDescription

let package = Package(
    name: "LineupDesign",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "LineupDesign", targets: ["LineupDesign"]),
    ],
    targets: [
        .target(name: "LineupDesign"),
        .testTarget(name: "LineupDesignTests", dependencies: ["LineupDesign"]),
    ]
)
