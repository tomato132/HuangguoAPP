// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "HuangguoCore",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [.library(name: "HuangguoCore", targets: ["HuangguoCore"])],
    targets: [
        .target(
            name: "HuangguoCore",
            path: "Huangguo",
            exclude: [
                "AgeGateView.swift", "Assets.xcassets", "ContentView.swift",
                "HuangguoApp.swift", "WebViewRepresentable.swift", "WebViewStore.swift"
            ],
            sources: ["AppConfiguration.swift", "AgeConfirmationStore.swift", "WebLoadError.swift"]
        ),
        .testTarget(name: "HuangguoCoreTests", dependencies: ["HuangguoCore"], path: "HuangguoTests")
    ]
)
