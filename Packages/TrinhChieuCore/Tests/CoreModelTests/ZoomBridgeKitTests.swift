import Foundation
import Testing

@testable import CoreModel

// TZ.16: cài Cầu nối Zoom ngay trong ứng dụng. Quy tắc tên, đọc bản phát hành GitHub, đánh giá gói trên máy.

private let version = "012bcebeedfb"

private func release(_ assets: String) -> Data {
    Data(#"{"tag_name":"kit-012bcebeedfb","assets":[\#(assets)]}"#.utf8)
}

@Suite("Gói Cầu nối Zoom")
struct ZoomBridgeKitTests {
    @Test("Tên thẻ và tên tệp theo phiên bản")
    func naming() {
        #expect(ZoomBridgeKit.releaseTag(version: version) == "kit-012bcebeedfb")
        #expect(ZoomBridgeKit.assetName(version: version) == "ZoomBridgeKit-012bcebeedfb.zip")
        #expect(ZoomBridgeKit.isValidVersion(version))
        #expect(!ZoomBridgeKit.isValidVersion("012BCEBEEDFB"))
        #expect(!ZoomBridgeKit.isValidVersion("012bce"))
        #expect(!ZoomBridgeKit.isValidVersion("../../etc/pa"))
    }

    @Test("Kho phải đúng dạng chủ/tên")
    func repository() {
        #expect(
            ZoomBridgeKit.normalizedRepository(" phuoclv235/trinh-chieu-zoom-kit ") == "phuoclv235/trinh-chieu-zoom-kit"
        )
        #expect(ZoomBridgeKit.normalizedRepository("a/b/c") == nil)
        #expect(ZoomBridgeKit.normalizedRepository("a/..") == nil)
        #expect(ZoomBridgeKit.normalizedRepository("a b/c") == nil)
        #expect(ZoomBridgeKit.normalizedRepository("/c") == nil)
    }

    @Test("Đánh giá gói trên máy")
    func status() {
        #expect(ZoomBridgeKitStatus.evaluate(.missing, expected: version) == .missing)
        #expect(ZoomBridgeKitStatus.evaluate(.installed(version: nil), expected: version) == .legacy)
        #expect(ZoomBridgeKitStatus.evaluate(.installed(version: version), expected: version) == .current)
        #expect(
            ZoomBridgeKitStatus.evaluate(.installed(version: "aaaaaaaaaaaa"), expected: version)
                == .outdated(found: "aaaaaaaaaaaa"))
        #expect(ZoomBridgeKitStatus.missing.blocksBridge)
        #expect(ZoomBridgeKitStatus.outdated(found: "x").blocksBridge)
        #expect(!ZoomBridgeKitStatus.legacy.blocksBridge)
        #expect(!ZoomBridgeKitStatus.current.blocksBridge)
    }

    @Test("Tìm tệp gói và tổng SHA-256 trong bản phát hành")
    func findAsset() throws {
        let hex = String(repeating: "ab", count: 32)
        let data = release(
            #"""
            {"url":"https://api.github.com/repos/o/r/releases/assets/1","name":"ghi-chu.txt","size":3},
            {"url":"https://api.github.com/repos/o/r/releases/assets/2","name":"ZoomBridgeKit-012bcebeedfb.zip",
             "size":251000000,"digest":"sha256:\#(hex.uppercased())"}
            """#)
        let asset = try ZoomBridgeKitAsset.find(inRelease: data, version: version)
        #expect(asset.apiURL.absoluteString == "https://api.github.com/repos/o/r/releases/assets/2")
        #expect(asset.size == 251_000_000)
        #expect(asset.sha256 == hex)
    }

    @Test("Bản phát hành không có digest thì bỏ qua tổng kiểm, vẫn tìm được tệp")
    func assetWithoutDigest() throws {
        let data = release(
            #"{"url":"https://api.github.com/repos/o/r/releases/assets/2","name":"ZoomBridgeKit-012bcebeedfb.zip","digest":"md5:x"}"#
        )
        let asset = try ZoomBridgeKitAsset.find(inRelease: data, version: version)
        #expect(asset.sha256 == nil)
        #expect(asset.size == 0)
    }

    @Test("L24: đường dẫn tệp gói không phải https của api.github.com thì không nhận")
    func assetURLMustBeGitHub() {
        for url in ["http://api.github.com/repos/o/r/releases/assets/2", "https://evil.example/kit.zip"] {
            let data = release(#"{"url":"\#(url)","name":"ZoomBridgeKit-012bcebeedfb.zip"}"#)
            #expect(throws: ZoomBridgeKitFailure.badResponse) {
                try ZoomBridgeKitAsset.find(inRelease: data, version: version)
            }
        }
    }

    @Test("Thiếu tệp gói, JSON hỏng: báo lỗi rõ, không sập")
    func brokenRelease() {
        #expect(throws: ZoomBridgeKitFailure.notPublished("kit-012bcebeedfb")) {
            try ZoomBridgeKitAsset.find(inRelease: release(""), version: version)
        }
        for junk in ["", "{", "null", #"{"assets":7}"#, "\u{0}\u{1}rác"] {
            #expect(throws: ZoomBridgeKitFailure.badResponse) {
                try ZoomBridgeKitAsset.find(inRelease: Data(junk.utf8), version: version)
            }
        }
    }

    @Test("Mã HTTP đổi thành lỗi")
    func httpMapping() {
        #expect(ZoomBridgeKitFailure.forHTTPStatus(200, tag: "kit-x") == nil)
        #expect(ZoomBridgeKitFailure.forHTTPStatus(401, tag: "kit-x") == .unauthorized)
        #expect(ZoomBridgeKitFailure.forHTTPStatus(403, tag: "kit-x") == .unauthorized)
        #expect(ZoomBridgeKitFailure.forHTTPStatus(404, tag: "kit-x") == .notPublished("kit-x"))
        #expect(ZoomBridgeKitFailure.forHTTPStatus(502, tag: "kit-x") == .http(502))
    }

    @Test("Lời báo tiếng Việt, số GB dùng dấu phẩy")
    func messages() {
        let space = ZoomBridgeKitFailure.notEnoughSpace(neededBytes: 2_000_000_000, availableBytes: 1_250_000_000)
        #expect(space.message.contains("1,3 GB") || space.message.contains("1,2 GB"))
        #expect(space.message.contains("2,0 GB"))
        #expect(ZoomBridgeKitFailure.versionMismatch(found: nil, expected: version).message.contains("không ghi"))
        #expect(ZoomFailure.bridgeOutdated.message.contains("Cập nhật Cầu nối Zoom"))
    }
}
