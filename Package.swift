// swift-tools-version:5.9
import PackageDescription

let version = "0.4.7"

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
            checksum: "42020cafcdc894cc1ff647a6826d6f0cdbc0c78c9a795613e560438c43586474"
        ),
    ]
)
