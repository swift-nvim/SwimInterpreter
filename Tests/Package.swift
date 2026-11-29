// swift-tools-version: 6.3

import PackageDescription

let package = Package(
    name: "SwimInterpreterTests",
    platforms: [
        .macOS(.v13),
    ],
    products: [
        .executable(
            name: "t_swiminterpreter",
            targets: [
                "SwimInterpreterTests",
            ]
        ),
    ],
    dependencies: [
        .package(
            url: "https://github.com/swift-lco/Surface.git",
            branch: "master"
        ),
        .package(
            url: "https://github.com/swift-tooling/Testing.git",
            branch: "master"
        ),
        .package(path: ".."),
    ],
    targets: [
        .executableTarget(
            name: "SwimInterpreterTests",
            dependencies: [
                .product(name: "SwimInterpreter", package: "SwimInterpreter"),
                .product(name: "Surface", package: "Surface"),
                .product(name: "Testing", package: "Testing"),
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)
