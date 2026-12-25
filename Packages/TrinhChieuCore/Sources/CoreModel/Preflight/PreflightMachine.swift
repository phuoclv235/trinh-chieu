import Foundation

/// Những gì tầng Mac đọc được về máy lúc bấm "Kiểm tra" (TD.8 PR 2). Dữ liệu thuần, chụp trên luồng chính rồi đưa
/// sang ``MachineFactsCheck`` để quy ra điểm cần xem; nhờ vậy cách quy được test trên Linux.
public struct PreflightMachineFacts: Sendable, Equatable {
    /// Một đầu ra đã gán màn: tên đầu ra (đã dịch) và tên màn lúc gán.
    public struct Output: Sendable, Equatable {
        public var role: String
        public var screen: String

        public init(role: String, screen: String) {
            self.role = role
            self.screen = screen
        }
    }

    /// Đầu ra gán cho màn không có mặt.
    public var unattachedOutputs: [Output] = []
    /// Đầu ra có màn nhưng không hiện được (màn đang chứa cửa sổ điều khiển, hoặc gắn lỗi).
    public var unavailableOutputs: [Output] = []
    /// Tên các màn bị hai đầu ra trở lên cùng gán.
    public var sharedScreens: [String] = []
    /// Tên thiết bị phát âm thanh đã chọn mà không có mặt.
    public var missingAudioDevice: String?
    /// Phiên dịch: có cần kiểm không (đang chạy, đang nghe, hoặc đã có khoá, tức là định dùng).
    public var interpretationInUse = false
    /// Tên các khoá API phiên dịch còn thiếu (`gemini`, `anthropic`).
    public var missingInterpretationKeys: [String] = []
    public var isOnline = true
    /// Tên micro đã chọn cho phiên dịch mà không có mặt.
    public var missingMicrophone: String?
    /// Chương trình hoặc Cài đặt dùng Nguồn Zoom hay nguồn bắt hình.
    public var needsScreenCapture = false
    public var hasScreenCapturePermission = true
    /// Thư mục ghi hình (TG.1), chỉ khi bạn đã từng ghi hoặc đã chọn thư mục ghi; `nil` thì bỏ qua phép kiểm.
    public var recording: RecordingFolderFacts?
    /// Tên các camera cần dùng mà không tìm ra thiết bị (``CameraMatcher/missing(needed:in:among:)``).
    public var missingCameras: [String] = []
    /// Dung lượng trống của ổ thư viện (byte); `nil` khi không đọc được.
    public var freeDiskBytes: Int64?
    /// `ProcessInfo.thermalState` từ `serious` trở lên.
    public var isHot = false
    public var isOnBattery = false
    /// Chia sẻ hình (TX.1): tên các hình không mở được máy chủ Syphon; rỗng khi tắt hay mọi hình đều mở.
    public var failedSharedOutputs: [String] = []
    /// Số Hình chia sẻ đang có app nhận.
    public var receivingSharedOutputs = 0
    /// Họ phông đã cài trên máy; `nil` khi chưa đọc được (bỏ qua phép kiểm phông).
    public var installedFonts: Set<String>?
    /// Chế độ hiện tại của các màn đang giữ đầu ra (PR 3).
    public var outputModes: [OutputMode] = []
    /// Ứng dụng khác đang chạy và phần trăm CPU (100 là một nhân) đo trong khoảng ngắn lúc bấm Kiểm tra (PR 3).
    public var processLoads: [ProcessLoad] = []
    /// Máy con đã ghép và đang được gán màn (TM.5): chỉ khi "Cho máy con nối vào" đang bật.
    public var nodes: [Node] = []
    /// Phòng phụ (TM.18): các dòng Lưu ý và Lỗi đã xét ở `NodeSync`.
    public var farRooms: [PreflightExternalFinding] = []
    /// Điểm cần xem của Máy dự phòng (TM.11), đã có câu chữ (`StandbyText.preflightFindings`); rỗng khi không đánh dấu máy
    /// nào hay đã sẵn sàng.
    public var standby: [PreflightFinding] = []
    /// Mảng Đèn (TL.8); `nil` khi công tắc "Dùng điều khiển đèn" tắt.
    public var lighting: LightingFacts?
    /// Tự sao lưu (TS.4) đang bật mà chương trình đang mở chưa có bản mới: câu ngắn cho dòng phụ ("Bản gần nhất:
    /// 13/12 20:00", "Chưa có bản nào"); `nil` khi đã có bản mới hay tự sao lưu tắt.
    public var backupMissing: String?
    /// Tên các camera PTZ chương trình dùng mà không trả lời trong 2 giây (TV.4 PR 3c).
    public var silentPTZCameras: [String] = []
    /// Lý do tiếng Nguồn trang web chưa tới đường tiếng clip, khi có trang bật tiếng (TH.1 mục 7); `nil` khi ổn.
    public var webPageAudioProblem: String?

    public init() {}

    /// Tình trạng mảng Đèn lúc bấm Kiểm tra (TL.8 mục 5.5).
    public struct LightingFacts: Sendable, Equatable {
        /// Dây USB-DMX đang nối.
        public var cableConnected: Bool
        /// Số vấn đề của Giàn đèn.
        public var rigIssueCount: Int
        /// Tắt đèn đang bật.
        public var isBlackout: Bool
        /// Cần tổng, 0...1.
        public var grandMaster: Double
        /// Đang xem thử một Cảnh đèn chưa lưu.
        public var isPreviewing: Bool

        public init(
            cableConnected: Bool, rigIssueCount: Int = 0, isBlackout: Bool = false, grandMaster: Double = 1,
            isPreviewing: Bool = false
        ) {
            self.cableConnected = cableConnected
            self.rigIssueCount = max(rigIssueCount, 0)
            self.isBlackout = isBlackout
            self.grandMaster = grandMaster
            self.isPreviewing = isPreviewing
        }
    }

    /// Cần tổng đèn dưới mức này (10%) thì báo.
    public static let lowGrandMaster = 0.1

    /// Chế độ của một màn đang giữ đầu ra, cùng khung vẽ bạn đã nhập cho đầu ra đó (nếu có).
    public struct OutputMode: Sendable, Equatable {
        public var role: String
        public var screen: String
        public var pixelSize: PixelSize
        /// Tần số làm tươi (Hz); 0 khi macOS không cho biết.
        public var refreshRate: Int
        /// Khung vẽ tự nhập ở Cài đặt; `nil` là theo điểm ảnh thật của màn (không thể lệch).
        public var canvas: PixelSize?

        public init(role: String, screen: String, pixelSize: PixelSize, refreshRate: Int, canvas: PixelSize? = nil) {
            self.role = role
            self.screen = screen
            self.pixelSize = pixelSize
            self.refreshRate = refreshRate
            self.canvas = canvas
        }
    }

    /// Một tiến trình khác và mức CPU của nó.
    public struct ProcessLoad: Sendable, Equatable {
        public var name: String
        /// Phần trăm của một nhân (một tiến trình nhiều luồng có thể vượt 100).
        public var percent: Double

        public init(name: String, percent: Double) {
            self.name = name
            self.percent = percent
        }
    }

    /// Dưới tần số này là màn đầu ra làm video giật (24p, 30p hiện không đều; chuyển cảnh nhảy bậc).
    public static let minimumRefreshRate = 50
    /// Lệch tỉ lệ khung hình quá mức này (1%) là có viền đen.
    public static let aspectTolerance = 0.01
    /// Ứng dụng khác chiếm CPU trên mức này (phần trăm một nhân) thì báo.
    public static let busyCPUPercent = 50.0

    /// Tình trạng một máy con lúc bấm Kiểm tra (dựng từ `NodeStatus` ở tầng ứng dụng).
    public struct Node: Sendable, Equatable {
        public var name: String
        /// Không nghe được máy con từ 10 giây.
        public var offline: Bool
        /// Khác phiên bản, hoặc máy con không đọc được cảnh.
        public var incompatible: Bool
        public var missingMedia: Int
        public var missingFonts: [String]

        public init(name: String, offline: Bool, incompatible: Bool, missingMedia: Int, missingFonts: [String]) {
            self.name = name
            self.offline = offline
            self.incompatible = incompatible
            self.missingMedia = max(missingMedia, 0)
            self.missingFonts = missingFonts
        }
    }

    /// Thư mục ghi hình lúc bấm Kiểm tra.
    public struct RecordingFolderFacts: Sendable, Equatable {
        /// Đường dẫn hiện cho người dùng.
        public var path: String
        /// Thư mục có mặt và ghi được.
        public var isWritable: Bool
        /// Chỗ trống (byte); `nil` khi không đọc được.
        public var freeBytes: Int64?
        public var settings: RecordingSettings

        public init(path: String, isWritable: Bool, freeBytes: Int64?, settings: RecordingSettings) {
            self.path = path
            self.isWritable = isWritable
            self.freeBytes = freeBytes
            self.settings = settings
        }
    }

    /// Ngưỡng báo đĩa đầy: 2 GB.
    public static let lowDiskThreshold: Int64 = 2_000_000_000
}

/// Phông được dùng trong chương trình: họ phông và các mục dùng nó.
public struct PreflightFontUse: Sendable, Equatable {
    public var family: String
    public var itemIDs: [UUID]

    public init(family: String, itemIDs: [UUID]) {
        self.family = family
        self.itemIDs = itemIDs
    }
}

extension PreflightContent {
    /// Họ phông mà các ô chữ của chương trình dùng (kiểu ô mẫu đã áp phần đè), theo thứ tự gặp. Bỏ phông hệ thống.
    @MainActor public static func fonts(plan: ServicePlan, provider: any ShowContentProvider) -> [PreflightFontUse] {
        var order: [String] = []
        var byFamily: [String: [UUID]] = [:]
        let saved = provider.plan(plan.id) == plan
        for item in plan.items where item.isLiveable {
            let byItem = saved ? provider.sequence(for: .planItem(planID: plan.id, itemID: item.id)) : nil
            guard let sequence = byItem ?? item.preflightSource.flatMap({ provider.sequence(for: $0) }) else {
                continue
            }
            let theme = provider.theme(sequence.themeID)
            for entry in sequence.slides {
                for case .text(let text) in entry.slide.elements {
                    let family = text.resolvedStyle(in: theme).fontFamily.trimmingCharacters(in: .whitespaces)
                    guard !family.isEmpty, family.lowercased() != "system" else { continue }
                    if byFamily[family] == nil {
                        order.append(family)
                    }
                    if byFamily[family]?.contains(item.id) != true {
                        byFamily[family, default: []].append(item.id)
                    }
                }
            }
        }
        return order.map { PreflightFontUse(family: $0, itemIDs: byFamily[$0] ?? []) }
    }
}

/// Quy ``PreflightMachineFacts`` và phông của chương trình ra điểm cần xem nhóm Máy (bảng mục 2 của đặc tả TD.8).
public struct MachineFactsCheck: PreflightCheck {
    public let name = "machine"
    public var facts: PreflightMachineFacts
    public var fonts: [PreflightFontUse]

    public init(facts: PreflightMachineFacts, fonts: [PreflightFontUse] = []) {
        self.facts = facts
        self.fonts = fonts
    }

    public func run(_ content: PreflightContent) async throws -> [PreflightFinding] {
        var found: [PreflightFinding] = []
        for output in facts.unattachedOutputs {
            found.append(
                PreflightFinding(
                    kind: .outputUnattached, severity: .blocking, subject: "\(output.role)\u{1F}\(output.screen)"))
        }
        for output in facts.unavailableOutputs {
            found.append(
                PreflightFinding(
                    kind: .outputUnavailable, severity: .blocking, subject: "\(output.role)\u{1F}\(output.screen)"))
        }
        for screen in facts.sharedScreens {
            found.append(PreflightFinding(kind: .outputSharedScreen, severity: .blocking, subject: screen))
        }
        if let device = facts.missingAudioDevice {
            found.append(PreflightFinding(kind: .audioDeviceMissing, severity: .blocking, subject: device))
        }
        if facts.interpretationInUse {
            for key in facts.missingInterpretationKeys {
                found.append(PreflightFinding(kind: .interpretationKeyMissing, severity: .blocking, subject: key))
            }
            if !facts.isOnline {
                found.append(PreflightFinding(kind: .interpretationOffline, severity: .blocking, subject: "network"))
            }
            if let microphone = facts.missingMicrophone {
                found.append(
                    PreflightFinding(kind: .interpretationMicrophoneMissing, severity: .blocking, subject: microphone))
            }
        }
        if facts.needsScreenCapture, !facts.hasScreenCapturePermission {
            found.append(PreflightFinding(kind: .screenCaptureDenied, severity: .blocking, subject: "screen-capture"))
        }
        if let recording = facts.recording {
            if !recording.isWritable {
                found.append(
                    PreflightFinding(kind: .recordingFolderUnavailable, severity: .shouldFix, subject: recording.path))
            } else if let free = recording.freeBytes,
                !RecordingSpaceGuard.coversPreflight(freeBytes: free, settings: recording.settings)
            {
                let minutes = RecordingSpaceGuard.minutesLeft(freeBytes: free, settings: recording.settings)
                found.append(PreflightFinding(kind: .recordingSpaceLow, severity: .shouldFix, subject: String(minutes)))
            }
        }
        for camera in facts.missingCameras {
            found.append(PreflightFinding(kind: .cameraMissing, severity: .shouldFix, subject: camera))
        }
        if let installed = facts.installedFonts {
            let lowered = Set(installed.map { $0.lowercased() })
            for use in fonts where !lowered.contains(use.family.lowercased()) {
                for item in use.itemIDs {
                    found.append(
                        PreflightFinding(
                            kind: .missingFont, severity: .shouldFix, planItemID: item, subject: use.family))
                }
            }
        }
        for node in facts.nodes {
            // Máy con mất liên lạc thì báo cáo cũ không còn đáng tin: chỉ báo mất liên lạc.
            if node.offline {
                found.append(PreflightFinding(kind: .nodeOffline, severity: .blocking, subject: node.name))
                continue
            }
            if node.incompatible {
                found.append(PreflightFinding(kind: .nodeVersion, severity: .blocking, subject: node.name))
            }
            if node.missingMedia > 0 {
                found.append(
                    PreflightFinding(
                        kind: .nodeMissingMedia, severity: .shouldFix,
                        subject: "\(node.name)\u{1F}\(node.missingMedia)"))
            }
            if !node.missingFonts.isEmpty {
                found.append(
                    PreflightFinding(
                        kind: .nodeMissingFonts, severity: .shouldFix,
                        subject: "\(node.name)\u{1F}\(node.missingFonts.joined(separator: ", "))"))
            }
        }
        found.append(contentsOf: facts.farRooms.map { $0.finding(.farRoom) })
        found += facts.standby
        if let backup = facts.backupMissing {
            found.append(PreflightFinding(kind: .backupMissing, severity: .shouldFix, subject: backup))
        }
        if let free = facts.freeDiskBytes, free >= 0, free < PreflightMachineFacts.lowDiskThreshold {
            found.append(PreflightFinding(kind: .lowDiskSpace, severity: .info, subject: String(free)))
        }
        if facts.isHot {
            found.append(PreflightFinding(kind: .thermalPressure, severity: .info, subject: "thermal"))
        }
        if facts.isOnBattery {
            found.append(PreflightFinding(kind: .onBattery, severity: .info, subject: "battery"))
        }
        if !facts.failedSharedOutputs.isEmpty {
            found.append(
                PreflightFinding(
                    kind: .sharedOutputFailed, severity: .shouldFix,
                    subject: facts.failedSharedOutputs.joined(separator: ", ")))
        }
        if facts.receivingSharedOutputs > 0 {
            found.append(
                PreflightFinding(
                    kind: .sharedOutputReceiving, severity: .info, subject: String(facts.receivingSharedOutputs)))
        }
        found += Self.outputModeFindings(facts.outputModes)
        if let problem = facts.webPageAudioProblem {
            found.append(PreflightFinding(kind: .webPageAudioMissing, severity: .shouldFix, subject: problem))
        }
        if !facts.silentPTZCameras.isEmpty {
            found.append(
                PreflightFinding(
                    kind: .ptzNoAnswer, severity: .shouldFix, subject: facts.silentPTZCameras.joined(separator: ", ")))
        }
        if let lighting = facts.lighting {
            found += Self.lightingFindings(lighting, hasLightActions: content.lightActionCount > 0)
        }
        for load in facts.processLoads.sorted(by: { $0.percent > $1.percent })
        where load.percent > PreflightMachineFacts.busyCPUPercent {
            found.append(
                PreflightFinding(
                    kind: .busyCPU, severity: .info, subject: "\(load.name)\u{1F}\(Int(load.percent.rounded()))"))
        }
        return found
    }
}

extension MachineFactsCheck {
    /// Điểm cần xem của mảng Đèn (TL.8 mục 5.5). Không điểm nào ở mức Chặn.
    static func lightingFindings(
        _ lighting: PreflightMachineFacts.LightingFacts, hasLightActions: Bool
    ) -> [PreflightFinding] {
        var found: [PreflightFinding] = []
        if !lighting.cableConnected {
            found.append(
                PreflightFinding(
                    kind: .lightCableMissing, severity: hasLightActions ? .shouldFix : .info, subject: "cable"))
        }
        if lighting.rigIssueCount > 0 {
            found.append(
                PreflightFinding(kind: .lightRigIssues, severity: .shouldFix, subject: String(lighting.rigIssueCount)))
        }
        if lighting.isBlackout {
            found.append(PreflightFinding(kind: .lightBlackout, severity: .shouldFix, subject: "blackout"))
        }
        if lighting.grandMaster.isFinite, lighting.grandMaster < PreflightMachineFacts.lowGrandMaster {
            let percent = Int((max(lighting.grandMaster, 0) * 100).rounded())
            found.append(PreflightFinding(kind: .lightMasterLow, severity: .shouldFix, subject: String(percent)))
        }
        if lighting.isPreviewing {
            found.append(PreflightFinding(kind: .lightPreviewing, severity: .info, subject: "preview"))
        }
        return found
    }

    /// Màn đầu ra chạy dưới 50 Hz, hoặc khác tỉ lệ khung vẽ đã nhập. Mức Nên sửa: đầu ra vẫn hiện (lõi dựng hình co
    /// hình cho vừa), chỉ kém đẹp; đặc tả ghi Chặn khi Cài đặt còn lưu sẵn độ phân giải, nay Cài đặt chỉ lưu khung vẽ.
    static func outputModeFindings(_ modes: [PreflightMachineFacts.OutputMode]) -> [PreflightFinding] {
        var found: [PreflightFinding] = []
        for mode in modes {
            let head = "\(mode.role)\u{1F}\(mode.screen)"
            if mode.refreshRate > 0, mode.refreshRate < PreflightMachineFacts.minimumRefreshRate {
                found.append(
                    PreflightFinding(
                        kind: .outputLowRefresh, severity: .shouldFix, subject: "\(head)\u{1F}\(mode.refreshRate)"))
            }
            if let canvas = mode.canvas, canvas.width > 0, canvas.height > 0, mode.pixelSize.width > 0,
                mode.pixelSize.height > 0
            {
                let screenRatio = mode.pixelSize.width / mode.pixelSize.height
                let canvasRatio = canvas.width / canvas.height
                if abs(screenRatio / canvasRatio - 1) > PreflightMachineFacts.aspectTolerance {
                    found.append(
                        PreflightFinding(
                            kind: .outputResolutionMismatch, severity: .shouldFix,
                            subject: "\(head)\u{1F}\(Self.size(mode.pixelSize))\u{1F}\(Self.size(canvas))"))
                }
            }
        }
        return found
    }

    static func size(_ size: PixelSize) -> String {
        "\(Int(size.width.rounded()))×\(Int(size.height.rounded()))"
    }
}
