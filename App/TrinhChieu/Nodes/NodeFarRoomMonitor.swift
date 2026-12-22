import CoreModel
import Foundation
import NodeSync
import os

/// Giám sát phòng phụ ở máy chủ (TM.18 PR 2): nuôi và lưu nhật ký buổi nhóm, giữ số liệu cho Kiểm tra trước buổi nhóm và kết
/// quả "Thử phòng phụ" gần nhất. ``NodeBridge`` gọi mỗi giây. Chưa có máy con đường xa nào thì không đọc, không ghi, không làm
/// gì. Đọc, ghi tệp ở hàng đợi nền; tệp hỏng hay đĩa đầy chỉ để lại một dòng nhật ký hệ thống.
@MainActor final class NodeFarRoomMonitor {
    /// Phần của máy chủ trong bảng kiểm tra.
    struct Host {
        var masterVersion: String
        var settings: NodeHostSettings
        var audioStatus: NodeProgramAudioHostStatus
        var manifestCount: Int
        var programCount: Int
    }

    private enum Store {
        case idle
        case loading
        case ready
    }

    /// Lưu cả khi không có gì mới, để mở lại máy chủ giữa buổi còn biết buổi chưa hết.
    private static let saveInterval: TimeInterval = 60
    nonisolated private static let queue = DispatchQueue(label: "app.trinhchieu.node.journal", qos: .utility)

    /// `~/Library/Application Support/TrinhChieu/nhat-ky-phong-phu.json`.
    nonisolated static var journalURL: URL {
        let base =
            FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("TrinhChieu", isDirectory: true)
            .appendingPathComponent(NodeServiceJournalStore.fileName)
    }

    private var store = Store.idle
    private var book = NodeServiceJournalBook()
    private var lastSave = Date.distantPast
    private var reportedSaveFailure = false
    private var nodes: [PairedNode] = []
    private var statuses: [NodeID: NodeStatus] = [:]
    private var playouts: [NodeID: NodePlayout] = [:]
    private var onlineSince: [NodeID: Date] = [:]
    private var probeResults: [NodeID: NodeFarRoomProbe.Result] = [:]
    private var probedAt = Date.distantPast
    private let logger = Logger(.node, "FarRoom")

    /// Còn máy con đường xa để theo dõi.
    var isActive: Bool { !nodes.isEmpty }

    static func isOnline(_ status: NodeStatus?) -> Bool {
        guard let status else { return false }
        return status.connected && status.health != .offline
    }

    /// Một nhịp. `far`: tình trạng các máy con đường xa; `nodes`: chính các máy đó trong danh sách đã ghép.
    func update(
        far: [NodeStatus], nodes next: [PairedNode], playouts nextPlayouts: [NodeID: NodePlayout],
        holding: NodeHoldingPage, live: Bool, now: Date
    ) {
        nodes = next
        playouts = nextPlayouts
        statuses = Dictionary(far.map { ($0.nodeID, $0) }, uniquingKeysWith: { first, _ in first })
        for status in far {
            if Self.isOnline(status) {
                if onlineSince[status.nodeID] == nil { onlineSince[status.nodeID] = now }
            } else {
                onlineSince[status.nodeID] = nil
            }
        }
        switch store {
        case .idle:
            if !far.isEmpty { loadJournal() }
        case .loading:
            break
        case .ready:
            let snapshot = NodeStatusSnapshot(
                live: live, statuses: far, playouts: nextPlayouts.mapValues(\.delayMs), holding: holding, now: now)
            let changed = book.observe(snapshot, now: now)
            let due = book.current != nil && now.timeIntervalSince(lastSave) >= Self.saveInterval
            if changed || due { saveJournal(now: now) }
        }
    }

    // MARK: - Kiểm tra trước buổi nhóm

    func finishProbe(_ results: [NodeID: NodeFarRoomProbe.Result], now: Date) {
        probeResults = results
        probedAt = now
    }

    /// Các dòng của từng phòng phụ theo bảng 2.1; Lỗi ghi vào nhật ký khi đang trong buổi nhóm.
    func readiness(_ host: Host, now: Date) -> [(name: String, findings: [NodeReadinessFinding])] {
        var rows: [(name: String, findings: [NodeReadinessFinding])] = []
        var noted = false
        for node in nodes {
            guard let status = statuses[node.id] else { continue }
            let findings = NodeRemoteReadiness.findings(input(node, status: status, host: host, now: now))
            if book.note(readiness: findings, node: node.id, now: now) { noted = true }
            rows.append((name: node.name, findings: findings))
        }
        if noted, store == .ready { saveJournal(now: now) }
        return rows
    }

    private func input(_ node: PairedNode, status: NodeStatus, host: Host, now: Date) -> NodeRemoteReadinessInput {
        var input = NodeRemoteReadinessInput(
            status: status, masterVersion: host.masterVersion, assigned: node.assignment,
            manifestCount: host.manifestCount, programCount: host.programCount)
        input.connectedFor = onlineSince[node.id].map { now.timeIntervalSince($0) } ?? 0
        input.programAudioOn = host.settings.programAudioOn
        input.audioSource = host.settings.audioSourceByNode[node.id] ?? host.settings.audioSource
        input.hostAudioDevicePresent = host.audioStatus != .noDevice
        input.playout = playouts[node.id] ?? .immediate
        input.playoutManual =
            NodeHostSettings.playoutTestDelayMs != nil || host.settings.playoutByNode[node.id]?.mode == .manual
        if now.timeIntervalSince(probedAt) < NodeFarRoomProbe.resultLifetime, let result = probeResults[node.id] {
            input.probeLostContact = result.lostContact
            input.hostLevelSilent = result.hostSilent
        }
        return input
    }

    // MARK: - Nhật ký

    private func loadJournal() {
        store = .loading
        Task { [weak self] in
            let result = await Self.read()
            self?.journalLoaded(result)
        }
    }

    private func journalLoaded(_ result: NodeServiceJournalStore.LoadResult) {
        guard store == .loading else { return }
        store = .ready
        switch result {
        case .loaded(let saved):
            book = saved
        case .none:
            break
        case .broken:
            logger.notice("Nhật ký phòng phụ hỏng: bỏ, bắt đầu sổ mới")
        }
    }

    private func saveJournal(now: Date) {
        lastSave = now
        let snapshot = book
        Task { [weak self] in
            let saved = await Self.write(snapshot)
            self?.journalSaved(saved)
        }
    }

    private func journalSaved(_ saved: Bool) {
        if saved {
            reportedSaveFailure = false
        } else if !reportedSaveFailure {
            // Một dòng cho mỗi đợt lỗi, không lặp mỗi phút.
            reportedSaveFailure = true
            logger.notice("Không lưu được nhật ký phòng phụ; buổi nhóm không bị ảnh hưởng")
        }
    }

    /// Thoát ứng dụng: lưu lần cuối khi đang trong buổi.
    func flush() async {
        guard store == .ready, book.current != nil else { return }
        journalSaved(await Self.write(book))
    }

    nonisolated private static func read() async -> NodeServiceJournalStore.LoadResult {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: NodeServiceJournalStore.load(journalURL)) }
        }
    }

    nonisolated private static func write(_ book: NodeServiceJournalBook) async -> Bool {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: NodeServiceJournalStore.save(book, to: journalURL)) }
        }
    }
}
