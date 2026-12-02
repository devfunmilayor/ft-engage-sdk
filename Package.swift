// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "FtEngage",
    platforms: [.iOS(.v14), .macOS(.v12)],
    products: [
        .library(name: "FtEngage", targets: ["FtEngage"]),
        .library(name: "FtEngageNotifications", targets: ["FtEngageNotifications"]),
    ],
    targets: [
        .target(name: "FtEngage", path: "packages/ios/Sources/FtEngage"),
        .target(name: "FtEngageNotifications", path: "packages/ios/Sources/FtEngageNotifications"),
        .testTarget(name: "FtEngageTests", dependencies: ["FtEngage", "FtEngageNotifications"], path: "packages/ios/Tests/FtEngageTests"),
    ]
)
