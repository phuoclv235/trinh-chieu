import Foundation

/// Một điểm cần xem trước buổi nhóm (TD.8). Câu chữ tiếng Việt cho từng loại thuộc tầng App; lõi chỉ mang dữ liệu.
public struct PreflightFinding: Sendable, Hashable, Codable, Identifiable {
    /// Mức nặng: Biết thôi, Nên sửa, Chặn.
    public enum Severity: Int, Sendable, Codable, Comparable {
        case info
        case shouldFix
        case blocking

        public static func < (lhs: Self, rhs: Self) -> Bool {
            lhs.rawValue < rhs.rawValue
        }
    }

    /// Loại điểm cần xem. PR 2 (Mac) thêm các loại của nhóm Máy.
    public enum Kind: String, Sendable, Codable, CaseIterable {
        /// Mục trỏ tới bài hát hoặc bài trình chiếu không còn trong thư viện.
        case missingDocument
        /// Media (của mục, nhạc của mục, nền hay ảnh, video trong trang) không có trong thư viện.
        case missingMedia
        /// Media có bản ghi nhưng tệp trên đĩa thiếu hoặc 0 byte (ổ NAS chưa gắn).
        case missingMediaFile
        /// Mục Kinh Thánh dùng bản dịch chưa nhập.
        case missingTranslation
        /// Địa chỉ Kinh Thánh không phân giải được.
        case unresolvedReference
        /// Bài không có trang nào.
        case emptyPresentation
        /// Có trang mà mọi ô chữ đều rỗng.
        case emptyTextBox
        /// Mẫu trình bày mà mục hoặc bài trỏ tới không còn.
        case missingTheme
        /// Cảnh đầu ra mà một đầu ra đang dùng không còn.
        case missingLook
        /// Cảnh đầu ra đang dùng có vùng Nguồn vào mà máy này không có trong danh sách Nguồn bắt hình (TZ.4);
        /// `subject` là ``PreflightContent/MissingInput/subject``.
        case missingInput
        /// Hành động khi vào mục (TD.9) trỏ tới Cảnh đầu ra, nguồn vào hay Thao tác nhanh không còn: hành động đó sẽ bị
        /// bỏ qua. `subject` là `look:<mã>`, `input:<mã>`, `macro:<mã>`, `device:<mã>` (thiết bị ngoài không có trên máy, N11),
        /// `lightScene:<mã>` (Cảnh đèn đã xoá, TL.8) hoặc `lightBase:<mã>` (nhả một Cảnh đèn nền, TL.8). Media đã mất đi theo ``missingMedia``.
        case brokenItemAction
        /// Cảnh đi kèm (T1.31) của bài hay media trong mục đã xoá: lên màn thì giữ Cảnh đang chiếu. `subject` là mã Cảnh.
        case missingAttachedLook
        /// Thời lượng dự kiến cộng lại vượt giờ kết thúc dự kiến.
        case overPlannedTime
        /// Mục có việc "Khi tới giờ bắt đầu" (Vòng trước giờ nhóm, TD.6) mà chương trình chưa đặt giờ bắt đầu.
        case loopWithoutPlannedStart
        /// Chương trình có hành động Bắt đầu ghi hình mà không có Dừng ở chỗ nào phía sau (TG.2): bản ghi chỉ dừng khi
        /// chạm trần. Gắn vào mục có lần Bắt đầu cuối chưa dừng.
        case recordingStartWithoutStop
        /// Một phép kiểm quá thời hạn hoặc gặp lỗi: chưa kiểm được phần đó.
        case checkIncomplete

        // Nhóm Máy (PR 2): phép kiểm chạy trên máy Mac, chỉ khi bấm nút.

        /// Phông dùng trong chương trình không cài trên máy (sẽ thay phông).
        case missingFont
        /// Mở hoặc giải mã thử media thất bại, hoặc quá thời hạn.
        case undecodableMedia
        /// Video không giải được bằng phần cứng (tốn CPU, dễ rớt khung).
        case softwareDecode
        /// Ảnh lớn hơn 8192 px một chiều.
        case oversizedImage
        /// Đầu ra đã gán cho một màn mà màn đó không có mặt.
        case outputUnattached
        /// Màn đầu ra đang chứa cửa sổ điều khiển, hoặc không hiện được đầu ra lên màn đó.
        case outputUnavailable
        /// Hai đầu ra cùng gán một màn.
        case outputSharedScreen
        /// Thiết bị phát âm thanh đã chọn không có mặt.
        case audioDeviceMissing
        /// Phiên dịch thiếu khoá API.
        case interpretationKeyMissing
        /// Phiên dịch cần mạng mà máy không có mạng.
        case interpretationOffline
        /// Micro đã chọn cho phiên dịch không có mặt.
        case interpretationMicrophoneMissing
        /// Chương trình hoặc Cài đặt dùng Nguồn Zoom, nguồn bắt hình mà chưa cấp quyền Ghi màn hình.
        case screenCaptureDenied
        /// Camera đang ghim hoặc nằm trong bố cục đang chọn mà chưa cắm, chưa bật hay chưa nhận ra (TV.1).
        case cameraMissing
        /// Thư mục ghi hình không có mặt hoặc không ghi được (TG.1).
        case recordingFolderUnavailable
        /// Chỗ trống của thư mục ghi hình không đủ 3 giờ ghi (TG.1); `subject` là số phút còn ghi được.
        case recordingSpaceLow
        /// Đĩa của thư viện còn dưới 2 GB.
        case lowDiskSpace
        /// Máy đang nóng (`thermalState` từ `serious`).
        case thermalPressure
        /// Máy đang chạy pin.
        case onBattery
        /// Chia sẻ hình (TX.1) đang bật mà không mở được máy chủ Syphon; `subject` là tên các hình, ngăn bằng ", ".
        case sharedOutputFailed
        /// Chia sẻ hình đang có app nhận; `subject` là số hình đang có app nhận.
        case sharedOutputReceiving

        // PR 3 (Mac).

        /// Chữ vẫn tràn ô ở cỡ nhỏ nhất của tự co chữ; `subject` là `<tên bài>\u{1F}<số trang>`.
        case textOverflow
        /// Màn đầu ra chạy dưới 50 Hz (thường là HDMI 4K 30 Hz): video, chuyển cảnh giật.
        /// `subject` là `<đầu ra>\u{1F}<màn>\u{1F}<số Hz>`.
        case outputLowRefresh
        /// Màn đầu ra khác tỉ lệ khung vẽ đã nhập trong Cài đặt: hình sẽ có viền đen.
        /// `subject` là `<đầu ra>\u{1F}<màn>\u{1F}<rộng×cao của màn>\u{1F}<rộng×cao khung vẽ>`.
        case outputResolutionMismatch
        /// Một ứng dụng khác chiếm CPU trên 50% (một nhân); `subject` là `<tên>\u{1F}<phần trăm>`.
        case busyCPU
        /// Máy con đang được gán màn mà mất liên lạc (TM.5); `subject` là tên máy con.
        case nodeOffline
        /// Máy con khác phiên bản hay không đọc được cảnh (TM.5); `subject` là tên máy con.
        case nodeVersion
        /// Máy con còn thiếu media (TM.5); `subject` là tên máy con, `\u{1F}`, số media.
        case nodeMissingMedia
        /// Máy con thiếu phông (TM.5); `subject` là tên máy con, `\u{1F}`, tên các phông.
        case nodeMissingFonts
        /// Một dòng Lưu ý hay Lỗi của phòng phụ (TM.18); `subject` theo ``PreflightExternalFinding/finding(_:)``.
        case farRoom

        // Máy dự phòng (TM.11 mục 9). Không điểm nào ở mức Chặn: máy dự phòng hỏng không cản buổi nhóm. `subject` là
        // tiêu đề, `\u{1F}`, mô tả: hai câu dựng ở `StandbyText.preflightFindings` vì cần tên máy, số tệp, phiên bản.

        /// Máy dự phòng chưa nối.
        case standbyOffline
        /// Máy dự phòng khác phiên bản, hay không đọc được trạng thái buổi nhóm.
        case standbyVersion
        /// Máy dự phòng còn thiếu tệp thư viện.
        case standbyMissingFiles
        /// Máy dự phòng chưa báo tình trạng thư viện.
        case standbyLibraryUnknown
        /// Máy dự phòng chưa có khoá API.
        case standbyNoAPIKey
        /// Máy dự phòng chưa cài Cầu nối Zoom hay chưa đăng nhập.
        case standbyNoZoomBridge
        /// Chưa diễn tập chuyển máy trong 30 ngày.
        case standbyRehearsalDue

        // Đèn (TL.8 mục 5.5). Không điểm nào ở mức Chặn: đèn hỏng không được cản việc chiếu.

        /// Chương trình có hành động đèn mà điều khiển đèn đang tắt trên máy này; `subject` là số hành động.
        case lightingOff
        /// Chưa thấy dây USB-DMX. Nên sửa khi chương trình có hành động đèn, không thì Biết thôi.
        case lightCableMissing
        /// Giàn đèn có vấn đề; `subject` là số vấn đề.
        case lightRigIssues
        /// Tắt đèn đang bật.
        case lightBlackout
        /// Cần tổng đèn thấp; `subject` là phần trăm.
        case lightMasterLow
        /// Đang xem thử một Cảnh đèn chưa lưu.
        case lightPreviewing

        /// Tự sao lưu đang bật mà chương trình sắp tới chưa có bản sao lưu mới (TS.4); `subject` là câu đã dựng
        /// (``PreflightMachineFacts/backupMissing``).
        case backupMissing

        /// Camera PTZ mà chương trình có hành động gọi vị trí nhớ không trả lời trong 2 giây (TV.4 PR 3c); `subject` là
        /// tên các camera, ngăn bằng ", ". Nên sửa, không chặn: camera hỏng không được cản việc chiếu.
        case ptzNoAnswer

        /// Có Nguồn trang web bật tiếng mà tiếng trang chưa tới được đường tiếng clip (TH.1 mục 7); `subject` là câu lý do.
        case webPageAudioMissing
    }

    /// Ổn định qua các lần kiểm: loại, mục và đối tượng. Giao diện dùng để giữ trạng thái mở, đóng.
    public var id: String
    public var kind: Kind
    public var severity: Severity
    /// Mục chương trình, cho nút "Tới mục". `nil` là điểm chung (đầu ra, giờ).
    public var planItemID: UUID?
    /// Tên bài, đường dẫn tệp (giao diện hiện tên tệp), mã bản dịch: dữ liệu, không phải câu chữ giao diện.
    public var subject: String

    public init(kind: Kind, severity: Severity, planItemID: UUID? = nil, subject: String) {
        self.kind = kind
        self.severity = severity
        self.planItemID = planItemID
        self.subject = subject
        id = [kind.rawValue, planItemID?.uuidString ?? "-", subject].joined(separator: ":")
    }
}

/// Các điểm cùng loại, gộp thành một dòng mở ra được ("3 mục thiếu media").
public struct PreflightGroup: Sendable, Hashable {
    public var kind: PreflightFinding.Kind
    /// Mức nặng nhất trong nhóm.
    public var severity: PreflightFinding.Severity
    public var findings: [PreflightFinding]

    public init(kind: PreflightFinding.Kind, severity: PreflightFinding.Severity, findings: [PreflightFinding]) {
        self.kind = kind
        self.severity = severity
        self.findings = findings
    }
}

extension PreflightFinding.Kind {
    /// Loại của nhóm Nội dung (``Preflight/contentChecks``, tự kiểm khi sửa chương trình): mọi loại khai báo tới
    /// ``checkIncomplete``, cộng ``lightingOff`` (``ItemActionCheck`` báo). Loại nhóm Máy chỉ có khi bấm Kiểm tra.
    public var isContent: Bool {
        if self == .lightingOff { return true }
        let all = Self.allCases
        guard let index = all.firstIndex(of: self), let last = all.firstIndex(of: .checkIncomplete) else {
            return false
        }
        return index <= last
    }
}

/// Kết quả một lần kiểm tra trước buổi nhóm.
public struct PreflightReport: Sendable, Hashable, Codable {
    /// Đã sắp: mức nặng trước, rồi theo thứ tự mục trong chương trình, điểm chung cuối.
    public var findings: [PreflightFinding]
    public var checkedAt: Date
    public var itemCount: Int

    public init(findings: [PreflightFinding], checkedAt: Date, itemCount: Int) {
        self.findings = findings
        self.checkedAt = checkedAt
        self.itemCount = itemCount
    }

    /// Kết quả đầy đủ (bấm Kiểm tra) với phần Nội dung lấy từ lần tự kiểm `content` mới hơn: đổi Cảnh, sửa chương trình
    /// thì dòng Nội dung cập nhật ngay, dòng nhóm Máy giữ tới lần bấm sau (Phuoc 31/12: đổi Cảnh LED mà dòng báo còn).
    public func replacingContent(with content: PreflightReport, itemOrder: [UUID: Int] = [:]) -> PreflightReport {
        let fresh = Set(content.findings.map(\.kind))
        let kept = findings.filter { !$0.kind.isContent && !fresh.contains($0.kind) }
        return PreflightReport(
            findings: Self.sorted(content.findings + kept, itemOrder: itemOrder), checkedAt: content.checkedAt,
            itemCount: content.itemCount)
    }

    /// Mức nặng nhất, `nil` khi sạch.
    public var worst: PreflightFinding.Severity? {
        findings.map(\.severity).max()
    }

    /// Gộp theo loại, theo thứ tự xuất hiện của loại trong danh sách đã sắp.
    public func grouped() -> [PreflightGroup] {
        var order: [PreflightFinding.Kind] = []
        var byKind: [PreflightFinding.Kind: [PreflightFinding]] = [:]
        for finding in findings {
            if byKind[finding.kind] == nil {
                order.append(finding.kind)
            }
            byKind[finding.kind, default: []].append(finding)
        }
        return order.map { kind in
            let members = byKind[kind] ?? []
            let severity = members.map(\.severity).max() ?? .info
            return PreflightGroup(kind: kind, severity: severity, findings: members)
        }
    }

    /// Gộp báo cáo nhóm Máy vào báo cáo nhóm Nội dung: bỏ điểm trùng `id`, sắp lại, giữ giờ kiểm của `self`.
    public func merging(_ other: PreflightReport, itemOrder: [UUID: Int]) -> PreflightReport {
        var seen: Set<String> = []
        let unique = (findings + other.findings).filter { seen.insert($0.id).inserted }
        return PreflightReport(
            findings: Self.sorted(unique, itemOrder: itemOrder), checkedAt: checkedAt,
            itemCount: max(itemCount, other.itemCount))
    }

    /// Sắp các điểm: mức nặng trước, rồi thứ tự mục trong chương trình (điểm chung sau cùng), rồi loại, rồi `id`.
    public static func sorted(_ findings: [PreflightFinding], itemOrder: [UUID: Int]) -> [PreflightFinding] {
        findings.sorted { lhs, rhs in
            if lhs.severity != rhs.severity {
                return lhs.severity > rhs.severity
            }
            let left = lhs.planItemID.flatMap { itemOrder[$0] } ?? Int.max
            let right = rhs.planItemID.flatMap { itemOrder[$0] } ?? Int.max
            if left != right {
                return left < right
            }
            if lhs.kind != rhs.kind {
                return lhs.kind.rawValue < rhs.kind.rawValue
            }
            return lhs.id < rhs.id
        }
    }
}
