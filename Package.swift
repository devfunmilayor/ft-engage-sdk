// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "FtEngage",
    platforms: [.iOS(.v14), .macOS(.v12)],
    products: [
        .library(name: "FtEngage", targets: ["FtEngage"]),
        .library(name: "FtEngageNotifications", targets: ["FtEngageNotifications"]),
        .library(name: "FtEngageCalls", targets: ["FtEngageCalls"]),
    ],
    dependencies: [
        .package(url: "https://github.com/stasel/WebRTC.git", from: "158.0.0"),
    ],
    targets: [
        .target(name: "FtEngage", path: "packages/ios/Sources/FtEngage"),
        .target(name: "FtEngageNotifications", path: "packages/ios/Sources/FtEngageNotifications"),
        .target(name: "FtEngageCalls", dependencies: ["FtEngage", .product(name: "WebRTC", package: "WebRTC")], path: "packages/ios/Sources/FtEngageCalls"),
        .testTarget(name: "FtEngageTests", dependencies: ["FtEngage", "FtEngageNotifications"], path: "packages/ios/Tests/FtEngageTests"),
    ]
)
