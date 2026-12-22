import CoreModel
import Foundation
import Testing

@testable import NodeSync

@Suite("TM.18: nhật ký phòng phụ")
struct NodeServiceJournalTests {
    private typealias F = NodeFixtures
    private typealias Kind = NodeJournalEntry.Kind

    private static func snapshot(
        live: Bool = true, online: Bool = true, heard: Date? = nil,
        _ change: (inout NodeStatusSnapshot.Node) -> Void = { _ in }
    ) -> NodeStatusSnapshot {
        var node = NodeStatusSnapshot.Node(online: online, lastHeard: heard)
        change(&node)
        return NodeStatusSnapshot(live: live, nodes: [F.nodeA: node])
    }

    /// Đưa các ảnh chụp theo giây vào sổ.
    private static func run(_ steps: [(TimeInterval, NodeStatusSnapshot)]) -> NodeServiceJournalBook {
        var book = NodeServiceJournalBook()
        for (at, snapshot) in steps {
            book.observe(snapshot, now: F.t0 + at)
        }
        return book
    }

    private static func kinds(_ book: NodeServiceJournalBook) -> [Kind] {
        book.services.flatMap { $0.entries.map(\.kind) }
    }

    @Test("Mất, hiện Trang chờ, nối lại: đúng giờ mất và kéo dài bao lâu")
    func lost() throws {
        let book = Self.run([
            (0, Self.snapshot(heard: F.t0)),
            (50, Self.snapshot(online: false, heard: F.t0 + 35)),
            (51, Self.snapshot(online: false, heard: F.t0 + 35)),
            (
                80,
                Self.snapshot(heard: F.t0 + 80) {
                    $0.holding = true
                    $0.holdingAfter = 30
                }
            ),
            (81, Self.snapshot(heard: F.t0 + 81) { $0.holding = true }),
            (90, Self.snapshot(heard: F.t0 + 90)),
        ])
        let entries = try #require(book.current?.entries)
        #expect(entries.map(\.kind) == [.connected, .lost, .restored, .holdingShown])
        #expect(entries[1].at == F.t0 + 35)
        #expect(entries[2].seconds == 45)
        #expect(entries[3].at == F.t0 + 65)
    }

    @Test("Đường yếu dưới 5 giây chỉ một mục; yếu lại ngay thì là cùng một đợt; dài thì có hai mục")
    func weak() throws {
        let short = Self.run([
            (0, Self.snapshot()), (10, Self.snapshot { $0.weak = true }), (13, Self.snapshot()),
        ])
        #expect(Self.kinds(short) == [.connected, .weak])
        #expect(short.current?.entries.last?.seconds == 3)
        let long = Self.run([
            (0, Self.snapshot()), (10, Self.snapshot { $0.weak = true }), (28, Self.snapshot()),
        ])
        #expect(Self.kinds(long) == [.connected, .weak, .weakEnded])
        #expect(long.current?.entries.last?.seconds == 18)
        let flapping = Self.run([
            (0, Self.snapshot()), (10, Self.snapshot { $0.weak = true }), (28, Self.snapshot()),
            (31, Self.snapshot { $0.weak = true }), (40, Self.snapshot()),
        ])
        #expect(Self.kinds(flapping) == [.connected, .weak, .weakEnded])
        #expect(flapping.current?.entries.last?.seconds == 30)
        let apart = Self.run([
            (0, Self.snapshot()), (10, Self.snapshot { $0.weak = true }), (28, Self.snapshot()),
            (60, Self.snapshot { $0.weak = true }), (90, Self.snapshot()),
        ])
        #expect(Self.kinds(apart).filter { $0 == .weak }.count == 2)
    }

    @Test("Hình, độ trễ phát, tiếng, media: chỉ ghi khi đổi, giá trị đầu là mốc so")
    func changes() {
        let book = Self.run([
            (
                0,
                Self.snapshot {
                    $0.videoHeight = 1080
                    $0.playoutMs = 1000
                }
            ),
            (1, Self.snapshot { $0.videoHeight = 720 }),
            (2, Self.snapshot { $0.playoutMs = 1500 }),
            (3, Self.snapshot { $0.audioMissing = true }),
            (4, Self.snapshot { $0.audioMissing = true }),
            (9, Self.snapshot { $0.missingMedia = 2 }),
            (10, Self.snapshot { $0.missingMedia = 1 }), (11, Self.snapshot()),
        ])
        #expect(
            Self.kinds(book) == [
                .connected, .videoLevel, .playoutChanged, .audioLost, .audioRestored, .mediaMissing, .mediaReady,
            ])
        #expect(book.current?.entries[1].value == "720")
        #expect(book.current?.entries[4].seconds == 6)
    }

    @Test("Một buổi: LIVE tắt 10 phút mới hết; bật lại sớm hơn là cùng buổi; giữ 10 buổi")
    func services() {
        var book = Self.run([
            (0, Self.snapshot(live: false)), (10, Self.snapshot()), (100, Self.snapshot(live: false)),
            (600, Self.snapshot()), (700, Self.snapshot(live: false)), (1190, Self.snapshot(live: false)),
        ])
        #expect(book.services.count == 1)
        #expect(book.current?.startedAt == F.t0 + 10)
        let ended = book.observe(Self.snapshot(live: false), now: F.t0 + 1300)
        #expect(ended)
        #expect(book.current == nil)
        #expect(book.services.first?.endedAt == F.t0 + 600)
        for index in 1...12 {
            let start = F.t0 + Double(index) * 10_000
            book.observe(Self.snapshot(), now: start)
            book.observe(Self.snapshot(live: false), now: start + 700)
        }
        #expect(book.services.count == NodeServiceJournalBook.maxServices)
        #expect(book.services.last?.startedAt == F.t0 + 120_000)
        // Không có phòng phụ thì không mở buổi.
        var empty = NodeServiceJournalBook()
        let opened = empty.observe(NodeStatusSnapshot(live: true), now: F.t0)
        #expect(!opened)
    }

    @Test("Máy chủ mở lại sau khi buổi đã quá 10 phút: buổi mới, buổi cũ hết ở lần LIVE cuối")
    func reopenedLate() {
        var book = Self.run([(0, Self.snapshot()), (30, Self.snapshot())])
        book.observe(Self.snapshot(), now: F.t0 + 4000)
        #expect(book.services.count == 2)
        #expect(book.services.first?.endedAt == F.t0 + 30)
    }

    @Test("Đầy 500 mục: gộp hình lên xuống liền nhau, rồi bỏ cũ nhất")
    func cap() throws {
        var journal = NodeServiceJournal(startedAt: F.t0)
        var previous = NodeStatusSnapshot()
        func step(_ second: Int, _ change: (inout NodeStatusSnapshot.Node) -> Void) {
            let next = Self.snapshot { change(&$0) }
            journal.observe(previous: previous, current: next, now: F.t0 + Double(second))
            previous = next
        }
        for second in 0..<600 {
            step(second) { $0.videoHeight = second.isMultiple(of: 2) ? 1080 : 720 }
        }
        // 599 lần đổi hình liền nhau gộp lại, mục "đã nối" vẫn còn.
        #expect(journal.entries.count <= NodeServiceJournal.maxEntries)
        #expect(journal.entries.first?.kind == .connected)
        for second in 600..<2000 {
            step(second) { $0.audioMissing = second.isMultiple(of: 2) }
        }
        #expect(journal.entries.count == NodeServiceJournal.maxEntries)
        #expect(journal.entries.last?.at == F.t0 + 1999)
        #expect(journal.entries.first?.kind != .connected)
    }

    @Test("Từ NodeStatus: chỉ máy đường xa; tiếng thiếu có ân hạn")
    func fromStatuses() {
        var report = NodeReport(nodeID: F.nodeA, app: F.app)
        report.presenting = NodePresentingReport(video: 540)
        report.holding = true
        let far = NodeStatus(
            nodeID: F.nodeA, health: .online, lastHeard: F.t0, connected: true, missingMediaCount: 3, report: report,
            programAudioMissingSince: F.t0 - 14, link: .far, linkGrade: .weak)
        let lan = NodeStatus(nodeID: F.nodeB, health: .online, connected: true)
        let page = NodeHoldingPage(mediaID: "a", afterSeconds: 20)
        let snapshot = NodeStatusSnapshot(
            live: true, statuses: [far, lan], playouts: [F.nodeA: 1200], holding: [F.nodeA: page], now: F.t0)
        #expect(Array(snapshot.nodes.keys) == [F.nodeA])
        let node = snapshot.nodes[F.nodeA]
        #expect(node?.weak == true && node?.videoHeight == 540 && node?.playoutMs == 1200)
        #expect(node?.audioMissing == false && node?.holding == true && node?.holdingAfter == 20)
        let later = NodeStatusSnapshot(live: true, statuses: [far], now: F.t0 + 1)
        #expect(later.nodes[F.nodeA]?.audioMissing == true)
    }

    @Test("Kiểm tra bị Lỗi vào nhật ký khi buổi đang mở")
    func readiness() {
        let findings = [
            NodeReadinessFinding(check: .fonts, level: .error, detailKey: "missing", values: ["A"]),
            NodeReadinessFinding(check: .link, level: .note, detailKey: "loss"),
        ]
        var book = NodeServiceJournalBook()
        let early = book.note(readiness: findings, node: F.nodeA, now: F.t0)
        #expect(!early)
        book.observe(Self.snapshot(), now: F.t0)
        let noted = book.note(readiness: findings, node: F.nodeA, now: F.t0 + 1)
        #expect(noted)
        #expect(book.current?.entries.last?.value == "fonts")
        #expect(
            book.current?.text(names: [F.nodeA: "Mẫu"], timeZone: .gmt).contains("Kiểm tra báo Lỗi ở dòng Phông chữ")
                == true)
    }

    // MARK: - Văn bản

    /// Bốn nhóm số có chấm, hay chuỗi hex có từ hai dấu hai chấm liền nhau hoặc từ ba nhóm trở lên có chữ a-f.
    private static func hasAddress(_ text: String) throws -> Bool {
        let patterns = [
            #"\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}"#, #"[0-9A-Fa-f]*::[0-9A-Fa-f]*"#,
            #"([0-9A-Fa-f]{1,4}:){3,}[0-9A-Fa-f]{1,4}"#,
        ]
        for pattern in patterns {
            let regex = try NSRegularExpression(pattern: pattern)
            let range = NSRange(text.startIndex..., in: text)
            if regex.firstMatch(in: text, range: range) != nil {
                return true
            }
        }
        return false
    }

    @Test("Văn bản tiếng Việt theo giờ, không có tên thì ghi Máy con")
    func text() throws {
        let book = Self.run([
            (0, Self.snapshot(heard: F.t0)), (20, Self.snapshot(online: false, heard: F.t0 + 5)),
            (125, Self.snapshot(heard: F.t0 + 125)),
        ])
        let journal = try #require(book.current)
        let start = NodeHostText.clockTime(F.t0, timeZone: .gmt)
        let text = journal.text(names: [F.nodeA: "Phòng mẫu"], timeZone: .gmt)
        #expect(
            text.hasPrefix(
                "Nhật ký phòng phụ, buổi nhóm ngày 15/1/2027, từ \(start)\n\(start) Phòng mẫu đã nối, đường xa\n"))
        #expect(text.contains("Mất liên lạc 2 phút\n"))
        #expect(journal.text(names: [:], timeZone: .gmt).contains(" Máy con đã nối"))
        #expect(
            NodeServiceJournal(startedAt: F.t0).text(names: [:], timeZone: .gmt).contains(
                "Đang ghi · 0 lần mất liên lạc"))
    }

    @Test("20 kịch bản hạt giống: văn bản không có địa chỉ mạng, số mục không quá trần, mọi lần mất đều khớp cặp")
    func noAddresses() throws {
        #expect(try Self.hasAddress("a 192.0.2.7 b") && Self.hasAddress("fe80::1") && !Self.hasAddress("10:42:07 A"))
        let names = [
            F.nodeA: "Máy 192.0.2.17:8717 sảnh", F.node(1): "2001:db8::7", F.node(2): "phong-phu (198.51.100.4)",
        ]
        for seed in UInt64(1)...20 {
            var random = SeededGenerator(seed: seed)
            var book = NodeServiceJournalBook()
            for second in 0..<1500 {
                var snapshot = NodeStatusSnapshot(live: Int.random(in: 0..<50, using: &random) != 0)
                for id in names.keys.sorted() {
                    var node = NodeStatusSnapshot.Node(
                        online: Int.random(in: 0..<10, using: &random) != 0, lastHeard: F.t0 + Double(second))
                    node.weak = Bool.random(using: &random)
                    node.videoHeight = [1080, 720, 540, nil].randomElement(using: &random) ?? nil
                    node.playoutMs = Int.random(in: 10...12, using: &random) * 100
                    node.audioMissing = Int.random(in: 0..<5, using: &random) == 0
                    node.holding = Bool.random(using: &random)
                    node.missingMedia = Int.random(in: 0...1, using: &random)
                    snapshot.nodes[id] = node
                }
                book.observe(snapshot, now: F.t0 + Double(second))
            }
            for service in book.services {
                #expect(service.entries.count <= NodeServiceJournal.maxEntries)
                let text = service.text(names: names, timeZone: .gmt)
                #expect(try !Self.hasAddress(text), "hạt giống \(seed)")
                #expect(text.contains("sảnh") && text.contains("phong-phu"))
                for id in names.keys {
                    let kinds = service.entries.filter { $0.node == id && [.lost, .restored].contains($0.kind) }
                    for (first, second) in zip(kinds, kinds.dropFirst()) {
                        #expect(first.kind != second.kind, "hạt giống \(seed)")
                    }
                }
            }
        }
    }

    // MARK: - Lưu

    @Test("Mã hoá vòng kín, ghi tiếp được sau khi đọc lại; tệp hỏng thì bỏ")
    func store() throws {
        let folder = TemporaryDirectory("journal")
        defer { folder.remove() }
        let url = folder.url.appendingPathComponent("con/" + NodeServiceJournalStore.fileName)
        #expect(NodeServiceJournalStore.load(url) == .none)
        let book = Self.run([
            (0, Self.snapshot(heard: F.t0)), (20, Self.snapshot(online: false, heard: F.t0 + 5)),
        ])
        #expect(NodeServiceJournalStore.save(book, to: url))
        guard case .loaded(var read) = NodeServiceJournalStore.load(url) else {
            Issue.record("phải đọc được")
            return
        }
        #expect(read == book)
        read.observe(Self.snapshot(heard: F.t0 + 60), now: F.t0 + 60)
        #expect(Self.kinds(read) == [.connected, .lost, .restored])
        #expect(folder.allFiles() == ["con/" + NodeServiceJournalStore.fileName])

        try Data("{hỏng".utf8).write(to: url)
        #expect(NodeServiceJournalStore.load(url) == .broken)
        let odd = #"{"services":[7,{"startedAt":0,"entries":[{"kind":"la"},{"at":1,"node":"x"}]}]}"#
        try Data(odd.utf8).write(to: url)
        guard case .loaded(let lenient) = NodeServiceJournalStore.load(url) else {
            Issue.record("phải đọc được phần còn tốt")
            return
        }
        #expect(lenient.services.count == 1)
        #expect(lenient.services.first?.entries.isEmpty == true)
        // Không ghi được (thư mục cha là một tệp): trả false, không ném.
        #expect(!NodeServiceJournalStore.save(book, to: url.appendingPathComponent("x.json")))
    }

    // MARK: - Mô phỏng

    @Test("Kịch bản buổi nhóm phòng phụ hai giờ cho đúng tệp mẫu, giữ bất biến")
    func golden() async throws {
        func fixture(_ name: String) throws -> String {
            try String(
                contentsOf: NodeSimulationTests.fixtures.appendingPathComponent(name), encoding: .utf8)
        }
        let steps = try NodeScript.parse(try fixture("kich-ban-buoi-nhom-phong-phu.jsonl")).get()
        let result = await NodeSimulation(steps: steps).run()
        #expect(result.lines.joined(separator: "\n") + "\n" == (try fixture("kich-ban-buoi-nhom-phong-phu.txt")))
        #expect(result.violations.isEmpty)
        #expect(result.checkedSettled)
        #expect(result.lines.filter { $0.contains("hiện Trang chờ trang-cho") }.count == 2)
        for seed in UInt64(1)...2 {
            let other = await NodeSimulation(steps: steps, seed: seed).run()
            #expect(other.violations.isEmpty, "hạt giống \(seed): \(other.violations)")
        }
    }
}
