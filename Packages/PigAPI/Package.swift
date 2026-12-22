// swift-tools-version: 6.2
// PigAPI: the Swift client generated from the server's OpenAPI spec (restructure plan 3.1).
// Sources/PigAPI/Generated is written by Tools/generate-pigapi.sh and committed; no build plugin runs.
// Nothing in the app links this package yet: callers adopt it after the transport equivalence check.
import PackageDescription

let package = Package(
    name: "PigAPI",
    platforms: [
        .iOS(.v26),
        .tvOS(.v26),
        .macOS(.v15), // swift test on the Mac
    ],
    products: [
        .library(name: "PigAPI", targets: ["PigAPI"]),
    ],
    dependencies: [
        // Exact pins; the runtime must suit the generator version in Tools/generate-pigapi.sh.
        .package(url: "https://github.com/apple/swift-openapi-runtime", exact: "1.13.4"),
        .package(url: "https://github.com/apple/swift-openapi-urlsession", exact: "1.4.0"),
        // Already the runtime's own dependency; named here so the tests can build a ClientTransport. Same version
        // as Package.resolved.
        .package(url: "https://github.com/apple/swift-http-types", exact: "1.9.0"),
    ],
    targets: [
        .target(
            name: "PigAPI",
            dependencies: [
                .product(name: "OpenAPIRuntime", package: "swift-openapi-runtime"),
                .product(name: "OpenAPIURLSession", package: "swift-openapi-urlsession"),
            ]
        ),
        .testTarget(
            name: "PigAPITests",
            dependencies: [
                "PigAPI",
                .product(name: "OpenAPIRuntime", package: "swift-openapi-runtime"),
                .product(name: "OpenAPIURLSession", package: "swift-openapi-urlsession"),
                .product(name: "HTTPTypes", package: "swift-http-types"),
            ],
            resources: [.copy("Fixtures")]
        ),
    ],
    swiftLanguageModes: [.v6]
)
