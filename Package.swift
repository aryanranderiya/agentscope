// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "agentscope",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "agentscope-sampler", targets: ["agentscope-sampler"]),
        .executable(name: "agentscope", targets: ["agentscope"]),
        .executable(name: "AgentScope", targets: ["AgentScopeApp"]),
    ],
    targets: [
        .target(name: "SamplerCore"),
        .executableTarget(name: "agentscope-sampler", dependencies: ["SamplerCore"]),
        .target(name: "Engine", dependencies: ["SamplerCore"]),
        .executableTarget(name: "agentscope", dependencies: ["Engine"]),
        .executableTarget(name: "AgentScopeApp", dependencies: ["Engine"]),
    ],
    swiftLanguageModes: [.v5]
)
