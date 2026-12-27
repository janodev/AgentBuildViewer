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
        .package(url: "git@github.com:janodev/agentlease.git", revision: "949baafc1ad3cc5fbfc70e7891fc9d1cde488f99"),
    ],
    targets: [
        .target(name: "LeaseActivity", dependencies: [agentLeaseCore]),
        .executableTarget(name: "AgentBuildViewer", dependencies: ["LeaseActivity"]),
        // Takes real leases in a separate process, so tests observe what the viewer observes.
        .executableTarget(name: "LeaseFixture", dependencies: [agentLeaseCore], path: "Tests/LeaseFixture"),
        .testTarget(name: "AgentBuildViewerTests", dependencies: ["AgentBuildViewer", "LeaseActivity", agentLeaseCore]),
        .testTarget(name: "LeaseActivityTests", dependencies: ["LeaseActivity", "LeaseFixture", agentLeaseCore]),
    ],
    swiftLanguageModes: [.v6]
)
