// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "FtEngage",
    platforms: [.iOS(.v14), .macOS(.v12)],
    products: [.library(name: "FtEngage", targets: ["FtEngage"])],
    targets: [
        .target(name: "FtEngage"),
        .testTarget(name: "FtEngageTests", dependencies: ["FtEngage"]),
    ]
)
