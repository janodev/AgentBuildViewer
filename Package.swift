// swift-tools-version: 6.4

import PackageDescription

// The same AgentLease revision AgentBuild pins, so both read one registry format.
let agentLeaseCore: Target.Dependency = .product(name: "AgentLeaseCore", package: "agentlease")

let package = Package(
    name: "AgentBuildViewer",
    platforms: [.macOS("27.0")],
    products: [
        .executable(name: "AgentBuildViewer", targets: ["AgentBuildViewer"]),
    ],
    dependencies: [
        .package(url: "git@github.com:janodev/agentlease.git", revision: "db00b7f2b7b307397850ca25d41f33437a7d3d24"),
    ],
    targets: [
        .target(name: "LeaseActivity", dependencies: [agentLeaseCore]),
        .executableTarget(name: "AgentBuildViewer", dependencies: ["LeaseActivity"]),
        // Takes real leases in a separate process, so tests observe what the viewer observes.
        .executableTarget(name: "LeaseFixture", dependencies: [agentLeaseCore], path: "Tests/LeaseFixture"),
        .testTarget(name: "AgentBuildViewerTests", dependencies: ["AgentBuildViewer", "LeaseActivity"]),
        .testTarget(name: "LeaseActivityTests", dependencies: ["LeaseActivity", "LeaseFixture", agentLeaseCore]),
    ],
    swiftLanguageModes: [.v6]
)
