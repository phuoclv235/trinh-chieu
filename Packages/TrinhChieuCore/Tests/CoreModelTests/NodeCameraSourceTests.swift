import Foundation
import Testing

@testable import CoreModel

@Suite("TM.12: camera máy con trong danh sách Nguồn vào")
struct NodeCameraSourceTests {
    static let nodeCamera = InputSource(
        id: InputSourceID("camera-node-0000000a-3f9a1c2b7d4e5f60"), name: "Camera cuối phòng",
        kind: .nodeCamera(NodeCameraRef(nodeID: "0000000A-0000-0000-0000-00000000000A", key: "3f9a1c2b7d4e5f60")),
        keepWarm: false)

    static let oldJSON = """
        {"mainCamera":"camera-x","sources":[{"crop":[0,0,1,1],"frameRate":30,\
        "id":"camera-x","keepWarm":true,"kind":{"camera":{"modelID":"","name":"","uniqueID":"u"},"type":"camera"},\
        "mirrored":false,"name":"Máy quay","showsCursor":false},{"crop":[0,0,1,1],\
        "frameRate":30,"id":"capture-1","kind":{"bundleID":"com.example.app","type":"application"},"name":"App",\
        "showsCursor":false}]}
        """

    static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }

    @Test("Cài đặt cũ (không có nodeCamera) đọc như cũ và ghi lại không đổi byte")
    func oldSettingsUnchanged() throws {
        let list = try JSONDecoder().decode(InputSourceList.self, from: Data(Self.oldJSON.utf8))
        #expect(list.sources.count == 2)
        #expect(list.cameras.map(\.id) == [InputSourceID("camera-x")])
        let written = String(decoding: try Self.encoder().encode(list), as: UTF8.self)
        #expect(written == Self.oldJSON)
    }

    @Test("Camera máy con: là camera, khứ hồi JSON type nodeCamera, làm được Camera chính")
    func roundTrip() throws {
        let source = Self.nodeCamera
        #expect(source.kind.isCamera && source.kind.isNodeCamera && source.id.isCamera)
        #expect(!InputSource.Kind.camera(CameraIdentity(uniqueID: "u", modelID: "", name: "")).isNodeCamera)
        let list = InputSourceList(sources: [source], mainCameraID: source.id)
        let data = try Self.encoder().encode(list)
        let text = String(decoding: data, as: UTF8.self)
        #expect(text.contains("\"type\":\"nodeCamera\""))
        #expect(text.contains("\"nodeCamera\":{\"key\":\"3f9a1c2b7d4e5f60\""))
        let decoded = try JSONDecoder().decode(InputSourceList.self, from: data)
        #expect(decoded == list)
        #expect(decoded.resolved(.mainCamera) == source.id)
        #expect(decoded.inputRef(for: .mainCamera)?.id == source.id)
        #expect(decoded.cameras.map(\.id) == [source.id])
        #expect(decoded.keepWarmCameras.isEmpty)
    }

    @Test("Camera máy con hỏng (thiếu key, ký tự lạ) bị bỏ riêng, nguồn khác vẫn đọc")
    func lossy() throws {
        let json = """
            {"sources":[{"id":"camera-node-a","kind":{"type":"nodeCamera","nodeCamera":{"nodeID":"x"}}},
            {"id":"camera-node-b","kind":{"type":"nodeCamera","nodeCamera":{"nodeID":"x","key":"a/b"}}},
            {"id":"camera-node-c","kind":{"type":"nodeCamera","nodeCamera":{"nodeID":"","key":"ab"}}},
            {"id":"camera-node-d","kind":{"type":"nodeCamera","nodeCamera":{"nodeID":"x","key":"ab"}}}]}
            """
        let list = try JSONDecoder().decode(InputSourceList.self, from: Data(json.utf8))
        #expect(list.sources.map(\.id) == [InputSourceID("camera-node-d")])
        #expect(NodeCameraRef.isClean("abc-123") && !NodeCameraRef.isClean("a b") && !NodeCameraRef.isClean(""))
        #expect(!NodeCameraRef.isClean(String(repeating: "a", count: 65)))
    }
}
