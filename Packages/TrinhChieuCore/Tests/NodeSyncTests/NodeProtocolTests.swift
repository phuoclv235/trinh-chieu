import CoreModel
import Foundation
import LocalWeb
import Testing

@testable import NodeSync

@Suite("TM.1: kiểu giao thức máy con")
struct NodeProtocolTests {
    private func roundTrip<T: Codable & Equatable>(_ value: T) throws -> T {
        let line = try #require(NodeCoding.encodeLine(value))
        #expect(!line.contains("\n"))
        return try #require(NodeCoding.decode(T.self, from: line))
    }

    @Test("Phiên bản giao thức chỉ nhận đúng bản hiện tại")
    func version() {
        #expect(NodeProtocolVersion.isCompatible(NodeProtocolVersion.current))
        #expect(!NodeProtocolVersion.isCompatible(NodeProtocolVersion.current + 1))
        #expect(NodeEventName.resync == SSEMessage.resyncEvent)
        #expect(Set(NodeEventName.all).count == 10)
    }

    @Test("Mã hoá rồi giải mã lại bằng nhau cho mọi kiểu")
    func roundTrips() throws {
        let node = NodeID(UUID(uuidString: "11111111-2222-3333-4444-555555555555")!)
        #expect(try roundTrip(node) == node)
        let nodeLine = try #require(NodeCoding.encodeLine([node]))
        #expect(nodeLine == "[\"11111111-2222-3333-4444-555555555555\"]")

        let display = NodeDisplay(id: "D-1", name: "Màn sảnh", pixelSize: .fullHD, refreshRate: 60)
        #expect(try roundTrip(display) == display)
        let app = NodeAppInfo(version: "0.9.16", build: "123")
        #expect(try roundTrip(app) == app)

        let assignment = NodeAssignment(displays: ["D-1": .program, "D-2": .stage])
        #expect(try roundTrip(assignment) == assignment)
        #expect(assignment.targets == [.program, .stage])

        let hello = NodeHello(
            masterID: NodeFixtures.epochB, masterName: "Mac mini", epoch: NodeFixtures.epochA,
            now: Date(timeIntervalSince1970: 1_800_000_000.250)
        )
        #expect(try roundTrip(hello) == hello)

        let scene = NodeFixtures.scene(
            7, [NodeFixtures.imageLayer("abc"), NodeFixtures.textLayer("Hội Thánh"), NodeFixtures.videoLayer("vid")])
        let envelope = NodeSceneEnvelope(
            epoch: NodeFixtures.epochA, target: .stage, scene: scene,
            sentAt: Date(timeIntervalSince1970: 1_800_000_000),
            applyAt: Date(timeIntervalSince1970: 1_800_000_000.05)
        )
        #expect(try roundTrip(envelope) == envelope)

        let report = NodeReport(
            nodeID: node, app: app, epoch: NodeFixtures.epochA, applied: [.program: 12, .stage: 3],
            missingMedia: ["m1"], missingFonts: ["Inter"], unsupportedInputs: [.zoomWindow], incompatibleScenes: 2,
            displays: [display], clock: NodeClockReport(offset: 3, roundTrip: 0.002, uncertainty: 0.001, samples: 8),
            health: NodeHealthReport(framesPerSecond: 60, droppedFrames: 1)
        )
        #expect(try roundTrip(report) == report)
    }

    @Test("Ngày giữ tới mili giây và ghi bằng số")
    func dates() throws {
        let date = Date(timeIntervalSince1970: 1_800_000_000.123)
        let hello = NodeHello(masterID: NodeFixtures.epochA, masterName: "A", epoch: NodeFixtures.epochB, now: date)
        let line = try #require(NodeCoding.encodeLine(hello))
        #expect(line.contains("\"now\":18000000001"))
        let back = try #require(NodeCoding.decode(NodeHello.self, from: line))
        #expect(abs(back.now.timeIntervalSince1970 - date.timeIntervalSince1970) < 0.000_5)
    }

    @Test("Vai lạ chỉ bỏ mục đó; thiếu khoá displays thì cả tin hỏng")
    func lenientAssignment() throws {
        let json = #"{"displays":{"A":"program","B":"hologram","C":42,"D":"stage"}}"#
        let assignment = try #require(NodeCoding.decode(NodeAssignment.self, from: json))
        #expect(assignment.displays == ["A": .program, "D": .stage])
        #expect(NodeCoding.decode(NodeAssignment.self, from: "{}") == nil)
        #expect(NodeCoding.decode(NodeAssignment.self, from: "không phải JSON") == nil)
    }

    @Test("applyAt nil không ghi ra JSON; header đọc được khi cảnh hỏng")
    func envelopeShape() throws {
        let envelope = NodeSceneEnvelope(
            epoch: NodeFixtures.epochA, target: .broadcast, scene: NodeFixtures.scene(1, []),
            sentAt: Date(timeIntervalSince1970: 1_800_000_000)
        )
        let line = try #require(NodeCoding.encodeLine(envelope))
        #expect(!line.contains("applyAt"))
        let broken = line.replacingOccurrences(of: "\"revision\":1", with: "\"revision\":\"x\"")
        #expect(NodeCoding.decode(NodeSceneEnvelope.self, from: broken) == nil)
        let header = try #require(NodeCoding.decode(NodeSceneHeader.self, from: broken))
        #expect(header == NodeSceneHeader(epoch: NodeFixtures.epochA, target: .broadcast))
    }

    @Test("Báo cáo: applied là đối tượng khoá chuỗi, mảng có trần 200")
    func reportShape() throws {
        let node = NodeID(NodeFixtures.epochA)
        let many = (0..<250).map { MediaID("m\($0)") }
        let report = NodeReport(
            nodeID: node, app: NodeAppInfo(version: "1", build: "1"), applied: [.program: 5], missingMedia: many)
        #expect(report.missingMedia.count == NodeReport.maxEntries)
        #expect(report.truncated)
        let line = try #require(NodeCoding.encodeLine(report))
        #expect(line.contains("\"applied\":{\"program\":5}"))
        #expect(line.contains("\"truncated\":true"))

        let small = NodeReport(nodeID: node, app: NodeAppInfo(version: "1", build: "1"))
        #expect(!small.truncated)

        // Máy con gửi quá trần hay Đầu ra đích lạ: máy chủ cắt và bỏ.
        let ids = (0..<300).map { "\"m\($0)\"" }.joined(separator: ",")
        let json =
            #"{"nodeID":"AAAAAAAA-0000-0000-0000-000000000001","app":{"version":"1","build":"1","proto":1},"#
            + #""applied":{"program":3,"hologram":9},"missingMedia":["# + ids + "]}"
        let decoded = try #require(NodeCoding.decode(NodeReport.self, from: json))
        #expect(decoded.applied == [.program: 3])
        #expect(decoded.missingMedia.count == NodeReport.maxEntries)
        #expect(decoded.truncated)
    }

    @Test("Số không hữu hạn trong báo cáo không làm hỏng mã hoá")
    func nonFinite() throws {
        let clock = NodeClockReport(offset: .nan, roundTrip: .infinity, uncertainty: -.infinity, samples: -1)
        #expect(clock == NodeClockReport(offset: 0, roundTrip: 0, uncertainty: 0, samples: 0))
        let health = NodeHealthReport(framesPerSecond: .nan, droppedFrames: -3)
        #expect(NodeCoding.encodeLine(health) != nil)
        let display = NodeDisplay(id: "x", name: "x", pixelSize: .fullHD, refreshRate: .infinity)
        #expect(display.refreshRate == nil)
    }
}
