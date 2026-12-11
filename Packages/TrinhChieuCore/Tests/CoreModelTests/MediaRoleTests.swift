import Foundation
import Testing

@testable import CoreModel

@Suite("Ngăn media (T1.23): định dạng tệp và ngăn gợi ý")
struct MediaRoleTests {
    static let created = Date(timeIntervalSince1970: 1_764_151_200)

    static func media(
        _ kind: MediaKind, duration: Double? = 20, hasAudio: Bool? = nil, role: MediaRole? = nil
    ) -> MediaAssetInfo {
        MediaAssetInfo(
            id: "abcdef012345", kind: kind, originalName: "Tep", fileExtension: kind == .image ? "png" : "mp4",
            duration: duration, importedAt: created, hasAudio: hasAudio, role: role)
    }

    @Test("Ngăn gợi ý theo loại, tiếng, thời lượng, kênh trong suốt")
    func suggested() {
        #expect(MediaRole.suggested(kind: .image, duration: nil, hasAudio: nil, hasAlpha: nil) == .background)
        #expect(MediaRole.suggested(kind: .image, duration: nil, hasAudio: nil, hasAlpha: false) == .background)
        #expect(MediaRole.suggested(kind: .image, duration: nil, hasAudio: nil, hasAlpha: true) == .overlay)
        #expect(MediaRole.suggested(kind: .video, duration: 20, hasAudio: nil, hasAlpha: nil) == .background)
        #expect(MediaRole.suggested(kind: .video, duration: 90, hasAudio: false, hasAlpha: nil) == .background)
        #expect(MediaRole.suggested(kind: .video, duration: 90.5, hasAudio: false, hasAlpha: nil) == .clip)
        #expect(MediaRole.suggested(kind: .video, duration: 10, hasAudio: true, hasAlpha: nil) == .clip)
        #expect(MediaRole.suggested(kind: .video, duration: nil, hasAudio: nil, hasAlpha: nil) == .background)
        #expect(MediaRole.suggested(kind: .video, duration: .infinity, hasAudio: nil, hasAlpha: nil) == .background)
        #expect(MediaRole.suggested(kind: .audio, duration: 200, hasAudio: true, hasAlpha: nil) == nil)
    }

    @Test("Ngăn có hiệu lực: xếp tay thắng gợi ý; âm thanh luôn không có ngăn")
    func effective() {
        #expect(Self.media(.video, hasAudio: true).effectiveRole(hasAlpha: nil) == .clip)
        #expect(Self.media(.video, hasAudio: true, role: .background).effectiveRole(hasAlpha: nil) == .background)
        #expect(Self.media(.image, role: .clip).effectiveRole(hasAlpha: true) == .clip)
        #expect(Self.media(.audio, role: .overlay).effectiveRole(hasAlpha: nil) == nil)
        #expect(MediaRole.clip.layer == .clip)
        #expect(MediaRole.background.layer == .background)
        #expect(MediaRole.overlay.layer == .overlay)
    }

    @Test("Khứ hồi giữ ngăn; JSON ghi khoá role")
    func roundTrip() throws {
        for role in MediaRole.allCases {
            let info = Self.media(.video, role: role)
            let data = try DocumentCoding.encode(info)
            let decoded = try DocumentCoding.decode(MediaAssetInfo.self, from: data)
            #expect(decoded == info)
            let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            #expect(object?["role"] as? String == role.rawValue)
            #expect(try DocumentCoding.encode(decoded) == data)
        }
    }

    @Test("Tệp cũ không có role: đọc ra nil, ghi lại không thêm khoá")
    func oldFileUnchanged() throws {
        let json = #"""
            {"schemaVersion":1,"id":"abcdef012345","kind":"video","originalName":"Nen.mp4","fileExtension":"mp4",
             "duration":20,"tags":[],"importedAt":"2025-11-26T10:00:00Z","origin":{"kind":"copied"}}
            """#
        let info = try DocumentCoding.decode(MediaAssetInfo.self, from: Data(json.utf8))
        #expect(info.role == nil)
        #expect(info.effectiveRole(hasAlpha: nil) == .background)
        #expect(!String(decoding: try DocumentCoding.encode(info), as: UTF8.self).contains("role"))
    }

    @Test("Giá trị lạ (bản mới hơn ghi) hoặc sai kiểu: role là nil, tệp vẫn đọc")
    func tolerant() throws {
        for value in [#""stage""#, "3", #"{"x":1}"#] {
            let json = #"""
                {"schemaVersion":1,"id":"abcdef012345","kind":"image","originalName":"A.png","fileExtension":"png",
                 "tags":[],"importedAt":"2025-11-26T10:00:00Z","origin":{"kind":"copied"},"role":\#(value)}
                """#
            let info = try DocumentCoding.decode(MediaAssetInfo.self, from: Data(json.utf8))
            #expect(info.role == nil)
        }
    }
}
