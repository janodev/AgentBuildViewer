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
        .package(url: "git@github.com:janodev/agentlease.git", revision: "69e5e8672b7f1cf467ec059766414a91a3c3bbf1"),
    ],
    targets: [
        .target(name: "LeaseActivity", dependencies: [agentLeaseCore]),
        .executableTarget(name: "AgentBuildViewer", dependencies: ["LeaseActivity", agentLeaseCore]),
        // Takes real leases in a separate process, so tests observe what the viewer observes.
        .executableTarget(name: "LeaseFixture", dependencies: [agentLeaseCore], path: "Tests/LeaseFixture"),
        .testTarget(name: "AgentBuildViewerTests", dependencies: ["AgentBuildViewer", "LeaseActivity", "LeaseFixture", agentLeaseCore]),
        .testTarget(name: "LeaseActivityTests", dependencies: ["LeaseActivity", "LeaseFixture", agentLeaseCore]),
    ],
    swiftLanguageModes: [.v6]
)
