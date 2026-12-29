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
                "AESDecryptor.h", "AESDecryptor.m", "AccountService.swift", "AgeGateView.swift",
                "Assets.xcassets", "AssetSchemeHandler.swift", "ContentView.swift", "CoverService.swift",
                "DOMParser.swift", "Huangguo-Bridging-Header.h", "HuangguoApp.swift", "KeychainStore.swift",
                "NativeBridge.swift", "NativePlayerViewController.swift", "PlayerModels.swift",
                "SiteRepository.swift", "WebAssets", "WebViewRepresentable.swift", "WebViewStore.swift"
            ],
            sources: [
                "AppConfiguration.swift", "AgeConfirmationStore.swift", "WebLoadError.swift",
                "JSONSupport.swift", "SiteProfile.swift", "AppStore.swift"
            ]
        ),
        .testTarget(name: "HuangguoCoreTests", dependencies: ["HuangguoCore"], path: "HuangguoTests")
    ]
)
