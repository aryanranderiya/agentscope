// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "agentscope",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "agentscope-sampler", targets: ["agentscope-sampler"]),
        .executable(name: "agentscope-dump", targets: ["agentscope-dump"]),
        .executable(name: "AgentScope", targets: ["AgentScopeApp"]),
    ],
    targets: [
        .target(name: "SamplerCore"),
        .executableTarget(name: "agentscope-sampler", dependencies: ["SamplerCore"]),
        .target(name: "Engine", dependencies: ["SamplerCore"]),
        .executableTarget(name: "agentscope-dump", dependencies: ["Engine"]),
        .executableTarget(name: "AgentScopeApp", dependencies: ["Engine", "ProcessList"]),
        .target(name: "ProcessList", dependencies: ["Engine"]),
        .testTarget(name: "AgentScopeAppTests", dependencies: ["AgentScopeApp", "ProcessList", "Engine"]),
        .testTarget(name: "ProcessListTests", dependencies: ["ProcessList", "Engine"]),
    ],
    swiftLanguageModes: [.v5]
)
