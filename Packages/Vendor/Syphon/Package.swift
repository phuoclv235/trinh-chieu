// swift-tools-version: 6.0
import PackageDescription

// Phần máy chủ Metal của Syphon-Framework (BSD-3, xem License.txt và README.md), chép bằng
// `scripts/cap-nhat-syphon.sh`. Ứng dụng chỉ thấy lớp bọc `TCSyphonPublisherShim` (bắt ngoại lệ Objective-C).
let package = Package(
    name: "Syphon",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "Syphon", targets: ["Syphon"])
    ],
    targets: [
        .target(
            name: "Syphon",
            cSettings: [
                // `#import <Syphon/…>` trong mã gốc trỏ về thư mục `Syphon/` cạnh đây.
                .headerSearchPath(".")
            ],
            linkerSettings: [
                .linkedFramework("Cocoa"),
                .linkedFramework("Metal"),
                .linkedFramework("IOSurface"),
            ]
        ),
        .testTarget(name: "SyphonTests", dependencies: ["Syphon"], swiftSettings: [.swiftLanguageMode(.v6)]),
    ]
)
