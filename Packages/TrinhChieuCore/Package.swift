// swift-tools-version: 6.0
import PackageDescription

let commonSettings: [SwiftSetting] = [
    .swiftLanguageMode(.v6),
    .enableUpcomingFeature("ExistentialAny"),
]

let package = Package(
    name: "TrinhChieuCore",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "VietText", targets: ["VietText"]),
        .library(name: "CoreModel", targets: ["CoreModel"]),
        .library(name: "Scripture", targets: ["Scripture"]),
        .library(name: "LibraryIndex", targets: ["LibraryIndex"]),
        .library(name: "LibraryStore", targets: ["LibraryStore"]),
        .library(name: "SemanticSearch", targets: ["SemanticSearch"]),
        .library(name: "Importers", targets: ["Importers"]),
        .library(name: "LiveCaption", targets: ["LiveCaption"]),
        .library(name: "LocalWeb", targets: ["LocalWeb"]),
        .library(name: "CaptionWeb", targets: ["CaptionWeb"]),
        .library(name: "ControlWeb", targets: ["ControlWeb"]),
        .library(name: "AudienceWeb", targets: ["AudienceWeb"]),
        .library(name: "ControlLink", targets: ["ControlLink"]),
        .library(name: "NodeSync", targets: ["NodeSync"]),
        .executable(name: "remote-replay", targets: ["RemoteReplay"]),
        .executable(name: "node-replay", targets: ["NodeReplay"]),
        .library(name: "SettingsTransfer", targets: ["SettingsTransfer"]),
        .executable(name: "caption-replay", targets: ["CaptionReplay"]),
        // Bộ tệp hỏng chuẩn (TR.6): chỉ dùng trong test, gói TrinhChieuMedia cũng dùng.
        .library(name: "CorruptCorpus", targets: ["CorruptCorpus"]),
        .executable(name: "translate-probe", targets: ["TranslateProbe"]),
        .library(name: "ComposeAssistant", targets: ["ComposeAssistant"]),
        .executable(name: "compose-draft", targets: ["ComposeDraft"]),
        .library(name: "CurtainKit", targets: ["CurtainKit"]),
        .library(name: "Lighting", targets: ["Lighting"]),
        .library(name: "LightingIO", targets: ["LightingIO"]),
        .executable(name: "dmx-probe", targets: ["DMXProbe"]),
        .executable(name: "visca-sim", targets: ["ViscaSim"]),
        .library(name: "AgentLink", targets: ["AgentLink"]),
        .library(name: "AgentLibrary", targets: ["AgentLibrary"]),
        .executable(name: "trinhchieu-mcp", targets: ["AgentRelay"]),
    ],
    dependencies: [
        // Thư viện ngoài đã duyệt (docs/kien-truc.md mục 6).
        .package(url: "https://github.com/groue/GRDB.swift", from: "7.12.0"),
        // Gói mang đi (LibraryStore), sau này đọc PPTX.
        .package(url: "https://github.com/weichsel/ZIPFoundation", from: "0.9.20"),
    ],
    targets: [
        // Màn chắn (TR.3): giao thức, chính sách mở lại, nhịp chụp, ngăn. Chỉ Foundation, không phụ thuộc target nào,
        // để tiến trình phụ TrinhChieuCurtain không kéo theo CoreModel.
        .target(name: "CurtainKit", dependencies: ["CCurtainShm"], swiftSettings: commonSettings),
        // Ba hàm C bọc `shm_open` (hàm nhận số đối số thay đổi, Swift không gọi thẳng được), TR.3 PR 2.
        .target(name: "CCurtainShm", exclude: ["CLAUDE.md"]),
        .testTarget(
            name: "CurtainKitTests", dependencies: ["CurtainKit", "CorruptCorpus"], swiftSettings: commonSettings),
        // Điều khiển đèn (mảng TL, `plans/den/`): mô hình đèn, Giàn đèn, định dạng tệp. Chỉ Foundation, không phụ thuộc
        // CoreModel: ShowController gọi đèn qua giao thức hẹp, lỗi của đèn không chạm đường hình.
        .target(name: "Lighting", swiftSettings: commonSettings),
        .testTarget(
            name: "LightingTests", dependencies: ["Lighting", "CorruptCorpus"], exclude: ["Fixtures"],
            swiftSettings: commonSettings
        ),
        // Đường xuất DMX (TL.0, TL.2): mã hoá gói sACN, Art-Net, khung ENTTEC Pro; UDP và cổng nối tiếp bằng POSIX.
        .target(name: "LightingIO", dependencies: ["Lighting"], swiftSettings: commonSettings),
        .testTarget(
            name: "LightingIOTests", dependencies: ["LightingIO", "Lighting", "CorruptCorpus"],
            swiftSettings: commonSettings
        ),
        // Thử tay đường xuất từ dòng lệnh (TL.0): `swift run --package-path Packages/TrinhChieuCore dmx-probe`.
        .executableTarget(name: "DMXProbe", dependencies: ["LightingIO", "Lighting"], swiftSettings: commonSettings),
        // Camera PTZ giả (TV.4): nghe VISCA qua UDP hay TCP, trả lời theo kiểu hãng; thử tay khi chưa có camera.
        .executableTarget(name: "ViscaSim", dependencies: ["ControlLink", "CoreModel"], swiftSettings: commonSettings),
        // Xuất, nhập cấu hình mã hoá bằng mật khẩu (TC.1): chỉ dùng Foundation; mã hoá thật dùng CryptoKit và
        // CommonCrypto của macOS, Linux chỉ chạy phần định dạng và xem trước.
        .target(name: "SettingsTransfer", swiftSettings: commonSettings),
        .testTarget(
            name: "SettingsTransferTests", dependencies: ["SettingsTransfer", "CorruptCorpus"],
            swiftSettings: commonSettings
        ),
        // Bộ tệp hỏng chuẩn (TR.6 PR 1): sinh biến thể có hạt giống, không phụ thuộc target nào khác.
        .target(name: "CorruptCorpus", swiftSettings: commonSettings),
        .testTarget(name: "CorruptCorpusTests", dependencies: ["CorruptCorpus"], swiftSettings: commonSettings),
        .target(name: "VietText", swiftSettings: commonSettings),
        .testTarget(name: "VietTextTests", dependencies: ["VietText"], swiftSettings: commonSettings),
        .target(name: "CoreModel", dependencies: ["VietText"], swiftSettings: commonSettings),
        .testTarget(
            name: "CoreModelTests", dependencies: ["CoreModel", "CorruptCorpus"], exclude: ["Fixtures"],
            swiftSettings: commonSettings
        ),
        .target(
            name: "Scripture",
            dependencies: ["CoreModel", "VietText", .product(name: "GRDB", package: "GRDB.swift")],
            resources: [.process("Resources")],
            swiftSettings: commonSettings
        ),
        .testTarget(name: "ScriptureTests", dependencies: ["Scripture", "CoreModel"], swiftSettings: commonSettings),
        .target(
            name: "LibraryIndex",
            dependencies: ["Scripture", "VietText", .product(name: "GRDB", package: "GRDB.swift")],
            resources: [.process("Resources")],
            swiftSettings: commonSettings
        ),
        .testTarget(name: "LibraryIndexTests", dependencies: ["LibraryIndex"], swiftSettings: commonSettings),
        // Tìm theo nghĩa (TA.5 PR 2): giao thức bộ nhúng, bộ nhúng băm tất định, kho vectơ trong `.cache/embeddings/`,
        // trộn thứ hạng. Target lá, chỉ `VietText`; bộ nhúng thật cắm vào ở ứng dụng.
        .target(name: "SemanticSearch", dependencies: ["VietText"], swiftSettings: commonSettings),
        .testTarget(
            name: "SemanticSearchTests", dependencies: ["SemanticSearch", "CorruptCorpus"],
            swiftSettings: commonSettings
        ),
        .target(
            name: "LibraryStore",
            dependencies: [
                "CoreModel", "Scripture", "LibraryIndex", "VietText", "SemanticSearch",
                .product(name: "ZIPFoundation", package: "ZIPFoundation"),
            ],
            resources: [.copy("Resources/default-themes")],
            swiftSettings: commonSettings
        ),
        .testTarget(
            name: "LibraryStoreTests",
            // NodeSync chỉ cho test vòng kín Máy dự phòng (TM.11 PR 2); target nguồn LibraryStore không phụ thuộc NodeSync.
            dependencies: [
                "LibraryStore", "Scripture", "ZIPFoundation", "CorruptCorpus", "SemanticSearch", "NodeSync",
            ],
            exclude: ["Fixtures"], swiftSettings: commonSettings
        ),
        .target(
            name: "Importers",
            dependencies: [
                "CoreModel", "Scripture", "VietText",
                // Đọc PPTX (TN.1).
                .product(name: "ZIPFoundation", package: "ZIPFoundation"),
            ],
            swiftSettings: commonSettings
        ),
        .testTarget(
            name: "ImportersTests",
            dependencies: ["Importers", "CoreModel", "Scripture", "VietText", "CorruptCorpus", "ZIPFoundation"],
            resources: [.copy("Fixtures")], swiftSettings: commonSettings
        ),
        // Phiên dịch trực tiếp (TP.1): phần thuần, không thu tiếng. Đường mạng ra ngoài duy nhất: ClaudeTranslator
        // gọi api.anthropic.com qua URLSession (TP.3b).
        .target(
            name: "LiveCaption",
            dependencies: ["CoreModel", "Scripture", "VietText"],
            resources: [.process("Resources")],
            swiftSettings: commonSettings
        ),
        // Công cụ phát lại bản chép lời qua CaptionSession (TP.3a), chạy trên Linux.
        .executableTarget(
            name: "CaptionReplay", dependencies: ["LiveCaption", "Scripture", "CaptionWeb", "CoreModel", "VietText"],
            swiftSettings: commonSettings
        ),
        // Thử tay bộ dịch Claude với khoá thật (TP.3b); không chạy trong CI.
        .executableTarget(name: "TranslateProbe", dependencies: ["LiveCaption"], swiftSettings: commonSettings),
        // Máy chủ web nội bộ, phần không đụng mạng (giai đoạn 5, X1): bộ đọc HTTP, hằng số tầng mạng, luồng SSE chung.
        // Trang phụ đề (TP.7) và remote web dùng chung. Target lá, chỉ Foundation.
        .target(name: "LocalWeb", swiftSettings: commonSettings),
        .testTarget(name: "LocalWebTests", dependencies: ["LocalWeb"], swiftSettings: commonSettings),
        // Remote web, phần không đụng mạng (giai đoạn 5, X2): ghép thiết bị, quyền, lọc máy gọi, chống bấm đúp; trang ở
        // `Resources/remote` (X4).
        .target(
            name: "ControlWeb",
            dependencies: ["CoreModel", "LocalWeb"],
            resources: [.copy("Resources/remote")],
            swiftSettings: commonSettings
        ),
        .testTarget(
            name: "ControlWebTests", dependencies: ["ControlWeb", "CoreModel"], exclude: ["Fixtures"],
            swiftSettings: commonSettings
        ),
        // Kết nối Claude (TY.1): máy chủ MCP không qua mạng, phần thuần (giao thức, phiên, công cụ, quyền, hạn mức).
        // Target lá, chỉ Foundation. Tầng ổ cắm Unix ở ứng dụng (PR 2).
        .target(name: "AgentLink", swiftSettings: commonSettings),
        .testTarget(name: "AgentLinkTests", dependencies: ["AgentLink"], swiftSettings: commonSettings),
        // Cầu stdio ↔ ổ cắm Unix `trinhchieu-mcp` (TY.1 mục 4.12), đóng gói vào `Contents/Helpers` (PR 2).
        .executableTarget(name: "AgentRelay", dependencies: ["AgentLink"], swiftSettings: commonSettings),
        // Công cụ Kết nối Claude chạy trên thư viện (TY.1 PR 2): đọc, soạn chương trình, tạo bài, đọc Kinh Thánh.
        .target(
            name: "AgentLibrary",
            dependencies: [
                "AgentLink", "CoreModel", "LibraryStore", "LibraryIndex", "Scripture", "ComposeAssistant", "Importers",
            ],
            swiftSettings: commonSettings
        ),
        .testTarget(
            name: "AgentLibraryTests", dependencies: ["AgentLibrary", "AgentLink", "LibraryStore", "CoreModel"],
            swiftSettings: commonSettings
        ),
        // Nút MIDI, OSC vào, sự kiện và lệnh ra thiết bị (N11): phần thuần. Tầng CoreMIDI, mạng ở ứng dụng.
        .target(name: "ControlLink", dependencies: ["CoreModel", "VietText"], swiftSettings: commonSettings),
        .testTarget(
            name: "ControlLinkTests", dependencies: ["ControlLink", "CoreModel", "CorruptCorpus"],
            swiftSettings: commonSettings
        ),
        // Phát lại kịch bản lệnh qua bảng đường remote, in luồng SSE (giai đoạn 5, X2); `scripts/check.sh` so tệp mẫu.
        .executableTarget(
            name: "RemoteReplay", dependencies: ["ControlWeb", "CoreModel", "LocalWeb"], swiftSettings: commonSettings
        ),
        // Máy con trình chiếu đồng bộ, phần không đụng mạng (giai đoạn 2b, TM.1): giao thức, ước lượng đồng hồ, cổng nhận
        // cảnh, nhịp nối lại. Chỉ Foundation; không dùng ControlWeb.
        .target(name: "NodeSync", dependencies: ["CoreModel", "LocalWeb"], swiftSettings: commonSettings),
        .testTarget(
            name: "NodeSyncTests", dependencies: ["NodeSync", "CoreModel", "LocalWeb", "CorruptCorpus"],
            exclude: ["Fixtures"], swiftSettings: commonSettings
        ),
        // Chạy kịch bản máy chủ và máy con trong bộ nhớ (TM.4, `NodeSimulation`); `scripts/check.sh` so tệp mẫu.
        .executableTarget(name: "NodeReplay", dependencies: ["NodeSync"], swiftSettings: commonSettings),
        // Trang phụ đề trên điện thoại (TP.7): hub phát SSE, bảng đường, trang. Không đụng mạng.
        .target(
            name: "CaptionWeb",
            dependencies: ["LiveCaption", "CoreModel", "LocalWeb"],
            resources: [.copy("Resources/phone")],
            swiftSettings: commonSettings
        ),
        .testTarget(
            name: "CaptionWebTests", dependencies: ["CaptionWeb", "LiveCaption"], exclude: ["Fixtures"],
            swiftSettings: commonSettings
        ),
        // Trang hội chúng (TI.1): trạng thái công khai của trang đang chiếu, luồng SSE dưới `/live/`, trang ở
        // `Resources/audience`. Phần không đụng mạng; tầng nối ở ứng dụng (PR 3).
        .target(
            name: "AudienceWeb",
            dependencies: ["CoreModel", "LocalWeb"],
            resources: [.copy("Resources/audience")],
            swiftSettings: commonSettings
        ),
        .testTarget(
            name: "AudienceWebTests", dependencies: ["AudienceWeb", "CoreModel", "LocalWeb"],
            swiftSettings: commonSettings
        ),
        // Trợ lý soạn (TA.2): chia trang lời bài hát, dựng chương trình từ văn bản dán. Target lá, thuần: không gọi mạng
        // (PR 1 đến PR 3), không phụ thuộc LibraryStore (thư viện chỉ đổi khi bạn bấm Áp dụng ở ứng dụng). Dùng
        // LiveCaption cho `ScriptureBounds` (PR 4 sẽ dùng thêm `HTTPTransport`).
        .target(
            name: "ComposeAssistant",
            dependencies: ["CoreModel", "VietText", "Scripture", "Importers", "LiveCaption"],
            swiftSettings: commonSettings
        ),
        // Chạy trợ lý soạn trên tệp văn bản (TA.2 mục 4.6), chạy trên Linux.
        .executableTarget(
            name: "ComposeDraft", dependencies: ["ComposeAssistant", "Importers", "LiveCaption"],
            swiftSettings: commonSettings
        ),
        .testTarget(
            name: "ComposeAssistantTests",
            dependencies: [
                "ComposeAssistant", "Importers", "CoreModel", "Scripture", "LiveCaption", "VietText", "CorruptCorpus",
            ],
            resources: [.copy("Fixtures")], swiftSettings: commonSettings
        ),
        .testTarget(
            name: "LiveCaptionTests",
            dependencies: ["LiveCaption", "CoreModel", "Scripture", "VietText", "CorruptCorpus"],
            resources: [.copy("Fixtures")], swiftSettings: commonSettings
        ),
    ]
)
