// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "ft_engage_flutter",
    platforms: [
        .iOS("13.0")
    ],
    products: [
        .library(name: "ft-engage-flutter", targets: ["ft_engage_flutter"])
    ],
    dependencies: [
        .package(name: "FlutterFramework", path: "../FlutterFramework")
    ],
    targets: [
        .target(
            name: "ft_engage_flutter",
            dependencies: [
                .product(name: "FlutterFramework", package: "FlutterFramework")
            ],
            resources: [.process("PrivacyInfo.xcprivacy")]
        )
    ]
)
