// swift-tools-version:5.9
import PackageDescription

let version = "0.4.6"

let package = Package(
    name: "WirexMobileSDK",
    platforms: [.iOS(.v13)],
    products: [
        .library(name: "WirexMobileSDK", targets: ["WirexMobileSDK"]),
    ],
    targets: [
        .binaryTarget(
            name: "WirexMobileSDK",
            url: "https://github.com/wirexpay/baas-mobile-ios-sdk/releases/download/\(version)/WirexMobileSDK.xcframework.zip",
            checksum: "71a1214a8aee824d4e02b7d98919fad0fc970a86bef7038ccde46c40ef4b5802"
        ),
    ]
)
