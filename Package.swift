// swift-tools-version:5.9
import PackageDescription

// Portable core (Foundation only): CBZ writer, text grouping,
// prompt building/parsing, Ollama client. Builds and tests on Linux too.
var targets: [Target] = [
    .target(name: "MangaCore"),
    .testTarget(name: "MangaCoreTests", dependencies: ["MangaCore"])
]
var products: [Product] = []

#if os(macOS)
// macOS app: PDFKit, Vision, CoreText, SwiftUI.
targets.append(.executableTarget(name: "Mangatranslator", dependencies: ["MangaCore"]))
products.append(.executable(name: "Mangatranslator", targets: ["Mangatranslator"]))
#endif

let package = Package(
    name: "Mangatranslator",
    platforms: [.macOS("27.0")],
    products: products,
    targets: targets
)
