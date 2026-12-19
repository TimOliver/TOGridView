// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "TOGridView",
    platforms: [
        .iOS(.v15)
    ],
    products: [
        .library(name: "TOGridView", targets: ["TOGridView"])
    ],
    targets: [
        .target(
            name: "TOGridView",
            path: "TOGridView",
            publicHeadersPath: "."
        ),
        .testTarget(
            name: "TOGridViewTests",
            dependencies: ["TOGridView"],
            path: "ExampleTests",
            sources: [
                "GridAPITests.m",
                "GridCellPreparationTests.m",
                "GridPrefetchTests.m",
                "GridReuseTests.m",
                "GridScrollingTests.m"
            ]
        ),
        .testTarget(
            name: "TOGridViewSwiftTests",
            dependencies: ["TOGridView"],
            path: "ExampleTests",
            sources: ["SwiftAPICompatibilityTests.swift"]
        )
    ]
)
