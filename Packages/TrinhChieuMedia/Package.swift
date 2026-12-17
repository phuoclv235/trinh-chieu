// swift-tools-version: 6.0
import PackageDescription

let commonSettings: [SwiftSetting] = [
    .swiftLanguageMode(.v6),
    .enableUpcomingFeature("ExistentialAny"),
]

let coreModel: Target.Dependency = .product(name: "CoreModel", package: "TrinhChieuCore")
let liveCaption: Target.Dependency = .product(name: "LiveCaption", package: "TrinhChieuCore")
// Bộ tệp hỏng chuẩn (TR.6), chỉ cho test.
let corruptCorpus: Target.Dependency = .product(name: "CorruptCorpus", package: "TrinhChieuCore")

let package = Package(
    name: "TrinhChieuMedia",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "RenderEngine", targets: ["RenderEngine"]),
        .library(name: "MediaImport", targets: ["MediaImport"]),
        .library(name: "Recording", targets: ["Recording"]),
        .executable(name: "ProbeApp", targets: ["ProbeApp"]),
        .executable(name: "SpeechProbe", targets: ["SpeechProbe"]),
    ],
    dependencies: [
        .package(path: "../TrinhChieuCore")
    ],
    targets: [
        .target(
            name: "RenderEngine",
            dependencies: [coreModel],
            resources: [.process("Shaders")],
            swiftSettings: commonSettings
        ),
        .testTarget(
            name: "RenderEngineTests",
            dependencies: ["RenderEngine", corruptCorpus],
            exclude: ["Fixtures"],
            swiftSettings: commonSettings
        ),
        .target(name: "MediaImport", dependencies: [coreModel], swiftSettings: commonSettings),
        // Ghi hình một đầu ra kèm tiếng (TG.1 PR 2).
        .target(name: "Recording", dependencies: [coreModel], swiftSettings: commonSettings),
        .testTarget(name: "RecordingTests", dependencies: ["Recording"], swiftSettings: commonSettings),
        .testTarget(
            name: "MediaImportTests", dependencies: ["MediaImport", corruptCorpus], swiftSettings: commonSettings
        ),
        // Bản thử Metal (T0.4): `swift run -c release ProbeApp --help`.
        .executableTarget(name: "ProbeApp", dependencies: ["RenderEngine"], swiftSettings: commonSettings),
        // Công cụ đo phiên dịch (TP.0): `swift run -c release SpeechProbe --help`. Không đi vào ứng dụng.
        .target(name: "SpeechProbeKit", dependencies: [liveCaption], swiftSettings: commonSettings),
        .testTarget(
            name: "SpeechProbeKitTests", dependencies: ["SpeechProbeKit", liveCaption], swiftSettings: commonSettings
        ),
        .executableTarget(
            name: "SpeechProbe", dependencies: ["SpeechProbeKit", liveCaption], swiftSettings: commonSettings
        ),
    ]
)
