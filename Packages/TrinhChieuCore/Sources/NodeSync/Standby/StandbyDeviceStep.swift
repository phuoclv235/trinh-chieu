import CoreModel
import Foundation

/// Một "Lệnh thiết bị khi nhận quyền" (TM.11, mẫu `standby-steps-a`): gửi tới thiết bị ngoài (N11) ngay khi máy dự phòng
/// nhận điều khiển, ví dụ đổi nguồn LED sang cổng của máy dự phòng. Thứ tự gửi là thứ tự trong mảng.
public struct StandbyDeviceStep: Codable, Hashable, Sendable {
    /// Các khoảng chờ chọn được, giây. 0 là gửi ngay.
    public static let delayChoices = [0, 1, 2, 3, 5, 10]

    /// ``CoreModel/ExternalDevice/id``.
    public var device: UUID
    public var command: DeviceCommand
    /// Chờ bao lâu trước khi gửi lệnh này, tính từ lúc lệnh trước xong.
    public var delaySeconds: Int {
        didSet { delaySeconds = Self.cleaned(delaySeconds) }
    }

    public init(device: UUID, command: DeviceCommand, delaySeconds: Int = 0) {
        self.device = device
        self.command = command
        self.delaySeconds = Self.cleaned(delaySeconds)
    }

    /// Số lạ thì lấy lựa chọn kế trên; âm là 0, quá 10 là 10.
    static func cleaned(_ seconds: Int) -> Int {
        delayChoices.first { $0 >= seconds } ?? 10
    }

    private enum CodingKeys: String, CodingKey {
        case device, command, delaySeconds
    }

    /// `delaySeconds` thiếu (bản trước 2026-12-22) hay hỏng là gửi ngay.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            device: try container.decode(UUID.self, forKey: .device),
            command: try container.decode(DeviceCommand.self, forKey: .command),
            delaySeconds: ((try? container.decodeIfPresent(Int.self, forKey: .delaySeconds)) ?? nil) ?? 0)
    }

    /// Chỉ ghi `delaySeconds` khi có chờ: tệp giống hệt bản cũ khi không dùng.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(device, forKey: .device)
        try container.encode(command, forKey: .command)
        if delaySeconds > 0 {
            try container.encode(delaySeconds, forKey: .delaySeconds)
        }
    }
}

/// Gửi lần lượt một chuỗi lệnh. Dùng chung cho "Gửi thử cả chuỗi" và lúc nhận quyền thật, nên bản thử đúng như bản thật.
public enum StandbyStepRunner {
    /// Chờ đúng khoảng của từng lệnh rồi gửi; lệnh lỗi không dừng lệnh sau. Trả thứ tự (từ 0) các lệnh không gửi được.
    /// Tác vụ bị huỷ thì thôi gửi phần còn lại. `send` phải tự có thời hạn.
    @MainActor
    public static func run(
        _ steps: [StandbyDeviceStep],
        pause: @MainActor (Int) async -> Void = { try? await Task.sleep(for: .seconds($0)) },
        send: @MainActor (Int, StandbyDeviceStep) async -> Bool
    ) async -> [Int] {
        var failed: [Int] = []
        for (index, step) in steps.enumerated() {
            if step.delaySeconds > 0 {
                await pause(step.delaySeconds)
            }
            guard !Task.isCancelled else { break }
            if await send(index, step) == false {
                failed.append(index)
            }
        }
        return failed
    }
}

/// Bảng "Thêm lệnh": các lệnh chọn được, gom theo thiết bị.
public struct StandbyStepGroup: Hashable, Sendable, Identifiable {
    public struct Item: Hashable, Sendable {
        public var command: DeviceCommand
        public var title: String
        /// Đã nằm trong chuỗi.
        public var isAdded: Bool
    }

    public var id: UUID
    public var title: String
    public var items: [Item]

    /// Máy chiếu có sẵn lệnh chọn đầu vào và bốn lệnh cố định. OSC, MIDI không có danh sách chung: lấy các lệnh đã dùng
    /// trong hành động của thư viện (`used`) và trong chuỗi đang sửa. Thiết bị chưa có lệnh nào thì không có nhóm; thiết bị
    /// gỡ rồi, lệnh sai loại thì bỏ.
    public static func groups(
        devices: [ExternalDevice], used: [StandbyDeviceStep], steps: [StandbyDeviceStep]
    ) -> [StandbyStepGroup] {
        devices.compactMap { device in
            var commands: [DeviceCommand] = []
            if case .pjlink = device.link {
                commands = [
                    .input(31), .input(32), .powerOn, .powerOff, .shutter(true), .shutter(false),
                ].map { .pjlink($0) }
            }
            commands += (used + steps).filter { $0.device == device.id }.map(\.command)
            let added = Set(steps.filter { $0.device == device.id }.map(\.command))
            var seen: Set<DeviceCommand> = []
            let items = commands.filter { device.link.accepts($0) && seen.insert($0).inserted }.map {
                Item(command: $0, title: StandbyText.stepCommand($0), isAdded: added.contains($0))
            }
            guard !items.isEmpty else { return nil }
            return StandbyStepGroup(
                id: device.id, title: "\(device.name) · \(StandbyText.stepKind(device.link))", items: items)
        }
    }

    /// Mọi lệnh thiết bị trong thư viện: trang, mục chương trình, mẫu chương trình, Thao tác nhanh. Mỗi lệnh một lần, thứ
    /// tự ổn định. Duyệt cả thư viện nên gọi ngoài luồng chính.
    public static func commands(
        presentations: [Presentation], plans: [ServicePlan], templates: [PlanTemplate], macros: [Macro]
    ) -> [StandbyDeviceStep] {
        var found: Set<StandbyDeviceStep> = []
        for presentation in presentations {
            for slide in presentation.groups.flatMap(\.slides) where !slide.actions.isEmpty {
                found.formUnion(commands(in: slide.actions))
            }
        }
        for item in plans.flatMap(\.items) + templates.flatMap(\.items) {
            found.formUnion(commands(in: item.entryActions))
        }
        for macro in macros {
            found.formUnion(commands(in: macro.steps))
        }
        return found.sorted {
            ($0.command.summary, $0.device.uuidString) < ($1.command.summary, $1.device.uuidString)
        }
    }

    /// Các lệnh thiết bị nằm trong hành động.
    public static func commands(in actions: [SlideAction]) -> [StandbyDeviceStep] {
        actions.compactMap { action in
            guard case .sendDeviceCommand(let device, let command) = action else { return nil }
            return StandbyDeviceStep(device: device, command: command)
        }
    }
}
