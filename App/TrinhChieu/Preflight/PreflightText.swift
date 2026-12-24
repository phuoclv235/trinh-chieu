import CoreModel
import Foundation
import NodeSync

/// Câu chữ tiếng Việt cho từng loại điểm cần xem (TD.8): một dòng gộp theo loại, ngắn để đọc trong 10 giây.
enum PreflightText {
    /// Việc bạn bấm được ở một dòng.
    enum Action: Equatable {
        case goToItem
        case openOutputSettings
        case openAudioSettings
        case openNodeSettings
        /// Máy dự phòng (TM.11): hướng dẫn cập nhật, diễn tập chuyển máy.
        case showStandbyUpdate
        case rehearseStandby
        case openScreenCapturePrivacy
        case revealInFinder
    }

    static func icon(_ kind: PreflightFinding.Kind) -> String {
        switch kind {
        case .missingDocument, .emptyPresentation, .emptyTextBox: return "music.note.list"
        case .missingMedia, .missingMediaFile, .undecodableMedia, .softwareDecode: return "film"
        case .oversizedImage: return "photo"
        case .missingTranslation, .unresolvedReference: return "book"
        case .missingTheme, .missingLook, .missingInput: return "rectangle.on.rectangle"
        case .brokenItemAction: return "bolt.slash"
        case .overPlannedTime: return "clock"
        case .loopWithoutPlannedStart: return "repeat"
        case .recordingStartWithoutStop: return "record.circle"
        case .checkIncomplete: return "hourglass"
        case .missingFont: return "textformat"
        case .outputUnattached, .outputUnavailable, .outputSharedScreen: return "display"
        case .audioDeviceMissing: return "speaker.wave.2"
        case .interpretationKeyMissing: return "key"
        case .interpretationOffline: return "wifi.slash"
        case .interpretationMicrophoneMissing: return "mic.slash"
        case .screenCaptureDenied: return "rectangle.dashed.badge.record"
        case .cameraMissing: return "video.slash"
        case .recordingFolderUnavailable, .recordingSpaceLow: return "record.circle"
        case .lowDiskSpace: return "internaldrive"
        case .thermalPressure: return "thermometer.high"
        case .onBattery: return "battery.25"
        case .sharedOutputFailed, .sharedOutputReceiving: return "rectangle.on.rectangle"
        case .textOverflow: return "text.badge.xmark"
        case .outputLowRefresh, .outputResolutionMismatch: return "display.trianglebadge.exclamationmark"
        case .busyCPU: return "cpu"
        case .nodeOffline, .nodeVersion, .nodeMissingMedia, .nodeMissingFonts, .farRoom: return "display.2"
        case .standbyOffline, .standbyVersion, .standbyMissingFiles, .standbyLibraryUnknown, .standbyRehearsalDue:
            return "display.2"
        case .standbyNoAPIKey: return "key"
        case .standbyNoZoomBridge: return "video"
        case .lightingOff, .lightCableMissing, .lightRigIssues, .lightBlackout, .lightMasterLow, .lightPreviewing:
            return "lightbulb"
        case .backupMissing: return "externaldrive"
        }
    }

    /// Dòng chính và dòng phụ của một nhóm.
    static func lines(for group: PreflightGroup) -> (title: String, detail: String) {
        let count = group.findings.count
        let first = group.findings.first?.subject ?? ""
        let subjects = Array(Set(group.findings.map(\.subject)))
        switch group.kind {
        case .missingDocument:
            return (
                "\(count) mục trỏ tới bài không còn",
                String(localized: "Bài hát hoặc bài trình chiếu đã bị xoá khỏi thư viện")
            )
        case .missingMedia:
            return ("\(count) mục thiếu media trong thư viện", String(localized: "Media đã bị xoá khỏi thư viện"))
        case .missingMediaFile:
            return ("\(count) mục thiếu tệp media", String(localized: "Ổ NAS chưa gắn hoặc tệp đã dời"))
        case .missingTranslation:
            let codes = subjects.sorted().joined(separator: ", ")
            return ("Bản dịch \(codes) chưa nhập", "\(count) mục Kinh Thánh sẽ trống")
        case .unresolvedReference:
            return ("\(count) địa chỉ Kinh Thánh không đọc được", String(localized: "Kiểm lại tên sách, chương, câu"))
        case .emptyPresentation:
            return ("\(count) bài không có trang nào", String(localized: "Lên màn sẽ trống"))
        case .emptyTextBox:
            return ("\(count) bài có trang trống chữ", String(localized: "Mọi ô chữ của trang đều rỗng"))
        case .missingTheme:
            return ("\(count) mục dùng mẫu trình bày đã xoá", String(localized: "Sẽ dùng mẫu mặc định"))
        case .missingLook:
            return (String(localized: "Cảnh đầu ra đã xoá vẫn đang dùng"), "\(count) đầu ra sẽ về bố cục mặc định")
        case .missingInput:
            return ("\(count) nguồn vào chưa có trên máy này", String(localized: "Thêm lại ở Nguồn bắt hình"))
        case .brokenItemAction:
            let items = Set(group.findings.compactMap(\.planItemID)).count
            return (
                "\(items) mục có hành động trỏ tới thứ đã xoá",
                String(
                    localized:
                        "Cảnh đầu ra, nguồn vào, Thao tác nhanh, thiết bị ngoài hoặc Cảnh đèn không còn (hay lệnh nhả trỏ tới Cảnh đèn nền); hành động đó sẽ bị bỏ qua"
                )
            )
        case .overPlannedTime:
            return (
                "Dự kiến kết thúc lúc \(first)", String(localized: "Tổng thời lượng các mục vượt giờ kết thúc dự kiến")
            )
        case .loopWithoutPlannedStart:
            return (
                "\(count) vòng trước giờ nhóm chưa có giờ bắt đầu",
                String(localized: "Đặt giờ bắt đầu cho chương trình để đếm ngược và việc khi tới giờ chạy được")
            )
        case .recordingStartWithoutStop:
            return (
                String(localized: "Có Bắt đầu ghi hình mà chưa có Dừng phía sau"),
                String(localized: "Bản ghi sẽ chỉ dừng khi chạm trần; thêm hành động Dừng ghi hình ở mục cuối cần ghi")
            )
        case .checkIncomplete:
            return ("Chưa kiểm xong \(count) phần", String(localized: "Quá thời hạn hoặc gặp lỗi; bấm Kiểm lại"))
        case .missingFont:
            let title = subjects.count == 1 ? "Phông “\(first)” chưa cài" : "\(subjects.count) phông chưa cài"
            return (title, "\(Set(group.findings.compactMap(\.planItemID)).count) mục sẽ dùng phông thay thế")
        case .undecodableMedia:
            return (
                "\(count) tệp media không giải mã được", String(localized: "Tệp hỏng, định dạng lạ hoặc mở quá 5 giây")
            )
        case .softwareDecode:
            return (
                "\(count) video không giải bằng phần cứng",
                String(localized: "Tốn CPU, dễ rớt khung; nên chuyển sang H.264, HEVC")
            )
        case .oversizedImage:
            return ("\(count) ảnh lớn hơn 8192 px", String(localized: "Nên thu nhỏ để nạp nhanh, đỡ tốn bộ nhớ"))
        case .outputUnattached:
            if count == 1 {
                let (role, screen) = outputParts(first)
                return ("Màn “\(screen)” chưa gắn", "\(role) không thấy màn này")
            }
            return ("\(count) đầu ra chưa gắn màn", String(localized: "Cắm màn hoặc chọn lại màn trong Cài đặt"))
        case .outputUnavailable:
            return (
                "\(count) đầu ra chưa hiện được", String(localized: "Màn đang chứa cửa sổ điều khiển, hoặc gắn lỗi")
            )
        case .outputSharedScreen:
            return ("Hai đầu ra cùng màn “\(first)”", String(localized: "Mỗi màn chỉ nên giữ một đầu ra"))
        case .audioDeviceMissing:
            return (
                "Thiết bị âm thanh “\(first)” không có mặt",
                String(localized: "Media sẽ im lặng thay vì phát ra loa máy Mac")
            )
        case .interpretationKeyMissing:
            return (String(localized: "Phiên dịch thiếu khoá API"), String(localized: "Menu Phiên dịch › Đặt khoá"))
        case .interpretationOffline:
            return (
                String(localized: "Phiên dịch cần mạng mà máy chưa có mạng"),
                String(localized: "Kiểm Wi‑Fi hoặc dây mạng")
            )
        case .interpretationMicrophoneMissing:
            return (
                String(localized: "Micro của phiên dịch không có mặt"),
                String(localized: "Cắm lại hoặc chọn micro khác ở bảng Phiên dịch")
            )
        case .screenCaptureDenied:
            return (
                String(localized: "Chưa cấp quyền Ghi màn hình"),
                String(localized: "Nguồn Zoom, nguồn bắt hình sẽ không có hình")
            )
        case .cameraMissing:
            let title = count == 1 ? "Camera “\(first)” chưa cắm" : "\(count) camera chưa cắm"
            return (title, String(localized: "Chưa cắm hoặc chưa bật chế độ phát qua USB"))
        case .recordingFolderUnavailable:
            return (
                String(localized: "Thư mục ghi hình không ghi được"),
                String(localized: "Ổ chưa cắm hoặc thư mục đã dời; bản ghi sẽ vào thư mục mặc định")
            )
        case .recordingSpaceLow:
            let minutes = Int(first) ?? 0
            return (
                "Thư mục ghi hình chỉ còn đủ \(minutes / 60) giờ \(minutes % 60) phút",
                String(localized: "Nên còn đủ 3 giờ ghi")
            )
        case .lowDiskSpace:
            let bytes = Int64(first) ?? 0
            let size = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
            return (
                "Đĩa thư viện còn \(size)", String(localized: "Dưới 2 GB: ghi tệp lời phiên dịch, bản ghi có thể lỗi")
            )
        case .thermalPressure:
            return (String(localized: "Máy đang nóng"), String(localized: "macOS có thể hạ xung, dễ rớt khung"))
        case .onBattery:
            return (String(localized: "Máy đang chạy pin"), String(localized: "Cắm sạc trước buổi nhóm"))
        case .sharedOutputFailed:
            return (
                String(localized: "Không mở được chia sẻ hình"),
                "\(first): Hệ thống đang thử lại, các đầu ra khác vẫn chạy"
            )
        case .sharedOutputReceiving:
            return (
                "Chia sẻ hình: \(first) hình có app đang nhận",
                String(localized: "OBS hay app khác đang nhận hình qua Syphon")
            )
        case .textOverflow:
            let items = Set(group.findings.compactMap(\.planItemID)).count
            return (
                "\(count) trang chữ tràn ô", "\(items) mục: co tới cỡ nhỏ nhất vẫn không vừa, dòng cuối bị cắt bằng “…”"
            )
        case .outputLowRefresh:
            let parts = fields(first)
            if count == 1, parts.count >= 3 {
                return ("Màn “\(parts[1])” chạy \(parts[2]) Hz", "\(parts[0]) dưới 50 Hz: video, chuyển cảnh sẽ giật")
            }
            return (
                "\(count) màn đầu ra chạy dưới 50 Hz",
                String(localized: "Video, chuyển cảnh sẽ giật; chọn 60 Hz trong Cài đặt hệ thống")
            )
        case .outputResolutionMismatch:
            let parts = fields(first)
            if count == 1, parts.count >= 4 {
                return (
                    "Màn “\(parts[1])” \(parts[2]) khác tỉ lệ khung vẽ \(parts[3])",
                    "\(parts[0]) sẽ có viền đen; sửa khung vẽ hoặc độ phân giải của màn"
                )
            }
            return (
                "\(count) màn khác tỉ lệ khung vẽ",
                String(localized: "Đầu ra sẽ có viền đen; sửa khung vẽ trong Cài đặt đầu ra")
            )
        case .busyCPU:
            let parts = fields(first)
            if count == 1, parts.count >= 2 {
                return (
                    "“\(parts[0])” đang dùng \(parts[1])% CPU",
                    String(localized: "Nên thoát trước buổi nhóm để đỡ rớt khung")
                )
            }
            return (
                "\(count) ứng dụng đang chiếm nhiều CPU", String(localized: "Nên thoát trước buổi nhóm để đỡ rớt khung")
            )
        case .nodeOffline:
            let title = count == 1 ? "Máy con “\(first)” mất liên lạc" : "\(count) máy con mất liên lạc"
            return (title, String(localized: "Màn của máy con đang giữ hình cuối; kiểm mạng và máy con"))
        case .nodeVersion:
            let title = count == 1 ? "Máy con “\(first)” khác phiên bản" : "\(count) máy con khác phiên bản"
            return (title, String(localized: "Máy con giữ hình đang chiếu, không nhận cảnh mới tới khi cập nhật"))
        case .nodeMissingMedia:
            let (name, value) = nodeParts(first)
            let title = count == 1 ? "Máy con “\(name)” còn thiếu \(value) media" : "\(count) máy con còn thiếu media"
            return (title, String(localized: "Đang chép; lớp thiếu tạm giữ hình cũ trên máy con"))
        case .nodeMissingFonts:
            let (name, value) = nodeParts(first)
            let title = count == 1 ? "Máy con “\(name)” thiếu phông" : "\(count) máy con thiếu phông"
            return (title, count == 1 ? "\(value). Cài tay trên máy con" : "Cài tay trên từng máy con")
        case .farRoom:
            return farRoomLines(group.findings.map(PreflightExternalFinding.init))
        case .standbyOffline, .standbyVersion, .standbyMissingFiles, .standbyLibraryUnknown, .standbyNoAPIKey,
            .standbyNoZoomBridge, .standbyRehearsalDue:
            // Lõi đã soạn sẵn hai dòng (`StandbyText.preflightFindings`).
            let (title, detail) = outputParts(first)
            return (title.isEmpty ? StandbyText.badge : title, detail.isEmpty ? StandbyText.toggleDetail : detail)
        case .lightingOff:
            return (
                "Chương trình có \(first) hành động đèn nhưng điều khiển đèn đang tắt trên máy này",
                String(localized: "Đèn sẽ không đổi; bật ở Cài đặt › Đèn nếu cần")
            )
        case .lightCableMissing:
            return (
                String(localized: "Chưa thấy dây USB-DMX"),
                String(localized: "Hành động đèn vẫn chạy nhưng đèn không nhận")
            )
        case .lightRigIssues:
            return ("Giàn đèn có \(first) vấn đề", String(localized: "Xem ở Cài đặt › Đèn"))
        case .lightBlackout:
            return (String(localized: "Tắt đèn đang bật"), String(localized: "Cảnh đèn chạy nhưng sân khấu vẫn tối"))
        case .lightMasterLow:
            return ("Cần tổng đèn đang ở \(first)%", String(localized: "Đèn sẽ rất tối dù Cảnh đèn đang chạy"))
        case .lightPreviewing:
            return (
                String(localized: "Đang xem thử một Cảnh đèn chưa lưu"),
                String(localized: "Lưu hoặc thôi xem thử ở cửa sổ Cảnh đèn")
            )
        case .backupMissing:
            return (
                String(localized: "Chương trình chưa có bản sao lưu mới"),
                (group.findings.first?.subject ?? "") + String(localized: ". Bấm Sao lưu ngay ở Cài đặt › Sao lưu")
            )
        }
    }

    /// Phòng phụ (TM.18): một dòng thì hiện thẳng; nhiều dòng thì mỗi kết quả một hàng, tên phòng chỉ ghi khi có từ hai phòng.
    private static func farRoomLines(_ rows: [PreflightExternalFinding]) -> (title: String, detail: String) {
        guard let first = rows.first else {
            return (String(localized: "Phòng phụ"), String(localized: "Không có gì cần xem"))
        }
        let name = first.source.isEmpty ? "" : " “\(first.source)”"
        if rows.count == 1 {
            let title = first.title.isEmpty ? "Phòng phụ\(name)" : "Phòng phụ\(name): \(first.title)"
            return (title, first.detail.isEmpty ? String(localized: "Xem ở Cài đặt › Máy con") : first.detail)
        }
        let isSingleRoom = Set(rows.map(\.source)).count == 1
        let details = rows.map { row in
            isSingleRoom ? "\(row.title): \(row.detail)" : "\(row.source) · \(row.title): \(row.detail)"
        }
        return ("Phòng phụ\(isSingleRoom ? name : ""): \(rows.count) điểm cần xem", details.joined(separator: "\n"))
    }

    /// Việc chung của cả nhóm (nút ở dòng gộp), khi các điểm không gắn với mục nào.
    static func groupAction(_ kind: PreflightFinding.Kind) -> Action? {
        switch kind {
        case .outputUnattached, .outputUnavailable, .outputSharedScreen, .missingLook, .outputLowRefresh,
            .outputResolutionMismatch:
            return .openOutputSettings
        case .audioDeviceMissing: return .openAudioSettings
        case .nodeOffline, .nodeVersion, .nodeMissingMedia, .nodeMissingFonts, .farRoom: return .openNodeSettings
        case .standbyOffline, .standbyMissingFiles, .standbyLibraryUnknown: return .openNodeSettings
        case .standbyVersion: return .showStandbyUpdate
        case .standbyRehearsalDue: return .rehearseStandby
        case .screenCaptureDenied: return .openScreenCapturePrivacy
        default: return nil
        }
    }

    static func actionTitle(_ action: Action) -> String {
        switch action {
        case .goToItem: return String(localized: "Tới mục")
        case .openOutputSettings: return String(localized: "Mở Cài đặt đầu ra")
        case .openAudioSettings: return String(localized: "Mở Cài đặt âm thanh")
        case .openNodeSettings: return String(localized: "Mở Cài đặt Máy con")
        case .showStandbyUpdate: return StandbyText.updateHelpButton
        case .rehearseStandby: return StandbyText.rehearseButton
        case .openScreenCapturePrivacy: return String(localized: "Mở quyền Ghi màn hình")
        case .revealInFinder: return String(localized: "Hiện trong Finder")
        }
    }

    /// Dòng con của một điểm gắn với mục: tên tệp hay tên bài, kèm số mục.
    static func subLine(_ finding: PreflightFinding, itemNumber: Int?) -> String {
        var subject = finding.subject
        if finding.kind == .textOverflow {
            let parts = fields(subject)
            subject = parts.count >= 2 ? "\(parts[0]) · trang \(parts[1])" : subject
        }
        if subject.hasPrefix("/") {
            subject = URL(fileURLWithPath: subject).lastPathComponent
        }
        guard let itemNumber else { return subject }
        return subject.isEmpty ? "Mục \(itemNumber)" : "\(subject) · mục \(itemNumber)"
    }

    /// Các phần của `subject` ngăn bằng U+001F.
    static func fields(_ subject: String) -> [String] {
        subject.split(separator: "\u{1F}", omittingEmptySubsequences: false).map(String.init)
    }

    /// Tên đầu ra và tên màn ghép trong `subject` của điểm đầu ra.
    static func outputParts(_ subject: String) -> (role: String, screen: String) {
        let parts = subject.split(separator: "\u{1F}", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        return (parts.first ?? "", parts.count > 1 ? parts[1] : "")
    }

    /// Tên máy con và giá trị (số media thiếu, danh sách phông) của điểm máy con (TM.5).
    static func nodeParts(_ subject: String) -> (name: String, value: String) {
        let parts = outputParts(subject)
        return (parts.role, parts.screen)
    }

    static func severityLabel(_ severity: PreflightFinding.Severity) -> String {
        switch severity {
        case .blocking: return String(localized: "CHẶN · sẽ hỏng trên màn")
        case .shouldFix: return String(localized: "NÊN SỬA · có thể xấu")
        case .info: return String(localized: "BIẾT THÔI")
        }
    }
}
