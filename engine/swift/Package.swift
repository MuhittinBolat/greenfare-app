// swift-tools-version:5.9
import PackageDescription
// iPhone motorunun Mac'te hızlı denenmesi için: `swift test`. Kaynaklar uygulamayla aynı dosyalardır (ios/OfferCore).
let package = Package(name: "OfferCore", platforms: [.macOS(.v13)], targets: [
    .target(name: "OfferCore", path: "Sources/OfferCore"),
    .testTarget(name: "OfferCoreTests", dependencies: ["OfferCore"]),
])
