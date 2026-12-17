import CoreModel
import Foundation
import LocalWeb
import Testing

@testable import NodeSync

private typealias F = NodeFixtures

@Suite("TM.3: trả tệp media và vòng kín máy chủ, máy con", .serialized)
struct NodeMediaLoopTests {
    private let item = F.item("a1b2c3", bytes: 1_000, etag: "1000-5")

    @Test("Ngoài danh sách 404; If-None-Match 304; Range 206, 416; If-Range lệch 200")
    func responsePlan() throws {
        let missing = NodeMediaResponse.plan(item: nil, rangeHeader: nil, ifRange: nil, ifNoneMatch: nil)
        #expect(missing.status == 404)
        #expect(String(decoding: missing.body, as: UTF8.self) == #"{"error":"not-in-manifest"}"#)
        #expect(missing.length == 0)

        let whole = NodeMediaResponse.plan(item: item, rangeHeader: nil, ifRange: nil, ifNoneMatch: nil)
        #expect(whole.status == 200)
        #expect(whole.offset == 0 && whole.length == 1_000)
        #expect(whole.headers["ETag"] == "\"1000-5\"")
        #expect(whole.headers["Accept-Ranges"] == "bytes")
        #expect(whole.headers["Content-Length"] == "1000")
        print(
            "TM3-HEAD 200 "
                + whole.headers.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }
                .joined(separator: "; "))

        for header in ["\"1000-5\"", "W/\"1000-5\"", "\"x\", \"1000-5\"", "*"] {
            let cached = NodeMediaResponse.plan(item: item, rangeHeader: "bytes=0-", ifRange: nil, ifNoneMatch: header)
            #expect(cached.status == 304, "\(header)")
            #expect(cached.length == 0)
            #expect(cached.headers["ETag"] == "\"1000-5\"")
        }

        let part = NodeMediaResponse.plan(
            item: item, rangeHeader: "bytes=400-", ifRange: "\"1000-5\"", ifNoneMatch: "\"x\"")
        #expect(part.status == 206)
        #expect(part.offset == 400 && part.length == 600)
        #expect(part.headers["Content-Range"] == "bytes 400-999/1000")
        #expect(part.headers["Content-Length"] == "600")
        print("TM3-HEAD 206 " + (part.headers["Content-Range"] ?? ""))

        let stale = NodeMediaResponse.plan(
            item: item, rangeHeader: "bytes=400-", ifRange: "\"999-1\"", ifNoneMatch: nil)
        #expect(stale.status == 200)
        #expect(stale.offset == 0 && stale.length == 1_000)

        let outside = NodeMediaResponse.plan(item: item, rangeHeader: "bytes=1000-", ifRange: nil, ifNoneMatch: nil)
        #expect(outside.status == 416)
        #expect(outside.headers["Content-Range"] == "bytes */1000")
        #expect(outside.length == 0)
    }

    @Test("Hub: setManifest phát manifest khi version đổi; GET /node/manifest đọc thẳng từ hub; mô tả media đủ")
    func hubAndRouter() async throws {
        let clock = FakeNodeClock()
        let random = FakeNodeRandom()
        let uuids = FakeUUIDs()
        let registry = NodeRegistry(
            masterID: F.masterID, masterName: "Máy chủ", randomBytes: { random.bytes($0) }, makeUUID: { uuids.next() })
        let hub = NodeHub(masterID: F.masterID, masterName: "Máy chủ", epoch: F.epochA, clock: { clock.now })
        let router = NodeRouter(registry: registry, hub: hub, clock: { clock.now })
        let peer = NodePeer(address: "192.168.1.50", isLocal: true)
        let pairBody =
            NodeCoding.encodeLine(
                NodePairBody(nodeID: F.nodeA, name: "Máy sảnh", code: "123456", app: F.app)) ?? ""
        let sent = await router.respond(
            to: HTTPRequest(method: "POST", path: "/node/pair", body: Array(pairBody.utf8)), from: peer, now: F.t0)
        #expect(sent.status == 202)
        let pending = try #require(await registry.pendingRequests(now: F.t0).first)
        _ = await registry.approve(requestID: pending.requestID, typedCode: "123456", now: F.t0)
        let polled = await router.respond(
            to: HTTPRequest(method: "GET", path: "/node/pair/" + pending.requestID.uuidString), from: peer, now: F.t0)
        let token = try #require(
            NodeCoding.decode(NodePairApproved.self, from: String(decoding: polled.body, as: UTF8.self))
        ).token
        func get(_ path: String, _ headers: [String: String] = [:]) async -> NodeResponse {
            var all = headers
            all["authorization"] = "Bearer " + token
            return await router.respond(to: HTTPRequest(method: "GET", path: path, headers: all), from: peer, now: F.t0)
        }

        #expect(await get("/node/manifest").status == 404)
        let stream = try #require(
            await hub.subscribe(
                nodeID: F.nodeA, assignment: NodeAssignment(), lastEventID: nil, resumeEpoch: nil, now: F.t0))
        _ = await hub.takePending(stream)

        let manifest = MediaManifest(version: 4, items: [item], fonts: ["BeVietnamPro-Bold"])
        await hub.setManifest(manifest)
        let events = await hub.takePending(stream)
        #expect(events.map(\.event) == [NodeEventName.manifest])
        #expect(events.first?.data == #"{"version":4}"#)
        // Cùng version: không phát lại.
        await hub.setManifest(manifest)
        #expect(await hub.takePending(stream).isEmpty)

        let fetched = await get("/node/manifest")
        #expect(fetched.status == 200)
        let decoded = NodeCoding.decode(MediaManifest.self, from: String(decoding: fetched.body, as: UTF8.self))
        #expect(decoded == manifest)
        #expect(await hub.manifestItem("a1b2c3") == item)
        #expect(await hub.manifestItem("khác") == nil)

        // Nối mới khi đã có danh sách: nhận kèm sự kiện manifest.
        let second = try #require(
            await hub.subscribe(
                nodeID: F.nodeA, assignment: NodeAssignment(), lastEventID: nil, resumeEpoch: nil, now: F.t0))
        #expect(await hub.takePending(second).map(\.event).last == NodeEventName.manifest)

        let media = await get(
            "/node/media/a1b2c3", ["range": "bytes=5-", "if-range": "\"1000-5\"", "if-none-match": "\"x\""])
        let expected = NodeResponse.media(
            nodeID: F.nodeA,
            request: NodeMediaRequest(id: "a1b2c3", range: "bytes=5-", ifRange: "\"1000-5\"", ifNoneMatch: "\"x\""))
        #expect(media == expected)
        guard case .media(_, let request) = media else {
            return
        }
        let reply = NodeMediaResponse.plan(request, manifest: await hub.currentManifest)
        #expect(reply.status == 206)
        #expect(NodeMediaResponse.plan(NodeMediaRequest(id: "khác"), manifest: manifest).status == 404)
    }

    @Test("Báo cáo: trường media tuỳ chọn; tin cũ thiếu trường vẫn đọc; NodeStatus dùng missingCount")
    func report() async throws {
        let media = NodeMediaReport(manifestVersion: 4, bytesRemaining: 1_048_576, missingCount: 3, overBudgetCount: 1)
        let full = NodeReport(nodeID: F.nodeA, app: F.app, missingMedia: ["a"], media: media)
        let line = try #require(NodeCoding.encodeLine(full))
        print("TM3-JSON report " + line)
        #expect(
            line.contains(
                #""media":{"bytesRemaining":1048576,"manifestVersion":4,"missingCount":3,"overBudgetCount":1}"#))
        #expect(NodeCoding.decode(NodeReport.self, from: line) == full)

        let old = try #require(
            NodeCoding.encodeLine(NodeReport(nodeID: F.nodeA, app: F.app, missingMedia: ["a", "b"])))
        #expect(!old.contains("\"media\""))
        #expect(NodeCoding.decode(NodeReport.self, from: old)?.media == nil)
        let broken = old.replacingOccurrences(of: "\"missingFonts\"", with: "\"media\":{\"x\":1},\"missingFonts\"")
        #expect(NodeCoding.decode(NodeReport.self, from: broken)?.media == nil)

        let hub = NodeHub(masterID: F.masterID, masterName: "Máy chủ", epoch: F.epochA)
        await hub.record(report: full, now: F.t0)
        let status = await hub.status(of: F.nodeA, now: F.t0)
        #expect(status.missingMediaCount == 3)
        #expect(status.media == media)
        #expect(status.warnings.contains(.missingMedia(F.nodeA, count: 3)))
        await hub.record(report: NodeReport(nodeID: F.nodeA, app: F.app, missingMedia: ["a", "b"]), now: F.t0)
        #expect(await hub.status(of: F.nodeA, now: F.t0).missingMediaCount == 2)

        let gate = NodeSceneGate(assignedTargets: [.program])
        let built = gate.makeReport(nodeID: F.nodeA, app: F.app, displays: [], media: media)
        #expect(built.media == media)
    }

    @Test("Vòng kín: dựng danh sách, lập kế hoạch, tải từng khối (đứt một lần, nối tiếp), cổng cảnh nhận cảnh thật")
    func closedLoop() async throws {
        let dir = TemporaryDirectory()
        defer { dir.remove() }
        // Máy chủ: ba tệp.
        let files: [MediaID: Data] = [
            "nen": F.payload(5_000, seed: 1), "clip": F.payload(12_345, seed: 2), "logo": F.payload(700, seed: 3),
        ]
        let modified = Date(timeIntervalSince1970: 1_799_999_000)
        let realScene = F.scene(7, [F.imageLayer("nen"), F.videoLayer("clip"), F.textLayer("Hội Thánh")])
        let built = MediaManifestBuilder.build(
            onAir: MediaManifestBuilder.mediaIDs(in: realScene), next: [], rest: ["logo", "không-có"],
            facts: { id in
                files[id].map { MediaFileFacts(fileExtension: "bin", byteCount: $0.count, modifiedAt: modified) }
            })
        #expect(built.unresolvedCount == 1)
        let manifest = try #require(
            NodeCoding.decode(MediaManifest.self, from: NodeCoding.encodeLine(built.manifest) ?? ""))

        // Máy con: cảnh tới trước media.
        let store = NodeMediaStore(root: dir.cache, now: F.t0)
        var gate = NodeSceneGate(assignedTargets: [.program])
        let available = await store.availableIDs
        guard case .apply(let first) = gate.receive(F.json(realScene), hasMedia: { available.contains($0) }) else {
            Issue.record("cảnh đầu không được áp")
            return
        }
        #expect(first.pendingMedia == [MediaID("nen"), MediaID("clip")])

        var dropped = false
        var presented: [NodePresentedScene] = []
        var rounds = 0
        while rounds < 5 {
            rounds += 1
            let plan = MediaSyncPlanner.plan(
                manifest: manifest, cache: await store.snapshot(), urgent: gate.missingMedia,
                blocked: await store.blocked(in: manifest))
            await store.discardPartials(plan.discardPartials)
            await store.remove(plan.evictions)
            if plan.downloads.isEmpty {
                break
            }
            if rounds == 1 {
                // Media cảnh đang vẽ còn thiếu (urgent) tải trước.
                #expect(Set(plan.downloads.prefix(2).map(\.id)) == [MediaID("nen"), MediaID("clip")])
            }
            for download in plan.downloads {
                let offset = try #require(await store.beginDownload(download))
                let range = offset > 0 ? "bytes=\(offset)-" : nil
                let reply = NodeMediaResponse.plan(
                    item: manifest.item(download.id), rangeHeader: range,
                    ifRange: offset > 0 ? NodeMediaResponse.quoted(download.etag) : nil, ifNoneMatch: nil)
                #expect(reply.status == (offset > 0 ? 206 : 200))
                let source = try #require(files[download.id])
                let body = source.subdata(in: reply.offset..<(reply.offset + reply.length))
                var sentBytes = 0
                var cut = false
                for start in stride(from: 0, to: body.count, by: 1_024) {
                    // Đứt mạng giữa chừng tệp clip, một lần.
                    if !dropped, download.id == "clip", sentBytes >= 4_000 {
                        dropped = true
                        cut = true
                        break
                    }
                    let chunk = body.subdata(in: start..<min(start + 1_024, body.count))
                    guard case .written = await store.append(chunk, to: download.id) else {
                        Issue.record("ghi hỏng")
                        return
                    }
                    sentBytes += chunk.count
                }
                if cut {
                    #expect(await store.finish(download.id, now: F.t0) == .incomplete(bytesOnDisk: sentBytes))
                    #expect(await store.url(for: download.id) == nil)
                    continue
                }
                #expect(await store.finish(download.id, now: F.t0) == .finished)
                let have = await store.availableIDs
                presented += gate.mediaArrived(download.id, hasMedia: { have.contains($0) })
            }
        }
        #expect(dropped)
        #expect(rounds == 3)
        for (id, data) in files {
            let url = try #require(await store.url(for: id))
            #expect(try Data(contentsOf: url) == data)
        }
        let last = try #require(presented.last)
        #expect(last.isComplete)
        #expect(last.scene == realScene)
        #expect(gate.missingMedia.isEmpty)
        let final = MediaSyncPlanner.plan(manifest: manifest, cache: await store.snapshot())
        #expect(final.missingCount == 0)
        #expect(final.bytesRemaining == 0)
    }
}
