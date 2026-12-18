import CoreModel
import Foundation
import Metal
import NodeSync
import RenderEngine
import os

/// Nhận camera máy con gửi về (TM.12 mục 3.5, máy chủ). Bọc ``NodeUplinkIntake`` (lõi: chỉ nhận nguồn đang được yêu
/// cầu từ đúng máy con, tối đa 2 kết nối, `409`, `503`); mỗi nguồn một làn giải nén tuần tự trên hàng đợi riêng bằng
/// ``NodeInputDecoder`` (phần cứng, chung với TM.9), khung ra ``NodeInputFrameSource`` đăng ký vào `InputFrameHub`
/// của máy chủ dưới đúng mã nguồn: lõi dựng hình, tách nền, chỉnh hình, Camera chính dùng như camera cắm máy chủ.
///
/// Kết nối đóng (máy con đi, im 10 giây, dữ liệu hỏng): khung cuối vẫn giữ trong hub, nối lại là chạy tiếp. Chỉ
/// ``forget(_:)`` (nguồn thôi được cần) mới gỡ nguồn khỏi hub. Làn chậm thì bỏ khung tới khung khoá kế tiếp (xin máy
/// con gửi khung khoá), không dồn việc. Dữ liệu máy con không tin được: mọi lỗi chỉ hỏng nguồn đó. Không chạm luồng
/// chính, không chạm vòng dựng hình.
final class NodeUplinkReceiver: NodeUplinkServing, @unchecked Sendable {
    /// Số khung tối đa chờ giải nén ở một làn; quá thì bỏ tới khung khoá.
    static let maxPending = 6

    private let intake: NodeUplinkIntake
    private weak var hub: InputFrameHub?
    private let device: (any MTLDevice)?
    private let lock = NSLock()
    private var sessions: [InputSourceID: NodeUplinkSession] = [:]
    private var lanes: [InputSourceID: Lane] = [:]
    private let logger = Logger(.node, "UplinkReceiver")

    /// Một nguồn: hàng đợi giải nén, bộ giải nén (tạo lười), nguồn khung trong hub.
    private final class Lane: @unchecked Sendable {
        let source: NodeInputFrameSource
        let queue: DispatchQueue
        /// Chỉ đọc ghi trên `queue`.
        var decoder: NodeInputDecoder?
        /// Dưới khoá của bộ nhận.
        var pending = 0
        var skipping = false

        init(id: InputSourceID) {
            source = NodeInputFrameSource(id: id)
            queue = DispatchQueue(label: "app.trinhchieu.node.uplink.decode", qos: .userInitiated)
        }
    }

    init(hub: InputFrameHub) {
        self.hub = hub
        device = MTLCreateSystemDefaultDevice()
        let forward = DeliverForward()
        intake = NodeUplinkIntake(
            clock: { ProcessInfo.processInfo.systemUptime },
            deliver: { source, action in forward.target?.deliver(source, action) })
        forward.target = self
    }

    // MARK: - NodeUplinkServing

    func open(_ source: InputSourceID, from nodeID: NodeID) async -> NodeUplinkOpenResult {
        let result = await intake.open(source, from: nodeID)
        if case .accept(let session) = result {
            lock.withLock { sessions[source] = session }
            logger.notice("Nhận camera máy con \(source.rawValue, privacy: .public)")
        }
        return result
    }

    // MARK: - Điều khiển (từ NodeBridge)

    /// Nguồn đang được yêu cầu và máy con gửi từng nguồn (``NodeUplinkPlan/owners``).
    func setRequested(_ owners: [InputSourceID: NodeID]) {
        intake.setRequested(owners)
    }

    /// Nguồn đang có kết nối mở.
    func activeSources() -> Set<InputSourceID> {
        intake.activeSources()
    }

    /// Nguồn có khung trong 10 giây vừa qua.
    func receiving(_ id: InputSourceID) -> Bool {
        let lane = lock.withLock { lanes[id] }
        return lane?.source.hasRecentFrame(now: ProcessInfo.processInfo.systemUptime) ?? false
    }

    /// Nguồn đã từng có khung (đang giữ khung cuối trong hub).
    func hasFrame(_ id: InputSourceID) -> Bool {
        let lane = lock.withLock { lanes[id] }
        return lane?.source.latestFrame() != nil
    }

    /// Nguồn thôi được cần: gỡ khung cuối khỏi hub, bỏ bộ giải nén.
    func forget(_ ids: Set<InputSourceID>) {
        let removed: [Lane] = lock.withLock {
            ids.compactMap { id in
                sessions[id] = nil
                return lanes.removeValue(forKey: id)
            }
        }
        for lane in removed {
            if let hub, hub.source(lane.source.id) === lane.source {
                hub.remove(lane.source.id)
            }
            lane.queue.async {
                lane.decoder?.reset()
                lane.decoder = nil
            }
        }
    }

    /// Tắt máy con: đóng mọi kết nối, gỡ mọi nguồn.
    func closeAll() {
        intake.closeAll()
        let ids = lock.withLock { Set(lanes.keys) }
        forget(ids)
    }

    // MARK: - Việc của phiên (luồng bất kỳ, không chờ)

    private func deliver(_ id: InputSourceID, _ action: NodeUplinkReceiverState.Action) {
        switch action {
        case .configure(let config):
            let lane = lane(for: id)
            lane.queue.async { [weak self] in
                guard let self, let decoder = self.decoder(for: lane) else { return }
                if !decoder.configure(config) {
                    self.logger.warning("Cấu hình hình camera máy con \(id.rawValue, privacy: .public) hỏng")
                    self.session(id)?.decoded(ok: false)
                }
            }
        case .frame(let record):
            let lane = lane(for: id)
            // 0: nhận; 1: bỏ (đang chờ khung khoá); 2: vừa bắt đầu bỏ vì làn chậm.
            let verdict: Int = lock.withLock {
                if lane.skipping {
                    guard record.isKeyFrame else { return 1 }
                    lane.skipping = false
                }
                guard lane.pending < Self.maxPending else {
                    lane.skipping = true
                    return 2
                }
                lane.pending += 1
                return 0
            }
            guard verdict == 0 else {
                // Vừa bắt đầu bỏ khung: xin khung khoá một lần (lõi đếm như một khung lỗi).
                if verdict == 2 {
                    session(id)?.decoded(ok: false)
                }
                return
            }
            lane.queue.async { [weak self] in
                guard let self else { return }
                let ok = self.decoder(for: lane)?.handle(record) ?? false
                self.lock.withLock { lane.pending -= 1 }
                self.session(id)?.decoded(ok: ok)
            }
        case .heartbeat, .requestKeyFrame:
            break
        case .close(let reason):
            logger.notice(
                "Kết nối camera máy con \(id.rawValue, privacy: .public) đóng (\(reason.rawValue, privacy: .public)); giữ khung cuối"
            )
            let lane = lock.withLock { () -> Lane? in
                if let current = sessions[id], current.isClosed { sessions[id] = nil }
                return lanes[id]
            }
            lane?.queue.async { lane?.decoder?.reset() }
        }
    }

    private func lane(for id: InputSourceID) -> Lane {
        let (lane, created): (Lane, Bool) = lock.withLock {
            if let lane = lanes[id] { return (lane, false) }
            let lane = Lane(id: id)
            lanes[id] = lane
            return (lane, true)
        }
        if created, let hub {
            hub.register(lane.source)
        }
        return lane
    }

    private func session(_ id: InputSourceID) -> NodeUplinkSession? {
        lock.withLock { sessions[id] }
    }

    /// Trên hàng đợi của làn.
    private func decoder(for lane: Lane) -> NodeInputDecoder? {
        if let decoder = lane.decoder { return decoder }
        guard let device, let made = NodeInputDecoder(device: device, source: lane.source) else {
            logger.warning("Không tạo được bộ giải nén cho camera máy con \(lane.source.id.rawValue, privacy: .public)")
            return nil
        }
        lane.decoder = made
        return made
    }
}

/// Trỏ yếu tới bộ nhận cho closure `deliver` của ``NodeUplinkIntake`` (tạo trước khi bộ nhận xong khởi tạo).
private final class DeliverForward: @unchecked Sendable {
    private let lock = NSLock()
    private weak var stored: NodeUplinkReceiver?

    var target: NodeUplinkReceiver? {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}
